import Foundation
import Testing
@testable import CopilotCore

/// COPILOT-35 P-05 (R-07): the excerpt clip keeps document numbers that sit deep in a chunk.
@Suite("COPILOT-35 P-05 — material excerpt clip (R-07)")
struct MaterialExcerptTests {
    private let deep = "Public APIs follow the HTTP semantics of RFC 9110: safe methods never change state, PUT and DELETE are idempotent, and unsupported methods return 405 with an Allow header. Error bodies use the problem details format from RFC 9457, with a stable machine-readable type and a human-readable detail."

    @Test("a number past the head clip survives, within the limit")
    func deepNumberKept() {
        let out = PromptBuilder.excerpt(deep, maxChars: 280)
        #expect(out.contains("RFC 9457"))
        #expect(out.count <= 280)
    }

    @Test("short text and text without numbers behave like the head clip")
    func unchangedCases() {
        #expect(PromptBuilder.excerpt("short", maxChars: 280) == "short")
        let plain = String(repeating: "word ", count: 100)
        #expect(PromptBuilder.excerpt(plain, maxChars: 280) == PromptBuilder.clipped(plain, maxChars: 280))
        let early = "See RFC 9110 first. " + String(repeating: "word ", count: 100)
        #expect(PromptBuilder.excerpt(early, maxChars: 280) == PromptBuilder.clipped(early, maxChars: 280))
    }

    @Test("a tiny limit with several numbers does not trap")
    func tinyLimit() {
        let text = "RFC 9110, RFC 9457 and RFC 6749 are listed. " + String(repeating: "word ", count: 20) + "ISO 27001"
        for limit in 2...8 { #expect(PromptBuilder.excerpt(text, maxChars: limit).count <= limit) }
    }

    @Test("a number that is a prefix of an earlier one is located at its own place")
    func prefixNumber() {
        let text = "Строк позовної давності визначає ст. 257 ЦК. " + String(repeating: "слово ", count: 60)
            + "Перебіг строку встановлює ст. 25 іншого акта."
        let out = PromptBuilder.excerpt(text, maxChars: 200)
        #expect(out.contains("ст. 257"))
        #expect(out.contains("ст. 25 іншого"))
        #expect(out.count <= 200)
    }
}
