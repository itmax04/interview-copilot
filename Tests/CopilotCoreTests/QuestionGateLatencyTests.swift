import Foundation
import Testing
@testable import CopilotCore

/// COPILOT-37 R-23: the auto-answer wait counts interviewer silence from the end of speech (not from the verdict), and a
/// streaming partial one word away from the final keeps its `question` verdict. Synthetic texts only.
@MainActor
@Suite struct QuestionGateLatencyTests {
    final class Sink { var answered: [Turn] = [] }

    /// Records each requested sleep and returns at once.
    final class InstantSleeper: @unchecked Sendable {
        private let lock = NSLock()
        private var asked: [TimeInterval] = []
        var requested: [TimeInterval] { lock.withLock { asked } }
        func sleep(_ s: TimeInterval) async { lock.withLock { asked.append(s) } }
    }

    /// Scripted silence readings (ms; nil — the interviewer speaks); the last one repeats.
    final class SilenceClock {
        var readings: [Double?]
        init(_ readings: [Double?]) { self.readings = readings }
        func read() -> Double? { readings.count > 1 ? readings.removeFirst() : readings.first ?? nil }
    }

    private let incomplete = QuestionCheckOutcome.Result.verdict(.init(verdict: .incomplete, clean: ""))
    private let notQuestion = QuestionCheckOutcome.Result.verdict(.init(verdict: .notQuestion, clean: ""))
    private let question = QuestionCheckOutcome.Result.verdict(.init(verdict: .question, clean: "Что такое индекс?"))

    private func gate(_ checker: QuestionChecking, sink: Sink, sleeper: InstantSleeper, clock: SilenceClock?) -> QuestionGate {
        let g = QuestionGate(checker: checker, context: { QuestionCheckContext(subject: "", terms: []) },
                             sleep: { await sleeper.sleep($0) })
        if let clock { g.silenceMs = { clock.read() } }
        g.onAnswer = { sink.answered.append($0) }
        g.onStatus = { _ in }
        g.onNoAnswer = {}
        return g
    }

    private func turn(_ text: String) -> Turn { Turn(id: 1, text: text, speechEndedAt: 0, firedAt: 0, forced: false) }

    private func autoAnswer(clock: SilenceClock?) async -> (sleeps: [TimeInterval], answered: [Turn]) {
        let sink = Sink()
        let sleeper = InstantSleeper()
        let g = gate(ScriptedChecker([incomplete]), sink: sink, sleeper: sleeper, clock: clock)
        await g.submit(turn("Расскажите про индексы в Postgres"))
        await g.autoAnswerWait?.value
        return (sleeper.requested, sink.answered)
    }

    @Test func waitCountsSilenceAlreadyPassed() async {
        // 1.5 s of silence by the verdict (pause + check): 2.5 s are left of the 4 s.
        let r = await autoAnswer(clock: SilenceClock([1500, 4000]))
        #expect(r.sleeps == [2.5])
        #expect(r.answered.count == 1)
        #expect(r.answered.first?.checkOutcome == "auto_after_wait")
        #expect(r.answered.first?.mustAnswer == true)
    }

    @Test func silenceLongerThanTheWaitAnswersAtOnce() async {
        let r = await autoAnswer(clock: SilenceClock([5200]))
        #expect(r.sleeps == [0])
        #expect(r.answered.count == 1)
    }

    @Test func interviewerSpeakingAgainDefersTheAnswer() async {
        // 1 s silent at the verdict → 3 s left; speaking at that time → look again in 0.5 s; then 4.1 s silent → answer.
        let r = await autoAnswer(clock: SilenceClock([1000, nil, 4100]))
        #expect(r.sleeps == [3, QuestionGate.speakingRecheck])
        #expect(r.answered.count == 1)
    }

    @Test func noSilenceReadingAtTheVerdictKeepsTheOldFixedWait() async {
        // Speaking or no speech end known: never later than before 37 (one fixed 4 s wait, then the answer).
        let r = await autoAnswer(clock: SilenceClock([nil]))
        #expect(r.sleeps == [PendingQuestionText.autoAnswerAfter])
        #expect(r.answered.count == 1)
    }

    @Test func silenceThatNeverComesBackIsCapped() async {
        let r = await autoAnswer(clock: SilenceClock([0, nil]))
        #expect(r.sleeps.reduce(0, +) >= QuestionGate.maxAutoAnswerWait)
        #expect(r.sleeps.reduce(0, +) < QuestionGate.maxAutoAnswerWait + QuestionGate.speakingRecheck)
        #expect(r.answered.count == 1)
    }

    @Test func withoutSilenceClockTheWaitIsTheOldFixedFourSeconds() async {
        let r = await autoAnswer(clock: nil)
        #expect(r.sleeps == [PendingQuestionText.autoAnswerAfter])
        #expect(r.answered.count == 1)
    }

    @Test func newTurnDuringTheWaitCancelsTheAutoAnswer() async {
        let sink = Sink()
        let sleeper = ManualSleeper()
        let clock = SilenceClock([1000, 4000])
        let g = QuestionGate(checker: ScriptedChecker([notQuestion, question]),
                             context: { QuestionCheckContext(subject: "", terms: []) }, sleep: { await sleeper.sleep($0) })
        g.silenceMs = { clock.read() }
        g.onAnswer = { sink.answered.append($0) }
        g.onStatus = { _ in }
        g.onNoAnswer = {}
        await g.submit(turn("Мы обсуждали индексы в Postgres вчера"))
        let wait = g.autoAnswerWait
        #expect(wait != nil)
        await g.submit(Turn(id: 2, text: "Как работает составной индекс?", speechEndedAt: 0, firedAt: 0, forced: false))
        sleeper.fire()
        await wait?.value
        #expect(sink.answered.count == 1)
        #expect(sink.answered.first?.checkOutcome == "question")
    }

    // MARK: precheck reuse

    private func precheckGate(_ checker: QuestionChecking, sink: Sink) -> QuestionGate {
        let g = QuestionGate(checker: checker, context: { QuestionCheckContext(subject: "", terms: []) })
        g.checkOnPartial = true
        g.onAnswer = { sink.answered.append($0) }
        g.onStatus = { _ in }
        g.onNoAnswer = {}
        return g
    }

    @Test func oneWordFixKeepsTheQuestionVerdictWithTheFinalHeading() async {
        let checker = ScriptedChecker([question])
        let sink = Sink()
        let g = precheckGate(checker, sink: sink)
        g.precheck(partial: "что такое индекс в базе данный")
        await g.submit(turn("Что такое индекс в базе данных?"))
        #expect(checker.recorded.count == 1)
        #expect(sink.answered.count == 1)
        #expect(sink.answered[0].cleanQuestion == "Что такое индекс в базе данных?")
        #expect(sink.answered[0].checkOutcome == "question")
    }

    @Test func oneWordFixWithPendingTextHeadsWithPendingAndFinal() async {
        let checker = ScriptedChecker([incomplete, question])
        let sink = Sink()
        let g = precheckGate(checker, sink: sink)
        await g.submit(turn("Давайте поговорим про базы"))   // `incomplete` → pending (4 words, auto-answer armed)
        g.precheck(partial: "что такое индекс в базе данный")
        await g.submit(turn("Что такое индекс в базе данных?"))
        #expect(checker.recorded.count == 2)
        #expect(checker.recorded.last?.turnText == "что такое индекс в базе данный")
        #expect(sink.answered.count == 1)
        #expect(sink.answered[0].cleanQuestion == "Давайте поговорим про базы Что такое индекс в базе данных?")
    }

    @Test func oneWordFixWithNotQuestionVerdictIsCheckedAgain() async {
        let checker = ScriptedChecker([notQuestion, question])
        let sink = Sink()
        let g = precheckGate(checker, sink: sink)
        g.precheck(partial: "что такое индекс в базе данный")
        await g.submit(turn("Что такое индекс в базе данных?"))
        #expect(checker.recorded.count == 2)
        #expect(checker.recorded.last?.turnText == "Что такое индекс в базе данных?")
        #expect(sink.answered.first?.cleanQuestion == "Что такое индекс?")
    }

    @Test func twoChangedWordsAreCheckedAgain() async {
        let checker = ScriptedChecker([question, question])
        let sink = Sink()
        let g = precheckGate(checker, sink: sink)
        g.precheck(partial: "что такое индекс в базе данный")
        await g.submit(turn("Что такое индексы в базе данных?"))
        #expect(checker.recorded.count == 2)
    }

    @Test func oneWordRuleNeedsFourWordsAndTheSameLength() {
        #expect(QuestionGate.differByOneWord(["a", "b", "c", "d"], ["a", "x", "c", "d"]))
        #expect(!QuestionGate.differByOneWord(["a", "b", "c"], ["a", "x", "c"]))
        #expect(!QuestionGate.differByOneWord(["a", "b", "c", "d"], ["a", "b", "c", "d"]))
        #expect(!QuestionGate.differByOneWord(["a", "b", "c", "d"], ["a", "b", "c", "d", "e"]))
    }

    @Test func latencyReportCountsNearReuse() {
        let log = """
        x] precheck turn=1 reused=1 partial_words=5 final_words=5
        x] precheck turn=2 reused=2 partial_words=6 final_words=6
        x] precheck turn=3 reused=0 partial_words=6 final_words=8
        """
        let r = LatencyReport.parse(log)
        #expect(r.prechecks == 3)
        #expect(r.precheckReused == 2)
        #expect(r.precheckNear == 1)
        #expect(r.render().contains("reused=2 (67%) near=1"))
    }
}
