import Foundation
import Testing
@testable import CopilotCore
@testable import InterviewCopilot

/// COPILOT-32 data loss: `swift test` wiped the owner's real `question-audio` and `stt-bakeoff` folders.
/// No test may ever resolve `AppPaths` to the real Application Support folder.
struct AppPathsIsolationTests {
    static let realRoot = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("InterviewCopilot", isDirectory: true).standardizedFileURL.path

    @Test func appPathsRootIsNotTheRealAppFolderDuringTests() {
        let root = AppPaths.root.standardizedFileURL.path
        #expect(root != Self.realRoot)
        #expect(!AppPaths.questionAudio.standardizedFileURL.path.hasPrefix(Self.realRoot + "/"))
        #expect(!AppPaths.sttBakeoff.standardizedFileURL.path.hasPrefix(Self.realRoot + "/"))
        #expect(!AppPaths.sessions.standardizedFileURL.path.hasPrefix(Self.realRoot + "/"))
    }
}
