import Testing
@testable import CopilotCore

/// COPILOT-39: garbled words reach the hint restored (synthetic phrases from the COPILOT-38 checklist).
@Suite struct GarbledTermsTests {
    static let raw = "Чим відрізняється процес відпотоку?"
    static let restored = "Чим відрізняється процес від потоку?"

    @Test("R-01: the misheard-question note follows <question> in every hint and strong request", arguments: SessionType.allCases)
    func noteNextToQuestion(type: SessionType) throws {
        let note = PromptBuilder.misheardQuestionNote
        for text in ["makes no sense", "words are real", "by sound", "(?)"] { #expect(note.contains(text), "\(text)") }
        for forced in [false, true] {
            let user = PromptBuilder.hintRequest(question: Self.raw, transcript: [], cards: [], baseCard: nil, profile: nil,
                                                 redactPII: false, session: SessionPrompt(type: type), forced: forced).messages[0].text
            let q = try #require(user.range(of: "</question>"))
            let n = try #require(user.range(of: note), "\(type) forced=\(forced)")
            #expect(q.upperBound <= n.lowerBound)
        }
        let base = PromptBuilder.hintRequest(question: Self.raw, transcript: [], cards: [], baseCard: nil, profile: nil,
                                             redactPII: false, session: SessionPrompt(type: type))
        let followUp = PromptBuilder.hintRequest(question: "А чому?", transcript: [], cards: [], baseCard: nil, profile: nil,
                                                 redactPII: false, session: SessionPrompt(type: type),
                                                 followUp: .init(isFollowUp: true))
        let strong = PromptBuilder.strongRequest(question: Self.raw, transcript: [], cards: [], baseCard: nil, profile: nil,
                                                 redactPII: false, session: SessionPrompt(type: type))
        let refined = PromptBuilder.refine(base, previousAnswer: "**A**", instruction: "shorter")
        for request in [base, followUp, strong, refined] {
            #expect(request.messages.map(\.text).joined().components(separatedBy: note).count == 2, "\(type): exactly once")
            #expect(!request.system.contains(note))
        }
    }

    @Test("R-02: the question check restores real words that make no sense together")
    func checkRule() {
        #expect(QuestionCheck.systemPrompt.contains("real words that make no sense together"))
    }

    @Test("R-03: the hint gets the check's clean text on a question verdict, the raw text otherwise")
    func checkedQuestion() {
        func outcome(_ r: QuestionCheckOutcome.Result) -> QuestionCheckOutcome { .init(result: r, model: "m", ms: 1) }
        #expect(PromptScenarios.checkedQuestion(raw: Self.raw, outcome: outcome(.verdict(.init(verdict: .question, clean: Self.restored))))
                == Self.restored)
        #expect(PromptScenarios.checkedQuestion(raw: Self.raw, outcome: outcome(.verdict(.init(verdict: .incomplete, clean: ""))))
                == Self.raw)
        #expect(PromptScenarios.checkedQuestion(raw: Self.raw, outcome: outcome(.failOpen(.rateLimited))) == Self.raw)
    }

    @Test("R-03: a turn with the check's clean text puts it in <question>")
    func cleanTextInQuestion() {
        var turn = Turn(id: 1, text: Self.raw, speechEndedAt: 0, firedAt: 0, forced: false)
        turn.cleanQuestion = Self.restored
        let request = PromptBuilder.hintRequest(question: turn.question, transcript: [], cards: [], baseCard: nil, profile: nil, redactPII: false)
        #expect(request.messages[0].text.contains("<question>\n\(Self.restored)\n</question>"))
        #expect(!request.messages[0].text.contains("відпотоку"))
    }

    @Test("R-03: via-check scenarios exist for both garbled phrases; the request takes the checked question")
    func viaCheckScenarios() throws {
        let via = PromptScenarios.all.filter(\.viaCheck)
        #expect(via.count == 2)
        #expect(via.allSatisfy { $0.name.contains("термин") && $0.name.contains("COPILOT-39") })
        let s = try #require(via.first)
        #expect(PromptScenarios.request(s, question: Self.restored).messages[0].text.contains("<question>\n\(Self.restored)\n</question>"))
        // The checks of the scenarios are the COPILOT-38 ones: a restored answer passes, the garbled term fails.
        #expect(s.check("**Різниця між процесом і потоком**\n- Процес має власну пам'ять") == nil)
        #expect(s.check("**Відпотік процесу**\n- …") != nil)
    }
}
