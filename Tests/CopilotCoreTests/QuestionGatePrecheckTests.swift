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

    /// Verdict depends on the checked text, not on call order (the partial check runs as a separate task).
    final class TextChecker: QuestionChecking, @unchecked Sendable {
        private let lock = NSLock()
        private(set) var texts: [String] = []
        func check(_ input: QuestionCheckInput) async -> QuestionCheckOutcome {
            lock.withLock { texts.append(input.turnText) }
            let clean = input.turnText.contains("составной") ? "Что такое составной индекс?" : "СТАРЫЙ ЗАГОЛОВОК"
            return QuestionCheckOutcome(result: .verdict(.init(verdict: .question, clean: clean)), model: "stub", ms: 1)
        }
        var recorded: [String] { lock.withLock { texts } }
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
        let checker = TextChecker()
        let sink = Sink()
        let g = gate(checker, sink: sink, enabled: true)
        g.precheck(partial: "что такое индекс в базе")
        await g.submit(turn("Что такое составной индекс в базе данных"))
        #expect(checker.recorded.count == 2)
        #expect(sink.answered.count == 1)
        #expect(sink.answered[0].cleanQuestion == "Что такое составной индекс?")
    }

    /// The partial's check hangs until cancelled; the final's check answers at once.
    final class HangingPartialChecker: QuestionChecking, @unchecked Sendable {
        private let lock = NSLock()
        private var cancelled = false
        func check(_ input: QuestionCheckInput) async -> QuestionCheckOutcome {
            if !input.turnText.contains("составной") {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                lock.withLock { cancelled = Task.isCancelled }
            }
            return QuestionCheckOutcome(result: .verdict(.init(verdict: .question, clean: "Что такое составной индекс?")), model: "stub", ms: 1)
        }
        var partialCancelled: Bool { lock.withLock { cancelled } }
    }

    @Test func unusedPartialCheckIsCancelledWhenTheFinalDiffers() async {
        // Review P-06: a partial check the final cannot reuse must not keep running (a wasted Groq call / TPM).
        let checker = HangingPartialChecker()
        let sink = Sink()
        let g = gate(checker, sink: sink, enabled: true)
        g.precheck(partial: "что такое индекс в базе")
        await g.submit(turn("Что такое составной индекс в базе данных"))
        for _ in 0..<100 where !checker.partialCancelled { try? await Task.sleep(nanoseconds: 10_000_000) }
        #expect(checker.partialCancelled)
        #expect(sink.answered.count == 1)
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
