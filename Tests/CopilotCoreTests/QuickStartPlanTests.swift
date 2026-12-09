import Testing
@testable import CopilotCore

/// COPILOT-37 R-01, R-04: быстрый старт не включает запись после отказа и не подменяет источник молча.
@Suite("Быстрый старт — COPILOT-37 R-01, R-04")
struct QuickStartPlanTests {
    @Test func screenModesWithoutPermissionNeedConsent() {
        for mode in [QuickAudioMode.call, .allSystem] {
            #expect(QuickStartPlan.source(desired: mode, current: .auto, screenCaptureGranted: false) == .needsMicrophoneConsent)
        }
    }

    @Test func grantedOrMicrophoneStartsDirectly() {
        #expect(QuickStartPlan.source(desired: .microphone, current: .auto, screenCaptureGranted: false) == .start(.microphone))
        #expect(QuickStartPlan.source(desired: .allSystem, current: .auto, screenCaptureGranted: true) == .start(.allSystem))
        let zoom = AudioSourceSetting.app(bundleID: "us.zoom.xos", name: "Zoom")
        #expect(QuickStartPlan.source(desired: .call, current: zoom, screenCaptureGranted: true) == .start(zoom))
    }

    /// Отказ от сохранения в мастере переживает быстрый старт (обе кнопки вызывают одну функцию).
    @Test func declinedTranscriptStaysDeclined() {
        var last = SessionConfig()
        last.saveTranscript = false
        last.reviewAfterEnd = true
        let base = last.defaultsForNext()
        for type in [SessionType.interview, .exam] {
            let c = QuickStartPlan.config(base: base, type: type, profileID: "p", subject: "  Тема  ", language: .ru)
            #expect(c.saveTranscript == false)
            #expect(c.type == type && c.profileID == "p" && c.subject == "Тема" && c.language == .ru)
        }
        var on = SessionConfig()
        on.saveTranscript = true
        #expect(QuickStartPlan.config(base: on, type: .interview, profileID: nil, subject: "", language: .uk).saveTranscript)
    }

    /// COPILOT-37 F5: «Слушать микрофон» — только на этот звонок; после End источник возвращается.
    @Test func microphoneFallbackIsForOneCall() {
        var fallback = MicrophoneFallback()
        fallback.begin(replacing: .auto)
        #expect(fallback.isActive)
        #expect(fallback.end(current: .microphone) == .auto)
        #expect(!fallback.isActive)
        #expect(fallback.end(current: .microphone) == nil)   // второй End ничего не меняет
    }

    /// Владелец сам сменил источник во время звонка — его выбор остаётся.
    @Test func ownerSourceChangeWinsOverFallback() {
        var fallback = MicrophoneFallback()
        fallback.begin(replacing: .auto)
        fallback.ownerChangedSource()
        #expect(fallback.end(current: .microphone) == nil)
        fallback.begin(replacing: .auto)
        #expect(fallback.end(current: .auto) == nil)   // источник уже не микрофон — не трогаем
    }
}

