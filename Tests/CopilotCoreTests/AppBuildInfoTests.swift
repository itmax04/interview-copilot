import Testing
@testable import CopilotCore

/// COPILOT-37 R-20: сборку можно однозначно сопоставить с ревизией.
@Suite("Идентификатор сборки — COPILOT-37 R-20")
struct AppBuildInfoTests {
    @Test func displayAndLogCarryCommit() {
        let info = AppBuildInfo(info: ["CFBundleShortVersionString": "0.15.1", "CFBundleVersion": "37.512", "ICGitCommit": "1a707df6d915"])
        #expect(info.display == "0.15.1 (37.512, 1a707df6d915)")
        #expect(info.logLine == "app_start version=0.15.1 build=37.512 commit=1a707df6d915")
        let dev = AppBuildInfo(info: ["CFBundleShortVersionString": "0.15.1", "CFBundleVersion": "37", "ICGitCommit": " "])
        #expect(dev.commit == nil && dev.display == "0.15.1 (37)")
        #expect(AppBuildInfo(info: nil).display == "? (?)")
    }
}
