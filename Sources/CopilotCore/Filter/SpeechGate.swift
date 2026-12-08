@preconcurrency import CoreML
import FluidAudio
import Foundation

/// Нейросетевая проверка «в реплике есть речь» — COPILOT-05 R-02. Silero VAD (FluidAudio) оценивает закрытую реплику
/// перед распознаванием: музыка, клавиатура и шум без речи не уходят в Parakeet и не дают «Угу»/«Yeah».
///
/// Решение исполнителя (handoff COPILOT-05): Silero работает кусками по 256 мс, поэтому сегментацию оставляет
/// быстрый энергетический детектор (конец фразы не запаздывает — COPILOT-04), а Silero проверяет уже закрытую реплику.
public final class SileroSpeechGate: @unchecked Sendable {
    /// Папка установленной модели (`scripts/fetch-filter-models.py`).
    public static let modelFolder = "silero-vad-coreml"
    public static let modelFile = "silero-vad-unified-256ms-v6.2.1.mlmodelc"

    /// Реплика — речь, если хотя бы в одном куске 256 мс вероятность речи не ниже порога (подбор — eval `filter`).
    public let threshold: Float
    private let manager: VadManager
    private let lock = NSLock()

    private init(manager: VadManager, threshold: Float) {
        self.manager = manager
        self.threshold = threshold
    }

    public static func isInstalled(in modelsDirectory: URL) -> Bool {
        FileManager.default.fileExists(atPath: modelsDirectory.appendingPathComponent(modelFolder)
            .appendingPathComponent(modelFile).appendingPathComponent("coremldata.bin").path)
    }

    public static func load(from modelsDirectory: URL, threshold: Float = defaultThreshold) throws -> SileroSpeechGate {
        let url = modelsDirectory.appendingPathComponent(modelFolder).appendingPathComponent(modelFile)
        let configuration = MLModelConfiguration()
        configuration.computeUnits = .cpuAndNeuralEngine
        let model = try MLModel(contentsOf: url, configuration: configuration)
        return SileroSpeechGate(manager: VadManager(config: VadConfig(computeUnits: .cpuAndNeuralEngine), vadModel: model),
                                threshold: threshold)
    }

    /// Наибольшая вероятность речи по кускам 256 мс (0…1). Синхронно — вызывается из очереди распознавания.
    public func speechProbability(_ samples: [Float]) -> Float {
        speechStats(samples).max
    }

    /// Наибольшая вероятность и число кусков 256 мс с речью (вероятность ≥ порога).
    public func speechStats(_ samples: [Float]) -> (max: Float, speechChunks: Int) {
        let probabilities = chunkProbabilities(samples)
        return (probabilities.max() ?? 0, probabilities.filter { $0 >= threshold }.count)
    }

    /// COPILOT-29 R-03: порог куска 0,35 (был 0,5) — тихие и невнятные слоги у Silero часто 0,35–0,5.
    public static let defaultThreshold: Float = 0.35
    /// Локальное распознавание: речь — если хотя бы один кусок с вероятностью ≥ 0,38 (было: 2 куска ≥ 0,5 или 0,78).
    public static let localAcceptMax: Float = 0.38
    /// Облачный STT: отбрасывается только явный не-речевой шум.
    public static let cloudRejectBelow: Float = 0.25
    /// Облачный STT: отрезок не короче 600 мс с речевой энергией не отбрасывается никогда (живой тест COPILOT-29:
    /// 5 реальных фраз 0,78–1,78 с ушли в `filtered reason=vad`).
    public static let cloudKeepMinMs = 600
    public static let cloudKeepMinDB: Float = -60
    /// COPILOT-30 R-05: «всегда оставлять» — только если Silero видит хоть след речи. Шмыганье и кашель (~1 с, громкие)
    /// без этого уходили в Groq и возвращались пометкой «Сміх».
    public static let cloudKeepMinProbability: Float = 0.10

    public func isSpeech(_ samples: [Float]) -> Bool {
        Self.isSpeech(speechStats(samples))
    }

    /// Решение для канала с учётом облачного STT (`cloudSTT == true` — Groq / Deepgram / Speechmatics).
    public func accepts(_ samples: [Float], cloudSTT: Bool, sessionSpeechDB: Float? = nil) -> Bool {
        let durationMs = samples.count / 16
        let energy = samples.isEmpty ? -120 : EnergyVAD.rmsDB(samples[...])
        let probabilities = chunkProbabilities(samples)
        let stats = (max: probabilities.max() ?? 0, speechChunks: probabilities.filter { $0 >= threshold }.count)
        let mean = probabilities.isEmpty ? 0 : probabilities.reduce(0, +) / Float(probabilities.count)
        let keep = Self.accepts(stats, durationMs: durationMs, energyDB: energy, cloudSTT: cloudSTT, sessionSpeechDB: sessionSpeechDB)
        let quiet = SpeechLevel.isQuietShort(durationMs: durationMs, energyDB: energy, sessionSpeechDB: sessionSpeechDB)
        let level = sessionSpeechDB.map { String(format: "%.1f", $0) } ?? "-"
        // COPILOT-30 R-06 / COPILOT-31 R-06: только числа — чтобы по живому логу подбирать пороги.
        Log.metrics.notice("speech_gate audio_ms=\(durationMs) db=\(energy, format: .fixed(precision: 1)) max=\(stats.max, format: .fixed(precision: 2)) mean=\(mean, format: .fixed(precision: 2)) chunks=\(stats.speechChunks) cloud=\(cloudSTT ? 1 : 0) level=\(level, privacy: .public) quiet=\(quiet ? 1 : 0) keep=\(keep ? 1 : 0)")
        return keep
    }

    public static func isSpeech(_ stats: (max: Float, speechChunks: Int)) -> Bool {
        stats.max >= localAcceptMax
    }

    /// Чистое правило (тестируется без модели). Короткие ложные «Дякую!» на шуме дальше ловит `HallucinationFilter`.
    /// COPILOT-31 R-06: с облачным STT «тихий короткий» отрезок (`SpeechLevel.isQuietShort`) отбрасывается до Groq.
    public static func accepts(_ stats: (max: Float, speechChunks: Int), durationMs: Int, energyDB: Float, cloudSTT: Bool,
                               sessionSpeechDB: Float? = nil) -> Bool {
        guard cloudSTT else { return isSpeech(stats) }
        if SpeechLevel.isQuietShort(durationMs: durationMs, energyDB: energyDB, sessionSpeechDB: sessionSpeechDB) { return false }
        if durationMs >= cloudKeepMinMs, energyDB >= cloudKeepMinDB, stats.max >= cloudKeepMinProbability { return true }
        return stats.max >= cloudRejectBelow
    }

    /// Усиливает тихую речь (−45…−58 dBFS на созвонах) перед нейросетевым VAD, не поднимая чистую тишину (< silenceDB).
    public static func normalizedForVAD(_ samples: [Float]) -> [Float] {
        guard !samples.isEmpty, EnergyVAD.rmsDB(samples[...]) >= WhisperEngine.silenceDB else { return samples }
        return WhisperEngine.normalized(samples)
    }

    private func chunkProbabilities(_ samples: [Float]) -> [Float] {
        guard !samples.isEmpty else { return [] }
        let prepared = Self.normalizedForVAD(samples)
        lock.lock()
        defer { lock.unlock() }
        let manager = self.manager
        let done = DispatchSemaphore(value: 0)
        final class Box: @unchecked Sendable { var value: [Float] = [1] }
        let box = Box()
        Task.detached(priority: .userInitiated) {
            // Ошибка модели не должна терять вопрос: считаем, что речь есть.
            if let results = try? await manager.process(prepared) { box.value = results.map(\.probability) }
            done.signal()
        }
        done.wait()
        return box.value
    }
}
