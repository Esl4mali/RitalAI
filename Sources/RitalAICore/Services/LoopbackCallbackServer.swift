import Darwin
import Foundation

/// Minimal HTTP listener bound to 127.0.0.1 that waits for one OAuth callback.
public final class LoopbackCallbackServer: @unchecked Sendable {
    public enum Callback: Equatable, Sendable {
        case code(String)
        /// Right path but wrong `state`, or no code: answered with 400, and the listener keeps waiting.
        case rejected
        case notFound
    }

    public let port: UInt16
    private let descriptor: Int32
    private let lock = NSLock()
    private var cancelled = false

    public init() throws {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { throw OpenRouterAuth.AuthError.listenerFailed }

        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = 0
        address.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)

        let bound = withUnsafeMutablePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { generic in
                bind(fd, generic, length) == 0
                    && listen(fd, 4) == 0
                    && getsockname(fd, generic, &length) == 0
            }
        }
        guard bound else {
            close(fd)
            throw OpenRouterAuth.AuthError.listenerFailed
        }
        descriptor = fd
        port = UInt16(bigEndian: address.sin_port)
    }

    deinit {
        close(descriptor)
    }

    public func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }

    private var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    /// Waits for the callback carrying `expectedState` and returns its code.
    public func waitForCode(expectedState: String, timeout: TimeInterval = 300, closePageText: String) async throws -> String {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String, Error>) in
                DispatchQueue.global(qos: .userInitiated).async {
                    continuation.resume(with: Result {
                        try self.run(expectedState: expectedState, timeout: timeout, closePageText: closePageText)
                    })
                }
            }
        } onCancel: {
            self.cancel()
        }
    }

    private func run(expectedState: String, timeout: TimeInterval, closePageText: String) throws -> String {
        let deadline = Date().addingTimeInterval(timeout)
        while !isCancelled {
            guard Date() < deadline else { throw OpenRouterAuth.AuthError.timedOut }
            guard Self.waitReadable(descriptor, milliseconds: 250) else { continue }
            let client = accept(descriptor, nil, nil)
            guard client >= 0 else { continue }
            defer { close(client) }
            var noSigPipe: Int32 = 1
            setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))

            // Browsers may open a spare connection and send nothing: never wait long on one client.
            guard let requestLine = Self.readRequestLine(client) else { continue }
            switch Self.parse(requestLine: requestLine, expectedState: expectedState) {
            case .code(let code):
                Self.respond(client, status: "200 OK", body: closePageText)
                return code
            case .rejected:
                Self.respond(client, status: "400 Bad Request", body: "Invalid sign-in response.")
            case .notFound:
                Self.respond(client, status: "404 Not Found", body: "")
            }
        }
        throw CancellationError()
    }

    static func parse(requestLine: String, expectedState: String) -> Callback {
        let parts = requestLine.split(separator: " ")
        guard parts.count >= 2, parts[0] == "GET",
              let components = URLComponents(string: "http://localhost\(parts[1])"),
              components.path == "/callback" else {
            return .notFound
        }
        let items = components.queryItems ?? []
        guard !expectedState.isEmpty,
              items.first(where: { $0.name == "state" })?.value == expectedState,
              let code = items.first(where: { $0.name == "code" })?.value, !code.isEmpty else {
            return .rejected
        }
        return .code(code)
    }

    private static func waitReadable(_ fd: Int32, milliseconds: Int32) -> Bool {
        var descriptor = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
        return poll(&descriptor, 1, milliseconds) > 0
    }

    private static func readRequestLine(_ fd: Int32) -> String? {
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while data.count < 16_384, waitReadable(fd, milliseconds: 1000) {
            let count = recv(fd, &buffer, buffer.count, 0)
            guard count > 0 else { break }
            data.append(contentsOf: buffer[0..<count])
            // Read all headers before answering, otherwise closing can reset the connection.
            if data.range(of: Data("\r\n\r\n".utf8)) != nil { break }
        }
        guard let end = data.firstIndex(of: 13) else { return nil }
        return String(data: data[data.startIndex..<end], encoding: .utf8)
    }

    private static func respond(_ fd: Int32, status: String, body: String) {
        let html = "<!doctype html><meta charset=\"utf-8\"><title>RitalAI</title><body style=\"font:18px system-ui;text-align:center;padding-top:20vh\"><p dir=\"auto\">\(body)</p>"
        let head = "HTTP/1.1 \(status)\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(html.utf8.count)\r\nCache-Control: no-store\r\nReferrer-Policy: no-referrer\r\nConnection: close\r\n\r\n"
        let bytes = Array((head + html).utf8)
        var sent = 0
        while sent < bytes.count {
            let count = bytes[sent...].withUnsafeBytes { (buffer: UnsafeRawBufferPointer) -> Int in
                guard let base = buffer.baseAddress else { return 0 }
                return send(fd, base, buffer.count, 0)
            }
            guard count > 0 else { return }
            sent += count
        }
    }
}
