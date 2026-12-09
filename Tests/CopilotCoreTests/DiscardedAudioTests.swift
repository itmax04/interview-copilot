import Foundation
import Testing
@testable import CopilotCore

/// COPILOT-32 R-12: запись отброшенных сегментов. Данные синтетические.
@Suite struct DiscardedAudioTests {
    private func tmp() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent("da-\(UUID().uuidString)", isDirectory: true) }
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func savesWavAndNumbersOnlySidecarInTheQuestionAudioFolder() throws {
        let dir = tmp(); defer { try? FileManager.default.removeItem(at: dir) }
        let store = QuestionAudioStore(directory: dir)
        let side = QuestionAudioStore.DiscardedSidecar(reason: "vad", durationSeconds: 0.5, dBFS: -31.5, sileroMax: 0.12)
        let size = store.saveDiscarded(samples: [Float](repeating: 0.1, count: 8_000), utterance: 4, sessionStart: start, sidecar: side)
        #expect(size == 44 + 16_000)
        let names = try FileManager.default.contentsOfDirectory(atPath: dir.path).sorted()
        #expect(names.count == 2 && names.allSatisfy { $0.hasSuffix("-d4.wav") || $0.hasSuffix("-d4.json") })
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: dir.appendingPathComponent(names.first { $0.hasSuffix(".json") }!))) as! [String: Any]
        #expect(Set(json.keys) == ["kind", "reason", "durationSeconds", "sampleRate", "dBFS", "sileroMax", "channel"])
        #expect(json["kind"] as? String == "discarded" && json["reason"] as? String == "vad")
        // Та же папка: счётчик, срок хранения и удаление общие с аудио вопросов.
        #expect(store.stats().count == 1)
        try store.deleteAll()
        #expect(!FileManager.default.fileExists(atPath: dir.path))
    }

    @Test func classifierLabelsAreOptional() throws {
        let side = QuestionAudioStore.DiscardedSidecar(reason: "nonverbal", durationSeconds: 1, dBFS: -20, classifierLabels: ["cough"])
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(side)) as! [String: Any]
        #expect(json["classifierLabels"] as? [String] == ["cough"] && json["sileroMax"] == nil)
    }

    @Test func settingIsOffByDefault() throws {
        let s = try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8))
        #expect(s.saveDiscardedAudio == false)
        #expect(AppSettings().saveDiscardedAudio == false)
    }

    private func feed(_ t: StreamingTranscriber, _ buffer: AudioRingBuffer) {
        for chunk in [EnergyVADTests.noise(ms: 300, amplitude: 0.001), EnergyVADTests.tone(ms: 1500, amplitude: 0.3),
                      EnergyVADTests.noise(ms: 700, amplitude: 0.001)] {
            var i = 0
            while i < chunk.count {
                let part = Array(chunk[i..<min(i + 320, chunk.count)])
                buffer.append(part)
                t.process(part)
                i += 320
            }
        }
    }

    private final class Box: @unchecked Sendable {
        let lock = NSLock()
        var items: [DiscardedAudio] = []
        func add(_ d: DiscardedAudio) { lock.withLock { items.append(d) } }
        var all: [DiscardedAudio] { lock.withLock { items } }
    }

    @Test func speechGateRejectionReachesTheSinkWithReasonAndAudio() async {
        let buffer = AudioRingBuffer(seconds: 30)
        let sink = EventSink()
        var config = StreamingTranscriber.Config()
        config.partialInterval = 10
        let t = StreamingTranscriber(recognizer: FakeRecognizer(), buffer: buffer, config: config) { sink.add($0) }
        t.setLanguage("uk")
        t.setSpeechGate { _ in false }
        let box = Box()
        t.setDiscardedAudioSink { box.add($0) }
        feed(t, buffer)
        #expect(await sink.waitFor { $0.contains { if case .discarded = $0 { true } else { false } } })
        let got = box.all
        #expect(got.count == 1 && got.first?.reason == "vad")
        #expect((got.first?.seconds ?? 0) >= 1.0)
        #expect((got.first?.dBFS ?? -120) > -30)
    }

    @Test func hallucinationAndJunkFinalReachTheSink() async {
        let buffer = AudioRingBuffer(seconds: 30)
        let sink = EventSink()
        var config = StreamingTranscriber.Config()
        config.partialInterval = 10
        let fake = FakeRecognizer()
        fake.text = "Дякую!"
        let t = StreamingTranscriber(recognizer: fake, buffer: buffer, config: config) { sink.add($0) }
        t.setLanguage("uk")
        let box = Box()
        t.setDiscardedAudioSink { box.add($0) }
        feed(t, buffer)
        #expect(await sink.waitFor { $0.contains { if case .discarded = $0 { true } else { false } } })
        #expect(box.all.map(\.reason) == ["hallucination"])

        // Итог, отброшенный после распознавания (фильтр языка), — по звуку фразы.
        fake.text = "Обычная фраза собеседника о проекте"
        feed(t, buffer)
        #expect(await sink.waitFor { $0.contains { if case .final = $0 { true } else { false } } })
        let u = sink.events.compactMap { e -> Int? in if case .final(let u, _, _, _, _) = e { return u }; return nil }.first!
        t.reportJunkFinal(utterance: u, reason: "lang")
        #expect(box.all.map(\.reason) == ["hallucination", "lang"])
    }

    @Test func noSinkNoWork() async {
        let buffer = AudioRingBuffer(seconds: 30)
        let sink = EventSink()
        var config = StreamingTranscriber.Config()
        config.partialInterval = 10
        let t = StreamingTranscriber(recognizer: FakeRecognizer(), buffer: buffer, config: config) { sink.add($0) }
        t.setLanguage("uk")
        t.setSpeechGate { _ in false }
        feed(t, buffer)
        #expect(await sink.waitFor { $0.contains { if case .discarded = $0 { true } else { false } } })
        t.reportJunkFinal(utterance: 1, reason: "lang")   // без получателя — ничего
    }
}
