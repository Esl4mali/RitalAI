import Foundation

public enum AIKeyDetector {
    /// Local FreeLLMAPI server: https://github.com/tashfeenahmed/freellmapi
    public static let freeLLMAPIBaseURL = "http://localhost:3001/v1"
    public static let freeLLMAPIModel = "auto"

    public static func isFreeLLMAPIKey(_ key: String) -> Bool {
        key.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("freellmapi-")
    }

    /// Detects the provider from an API key prefix. Plain `sk-` is shared by several providers, so it returns nil.
    public static func provider(for key: String) -> AIProvider? {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefixes: [(String, AIProvider)] = [
            ("sk-or-", .openrouter),
            ("sk-ant-", .anthropic),
            ("sk-proj-", .openai),
            ("gsk_", .groq),
            ("AIza", .gemini),
            ("xai-", .xai)
        ]
        return prefixes.first { trimmed.hasPrefix($0.0) }?.1
    }
}
