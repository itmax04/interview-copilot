import Foundation
import Testing
@testable import CopilotCore

/// COPILOT-33 R-10 (AC-08, AC-09): the question check may start on the streaming partial before the cloud final.
/// Reused only when the final has exactly the same words; otherwise the final text is checked again. Flag off == today.
@MainActor
@Suite struct QuestionGatePrecheckTests {
    final class Sink { var answered: [Turn] = [] }

    private func gate(_ checker: QuestionChecking, sink: Sink, enabled: Bool) -> QuestionGate {
        let g = QuestionGate(checker: checker, context: { QuestionCheckContext(subject: "", terms: []) })
        g.checkOnPartial = enabled
        g.onAnswer = { sink.answered.append($0) }
        g.onStatus = { _ in }
        g.onNoAnswer = {}
        return g
    }

    private func turn(_ text: String) -> Turn {
        Turn(id: 1, text: text, speechEndedAt: 0, firedAt: 0, forced: false)
    }

    private let question = QuestionCheckOutcome.Result.verdict(.init(verdict: .question, clean: "Что такое индекс?"))

    @Test func partialVerdictIsReusedWhenFinalHasTheSameWords() async {
        let checker = ScriptedChecker([question])
        let sink = Sink()
        let g = gate(checker, sink: sink, enabled: true)
        g.precheck(partial: "что такое индекс в базе данных")
        await g.submit(turn("Что такое индекс в базе данных?"))   // case and punctuation differ only
        #expect(checker.recorded.count == 1)
        #expect(sink.answered.count == 1)
        #expect(sink.answered[0].cleanQuestion == "Что такое индекс?")
    }

    @Test func differentFinalIsCheckedAgainAndUsesTheFinalVerdict() async {
        let checker = ScriptedChecker([.verdict(.init(verdict: .question, clean: "СТАРЫЙ ЗАГОЛОВОК")),
                                       .verdict(.init(verdict: .question, clean: "Что такое составной индекс?"))])
        let sink = Sink()
        let g = gate(checker, sink: sink, enabled: true)
        g.precheck(partial: "что такое индекс в базе")
        await g.submit(turn("Что такое составной индекс в базе данных"))
        #expect(checker.recorded.count == 2)
        #expect(sink.answered.count == 1)
        #expect(sink.answered[0].cleanQuestion == "Что такое составной индекс?")
    }

    @Test func flagOffIgnoresPrecheck() async {
        let checker = ScriptedChecker([question])
        let sink = Sink()
        let g = gate(checker, sink: sink, enabled: false)
        g.precheck(partial: "что такое индекс в базе данных")
        #expect(checker.recorded.isEmpty)
        await g.submit(turn("Что такое индекс в базе данных"))
        #expect(checker.recorded.count == 1)
        #expect(sink.answered.count == 1)
    }

    @Test func resetDropsThePrecheck() async {
        let checker = ScriptedChecker([question, question])
        let sink = Sink()
        let g = gate(checker, sink: sink, enabled: true)
        g.precheck(partial: "что такое индекс в базе данных")
        g.reset()
        await g.submit(turn("Что такое индекс в базе данных"))
        #expect(checker.recorded.count == 2)   // the dropped precheck is not reused
        #expect(sink.answered.count == 1)
    }

    @Test func failOpenOfThePrecheckIsReusedAsFailOpen() async {
        let checker = ScriptedChecker([.failOpen(.timeout)])
        let sink = Sink()
        let g = gate(checker, sink: sink, enabled: true)
        g.precheck(partial: "что такое индекс в базе данных")
        await g.submit(turn("Что такое индекс в базе данных"))
        #expect(checker.recorded.count == 1)
        #expect(sink.answered.count == 1)
        #expect(sink.answered[0].checkOutcome == "fail_open")
    }

    @Test func shortOrEmptyPartialDoesNotStartACheck() {
        let checker = ScriptedChecker([question])
        let g = gate(checker, sink: Sink(), enabled: true)
        g.precheck(partial: "")
        g.precheck(partial: "что такое")
        #expect(checker.recorded.isEmpty)
    }
}
