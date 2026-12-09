import Foundation
import CryptoKit
import Testing
@testable import CopilotCore

/// COPILOT-35 P-03 (AC-01): one shared citation rule in every hint prompt; flag off == the `52a2012` prompts.
@Suite("COPILOT-35 P-03 — citation rule in prompts (AC-01)")
struct CitationRulePromptTests {
    private let profile = Profile(name: "p", resume: "r", job: "j", stories: "s")
    /// COPILOT-38 rule additions are undone first (`Copilot38PromptBaseline`): the golden still guards everything else.
    private func sha(_ s: String) -> String {
        SHA256.hash(data: Data(Copilot38PromptBaseline.undo(s).utf8)).map { String(format: "%02x", $0) }.joined()
    }
    private func sys(_ t: SessionType, profile: Profile?, strict: Bool = true) -> String {
        PromptBuilder.system(profile: profile, redactPII: false, generalInstructions: "g",
                             session: SessionPrompt(type: t, instructions: "i", subject: "sub"), strictCitations: strict)
    }

    @Test("citationRule is a document-number rule with sources and no numbers of its own")
    func ruleShape() {
        let r = PromptBuilder.citationRule
        for word in ["<materials>", "<cards>", "<active_topic>", "resume", "<transcript>", "owner", "ISO", "RFC", "CVE", "article"] {
            #expect(r.contains(word), "missing \(word)")
        }
        #expect(Citation.references(in: r).isEmpty)
    }

    @Test("every hint system prompt carries the rule: exam, regular, interview, AI interview, no profile, no session")
    func everyPrompt() {
        for t in SessionType.allCases {
            #expect(sys(t, profile: profile).contains(PromptBuilder.citationRule), "\(t) with profile")
            #expect(sys(t, profile: nil).contains(PromptBuilder.citationRule), "\(t) without profile")
        }
        #expect(PromptBuilder.system(profile: nil, redactPII: false).contains(PromptBuilder.citationRule))
        let hint = PromptBuilder.hintRequest(question: "q q q", transcript: [], cards: [], baseCard: nil, profile: profile, redactPII: false)
        #expect(hint.system.contains(PromptBuilder.citationRule))
        let strong = PromptBuilder.strongRequest(question: "q q q", transcript: [], cards: [], baseCard: nil, profile: profile, redactPII: false)
        #expect(strong.system.contains(PromptBuilder.citationRule))
    }

    @Test("the rule precedes the owner's instructions (they cannot cancel it)")
    func ruleBeforeOwner() {
        let s = sys(.exam, profile: nil)
        let rule = s.range(of: PromptBuilder.citationRule), owner = s.range(of: "<owner_instructions>")
        #expect(rule != nil && owner != nil && rule!.lowerBound < owner!.lowerBound)
    }

    @Test("exam: the «and you are uncertain» loophole is gone, the D1 guide wording stays")
    func examLoophole() {
        let s = sys(.exam, profile: nil)
        #expect(!s.contains("and you are uncertain"))
        #expect(s.contains("are a guide (COPILOT-24 R-01)"))
        #expect(s.contains("add from your own knowledge what makes the answer complete"))
        #expect(s.contains("NEVER fabricate or guess specific article numbers"))
        #expect(sys(.interview, profile: profile).contains("answer from your own expert knowledge"))
    }

    @Test("refine carries the rule")
    func refine() {
        let req = PromptBuilder.hintRequest(question: "q q q", transcript: [], cards: [], baseCard: nil, profile: profile, redactPII: false)
        let r = PromptBuilder.refine(req, previousAnswer: "a", instruction: "x")
        #expect(r.messages[0].text.contains(PromptBuilder.citationRule))
        for chip in ["Подробнее", "Пример"] {
            let ex = PromptBuilder.refine(req, previousAnswer: "a", instruction: PromptBuilder.quickRefinement(chip, exam: true)!)
            #expect(ex.messages[0].text.contains(PromptBuilder.citationRule))
        }
    }

    @Test("follow-up task instruction carries the rule; a plain question does not repeat it in the user part")
    func followUp() {
        let fu = PromptBuilder.hintRequest(question: "а статья?", transcript: [], cards: [], baseCard: nil, profile: profile, redactPII: false,
                                           followUp: FollowUpContext(isFollowUp: true))
        #expect(fu.messages[0].text.contains(PromptBuilder.citationRule))
        let plain = PromptBuilder.hintRequest(question: "q q q", transcript: [], cards: [], baseCard: nil, profile: profile, redactPII: false)
        #expect(!plain.messages[0].text.contains(PromptBuilder.citationRule))
    }

    @Test("flag off: prompts are byte-equal to 52a2012 (sha256 golden)")
    func flagOffGolden() {
        let golden: [String: String] = [
            "interview.profile": "dc35bc862a94f967e3302437384772d10a4c5638fe322db35a11d1b3e2c73479",
            "exam.profile": "9ed9806bbff0d8475f703161c7f28f34a2f5cb9313f157d6257886a3ae94fd22",
            "regular.profile": "cc6d24252c6d40873db0cc7744d631c5b415f80498879d8d1d6adc99d9a38050",
            "mock.profile": "dc35bc862a94f967e3302437384772d10a4c5638fe322db35a11d1b3e2c73479",
        ]
        for (k, want) in golden {
            let t = SessionType(rawValue: String(k.split(separator: ".")[0]))!
            #expect(sha(sys(t, profile: profile, strict: false)) == want, Comment(rawValue: k))
        }
        let noProfile: [SessionType: String] = [
            .interview: "d99c19a6e06662999723a68463c65dfa19e76cc56b23552882ecb5921ea78dca",
            .exam: "374e88c0536e98f4fe90d4b032d7ad5da319163c4e6709d7f5765acef0fc84eb",
            .regular: "48beecdcbfabf40f294338fdb0abaa7a5e0bed8cb3461075b7fca3e8b6e6da00",
            .mock: "d99c19a6e06662999723a68463c65dfa19e76cc56b23552882ecb5921ea78dca",
        ]
        for (t, want) in noProfile {
            let s = PromptBuilder.system(profile: nil, redactPII: false, session: SessionPrompt(type: t, instructions: "i", subject: "sub"),
                                         understoodLine: true, strictCitations: false)
            #expect(sha(s) == want, "\(t) no profile")
        }
        #expect(sha(PromptBuilder.system(profile: nil, redactPII: false, strictCitations: false))
                == "22443925f3ffebbac1d57029cc3cb1cac858094fe9f6843300492261d20bc9fc")
        let req = PromptBuilder.hintRequest(question: "q q q", transcript: [], cards: [], baseCard: nil, profile: profile, redactPII: false, strictCitations: false)
        #expect(sha(req.messages[0].text) == "520a8897ce6ac1356022e7e77eb9a6f1b4bcc3293db3816a642f25d9a8acbf48")
        #expect(sha(PromptBuilder.refine(req, previousAnswer: "a", instruction: "x", strictCitations: false).messages[0].text)
                == "36fc2bc2eb4c86ff7aad6ee104b6084cb204fd31e9ab70e77734a5d9ca754ca2")
        let fu = PromptBuilder.hintRequest(question: "а статья?", transcript: [], cards: [], baseCard: nil, profile: profile, redactPII: false,
                                           followUp: FollowUpContext(isFollowUp: true), strictCitations: false)
        #expect(sha(fu.messages[0].text) == "e110a2b260cc5d91b27b13783bef14c2381178ee602ae8913a04b4dee688dd19")
        #expect(!sys(.exam, profile: nil, strict: false).contains(PromptBuilder.citationRule))
        #expect(sys(.exam, profile: nil, strict: false).contains("and you are uncertain"))
    }

    @Test("the log line carries numbers only")
    func logLine() {
        let line = Citation.logLine(turn: 7, answer: "Згідно зі ст. 233 КЗпП та RFC 6749.", sources: ["ст. 233 КЗпП"])
        #expect(line == "hint_citation turn=7 cited=2 unsupported=1")
        #expect(Citation.logLine(turn: 8, answer: "Без номерів.", sources: []) == "hint_citation turn=8 cited=0 unsupported=0")
    }

    @Test("latency report sums hint_citation lines")
    func latencySums() {
        let log = """
        x [metrics] hint_citation turn=1 cited=2 unsupported=1
        x [metrics] hint_citation turn=2 cited=0 unsupported=0
        x [metrics] hint_citation turn=3 cited=3 unsupported=0
        """
        let r = LatencyReport.parse(log)
        #expect(r.citationHints == 3 && r.citationsCited == 5 && r.citationsUnsupported == 1)
        #expect(r.render().contains("citations: hints=3 cited=5 unsupported=1"))
    }

    @Test("COPILOT-36 R-07: the strictCitations setting is gone; a stored key is ignored")
    func storedKeyIgnored() throws {
        let old = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"strictCitations":false}"#.utf8))
        #expect(old.adherenceLevel == .standard)
        let encoded = String(decoding: try JSONEncoder().encode(AppSettings()), as: UTF8.self)
        #expect(!encoded.contains("strictCitations"))
    }
}
