import Foundation
import Testing
@testable import CopilotCore

/// COPILOT-21: пауза — гейт действий, отрезки паузы, метки истории и разбора.
@Suite("Пауза — COPILOT-21")
struct PauseTests {
    private let start = Date(timeIntervalSince1970: 1_792_400_000)
    private func at(_ s: Double) -> Date { start.addingTimeInterval(s) }

    // MARK: AC-02, AC-03 гейт

    @Test func gateBlocksEveryModelPathWhilePaused() {
        let blocked: [PauseGate.Action] = [.answerNow, .strongModel, .screenshot, .chatQuestion, .chatRefine,
                                           .voiceQuestion, .voiceClarify, .ownerAnswer, .phraseClick]
        for a in blocked { #expect(!PauseGate.allows(a, paused: true), "\(a)") }
        #expect(PauseGate.allows(.chatNote, paused: true))      // заметка без модели
    }

    @Test func gateAllowsEverythingWhenNotPaused() {
        for a in PauseGate.Action.allCases { #expect(PauseGate.allows(a, paused: false)) }
    }

    @Test func hotkeysMapToBlockedActions() {
        #expect(PauseGate.action(for: .answerNow) == .answerNow)
        #expect(PauseGate.action(for: .voiceQuestion) == .voiceQuestion)
        #expect(PauseGate.action(for: .strongModel) == .strongModel)
        #expect(PauseGate.action(for: .screenshot) == .screenshot)
        for h in [HotkeyAction.togglePause, .togglePanel, .chat, .clearTranscript, .toggleMic, .newSession, .previousAnswer, .nextAnswer] {
            #expect(PauseGate.action(for: h) == nil, "\(h)")    // пауза и интерфейс не блокируются
        }
        // Всё, что гейт знает по хоткею, на паузе заблокировано.
        for h in HotkeyAction.allCases { if let a = PauseGate.action(for: h) { #expect(!PauseGate.allows(a, paused: true)) } }
    }

    @Test func voiceQuestionIsDisabledWhileNotListening() {
        #expect(VoiceQuestionAvailability.evaluate(sessionActive: true, type: .interview, testCall: false, testSource: false,
                                                   source: .none, listening: false) == .disabled)
    }

    // MARK: AC-06 отрезки

    @Test func intervalOpensAndClosesOnToggle() {
        var v: [PausedInterval] = []
        PausedInterval.apply(paused: false, at: at(5), to: &v)          // закрывать нечего
        #expect(v.isEmpty)
        PausedInterval.apply(paused: true, at: at(10), to: &v)
        PausedInterval.apply(paused: true, at: at(12), to: &v)          // повтор
        #expect(v == [PausedInterval(start: at(10), end: nil)])
        PausedInterval.apply(paused: false, at: at(40), to: &v)
        #expect(v == [PausedInterval(start: at(10), end: at(40))])
        PausedInterval.apply(paused: true, at: at(60), to: &v)
        PausedInterval.close(&v, at: at(90))                            // конец сессии на паузе
        #expect(v.count == 2 && v[1].end == at(90))
        #expect(PausedInterval.contains(at(15), in: v) && !PausedInterval.contains(at(50), in: v))
    }

    private func record() -> SessionRecord {
        var r = SessionRecord(id: "s", startedAt: start, source: "Meet")
        r.utterances = [.init(id: 1, text: "Расскажите о проекте?", language: "ru", at: at(5))]
        r.ownerUtterances = [.init(id: 1, text: "Это был платёжный сервис.", language: "", at: at(60))]
        r.pausedIntervals = [PausedInterval(start: at(20), end: at(50))]
        return r
    }

    @Test func timelineMarksPausedInterval() {
        let t = record().timeline
        #expect(t.map(\.speaker) == [.interviewer, .paused, .owner])
        #expect(t.first { $0.speaker == .paused }?.mutedRange == "0:20–0:50")
        var open = record()
        open.pausedIntervals = [PausedInterval(start: at(20), end: nil)]
        #expect(open.timeline.first { $0.speaker == .paused }?.mutedRange == "0:20–…")
    }

    @Test func reviewTranscriptSaysPausedNotSilent() {
        let text = ReviewPrompt.transcriptText(record(), redactPII: false)
        #expect(text.contains("the app was paused until 0:50"))
        var plain = record()
        plain.pausedIntervals = []
        #expect(!ReviewPrompt.transcriptText(plain, redactPII: false).contains("paused"))
    }

    @Test func oldFilesLoadAndIntervalsAreTimesOnly() throws {
        let r = SessionRecord(id: "s", startedAt: start, source: nil)
        var obj = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(r)) as? [String: Any])
        obj.removeValue(forKey: "pausedIntervals")
        let back = try JSONDecoder().decode(SessionRecord.self, from: JSONSerialization.data(withJSONObject: obj))
        #expect(back.pausedIntervals.isEmpty)
        let keys = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(PausedInterval(start: at(1), end: at(2)))) as? [String: Any]).keys.sorted()
        #expect(keys == ["end", "start"])
    }
}

@Suite("Mock interviewer pause (COPILOT-21 R-04)")
struct InterviewerPauseTests {
    @Test func audioStopsWhilePaused() throws {
        #expect(InterviewerPause.audioPlays(speaking: true, paused: false))
        #expect(!InterviewerPause.audioPlays(speaking: true, paused: true))
        #expect(!InterviewerPause.audioPlays(speaking: false, paused: false))
    }

    @Test func stateFlagsEncode() throws {
        let paused = try JSONSerialization.jsonObject(with: JSONEncoder().encode(InterviewerPause.Flags(paused: true, speaking: true))) as? [String: Bool]
        #expect(paused == ["paused": true, "audio": false])
        let live = try JSONSerialization.jsonObject(with: JSONEncoder().encode(InterviewerPause.Flags(paused: false, speaking: true))) as? [String: Bool]
        #expect(live == ["paused": false, "audio": true])
    }

    @Test func resumeActions() {
        #expect(InterviewerPause.resumeAction(stage: "thinking", generationInterrupted: true) == .requestQuestion)
        #expect(InterviewerPause.resumeAction(stage: "thinking", generationInterrupted: false) == .none)
        #expect(InterviewerPause.resumeAction(stage: "speaking", generationInterrupted: false) == .replayQuestion)
        #expect(InterviewerPause.resumeAction(stage: "answering", generationInterrupted: false) == .restartAnswerSilence)
        #expect(InterviewerPause.resumeAction(stage: "finishing", generationInterrupted: false) == .restartAnswerSilence)
        #expect(InterviewerPause.resumeAction(stage: "failed", generationInterrupted: true) == .none)
    }

    @Test func pausedTimeIsNotAnswerSilence() {
        var a = AnswerCapture(startedAt: 0)
        a.handle(.speechStarted(utterance: 1), at: 1)
        a.handle(.speechEnded(utterance: 1, at: 0), at: 2)
        a.handle(.final(utterance: 1, text: "hello", language: "en", phraseEnd: 0, emittedAt: 0), at: 2)
        #expect(a.shouldAutoFinish(at: 100, silence: 3))
        a.restartSilence(at: 100)
        #expect(!a.shouldAutoFinish(at: 101, silence: 3))
    }

    @Test func pausedTimeIsNotFinishWait() {
        var a = AnswerCapture(startedAt: 0)
        a.handle(.speechStarted(utterance: 1), at: 1)
        a.requestFinish(at: 2)
        a.restartSilence(at: 100)
        #expect(!a.isComplete(at: 105))
    }
}
