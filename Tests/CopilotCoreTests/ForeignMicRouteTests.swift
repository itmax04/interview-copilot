import Foundation
import Testing
@testable import CopilotCore

/// COPILOT-32 R-11: звук владельца (кашель, шмыганье) с микрофона не становится вопросом собеседника в режиме «Звонок».
/// Найденный путь: канал владельца → отпечаток голоса отклоняет кашель (`foreignVoice`) → звонок молчит > 2 с →
/// фраза уходила в определение хода как вопрос. Синтетические события, без звука.
@Suite("Чужой голос микрофона — вопрос только в «Весь Mac»")
struct ForeignMicRouteTests {
    /// Тот же путь, что живой: кашель владельца в паузе звонка (5 с тишины) в «Звонке» — не вопрос.
    @Test func ownerCoughInCallModeIsNotAQuestion() {
        #expect(ForeignMicRoute.decide(mode: .call, callSpeaking: false, msSinceCallSpeech: 5000) == .drop(reason: "call_mode"))
        // Выбор Auto в меню — режим «Звонок»; без запущенного приложения звонка маршрут — «Весь Mac» (см. ниже).
        #expect(QuickAudioMode.from(.auto) == .call)
        #expect(QuickAudioMode.from(.app(bundleID: "us.zoom.xos", name: "Zoom")) == .call)
    }

    @Test func longCallSilenceInCallModeStillDrops() {
        #expect(ForeignMicRoute.decide(mode: .call, callSpeaking: false, msSinceCallSpeech: 600_000) == .drop(reason: "call_mode"))
    }

    /// «Весь Mac»: звонок по телефону на громкой связи — чужой голос в паузе остаётся вопросом (поведение a45f63b).
    @Test func allSystemKeepsTheRoomVoiceRoute() {
        #expect(ForeignMicRoute.decide(mode: .allSystem, callSpeaking: false, msSinceCallSpeech: 2500) == .question)
    }

    @Test func allSystemDropsWhileTheCallSpeaksOrJustSpoke() {
        #expect(ForeignMicRoute.decide(mode: .allSystem, callSpeaking: true, msSinceCallSpeech: 10_000) == .drop(reason: "call_active"))
        #expect(ForeignMicRoute.decide(mode: .allSystem, callSpeaking: false, msSinceCallSpeech: 2000) == .drop(reason: "call_active"))
    }

    @Test func logValues() {
        #expect(ForeignMicRoute.Decision.question.logValue == "question")
        #expect(ForeignMicRoute.Decision.drop(reason: "call_mode").logValue == "drop_call_mode")
    }

    /// Review P-06 #4: Auto with no call app running captures the whole Mac — it routes like «Весь Mac».
    @Test func autoWithoutACallAppRoutesLikeAllSystem() {
        #expect(ForeignMicRoute.mode(setting: .auto, resolved: .allSystem) == .allSystem)
        let zoom = RunningAppInfo(bundleID: "us.zoom.xos", name: "Zoom")
        #expect(ForeignMicRoute.mode(setting: .auto, resolved: .app(zoom)) == .call)
        #expect(ForeignMicRoute.mode(setting: .app(bundleID: "us.zoom.xos", name: "Zoom"), resolved: .none) == .call)
        #expect(ForeignMicRoute.mode(setting: .allSystem, resolved: .allSystem) == .allSystem)
    }
}
