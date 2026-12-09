import Foundation
import Testing
@testable import CopilotCore

/// COPILOT-34 P-01a R-04: auto-answer once per chain, never on fragments under `autoAnswerMinWords`. Red until P-02.
@MainActor
@Suite struct QuestionGateChainTests {
    final class Sink { var answered: [Turn] = [] }

    private func gate(_ checker: QuestionChecking, sink: Sink, sleeper: ManualSleeper, separate: Bool = true) -> QuestionGate {
        let g = QuestionGate(checker: checker, context: { QuestionCheckContext(subject: "System Design", terms: ["Saga"]) },
                             sleep: { await sleeper.sleep($0) })
        g.separateQuestions = separate
        g.onAnswer = { sink.answered.append($0) }
        g.onStatus = { _ in }
        g.onNoAnswer = {}
        return g
    }

    private func turn(_ id: Int, _ text: String, continuation: Bool = false, previous: String = "", newPart: String? = nil) -> Turn {
        Turn(id: id, text: text, speechEndedAt: 0, firedAt: 0, forced: false,
             isContinuation: continuation, previousText: previous, newPartText: newPart)
    }

    private let incomplete = QuestionCheckOutcome.Result.verdict(.init(verdict: .incomplete, clean: ""))

    /// Runs the chain: auto-answer fires once, then a continuation of the same turn is `incomplete` again.
    private func secondIncompleteInTheChain(separate: Bool) async -> (answers: Int, waits: Int) {
        let checker = ScriptedChecker([incomplete, incomplete])
        let sink = Sink()
        let sleeper = ManualSleeper()
        let g = gate(checker, sink: sink, sleeper: sleeper, separate: separate)
        await g.submit(turn(1, "Расскажите про индексы в Postgres"))
        sleeper.fire()
        await g.autoAnswerWait?.value
        await g.submit(turn(1, "Расскажите про индексы в Postgres и про транзакции", continuation: true,
                            previous: "Расскажите про индексы в Postgres", newPart: "и про транзакции в нём"))
        await g.autoAnswerWait?.value
        return (sink.answered.count, sleeper.requested.count)
    }

    @Test func secondIncompleteInOneChainDoesNotAutoAnswerAgain() async {
        let r = await secondIncompleteInTheChain(separate: true)
        #expect(r.answers == 1)
        #expect(r.waits == 1)
    }

    @Test func pendingUnderFourWordsDoesNotArmTheAutoAnswer() async {
        let checker = ScriptedChecker([incomplete])
        let sink = Sink()
        let sleeper = ManualSleeper()
        let g = gate(checker, sink: sink, sleeper: sleeper)
        await g.submit(turn(1, "Расскажите про"))
        #expect(g.autoAnswerWait == nil)
        #expect(sleeper.requested.isEmpty)
        #expect(sink.answered.isEmpty)
    }

    @Test func fourWordPendingStillArmsTheAutoAnswer() async {
        let checker = ScriptedChecker([incomplete])
        let sink = Sink()
        let sleeper = ManualSleeper()
        let g = gate(checker, sink: sink, sleeper: sleeper)
        await g.submit(turn(1, "Расскажите про индексы в Postgres"))
        #expect(g.autoAnswerWait != nil)
        sleeper.fire()
        await g.autoAnswerWait?.value
        #expect(sink.answered.count == 1)
    }

    @Test func flagOffKeepsTheOldBehaviour() async {
        // Old behaviour: a second `incomplete` of the chain arms (and answers) again.
        let r = await secondIncompleteInTheChain(separate: false)
        #expect(r.answers == 2)
        #expect(r.waits == 2)

        let checker = ScriptedChecker([incomplete])
        let sink = Sink()
        let sleeper = ManualSleeper()
        let g = gate(checker, sink: sink, sleeper: sleeper, separate: false)
        await g.submit(turn(1, "Расскажите про"))
        #expect(g.autoAnswerWait != nil)   // fragments arm as before
    }
}
