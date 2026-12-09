import Foundation
import Testing
@testable import CopilotCore
@testable import InterviewCopilot

/// COPILOT-37 F1, N2: удаление сессии — сначала аудио, потом запись; текущая сессия перестаёт писать аудио до удаления.
@MainActor
struct SessionDeletionOrderTests {
    struct Fixture {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("session-delete-\(UUID().uuidString)")
        var store: SessionStore { SessionStore(directory: base.appendingPathComponent("sessions")) }
        var audio: QuestionAudioStore { QuestionAudioStore(directory: base.appendingPathComponent("audio")) }
        var audioDir: URL { base.appendingPathComponent("audio") }
        @MainActor func controller() -> SessionController {
            SessionController(store: store, questionAudio: audio, sttBakeoff: base.appendingPathComponent("bakeoff"))
        }
        func saveAudio(_ start: Date) {
            audio.save(samples: [0.1], turn: 1, sessionStart: start, sidecar: .init(durationSeconds: 1, language: "en", decodeMs: 1))
        }
        func audioCount() -> Int {
            ((try? FileManager.default.contentsOfDirectory(atPath: audioDir.path)) ?? []).count
        }
    }

    /// Запись не читается (повреждённый JSON): время начала берётся из имени файла, аудио удаляется вместе с записью.
    @Test func corruptRecordStillDeletesAudio() throws {
        let f = Fixture()
        defer { try? FileManager.default.removeItem(at: f.base) }
        let sessions = f.controller()
        sessions.start(source: nil, retentionDays: 30)
        sessions.addOwnerUtterance("Synthetic utterance")
        let record = try #require(sessions.finish())
        f.saveAudio(record.startedAt)
        #expect(f.audioCount() > 0)
        try Data("{not json".utf8).write(to: f.store.url(for: record.id))
        #expect(f.store.load(record.id) == nil)

        try sessions.delete(record.id)
        #expect(f.audioCount() == 0)
        #expect(!f.store.hasFiles)
    }

    /// Аудио не удаляется — запись остаётся, ошибка видна (раньше запись пропадала, аудио оставалось без неё).
    @Test func audioDeleteFailureKeepsRecord() throws {
        let f = Fixture()
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: f.audioDir.path)
            try? FileManager.default.removeItem(at: f.base)
        }
        let sessions = f.controller()
        sessions.start(source: nil, retentionDays: 30)
        sessions.addOwnerUtterance("Synthetic utterance")
        let record = try #require(sessions.finish())
        f.saveAudio(record.startedAt)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: f.audioDir.path)

        #expect(throws: (any Error).self) { try sessions.delete(record.id) }
        #expect(f.store.load(record.id) != nil)
    }

    /// Текущая сессия или «Удалить всё» во время звонка: запись аудио останавливается до удаления файлов;
    /// удаление прошлой сессии звонок не трогает.
    @Test(arguments: [0, 1, 2])
    func stopsAudioSavingOnlyForCurrentSession(mode: Int) throws {
        let f = Fixture()
        defer { try? FileManager.default.removeItem(at: f.base) }
        let sessions = f.controller()
        sessions.start(source: nil, retentionDays: 30)
        sessions.addOwnerUtterance("Old call")
        let old = try #require(sessions.finish())
        sessions.start(source: nil, retentionDays: 30, config: nil)
        sessions.addOwnerUtterance("Current call")
        sessions.saveNow()
        let current = try #require(sessions.current)
        f.saveAudio(current.startedAt)
        var audioAtStop: Int?
        sessions.onStopAudioSaving = { audioAtStop = f.audioCount() }

        switch mode {
        case 0: try sessions.delete(current.id)
        case 1: try sessions.deleteAll()
        default: try sessions.delete(old.id)
        }
        if mode == 2 {
            #expect(audioAtStop == nil)
        } else {
            #expect(audioAtStop.map { $0 > 0 } == true)   // остановлено до удаления аудио
            #expect(f.audioCount() == 0)
        }
    }

    /// «Удалить всё» сразу после End тоже закрывает запись аудио: запись, поставленная в очередь до End, не появится.
    @Test func deleteAllAfterEndStopsAudioSaving() throws {
        let f = Fixture()
        defer { try? FileManager.default.removeItem(at: f.base) }
        let sessions = f.controller()
        sessions.start(source: nil, retentionDays: 30)
        sessions.addOwnerUtterance("Synthetic")
        sessions.finish()
        var stopped = false
        sessions.onStopAudioSaving = { stopped = true }
        try sessions.deleteAll()
        #expect(stopped)
    }

    /// Закрытый затвор останавливает и уже поставленные в очередь записи; у новой сессии затвор новый.
    @Test func gateStopsQueuedWrites() {
        let f = Fixture()
        defer { try? FileManager.default.removeItem(at: f.base) }
        let gate = QuestionAudioGate()
        let queue = DispatchQueue(label: "test.question-audio")
        let hold = DispatchSemaphore(value: 0)
        let audio = f.audio
        queue.async { hold.wait() }
        queue.async {
            guard gate.isOpen else { return }
            audio.save(samples: [0.1], turn: 1, sessionStart: Date(), sidecar: .init(durationSeconds: 1, language: "en", decodeMs: 1))
        }
        gate.stop()
        hold.signal()
        queue.sync {}
        #expect(f.audioCount() == 0)
        #expect(QuestionAudioGate().isOpen)
    }
}
