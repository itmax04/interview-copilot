import CopilotCore
import Testing

@Suite("COPILOT-23 — голосовой ввод вопроса: доступность и сбор фраз")
struct VoiceQuestionTests {
    typealias A = VoiceQuestionAvailability

    private func avail(active: Bool = true, type: SessionType = .interview, testCall: Bool = false, testSource: Bool = false,
                       source: AudioSourceSetting = .allSystem, listening: Bool = true) -> A {
        A.evaluate(sessionActive: active, type: type, testCall: testCall, testSource: testSource, source: source, listening: listening)
    }

    @Test("R-01: доступность — все комбинации")
    func availability() {
        #expect(avail() == .available)
        #expect(avail(type: .exam) == .available)
        #expect(avail(type: .regular, source: .auto) == .available)
        #expect(avail(source: .app(bundleID: "a", name: "A")) == .available)
        #expect(avail(active: false) == .hidden)
        #expect(avail(type: .mock) == .hidden)
        #expect(avail(testCall: true) == .hidden)
        #expect(avail(testSource: true) == .hidden)
        #expect(avail(source: .microphone) == .hidden)
        #expect(avail(listening: false) == .disabled)
        #expect(avail(type: .mock, listening: false) == .hidden)
    }

    @Test("D3: нажатие во время фразы — запись с неё; прежние итоги не входят")
    func startsAtSoundingPhrase() {
        var c = VoiceQuestionCollector()
        c.start(at: 0, soundingUtterance: 5)
        c.final(utterance: 4, text: "старая фраза")      // закончилась до нажатия
        c.speechEnded(utterance: 5)
        c.final(utterance: 5, text: "Как вы тестируете?")
        c.requestStop(at: 1000)
        let r = c.finish(at: 1000)
        #expect(r?.utterances == [5])
        #expect(r?.fallbackText == "Как вы тестируете?")
        #expect(c.phase == .idle)
    }

    @Test("D3: звонок молчал — запись со следующей фразы; номера ≤ 0 игнорируются")
    func startsAtNextPhrase() {
        var c = VoiceQuestionCollector()
        c.start(at: 0, soundingUtterance: nil)
        c.speechStarted(utterance: 0)
        c.final(utterance: 0, text: "микрофон")
        c.speechStarted(utterance: 8)
        c.speechEnded(utterance: 8)
        c.final(utterance: 8, text: "Первая часть.")
        c.speechStarted(utterance: 9)
        c.speechEnded(utterance: 9)
        c.final(utterance: 9, text: "Вторая часть?")
        c.requestStop(at: 500)
        #expect(c.finish(at: 500)?.utterances == [8, 9])
    }

    @Test("Отброшенные фразы (шум, чужой голос) не входят; фразы идут по порядку номеров")
    func discardedAndOrder() {
        var c = VoiceQuestionCollector()
        c.start(at: 0, soundingUtterance: 1)
        c.speechStarted(utterance: 2)
        c.speechEnded(utterance: 1); c.speechEnded(utterance: 2)
        c.final(utterance: 2, text: "Второе.")
        c.discarded(utterance: 1)
        c.speechStarted(utterance: 3); c.speechEnded(utterance: 3)
        c.final(utterance: 3, text: "Третье.")
        c.requestStop(at: 10)
        let r = c.finish(at: 10)
        #expect(r?.utterances == [2, 3])
        #expect(r?.fallbackText == "Второе. Третье.")
    }

    @Test("R-06: закончившаяся фраза без текста ждётся до 1500 мс; звучащая не входит")
    func tailWait() {
        var c = VoiceQuestionCollector()
        c.start(at: 0, soundingUtterance: 1)
        c.speechEnded(utterance: 1)
        c.requestStop(at: 1000)
        #expect(c.finish(at: 1200) == nil)
        c.final(utterance: 1, text: "Готово.")
        #expect(c.finish(at: 1300)?.utterances == [1])

        var d = VoiceQuestionCollector()
        d.start(at: 0, soundingUtterance: 1)
        d.speechEnded(utterance: 1)
        d.requestStop(at: 1000)
        #expect(d.finish(at: 2400) == nil)
        #expect(d.finish(at: 2500)?.isEmpty == true)   // итог не пришёл за 1500 мс

        var e = VoiceQuestionCollector()
        e.start(at: 0, soundingUtterance: 1)
        e.speechEnded(utterance: 1); e.final(utterance: 1, text: "Раз.")
        e.speechStarted(utterance: 2)                     // ещё звучит
        e.requestStop(at: 100)
        #expect(e.finish(at: 100)?.utterances == [1])
    }

    @Test("D5: таймаут 60 с; отмена очищает; события вне записи ничего не делают")
    func timeoutAndCancel() {
        var c = VoiceQuestionCollector()
        c.final(utterance: 1, text: "x")
        #expect(c.phase == .idle)
        c.start(at: 1000, soundingUtterance: nil)
        #expect(!c.timedOut(at: 60_999))
        #expect(c.timedOut(at: 61_000))
        c.speechStarted(utterance: 1); c.final(utterance: 1, text: "x")
        c.cancel()
        #expect(c.phase == .idle)
        #expect(c.finish(at: 70_000) == nil)
        c.start(at: 0, soundingUtterance: nil)
        c.requestStop(at: 0)
        #expect(c.finish(at: 0)?.isEmpty == true)           // ничего не услышали
    }

    @Test("R-02: хоткей — последний в allCases, ⌃⌥V, без ⌘-варианта, не повторяет другие")
    func hotkey() {
        #expect(HotkeyAction.allCases.last == .voiceQuestion)
        let b = HotkeyBinding.defaults[.voiceQuestion]
        #expect(b?.displayString == "⌃⌥V")
        #expect(HotkeyBinding.sessionDefaults[.voiceQuestion] == nil)
        let same = HotkeyBinding.defaults.filter { $0.value == b }
        #expect(same.count == 1)
        #expect(HotkeyAction.voiceQuestion.title == "Голосовой ввод вопроса")
    }
}
