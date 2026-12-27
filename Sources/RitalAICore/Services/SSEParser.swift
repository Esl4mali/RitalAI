import Foundation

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
        let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty else { return .ignore }
        if line.hasPrefix("event:") || line.hasPrefix(":") {
            return .ignore
        }
        guard line.hasPrefix("data:") else {
            return .ignore
        }

        let payload = String(line.dropFirst(5)).trimmingCharacters(in: .whitespacesAndNewlines)
        if payload.isEmpty { return .ignore }
        if payload == "[DONE]" { return .done }

        guard let data = payload.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return .ignore
        }

        if let errorObj = json["error"] as? [String: Any],
           let msg = errorObj["message"] as? String {
            return .error(msg)
        }
        if let msg = json["error"] as? String, !msg.isEmpty {
            return .error(msg)
        }

        switch style {
        case .openAICompatible:
            if let choices = json["choices"] as? [[String: Any]],
               let first = choices.first,
               let delta = first["delta"] as? [String: Any] {
                if let content = delta["content"] as? String, !content.isEmpty {
                    return .delta(content)
                }
                for field in ["reasoning", "reasoning_content"] {
                    if let thought = delta[field] as? String, !thought.isEmpty {
                        return .reasoning
                    }
                }
            }
            return .ignore

        case .gemini:
            if let feedback = json["promptFeedback"] as? [String: Any],
               let reason = feedback["blockReason"] as? String,
               !reason.isEmpty,
               reason != "BLOCK_REASON_UNSPECIFIED" {
                return .error("Gemini blocked the request: \(reason)")
            }
            guard let candidates = json["candidates"] as? [[String: Any]],
                  let first = candidates.first else {
                return .ignore
            }
            let finishReason = first["finishReason"] as? String ?? ""
            let blockedReasons: Set<String> = [
                "SAFETY", "RECITATION", "BLOCKLIST", "PROHIBITED_CONTENT", "SPII", "IMAGE_SAFETY"
            ]
            if blockedReasons.contains(finishReason) {
                return .error("Gemini stopped generating: \(finishReason)")
            }
            if let content = first["content"] as? [String: Any],
               let parts = content["parts"] as? [[String: Any]] {
                let text = parts
                    .filter { ($0["thought"] as? Bool) != true }
                    .compactMap { $0["text"] as? String }
                    .joined()
                if !text.isEmpty {
                    return .delta(text)
                }
                if finishReason.isEmpty && parts.contains(where: { ($0["thought"] as? Bool) == true }) {
                    return .reasoning
                }
            }
            if finishReason == "MAX_TOKENS" {
                return .done
            }
            if !finishReason.isEmpty && finishReason != "STOP" {
                return .error("Gemini stopped generating: \(finishReason)")
            }
            return .ignore

        case .anthropic:
            let eventType = json["type"] as? String
            if eventType == "message_stop" {
                return .done
            }
            if eventType == "content_block_delta",
               let delta = json["delta"] as? [String: Any] {
                if let text = delta["text"] as? String, !text.isEmpty {
                    return .delta(text)
                }
                if delta["type"] as? String == "thinking_delta" {
                    return .reasoning
                }
            }
            return .ignore
        }
    }

    public static func extractErrorMessage(from data: Data, statusCode: Int) -> String {
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let errorObj = json["error"] as? [String: Any],
               let message = errorObj["message"] as? String, !message.isEmpty {
                return "HTTP \(statusCode): \(message)"
            }
            if let message = json["message"] as? String, !message.isEmpty {
                return "HTTP \(statusCode): \(message)"
            }
        }
        let raw = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return raw.isEmpty ? "HTTP \(statusCode)" : "HTTP \(statusCode): \(String(raw.prefix(240)))"
    }
}
