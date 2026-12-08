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

    /// «Удалить всё» очищает только переданные папки звука вопросов и сравнения STT.
    @MainActor @Test func deleteAllWipesOnlyInjectedFolders() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: base) }
        let audio = base.appendingPathComponent("audio"), bakeoff = base.appendingPathComponent("bakeoff")
        let bystander = base.appendingPathComponent("bystander")
        for dir in [audio, bakeoff, bystander] {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try Data("synthetic".utf8).write(to: dir.appendingPathComponent("clip.wav"))
        }
        let sessions = SessionController(store: SessionStore(directory: base.appendingPathComponent("sessions")),
                                         questionAudio: QuestionAudioStore(directory: audio), sttBakeoff: bakeoff)
        #expect(sessions.questionAudio.directory == audio && sessions.sttBakeoff == bakeoff)
        try sessions.deleteAll()
        #expect(!FileManager.default.fileExists(atPath: audio.appendingPathComponent("clip.wav").path))
        #expect(!FileManager.default.fileExists(atPath: bakeoff.appendingPathComponent("clip.wav").path))
        #expect(FileManager.default.fileExists(atPath: bystander.appendingPathComponent("clip.wav").path))
    }

    /// Модели только читаются: в тестах они берутся из настоящей папки, данные — из временной.
    @Test func modelsStayReadableWhileDataIsIsolated() {
        guard ProcessInfo.processInfo.environment["INTERVIEWCOPILOT_HOME"] == nil,
              ProcessInfo.processInfo.environment["INTERVIEWCOPILOT_MODELS_DIR"] == nil else { return }
        #expect(AppPaths.models.standardizedFileURL.path == Self.realRoot + "/models")
    }
}
