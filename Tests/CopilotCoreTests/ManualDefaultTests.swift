import Foundation
import Testing
@testable import CopilotCore

/// COPILOT-26 P-04 (R-01, R-08 storage, AC-01): по умолчанию автоответ выключен; старый ключ не читается.
@Suite("Ручной режим по умолчанию — COPILOT-26 R-01")
struct ManualDefaultTests {
    @Test func newSessionConfigIsManual() {
        #expect(SessionConfig().autoGenerate == false)
    }

    @Test func encodesUnderCodingKeyAutoAnswer() throws {
        var c = SessionConfig()
        c.autoGenerate = true
        let json = try #require(String(data: JSONEncoder().encode(c), encoding: .utf8))
        #expect(json.contains("\"autoAnswer\":true"))
        #expect(!json.contains("\"autoGenerate\""))
    }

    @Test func oldKeyIgnored() throws {
        // Старый файл с autoGenerate:true (владелец включал автоответ раньше) читается как выключенный.
        let old = Data(#"{"type":"regular","autoGenerate":true}"#.utf8)
        let c = try JSONDecoder().decode(SessionConfig.self, from: old)
        #expect(c.autoGenerate == false)
        #expect(c.type == .regular)
    }

    @Test func newKeyDecodes() throws {
        let on = try JSONDecoder().decode(SessionConfig.self, from: Data(#"{"autoAnswer":true}"#.utf8))
        #expect(on.autoGenerate == true)
        let off = try JSONDecoder().decode(SessionConfig.self, from: Data(#"{"autoAnswer":false}"#.utf8))
        #expect(off.autoGenerate == false)
    }

    @Test func savedFileNotRewritten() throws {
        // Загрузка настроек со старым lastSessionConfig не пишет файл обратно (Q4).
        let suite = "com.itmax04.interviewcopilot.tests.manualdefault.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let old = Data(#"{"lastSessionConfig":{"type":"interview","autoGenerate":true}}"#.utf8)
        defaults.set(old, forKey: SettingsStore.defaultsKey)
        let store = SettingsStore(defaults: defaults)
        let loaded = store.load()
        #expect(loaded.lastSessionConfig?.autoGenerate == false)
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
