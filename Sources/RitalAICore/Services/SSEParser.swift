import Foundation
import RitalAIRustCore

public enum SSEParseResult: Equatable, Sendable {
    case delta(String)
    /// The model is thinking: nothing to show, but the stream is alive.
    case reasoning
    case done
    case ignore
    case error(String)
}

public enum SSEParser {
    public static func parseLine(_ rawLine: String, style: SSEStyle) -> SSEParseResult {
        parse(rawLine, style: style).result
    }

    /// `code` is the HTTP status an in-stream error names, or 0.
    static func parse(_ line: String, style: SSEStyle) -> (result: SSEParseResult, code: Int) {
        let coreStyle: RitalAIRustCore.SseStyle
        switch style {
        case .openAICompatible: coreStyle = .openAi
        case .gemini: coreStyle = .gemini
        case .anthropic: coreStyle = .anthropic
        }
        switch RitalAIRustCore.parseSseLine(line: line, style: coreStyle) {
        case .delta(let text): return (.delta(text), 0)
        case .reasoning: return (.reasoning, 0)
        case .done: return (.done, 0)
        case .ignore: return (.ignore, 0)
        case .error(let message, let code, _): return (.error(message), Int(code))
        }
    }

    public static func extractErrorMessage(from data: Data, statusCode: Int) -> String {
        // Lossy on purpose: a long body is cut at 8 KB, possibly inside a character.
        let body = String(decoding: data, as: UTF8.self)
        let failure = RitalAIRustCore.classifyHttp(status: Int32(statusCode), body: body, model: "")
        // The error keeps only the message, so keep the one code that changes the class of a 429.
        if statusCode == 429, failure.class == .noCredit, !failure.detail.contains("insufficient_quota") {
            return "\(failure.detail) (insufficient_quota)"
        }
        return failure.detail
    }
}
