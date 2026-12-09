import Foundation
import Testing
@testable import CopilotCore

/// COPILOT-38: the split question of the 2026-12-09 test call, replayed with synthetic text — a vague lead-in, a long
/// continuation checked as `incomplete` / `not_question`, nothing answered.
@MainActor
@Suite struct QuestionContinuationTests {
    final class Sink { var answered: [Turn] = [] }

    private let leadIn = "Мені цікавить ваш досвід."
    private let tail = "З розгортанням сервісів, особливо як ви налаштовували масштабування і стеження за їх роботою"

    private func result(_ v: QuestionVerdict, _ clean: String = "") -> QuestionCheckOutcome.Result {
        .verdict(.init(verdict: v, clean: clean))
    }

    private func gate(_ script: [QuestionCheckOutcome.Result], _ sink: Sink, _ sleeper: ManualSleeper) -> QuestionGate {
        let g = QuestionGate(checker: ScriptedChecker(script), context: { QuestionCheckContext(subject: "", terms: []) },
                             sleep: { await sleeper.sleep($0) })
        g.onAnswer = { sink.answered.append($0) }
        return g
    }

    private func turn(_ id: Int, _ text: String, previous: String? = nil) -> Turn {
        Turn(id: id, text: previous.map { $0 + " " + text } ?? text, speechEndedAt: 0, firedAt: 0, forced: false,
             isContinuation: previous != nil, previousText: previous ?? "", newPartText: previous == nil ? nil : text)
    }

    private func fire(_ g: QuestionGate, _ sleeper: ManualSleeper) async {
        let wait = g.autoAnswerWait
        sleeper.fire()
        await wait?.value
    }

    @Test("R-04: a short last phrase does not strand a long pending question")
    func longPendingIsNotStranded() async {
        let sink = Sink(), sleeper = ManualSleeper()
        let g = gate([result(.incomplete), result(.notQuestion)], sink, sleeper)
        await g.submit(turn(1, tail))
        await g.submit(turn(1, "за їх роботою", previous: tail))
        #expect(g.autoAnswerWait != nil)
        await fire(g, sleeper)
        #expect(sink.answered.count == 1)
        #expect(sink.answered.first?.question.contains("масштабування") == true)
    }

    @Test("R-04: a chain that already auto-answered answers a substantive new tail as the refined question")
    func substantiveTailOfAnAnsweredChain() async {
        let sink = Sink(), sleeper = ManualSleeper()
        let g = gate([result(.incomplete), result(.incomplete)], sink, sleeper)
        await g.submit(turn(1, "Мені цікавить ваш досвід роботи."))
        await fire(g, sleeper)
        #expect(sink.answered.count == 1)
        await g.submit(turn(1, tail, previous: "Мені цікавить ваш досвід роботи."))
        #expect(g.autoAnswerWait != nil)
        await g.autoAnswerWait?.value
        #expect(sink.answered.count == 2)
        #expect(sink.answered.last?.isContinuation == true)
        #expect(sink.answered.last?.question.contains("масштабування") == true)
    }

    @Test("R-05: the repeated lead-in is not answered a second time")
    func repeatedLeadIn() async {
        let sink = Sink(), sleeper = ManualSleeper()
        let g = gate([result(.question, leadIn), result(.incomplete)], sink, sleeper)
        await g.submit(turn(1, leadIn))
        await g.submit(turn(2, "Мені цікавить ваш досвід"))
        #expect(g.autoAnswerWait == nil)
        #expect(sink.answered.count == 1)
    }

    @Test("R-05: after the skipped repeat, the continuation is answered together with the lead-in")
    func repeatThenContinuation() async {
        let sink = Sink(), sleeper = ManualSleeper()
        let g = gate([result(.question, leadIn), result(.incomplete), result(.incomplete)], sink, sleeper)
        await g.submit(turn(1, leadIn))
        await g.submit(turn(2, "Мені цікавить ваш досвід"))
        await g.submit(turn(2, tail, previous: "Мені цікавить ваш досвід"))
        await fire(g, sleeper)
        #expect(sink.answered.count == 2)
        #expect(sink.answered.last?.question.contains("цікавить") == true)
        #expect(sink.answered.last?.question.contains("масштабування") == true)
    }

    @Test("R-03: only a `question` verdict closes the glue to a continuation", arguments: [
        ("auto_after_wait", true), ("fail_open", true), ("question", false),
    ])
    func glueAfterAutoAnswer(outcome: String, glued: Bool) {
        var d = TurnDetector()
        d.interviewerStartedSpeaking(at: 0)
        d.phraseFinal("Мені цікавить ваш досвід.", speechEnd: 1500)
        guard var first = d.tick(at: 2600) else { Issue.record("no lead-in turn"); return }
        first.checkOutcome = outcome
        d.markAnswered(first.closesGlue, turnID: first.id)
        d.interviewerStartedSpeaking(at: 3500)
        d.phraseFinal(tail, speechEnd: 8500)
        let next = d.tick(at: 9600)
        #expect(next?.isContinuation == glued)
        #expect(next?.id == (glued ? first.id : first.id + 1))
    }

    @Test("Review F-1: with no check (no Groq key) the answered turn closes the glue; a failed check keeps it open")
    func noCheckClosesGlue() async {
        var answered: [Turn] = []
        let g = QuestionGate(checker: nil, context: { QuestionCheckContext(subject: "", terms: []) })
        g.onAnswer = { answered.append($0) }
        await g.submit(turn(1, leadIn))
        #expect(answered.count == 1)
        #expect(answered.first?.checkOutcome == "fail_open")
        #expect(answered.first?.closesGlue == true)

        let sink = Sink(), sleeper = ManualSleeper()
        let failing = gate([.failOpen(.timeout)], sink, sleeper)
        await failing.submit(turn(1, leadIn))
        #expect(sink.answered.first?.checkOutcome == "fail_open")
        #expect(sink.answered.first?.closesGlue == false)
    }

    @Test("Review F-3: two substantive incomplete tails of one answered chain are answered once each")
    func twoSubstantiveTailsOneAnswerEach() async {
        let sink = Sink(), sleeper = ManualSleeper()
        let first = "Мені цікавить ваш досвід роботи."
        let second = "І ще розкажіть, як ви будували резервне копіювання баз даних та відновлення після збоїв"
        let g = gate([result(.incomplete), result(.incomplete), result(.incomplete)], sink, sleeper)
        await g.submit(turn(1, first))
        await fire(g, sleeper)
        #expect(sink.answered.count == 1)
        await g.submit(turn(1, tail, previous: first))
        await fire(g, sleeper)
        #expect(sink.answered.count == 2)
        await fire(g, sleeper)   // nothing armed again for the same tail
        #expect(sink.answered.count == 2)
        await g.submit(turn(1, second, previous: first + " " + tail))
        await fire(g, sleeper)
        #expect(sink.answered.count == 3)
        #expect(sink.answered.last?.isContinuation == true)
        #expect(sink.answered.map(\.checkOutcome) == ["auto_after_wait", "auto_after_wait", "auto_after_wait"])
        #expect(sink.answered[1].question.contains("масштабування") && sink.answered[2].question.contains("резервне"))
        await fire(g, sleeper)
        #expect(sink.answered.count == 3)
    }
}

/// COPILOT-38 R-01, R-02, R-06, R-07: the rules are in the prompts (model behaviour itself is checked live).
@Suite struct SplitQuestionPromptTests {
    @Test("R-01, R-02, R-07: the question check")
    func checkRules() {
        let p = QuestionCheck.systemPrompt
        for text in ["names only a generic object", "starts mid-sentence", "adds a topic or a detail to the answered question",
                     "word boundaries"] {
            #expect(p.contains(text), "\(text)")
        }
    }

    @Test("R-06, R-07: the hint prompt", arguments: [SessionType.interview, .regular, .exam])
    func hintRules(type: SessionType) {
        let s = PromptBuilder.system(profile: nil, redactPII: false, session: SessionPrompt(type: type))
        // The title rule is in the interview prompt only: regular / exam prompts are at the Groq budget and rarely meet a vague lead-in.
        #expect(s.contains(PromptBuilder.titleSourceRule) == (type == .interview))
        #expect(s.contains(PromptBuilder.phoneticReconstructionRule))
        #expect(PromptBuilder.phoneticReconstructionRule.contains("«стекомі купою» → «стеком і купою»"))
        #expect(PromptBuilder.phoneticReconstructionRule.contains("(?)"))
    }

    @Test("R-06: a short statement of interest is not told to continue the previous topic")
    func shortStatement() {
        let user = PromptBuilder.hintRequest(question: "Мені цікавить ваш досвід.", transcript: [], cards: [], baseCard: nil,
                                             profile: nil, redactPII: false,
                                             followUp: FollowUpContext(activeTopic: ActiveTopic(rootQuestion: "Черги повідомлень"))).messages[0].text
        #expect(user.contains("a statement of interest with a generic object is a new question with no topic yet"))
    }
}
