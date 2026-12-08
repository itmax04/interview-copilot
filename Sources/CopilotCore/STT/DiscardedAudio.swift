import Foundation

/// COPILOT-32 R-12: звук сегмента, который конвейер отбросил (`filtered reason=…`) или мусорного итога. Текста нет —
/// только номер фразы, код причины и звук; sidecar с числами строит получатель (`QuestionAudioStore.DiscardedSidecar`).
public struct DiscardedAudio: Sendable, Equatable {
    public var utterance: Int
    public var reason: String
    public var samples: [Float]
    /// COPILOT-32 R-14: nonverbal classes the classifier saw (`reason=nonverbal`), nil otherwise.
    public var classifierLabels: [String]?
    public var seconds: Double { Double(samples.count) / 16_000 }
    public var dBFS: Float { samples.isEmpty ? -120 : EnergyVAD.rmsDB(samples[...]) }
    public init(utterance: Int, reason: String, samples: [Float], classifierLabels: [String]? = nil) {
        self.utterance = utterance; self.reason = reason; self.samples = samples; self.classifierLabels = classifierLabels
    }
}
