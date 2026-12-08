import Foundation

/// COPILOT-32 R-12: звук сегмента, который конвейер отбросил (`filtered reason=…`) или мусорного итога. Текста нет —
/// только номер фразы, код причины и звук; sidecar с числами строит получатель (`QuestionAudioStore.DiscardedSidecar`).
public struct DiscardedAudio: Sendable, Equatable {
    public var utterance: Int
    public var reason: String
    public var samples: [Float]
    public var seconds: Double { Double(samples.count) / 16_000 }
    public var dBFS: Float { samples.isEmpty ? -120 : EnergyVAD.rmsDB(samples[...]) }
    public init(utterance: Int, reason: String, samples: [Float]) {
        self.utterance = utterance; self.reason = reason; self.samples = samples
    }
}
