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
}
