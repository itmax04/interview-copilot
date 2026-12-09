import Foundation
import Testing
@testable import CopilotCore

/// COPILOT-19 R-02, AC-03. Данные синтетические.
@Suite struct StoreDirectoryTests {
    private func tmp() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent("sd-\(UUID().uuidString)", isDirectory: true) }
    private func perms(_ u: URL) -> Int { ((try? FileManager.default.attributesOfItem(atPath: u.path)[.posixPermissions]) as? Int) ?? -1 }

    @Test func bakeoffPathIsSiblingOfQuestionAudio() {
        #expect(AppPaths.sttBakeoff.lastPathComponent == "stt-bakeoff")
        #expect(AppPaths.sttBakeoff.deletingLastPathComponent() == AppPaths.questionAudio.deletingLastPathComponent())
    }

    @Test func ensureAndWriteSetPermissionsAndBackupExclusion() throws {
        let root = tmp(); defer { try? FileManager.default.removeItem(at: root) }
        let dir = root.appendingPathComponent("stt-bakeoff/clips", isDirectory: true)
        try StoreDirectory.ensure(dir)
        let file = dir.appendingPathComponent("a.wav")
        try StoreDirectory.write(Data([1, 2, 3]), to: file)
        #expect(perms(dir) == 0o700)
        #expect(perms(file) == 0o600)
        #expect(try dir.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        #expect(try file.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        // Повторный вызов исправляет слишком широкие права.
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.path)
        try StoreDirectory.ensure(dir)
        #expect(perms(dir) == 0o700)
    }

    @Test func deleteAllRemovesUnreadableFilesAndFolders() throws {
        let dir = tmp(); defer { try? FileManager.default.removeItem(at: dir) }
        try StoreDirectory.ensure(dir)
        let sub = dir.appendingPathComponent("results", isDirectory: true)
        try StoreDirectory.ensure(sub)
        let f1 = dir.appendingPathComponent("references.tsv"), f2 = sub.appendingPathComponent("x.json")
        try StoreDirectory.write(Data([1]), to: f1); try StoreDirectory.write(Data([2]), to: f2)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: f1.path)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: sub.path)
        try StoreDirectory.deleteAll(dir)
        #expect(!FileManager.default.fileExists(atPath: dir.path))
        try StoreDirectory.deleteAll(dir)   // повторный вызов без папки безопасен
    }

    @Test func questionAudioPurgeDoesNotTouchBakeoffFolder() throws {
        let root = tmp(); defer { try? FileManager.default.removeItem(at: root) }
        let audio = root.appendingPathComponent("question-audio", isDirectory: true)
        let bakeoff = root.appendingPathComponent("stt-bakeoff", isDirectory: true)
        try StoreDirectory.ensure(bakeoff)
        let keep = bakeoff.appendingPathComponent("old.wav")
        try StoreDirectory.write(Data([1]), to: keep)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-400 * 86_400)], ofItemAtPath: keep.path)
        let store = QuestionAudioStore(directory: audio, now: { Date().addingTimeInterval(400 * 86_400) })
        store.save(samples: [0.1], turn: 1, sessionStart: Date(timeIntervalSince1970: 1_800_000_000),
                   sidecar: .init(durationSeconds: 1, language: "uk", decodeMs: 1))
        #expect(store.purge(olderThanDays: 1) == 2)
        #expect(FileManager.default.fileExists(atPath: keep.path))
        try store.deleteAll()
        #expect(FileManager.default.fileExists(atPath: keep.path))
    }
}
