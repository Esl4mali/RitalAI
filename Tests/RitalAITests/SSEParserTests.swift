import Foundation
import Testing
@testable import RitalAICore

@Suite("SSEParser")
struct SSEParserTests {
    @Test func openAISSEParsing() {
        let line = #"data: {"choices":[{"delta":{"content":"مرحبا"}}]}"#
        #expect(SSEParser.parseLine(line, style: .openAICompatible) == .delta("مرحبا"))
        #expect(SSEParser.parseLine("data: [DONE]", style: .openAICompatible) == .done)
        #expect(SSEParser.parseLine(": keepalive", style: .openAICompatible) == .ignore)
    }

    @Test func geminiSSEParsing() {
        let line = #"data: {"candidates":[{"content":{"parts":[{"text":"internal reasoning","thought":true},{"text":"أهلاً بك"}]}}]}"#
        #expect(SSEParser.parseLine(line, style: .gemini) == .delta("أهلاً بك"))
        let thoughtOnly = #"data: {"candidates":[{"content":{"parts":[{"text":"reasoning","thought":true}]}}]}"#
        #expect(SSEParser.parseLine(thoughtOnly, style: .gemini) == .reasoning)
    }

    @Test func reasoningTokensAreASignOfLife() {
        let lines: [(String, SSEStyle)] = [
            (#"data: {"choices":[{"delta":{"content":"","reasoning":"Hmm"}}]}"#, .openAICompatible),
            (#"data: {"choices":[{"delta":{"reasoning_content":"Hmm"}}]}"#, .openAICompatible),
            (#"data: {"type":"content_block_delta","delta":{"type":"thinking_delta","thinking":"Hmm"}}"#, .anthropic)
        ]
        for (line, style) in lines {
            #expect(SSEParser.parseLine(line, style: style) == .reasoning)
        }
    }

    @Test func anthropicSSEParsing() {
        let deltaLine = #"data: {"type":"content_block_delta","delta":{"type":"text_delta","text":"Hello"}}"#
        #expect(SSEParser.parseLine(deltaLine, style: .anthropic) == .delta("Hello"))

        let stopLine = #"data: {"type":"message_stop"}"#
        #expect(SSEParser.parseLine(stopLine, style: .anthropic) == .done)
    }

    @Test func geminiBlockReasons() {
        let blocked = #"data: {"promptFeedback":{"blockReason":"SAFETY"}}"#
        #expect(SSEParser.parseLine(blocked, style: .gemini) == .error("Gemini blocked the request: SAFETY"))

        let finishBlocked = #"data: {"candidates":[{"finishReason":"PROHIBITED_CONTENT"}]}"#
        #expect(SSEParser.parseLine(finishBlocked, style: .gemini) == .error("Gemini stopped generating: PROHIBITED_CONTENT"))

        let normalStop = #"data: {"candidates":[{"finishReason":"STOP"}]}"#
        #expect(SSEParser.parseLine(normalStop, style: .gemini) == .ignore)
    }

    @Test func errorExtraction() {
        let json = #"{"error":{"message":"Invalid API key"}}"#.data(using: .utf8)!
        #expect(SSEParser.extractErrorMessage(from: json, statusCode: 401) == "HTTP 401: Invalid API key")
    }
}
