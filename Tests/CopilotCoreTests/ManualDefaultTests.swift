import Foundation
import Testing
@testable import CopilotCore

/// COPILOT-27 R-07: по умолчанию автоответ включён («Auto Answer On» как в ParakeetAI); старые ключи `autoGenerate` и `autoAnswer` игнорируются.
@Suite("Auto Answer On по умолчанию — COPILOT-27 R-07")
struct ManualDefaultTests {
    @Test func newSessionConfigIsAutoAnswerOn() {
        #expect(SessionConfig().autoGenerate == true)
        #expect(SessionConfig().language == .uk)
    }

    @Test func encodesUnderCodingKeyAutoAnswerV2() throws {
        var c = SessionConfig()
        c.autoGenerate = false
        let json = try #require(String(data: JSONEncoder().encode(c), encoding: .utf8))
        #expect(json.contains("\"autoAnswerV2\":false"))
        #expect(!json.contains("\"autoGenerate\""))
    }

    @Test func oldKeysIgnoredDefaultingToAutoOn() throws {
        let old1 = Data(#"{"type":"regular","autoGenerate":false}"#.utf8)
        let c1 = try JSONDecoder().decode(SessionConfig.self, from: old1)
        #expect(c1.autoGenerate == true)
        #expect(c1.type == .regular)

        let old2 = Data(#"{"type":"interview","autoAnswer":false}"#.utf8)
        let c2 = try JSONDecoder().decode(SessionConfig.self, from: old2)
        #expect(c2.autoGenerate == true)
    }

    @Test func newKeyDecodes() throws {
        let on = try JSONDecoder().decode(SessionConfig.self, from: Data(#"{"autoAnswerV2":true}"#.utf8))
        #expect(on.autoGenerate == true)
        let off = try JSONDecoder().decode(SessionConfig.self, from: Data(#"{"autoAnswerV2":false}"#.utf8))
        #expect(off.autoGenerate == false)
    }

    @Test func savedFileNotRewritten() throws {
        let suite = "com.itmax04.interviewcopilot.tests.manualdefault.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let old = Data(#"{"lastSessionConfig":{"type":"interview","autoAnswer":false}}"#.utf8)
        defaults.set(old, forKey: SettingsStore.defaultsKey)
        let store = SettingsStore(defaults: defaults)
        let loaded = store.load()
        #expect(loaded.lastSessionConfig?.autoGenerate == true)
        #expect(defaults.data(forKey: SettingsStore.defaultsKey) == old)
    }

    @Test func answerKeySettingDefaultsAndOldFilesDecode() throws {
        #expect(AppSettings().answerKeyChoice == .rightOption)
        #expect(AppSettings().answerFunctionKeyCode == 96)
        let s = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"panelOpacity":0.5}"#.utf8))
        #expect(s.answerKeyChoice == .rightOption)
        let f = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"answerKeyChoice":"functionKey","answerFunctionKeyCode":111}"#.utf8))
        #expect(f.answerKeyChoice == .functionKey && f.answerFunctionKeyCode == 111)
    }
}
