import Foundation
import Testing
@testable import CopilotCore

/// COPILOT-34 H-02 audit 2: F-1 (an auto-answer must not be vetoed by «—») and F-2 (a stale tail of an answered question
/// must not be mixed into the next, new question). Synthetic data only.
@MainActor
@Suite struct QuestionGateAuditFixTests {
    final class Sink { var answered: [Turn] = [] }

    private func gate(_ checker: QuestionChecking?, sink: Sink, sleeper: ManualSleeper = ManualSleeper()) -> QuestionGate {
        let g = QuestionGate(checker: checker, context: { QuestionCheckContext(subject: "", terms: []) },
                             sleep: { await sleeper.sleep($0) })
        g.onAnswer = { sink.answered.append($0) }
        g.onStatus = { _ in }
        g.onNoAnswer = {}
        return g
    }

    private func turn(_ id: Int, _ text: String, continuation: Bool = false, previous: String = "", newPart: String? = nil) -> Turn {
        Turn(id: id, text: text, speechEndedAt: 0, firedAt: 0, forced: false,
             isContinuation: continuation, previousText: previous, newPartText: newPart)
    }

    private static func verdict(_ v: QuestionVerdict, _ clean: String = "") -> QuestionCheckOutcome.Result {
        .verdict(.init(verdict: v, clean: clean))
    }

    private static func hint(_ turn: Turn) -> String {
        PromptBuilder.hintRequest(question: turn.question, transcript: [], cards: [], baseCard: nil, profile: nil,
                                  redactPII: false, session: SessionPrompt(type: .regular),
                                  forced: turn.answerRequired).messages[0].text
    }

    // MARK: F-1

    @Test func autoAfterWaitTurnIsAnsweredWithoutTheDashOption() async {
        let sink = Sink(), sleeper = ManualSleeper()
        let g = gate(ScriptedChecker([Self.verdict(.notQuestion)]), sink: sink, sleeper: sleeper)
        await g.submit(turn(1, "А какие бывают виды договоров аренды"))
        sleeper.fire()
        await g.autoAnswerWait?.value
        #expect(sink.answered.count == 1)
        let t = sink.answered[0]
        #expect(t.checkOutcome == "auto_after_wait")
        #expect(t.mustAnswer)
        #expect(t.answerRequired)
        let text = Self.hint(t)
        #expect(text.contains(PromptBuilder.forcedRule))
        #expect(!text.contains("unless replying"))
        #expect(!text.contains(PromptBuilder.nonQuestionGate))
    }

    @Test func failOpenOnACheckErrorIsAnsweredWithoutTheDashOption() async {
        let sink = Sink()
        let g = gate(ScriptedChecker([.failOpen(.timeout)]), sink: sink)
        await g.submit(turn(1, "Что такое срок исковой давности"))
        #expect(sink.answered.count == 1)
        #expect(sink.answered[0].checkOutcome == "fail_open")
        #expect(sink.answered[0].answerRequired)
        #expect(!Self.hint(sink.answered[0]).contains("unless replying"))
    }

    @Test func questionVerdictKeepsTheDashOption() async {
        let sink = Sink()
        let g = gate(ScriptedChecker([Self.verdict(.question, "Что такое срок исковой давности?")]), sink: sink)
        await g.submit(turn(1, "что такое срок исковой давности"))
        #expect(sink.answered.count == 1)
        #expect(!sink.answered[0].mustAnswer)
        #expect(!sink.answered[0].answerRequired)
        #expect(Self.hint(sink.answered[0]).contains("unless replying"))
    }

    @Test func noCheckerKeepsTheDashOption() async {
        // Without a Groq key there is no gate at all: the hint model's «—» stays the only filter.
        let sink = Sink()
        let g = gate(nil, sink: sink)
        await g.submit(turn(1, "ну вот как-то так у нас"))
        #expect(sink.answered.count == 1)
        #expect(!sink.answered[0].answerRequired)
    }

    @Test func forcedTurnStillHasNoDashOption() async {
        let sink = Sink()
        let g = gate(ScriptedChecker([]), sink: sink)
        var t = turn(1, "ну")
        t.forced = true
        await g.submit(t)
        #expect(sink.answered[0].answerRequired)
        #expect(!sink.answered[0].mustAnswer)
    }

    // MARK: F-2

    @Test func staleTailOfAnAnsweredQuestionIsNotMixedIntoANewQuestion() async {
        let checker = ScriptedChecker([Self.verdict(.question, "Что такое аренда?"),
                                       Self.verdict(.incomplete),
                                       Self.verdict(.question, "Как зарегистрировать товарный знак?")])
        let sink = Sink()
        let g = gate(checker, sink: sink)
        await g.submit(turn(1, "что такое аренда"))
        // A short tail glued to the answered question: `incomplete`, too short to auto-answer.
        await g.submit(turn(1, "что такое аренда и вот", continuation: true, previous: "Что такое аренда?", newPart: "и вот"))
        #expect(sink.answered.count == 1)
        // A new, unglued question on another topic.
        await g.submit(turn(2, "как зарегистрировать товарный знак"))
        #expect(checker.recorded[2].pending.isEmpty)
        #expect(checker.recorded[2].answeredContext == nil)
        #expect(sink.answered.count == 2)
        #expect(sink.answered[1].question == "Как зарегистрировать товарный знак?")
        #expect(g.pendingText.isEmpty)
    }

    @Test func tailOfAnAnsweredQuestionStaysForItsOwnContinuation() async {
        let checker = ScriptedChecker([Self.verdict(.question, "Что такое аренда?"),
                                       Self.verdict(.incomplete),
                                       Self.verdict(.question, "Что такое аренда и чем она отличается от лизинга?")])
        let sink = Sink()
        let g = gate(checker, sink: sink)
        await g.submit(turn(1, "что такое аренда"))
        await g.submit(turn(1, "что такое аренда и чем", continuation: true, previous: "Что такое аренда?", newPart: "и чем"))
        await g.submit(turn(1, "что такое аренда и чем она отличается от лизинга", continuation: true,
                            previous: "Что такое аренда?", newPart: "она отличается от лизинга"))
        #expect(checker.recorded[2].pending == "и чем")
        #expect(checker.recorded[2].answeredContext == "Что такое аренда?")
        #expect(sink.answered.count == 2)
        #expect(sink.answered[1].isContinuation)
    }

    @Test func unansweredLeadInIsStillMergedIntoTheNextTurn() async {
        // COPILOT-32 behaviour: a lead-in that was never answered belongs to the next question.
        let checker = ScriptedChecker([Self.verdict(.incomplete),
                                       Self.verdict(.question, "Расскажите про договор подряда")])
        let sink = Sink()
        let g = gate(checker, sink: sink)
        await g.submit(turn(1, "Расскажите про"))
        await g.submit(turn(2, "договор подряда"))
        #expect(checker.recorded[1].pending == "Расскажите про")
        #expect(sink.answered.count == 1)
    }
}
