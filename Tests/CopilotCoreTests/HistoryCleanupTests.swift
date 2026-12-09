import Foundation
import Testing
@testable import CopilotCore
@testable import InterviewCopilot

/// COPILOT-37 R-08…R-11: хранение и очистка истории и аудио. Только синтетические данные во временных папках.
@MainActor
@Suite("История и аудио — COPILOT-37 R-08…R-11")
struct HistoryCleanupTests {
    @MainActor struct Fixture {
        let base: URL, store: SessionStore, audio: QuestionAudioStore, audioDir: URL, bakeoff: URL, sessions: SessionController
        init() {
            base = FileManager.default.temporaryDirectory.appendingPathComponent("hist-\(UUID().uuidString)")
            store = SessionStore(directory: base.appendingPathComponent("sessions"))
            audioDir = base.appendingPathComponent("question-audio")
            audio = QuestionAudioStore(directory: audioDir)
            bakeoff = base.appendingPathComponent("stt-bakeoff")
            sessions = SessionController(store: store, questionAudio: audio, sttBakeoff: bakeoff)
        }
        func cleanup() {
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: audioDir.path)
            try? FileManager.default.removeItem(at: base)
        }
        func wavs() -> [String] {
            ((try? FileManager.default.contentsOfDirectory(atPath: audioDir.path)) ?? []).filter { $0.hasSuffix(".wav") }.sorted()
        }
    }

    static let side = QuestionAudioStore.Sidecar(durationSeconds: 1, language: "uk", decodeMs: 1)
    static let noise = QuestionAudioStore.DiscardedSidecar(reason: "vad", durationSeconds: 1, dBFS: -40)

    // R-08
    @Test func microphoneModeStoresNoAudio() {
        #expect(QuestionAudioPolicy.mayStore(enabled: true, source: .app(RunningAppInfo(bundleID: "us.zoom.xos", name: "Zoom")), synthetic: false))
        #expect(QuestionAudioPolicy.mayStore(enabled: true, source: .allSystem, synthetic: false))
        #expect(!QuestionAudioPolicy.mayStore(enabled: true, source: .microphone, synthetic: false))
        #expect(!QuestionAudioPolicy.mayStore(enabled: false, source: .allSystem, synthetic: false))
        #expect(!QuestionAudioPolicy.mayStore(enabled: true, source: .allSystem, synthetic: true))
        #expect(!QuestionAudioPolicy.mayStore(enabled: true, source: .none, synthetic: false))
    }

    // R-10
    @Test func deletingOneSessionRemovesOnlyItsAudio() throws {
        let f = Fixture(); defer { f.cleanup() }
        f.sessions.start(source: nil, retentionDays: 30)
        f.sessions.addOwnerUtterance("Synthetic")
        f.sessions.saveNow()
        let mine = try #require(f.sessions.current)
        _ = f.sessions.finish()
        // Файлы аудио могли получить секунду раньше записи истории (время берётся при старте).
        f.audio.save(samples: [0.1], turn: 1, sessionStart: mine.startedAt.addingTimeInterval(-1), sidecar: Self.side)
        f.audio.save(samples: [0.1], turn: 2, part: 1, sessionStart: mine.startedAt, sidecar: Self.side)
        f.audio.saveDiscarded(samples: [0.1], utterance: 3, sessionStart: mine.startedAt, sidecar: Self.noise)
        let other = mine.startedAt.addingTimeInterval(-3600)
        f.audio.save(samples: [0.1], turn: 1, sessionStart: other, sidecar: Self.side)
        #expect(f.wavs().count == 4)
        try f.sessions.delete(mine.id)
        #expect(f.store.load(mine.id) == nil)
        #expect(f.wavs() == [QuestionAudioStore.baseName(sessionStart: other, turn: 1) + ".wav"])
        let jsons = try FileManager.default.contentsOfDirectory(atPath: f.audioDir.path).filter { $0.hasSuffix(".json") }
        #expect(jsons.count == 1)
    }

    @Test func sessionSuffixAcceptsOnlyNumbers() {
        #expect(QuestionAudioStore.isSessionSuffix("12") && QuestionAudioStore.isSessionSuffix("12-2") && QuestionAudioStore.isSessionSuffix("d7"))
        #expect(!QuestionAudioStore.isSessionSuffix("") && !QuestionAudioStore.isSessionSuffix("d") && !QuestionAudioStore.isSessionSuffix("1-2-3")
                && !QuestionAudioStore.isSessionSuffix("x1") && !QuestionAudioStore.isSessionSuffix("d1-2"))
    }

    // R-09: частичный отказ — ошибка, а не тихий успех.
    @Test func partialBulkDeletionIsReported() throws {
        let f = Fixture(); defer { f.cleanup() }
        f.audio.save(samples: [0.1], turn: 1, sessionStart: Date(), sidecar: Self.side)
        // Папка аудио без права записи: файлы внутри удалить нельзя.
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: f.audioDir.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: f.audioDir.path) }
        #expect(throws: SessionController.PartialDeletion.self) { try f.sessions.deleteAll() }
        #expect(f.sessions.hasStoredData)
    }

    // R-09: остатки при пустом списке истории видны и удаляются.
    @Test func residualDataWithoutReadableSessions() throws {
        let f = Fixture(); defer { f.cleanup() }
        #expect(!f.sessions.hasStoredData)
        try FileManager.default.createDirectory(at: f.store.directory, withIntermediateDirectories: true)
        try Data("{broken".utf8).write(to: f.store.directory.appendingPathComponent("2026-01-01T10-00-00.json"))
        try StoreDirectory.ensure(f.bakeoff)
        try StoreDirectory.write(Data([1]), to: f.bakeoff.appendingPathComponent("clip.wav"))
        #expect(f.store.list().isEmpty)
        #expect(f.sessions.hasStoredData)
        try f.sessions.deleteAll()
        #expect(!f.sessions.hasStoredData)
        #expect(!FileManager.default.fileExists(atPath: f.bakeoff.path))
    }

    // R-11: открытие истории без нового звонка убирает просроченные записи.
    @Test func retentionAppliesWhenHistoryOpens() throws {
        let f = Fixture(); defer { f.cleanup() }
        var old = f.store.newSession(source: nil, at: Date().addingTimeInterval(-40 * 86_400))
        old.endedAt = old.startedAt.addingTimeInterval(600)
        try f.store.save(old)
        let fresh = f.store.newSession(source: nil)
        try f.store.save(fresh)
        f.sessions.retentionDays = 30
        let listed = f.sessions.listApplyingRetention()
        #expect(listed.map(\.id) == [fresh.id])
        #expect(f.store.load(old.id) == nil)
    }
}

/// COPILOT-37 R-13: «Без профиля» во время звонка сохраняется в записи и действует при позднем разборе.
@MainActor
@Suite("Без профиля и поздний разбор — COPILOT-37 R-13")
struct ReviewProfileDecisionTests {
    @Test func recordDecisionOutranksCurrentMenu() throws {
        var r = SessionRecord(id: "2026-01-01T10-00-00", startedAt: Date(), source: nil)
        var c = SessionConfig(); c.type = .interview; r.config = c
        #expect(r.allowsProfileInReview(currentUseProfile: true))          // старые записи — по текущей настройке
        #expect(!r.allowsProfileInReview(currentUseProfile: false))
        r.profileDisabled = true
        #expect(!r.allowsProfileInReview(currentUseProfile: true))         // профиль вернули после звонка — всё равно без резюме
        r.profileDisabled = false
        #expect(r.allowsProfileInReview(currentUseProfile: true) && !r.allowsProfileInReview(currentUseProfile: false))
        c.type = .regular; r.config = c
        #expect(!r.allowsProfileInReview(currentUseProfile: true))
        // Сохраняется и читается; старые файлы без поля — nil.
        r.profileDisabled = true
        let data = try JSONEncoder().encode(r)
        #expect(try JSONDecoder().decode(SessionRecord.self, from: data).profileDisabled == true)
        let legacy = #"{"id":"x","startedAt":0}"#
        #expect(try JSONDecoder().decode(SessionRecord.self, from: Data(legacy.utf8)).profileDisabled == nil)
    }

    @Test func turningProfileOffOnceSticks() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let sessions = SessionController(store: SessionStore(directory: dir),
                                         questionAudio: QuestionAudioStore(directory: dir.appendingPathExtension("a")),
                                         sttBakeoff: dir.appendingPathExtension("b"))
        sessions.start(source: nil, retentionDays: 30)
        sessions.profileUseChanged(true)
        #expect(sessions.current?.profileDisabled == false)
        sessions.profileUseChanged(false)
        sessions.profileUseChanged(true)
        #expect(sessions.current?.profileDisabled == true)
    }
}
