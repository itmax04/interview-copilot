import Foundation
import Testing
@testable import CopilotCore

/// COPILOT-33 R-01/R-02 (AC-01, AC-02): per-stage hint latency line and the latency report. Synthetic data only.
@Suite struct HintTimingTests {
    private func turn(speechEnd: Double = 10_000, fired: Double = 11_000, redecoded: Double? = 12_400,
                      checked: Double? = 12_900, outcome: String? = "question") -> Turn {
        var t = Turn(id: 7, text: "Что такое индекс?", speechEndedAt: speechEnd, firedAt: fired, forced: false)
        t.redecodedAt = redecoded
        t.checkedAt = checked
        t.checkOutcome = outcome
        return t
    }

    @Test func stagesAddUpToTotal() {
        let h = HintTiming(turn: turn(), requestSentAt: 12_950, firstTokenAt: 13_550,
                           provider: "groq", model: "openai/gpt-oss-120b", speculative: false)
        #expect(h.pauseMs == 1000)
        #expect(h.redecodeMs == 1400)
        #expect(h.checkMs == 500)
        #expect(h.queueMs == 50)
        #expect(h.firstTokenMs == 600)
        #expect(h.totalMs == 3550)
        #expect(h.pauseMs + h.redecodeMs + h.checkMs + h.queueMs + h.firstTokenMs == h.totalMs)
        #expect(h.path == "auto")
        #expect(h.verdict == "question")
    }

    @Test func fractionalClockStillSumsExactly() {
        let h = HintTiming(turn: turn(speechEnd: 10_000.4, fired: 11_000.6, redecoded: 12_400.5, checked: 12_900.49),
                           requestSentAt: 12_950.51, firstTokenAt: 13_550.7, provider: "groq", model: "m", speculative: false)
        #expect(h.pauseMs + h.redecodeMs + h.checkMs + h.queueMs + h.firstTokenMs == h.totalMs)
    }

    @Test func missingStagesCountAsZero() {
        // Forced turn: no check; no redecode.
        var t = turn(redecoded: nil, checked: nil, outcome: nil)
        t.forced = true
        let h = HintTiming(turn: t, requestSentAt: 11_020, firstTokenAt: 11_720, provider: "groq", model: "m", speculative: false)
        #expect(h.redecodeMs == 0)
        #expect(h.checkMs == 0)
        #expect(h.queueMs == 20)
        #expect(h.totalMs == 1720)
        #expect(h.path == "forced")
        #expect(h.verdict == "-")
    }

    @Test func outOfOrderStampsNeverGoNegative() {
        // Draft (speculative) request started before the turn closed.
        let h = HintTiming(turn: turn(), requestSentAt: 10_500, firstTokenAt: 12_000, provider: "groq", model: "m", speculative: true)
        for v in [h.pauseMs, h.redecodeMs, h.checkMs, h.queueMs, h.firstTokenMs] { #expect(v >= 0) }
        #expect(h.pauseMs + h.redecodeMs + h.checkMs + h.queueMs + h.firstTokenMs == h.totalMs)
        #expect(h.path == "draft")
    }

    @Test func pathNames() {
        var glued = turn(); glued.isContinuation = true
        var manual = turn(outcome: nil); manual.manual = true
        let wait = turn(outcome: "auto_after_wait")
        func path(_ t: Turn) -> String {
            HintTiming(turn: t, requestSentAt: 13_000, firstTokenAt: 13_500, provider: "p", model: "m", speculative: false).path
        }
        #expect(path(glued) == "glued")
        #expect(path(manual) == "manual")
        #expect(path(wait) == "auto_after_wait")
    }

    @Test func logLineIsNumbersOnly() {
        let h = HintTiming(turn: turn(), requestSentAt: 12_950, firstTokenAt: 13_550,
                           provider: "groq", model: "openai/gpt-oss-120b", speculative: false)
        #expect(h.logLine == "hint_timing turn=7 path=auto verdict=question pause_ms=1000 redecode_ms=1400 check_ms=500 queue_ms=50 first_token_ms=600 total_ms=3550 provider=groq model=openai/gpt-oss-120b speculative=0")
        #expect(!h.logLine.contains("индекс"))
    }

    @Test func onlyHintRequestsAreLogged() {
        #expect(HintTiming.logs(purpose: .hint))
        #expect(!HintTiming.logs(purpose: .strong))
        #expect(!HintTiming.logs(purpose: .screenshot))
    }
}

@Suite struct LatencyReportTests {
    private func fixture() throws -> String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("evals/latency/fixture.log")
        return try String(contentsOf: url, encoding: .utf8)
    }

    @Test func fixtureGivesNearestRankPercentiles() throws {
        let r = LatencyReport.parse(try fixture())
        #expect(r.source == .timing)
        #expect(r.turns == 4)
        #expect(r.stats["total_ms"] == LatencyReport.Stats(count: 4, p50: 3130, p90: 8840, max: 8840))
        #expect(r.stats["redecode_ms"] == LatencyReport.Stats(count: 4, p50: 1200, p90: 1400, max: 1400))
        #expect(r.stats["check_ms"] == LatencyReport.Stats(count: 4, p50: 400, p90: 4600, max: 4600))
        #expect(r.paths == ["auto": 2, "auto_after_wait": 1, "forced": 1])
        #expect(r.models == ["openai/gpt-oss-120b": 3, "llama-3.3-70b-versatile": 1])
        #expect(r.rateLimits == 1)
    }

    @Test func renderListsEveryStage() throws {
        let text = LatencyReport.parse(try fixture()).render()
        for key in ["pause_ms", "redecode_ms", "check_ms", "queue_ms", "first_token_ms", "total_ms"] {
            #expect(text.contains(key))
        }
        #expect(text.contains("turns=4"))
    }

    @Test func legacyLogUsesExistingLines() {
        // Logs from before COPILOT-33 have no hint_timing: stages come from turn_end, redecode, question_check, first_token.
        let log = """
        x [metrics] turn_end turn=1 speech_end_ms=10000 fired_ms=11000 forced=false words=6 glued=0
        x [metrics] redecode turn=1 audio_ms=3000 decode_ms=1400 source=cloud words_provisional=6 words_final=6
        x [metrics] question_check turn=1 verdict=question reason=- model=openai/gpt-oss-20b ms=500 pending_words=6 clean_words=6
        x [metrics] first_token turn=1 kind=hint provider=groq at_ms=13550 ms_from_speech_end=3550 ms_from_turn_end=2550 speculative=0
        x [metrics] turn_end turn=2 speech_end_ms=20000 fired_ms=21000 forced=false words=4 glued=0
        x [metrics] question_check turn=2 verdict=auto_after_wait reason=- model=- ms=4000 pending_words=4 clean_words=4
        x [metrics] first_token turn=2 kind=strong provider=anthropic at_ms=1 ms_from_speech_end=9999 ms_from_turn_end=1 speculative=0
        """
        let r = LatencyReport.parse(log)
        #expect(r.source == .legacy)
        #expect(r.turns == 1)   // only kind=hint first tokens
        #expect(r.stats["total_ms"] == LatencyReport.Stats(count: 1, p50: 3550, p90: 3550, max: 3550))
        #expect(r.stats["pause_ms"] == LatencyReport.Stats(count: 2, p50: 1000, p90: 1000, max: 1000))
        #expect(r.stats["redecode_ms"]?.p50 == 1400)
        #expect(r.stats["check_ms"] == LatencyReport.Stats(count: 1, p50: 500, p90: 500, max: 500))   // auto_after_wait excluded
    }

    @Test func precheckLinesGiveHitRate() {
        // COPILOT-33 R-10 / AC-08: `precheck_start` = checks started on the partial, `precheck turn=` = finals that met one.
        let log = """
        x [metrics] precheck_start words=6 silence_ms=610
        x [metrics] precheck turn=1 reused=1 partial_words=6 final_words=6
        x [metrics] precheck_start words=5 silence_ms=640
        x [metrics] precheck_start words=7 silence_ms=600
        x [metrics] precheck turn=2 reused=0 partial_words=7 final_words=8
        x [metrics] precheck turn=3 reused=1 partial_words=4 final_words=4
        """
        let r = LatencyReport.parse(log)
        #expect(r.precheckStarts == 3)
        #expect(r.prechecks == 3)
        #expect(r.precheckReused == 2)
        #expect(r.render().contains("precheck: starts=3 finals=3 reused=2 (67%)"))
    }

    @Test func glueLinesAreCountedByReason() {
        // COPILOT-34 R-06: numbers only; `turn_glued` without a reason (old logs) counts under «-».
        let log = """
        x [metrics] turn_glued turn=2 reason=tail gap_ms=1500 words_prev=6 words_added=2 rebuild=replaced
        x [metrics] turn_glued turn=3 reason=unfinished gap_ms=900 words_prev=5 words_added=7 rebuild=replaced
        x [metrics] turn_glued turn=4 gap_ms=900 words_prev=5 words_added=7 rebuild=replaced
        x [metrics] turn_unglued reason=new_question gap_ms=3500 words=6
        x [metrics] turn_unglued reason=new_question gap_ms=2100 words=5
        x [metrics] turn_unglued reason=fragments gap_ms=1000 words=9
        """
        let r = LatencyReport.parse(log)
        #expect(r.glued == ["tail": 1, "unfinished": 1, "-": 1])
        #expect(r.unglued == ["new_question": 2, "fragments": 1])
        #expect(r.render().contains("glue: glued=3 [-=1 tail=1 unfinished=1] unglued=3 [fragments=1 new_question=2]"))
    }

    @Test func noPrecheckLineWithoutPrechecks() throws {
        let r = LatencyReport.parse(try fixture())
        #expect(r.precheckStarts == 0 && r.prechecks == 0 && r.precheckReused == 0)
        #expect(!r.render().contains("precheck"))
    }
}

@MainActor
@Suite struct QuestionGateTimingTests {
    final class Sink { var answered: [Turn] = [] }

    private func gate(_ checker: QuestionChecking?, sink: Sink) -> QuestionGate {
        let g = QuestionGate(checker: checker, context: { QuestionCheckContext(subject: "", terms: []) })
        g.stamp = { 42 }
        g.onAnswer = { sink.answered.append($0) }
        g.onStatus = { _ in }
        g.onNoAnswer = {}
        return g
    }

    private func turn(forced: Bool = false) -> Turn {
        Turn(id: 1, text: "Что такое индекс в базе данных", speechEndedAt: 0, firedAt: 0, forced: forced)
    }

    @Test func questionVerdictStampsCheckTime() async {
        let sink = Sink()
        await gate(ScriptedChecker([.verdict(.init(verdict: .question, clean: "Что такое индекс?"))]), sink: sink).submit(turn())
        #expect(sink.answered.first?.checkedAt == 42)
        #expect(sink.answered.first?.checkOutcome == "question")
    }

    @Test func failOpenStampsCheckTime() async {
        let sink = Sink()
        await gate(ScriptedChecker([.failOpen(.timeout)]), sink: sink).submit(turn())
        #expect(sink.answered.first?.checkedAt == 42)
        #expect(sink.answered.first?.checkOutcome == "fail_open")
    }

    @Test func forcedTurnHasNoCheckStamp() async {
        let sink = Sink()
        await gate(ScriptedChecker([]), sink: sink).submit(turn(forced: true))
        #expect(sink.answered.first?.checkedAt == nil)
        #expect(sink.answered.first?.checkOutcome == nil)
    }

    @Test func notQuestionIsNotAnswered() async {
        let sink = Sink()
        await gate(ScriptedChecker([.verdict(.init(verdict: .notQuestion, clean: ""))]), sink: sink).submit(turn())
        #expect(sink.answered.isEmpty)
    }
}
