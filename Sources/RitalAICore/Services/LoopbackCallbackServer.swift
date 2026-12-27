import Darwin
import Foundation

/// Minimal HTTP listener bound to localhost (127.0.0.1 and ::1 when available) that waits for one OAuth callback.
public final class LoopbackCallbackServer: @unchecked Sendable {
    public enum Callback: Equatable, Sendable {
        case code(String)
        /// Right path but wrong `state`, bad `Host`, or no code: answered with 400, and the listener keeps waiting.
        case rejected
        case notFound
    }

    public let port: UInt16
    private let v4Descriptor: Int32
    private let v6Descriptor: Int32
    private let lock = NSLock()
    private var cancelled = false

    public init() throws {
        var boundV4: Int32 = -1
        var boundV6: Int32 = -1
        var chosenPort: UInt16 = 0

        for _ in 0..<8 {
            let fd4 = socket(AF_INET, SOCK_STREAM, 0)
            guard fd4 >= 0 else { throw OpenRouterAuth.AuthError.listenerFailed }

            var address4 = sockaddr_in()
            address4.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            address4.sin_family = sa_family_t(AF_INET)
            address4.sin_port = 0
            address4.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))
            var length4 = socklen_t(MemoryLayout<sockaddr_in>.size)

            let ok4 = withUnsafeMutablePointer(to: &address4) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { generic in
                    bind(fd4, generic, length4) == 0
                        && listen(fd4, 4) == 0
                        && getsockname(fd4, generic, &length4) == 0
                }
            }
            guard ok4 else {
                close(fd4)
                continue
            }

            let candidatePort = UInt16(bigEndian: address4.sin_port)
            let fd6 = Self.bindIPv6Loopback(port: candidatePort)
            boundV4 = fd4
            boundV6 = fd6
            chosenPort = candidatePort
            break
        }

        guard boundV4 >= 0 else { throw OpenRouterAuth.AuthError.listenerFailed }
        v4Descriptor = boundV4
        v6Descriptor = boundV6
        port = chosenPort
    }

    private static func bindIPv6Loopback(port: UInt16) -> Int32 {
        let fd6 = socket(AF_INET6, SOCK_STREAM, 0)
        guard fd6 >= 0 else { return -1 }

        var v6Only: Int32 = 1
        setsockopt(fd6, IPPROTO_IPV6, IPV6_V6ONLY, &v6Only, socklen_t(MemoryLayout<Int32>.size))

        var address6 = sockaddr_in6()
        address6.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
        address6.sin6_family = sa_family_t(AF_INET6)
        address6.sin6_port = port.bigEndian
        address6.sin6_addr = in6addr_loopback
        let length6 = socklen_t(MemoryLayout<sockaddr_in6>.size)

        let ok6 = withUnsafeMutablePointer(to: &address6) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { generic in
                bind(fd6, generic, length6) == 0 && listen(fd6, 4) == 0
            }
        }
        if !ok6 {
            close(fd6)
            return -1
        }
        return fd6
    }

    deinit {
        close(v4Descriptor)
        if v6Descriptor >= 0 {
            close(v6Descriptor)
        }
    }

    public func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
        Darwin.shutdown(v4Descriptor, SHUT_RDWR)
        if v6Descriptor >= 0 {
            Darwin.shutdown(v6Descriptor, SHUT_RDWR)
        }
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
            guard let listenerFD = waitNextReadableListener(milliseconds: 250) else { continue }
            let client = accept(listenerFD, nil, nil)
            guard client >= 0 else { continue }
            defer { close(client) }

            var noSigPipe: Int32 = 1
            setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))
            var ioTimeout = timeval(tv_sec: 2, tv_usec: 0)
            setsockopt(client, SOL_SOCKET, SO_SNDTIMEO, &ioTimeout, socklen_t(MemoryLayout<timeval>.size))
            setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &ioTimeout, socklen_t(MemoryLayout<timeval>.size))

            // Enforce a 2-second total deadline per client so slow or idle connections never starve the listener.
            guard let rawRequest = Self.readRequest(client, deadline: Date().addingTimeInterval(2.0)) else { continue }
            switch Self.parse(rawRequest: rawRequest, expectedState: expectedState, expectedPort: port) {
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

    private func waitNextReadableListener(milliseconds: Int32) -> Int32? {
        if v6Descriptor >= 0 {
            var fds = [
                pollfd(fd: v4Descriptor, events: Int16(POLLIN), revents: 0),
                pollfd(fd: v6Descriptor, events: Int16(POLLIN), revents: 0)
            ]
            guard poll(&fds, 2, milliseconds) > 0 else { return nil }
            if (fds[0].revents & Int16(POLLIN)) != 0 { return v4Descriptor }
            if (fds[1].revents & Int16(POLLIN)) != 0 { return v6Descriptor }
            return nil
        } else {
            return Self.waitReadable(v4Descriptor, milliseconds: milliseconds) ? v4Descriptor : nil
        }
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

    static func parse(rawRequest: String, expectedState: String, expectedPort: UInt16? = nil) -> Callback {
        let lines = rawRequest.components(separatedBy: "\r\n")
        guard let requestLine = lines.first, !requestLine.isEmpty else {
            return .notFound
        }
        for line in lines.dropFirst() {
            if line.isEmpty { break }
            if let colon = line.firstIndex(of: ":") {
                let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                if name == "host" {
                    let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces).lowercased()
                    if !isAllowedHostHeader(value, expectedPort: expectedPort) {
                        return .rejected
                    }
                }
            }
        }
        return parse(requestLine: requestLine, expectedState: expectedState)
    }

    private static func isAllowedHostHeader(_ rawHost: String, expectedPort: UInt16?) -> Bool {
        let hostOnly: String
        let portPart: String?
        if rawHost.hasPrefix("[") {
            guard let closeIdx = rawHost.firstIndex(of: "]") else { return false }
            hostOnly = String(rawHost[rawHost.index(after: rawHost.startIndex)..<closeIdx])
            let rest = rawHost[rawHost.index(after: closeIdx)...]
            if rest.isEmpty {
                portPart = nil
            } else if rest.hasPrefix(":") {
                portPart = String(rest.dropFirst())
            } else {
                return false
            }
        } else if let colon = rawHost.firstIndex(of: ":") {
            hostOnly = String(rawHost[..<colon])
            portPart = String(rawHost[rawHost.index(after: colon)...])
        } else {
            hostOnly = rawHost
            portPart = nil
        }

        guard hostOnly == "localhost" || hostOnly == "127.0.0.1" || hostOnly == "::1" else {
            return false
        }
        if let portPart {
            guard let parsedPort = UInt16(portPart) else { return false }
            if let expectedPort, parsedPort != expectedPort {
                return false
            }
        }
        return true
    }

    private static func waitReadable(_ fd: Int32, milliseconds: Int32) -> Bool {
        var descriptor = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
        return poll(&descriptor, 1, milliseconds) > 0
    }

    private static func readRequest(_ fd: Int32, deadline: Date) -> String? {
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while data.count < 16_384 {
            let remainingMs = Int32(max(0, min(250, deadline.timeIntervalSinceNow * 1000.0)))
            if remainingMs <= 0 { return nil }
            guard waitReadable(fd, milliseconds: remainingMs) else {
                if Date() >= deadline { return nil }
                continue
            }
            let count = recv(fd, &buffer, buffer.count, 0)
            guard count > 0 else { break }
            data.append(contentsOf: buffer[0..<count])
            if data.range(of: Data("\r\n\r\n".utf8)) != nil { break }
        }
        guard data.range(of: Data("\r\n\r\n".utf8)) != nil else { return nil }
        return String(data: data, encoding: .utf8)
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
