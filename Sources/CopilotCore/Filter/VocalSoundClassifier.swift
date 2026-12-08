import AVFoundation
import SoundAnalysis

/// COPILOT-32 R-14: nonverbal vocal sounds (cough, sneeze, sniff/breathing, laughter, gasp, sigh, hiccup) that Silero
/// can legitimately score as voice. Apple SoundAnalysis labels 0.5 s windows (hop 0.25 s); nonverbal windows are cut
/// at the segment edges before recognition. A segment with no speech window that is mostly nonverbal is dropped whole.
/// Everything from the first to the last window with any voice (`speech ≥ voiceThreshold`) is kept: a cough before or
/// after a question is cut, but laughter under the question never cuts words (R-15, bench P-04). The rule uses sound
/// type only — never loudness.
public enum VocalSound {
    public enum Label: String, Sendable, Equatable { case speech, nonverbal, other }

    /// One labelled analysis window, in samples of the 16 kHz segment.
    public struct Window: Sendable, Equatable {
        public var start: Int
        public var end: Int
        /// Confidence of `speech` and of the strongest nonverbal class in this window.
        public var speech: Float
        public var nonverbal: Float
        /// The strongest nonverbal class identifier (`cough`, `breathing`, …), nil when none scored.
        public var nonverbalClass: String?
        public init(start: Int, end: Int, speech: Float, nonverbal: Float, nonverbalClass: String? = nil) {
            self.start = start; self.end = end; self.speech = speech; self.nonverbal = nonverbal
            self.nonverbalClass = nonverbalClass
        }

        public var label: Label {
            if speech >= VocalSound.speechThreshold && speech >= nonverbal { return .speech }
            if nonverbal >= VocalSound.nonverbalThreshold && nonverbal > speech { return .nonverbal }
            return .other
        }
    }

    /// The decision for one segment.
    public struct Trim: Sendable, Equatable {
        /// Audio to recognise: the segment without nonverbal stretches (unchanged when nothing was cut).
        public var samples: [Float]
        /// Samples cut out.
        public var removed: Int
        /// The whole segment is nonverbal: drop it (`filtered reason=nonverbal`).
        public var allNonverbal: Bool
        /// Nonverbal classes seen, in order of first appearance (for logs and the discarded-audio sidecar).
        public var labels: [String]
    }

    /// Window classes treated as nonverbal vocal sounds (SoundAnalysis `version1` identifiers).
    public static let nonverbalClasses: Set<String> = [
        "cough", "sneeze", "sniff", "breathing", "gasp", "sigh", "hiccup", "snoring",
        "laughter", "giggling", "chuckle_chortle", "belly_laugh", "snicker", "baby_laughter",
    ]
    static let speechThreshold: Float = 0.5
    static let nonverbalThreshold: Float = 0.4
    /// A window with this much speech has a voice in it (speech under laughter scores 0.33–0.51 on the bench).
    static let voiceThreshold: Float = 0.3
    /// Any window at or above this speech score keeps the segment from being dropped whole (review P-06).
    static let dropGuardThreshold: Float = 0.4
    static let sampleRate = 16_000
    static let windowSamples = 8_000
    static let hopSamples = 4_000
    /// Silence put where a stretch was cut, so the decoder hears a pause instead of a click.
    static let joinGapSamples = 1_280
    /// Less than this left after cutting (no speech window): treat the segment as nonverbal.
    static let minKeptSamples = 3_200

    /// Labels the segment and cuts its nonverbal windows. `classify` is injectable for tests.
    public static func trim(_ samples: [Float], classify: ([Float]) -> [Window]? = windows) -> Trim {
        guard !samples.isEmpty, let found = classify(samples), !found.isEmpty else {
            return Trim(samples: samples, removed: 0, allNonverbal: false, labels: [])
        }
        return trim(samples, windows: found)
    }

    /// The pure rule over labelled windows.
    public static func trim(_ samples: [Float], windows: [Window]) -> Trim {
        let nonverbal = windows.filter { $0.label == .nonverbal }
        var labels: [String] = []
        for w in nonverbal { if let c = w.nonverbalClass, !labels.contains(c) { labels.append(c) } }
        guard !nonverbal.isEmpty else { return Trim(samples: samples, removed: 0, allNonverbal: false, labels: []) }
        let speech = windows.filter { $0.label == .speech }
        let others = windows.count - nonverbal.count - speech.count
        // Windows with any voice (speech ≥ voiceThreshold): the span between them is never cut.
        let voiced = windows.filter { $0.speech >= voiceThreshold }
        // Review P-06: a question spoken while laughing can have every window labelled nonverbal; a window with
        // speech ≥ dropGuardThreshold blocks the whole-segment drop (bench: words under laughter 0.42–0.50, pure
        // cough ≤ 0.38, breathing ≤ 0.34).
        let guarded = windows.contains { $0.speech >= dropGuardThreshold }
        // No speech anywhere and mostly nonverbal: the whole segment is a cough/breath/laugh.
        if speech.isEmpty && !guarded && nonverbal.count >= others {
            return Trim(samples: samples, removed: samples.count, allNonverbal: true, labels: labels)
        }
        // Cut samples covered by a nonverbal window, outside the voiced span (first…last window with any voice).
        let keepFrom = voiced.map(\.start).min() ?? samples.count
        let keepTo = voiced.map(\.end).max() ?? 0
        var cut = [Bool](repeating: false, count: samples.count)
        for w in nonverbal {
            let lo = max(0, w.start), hi = min(samples.count, w.end)
            if lo < hi { for i in lo..<hi where i < keepFrom || i >= keepTo { cut[i] = true } }
        }
        var kept: [Float] = []
        kept.reserveCapacity(samples.count)
        var removed = 0
        var i = 0
        while i < samples.count {
            if cut[i] {
                var j = i
                while j < samples.count && cut[j] { j += 1 }
                removed += j - i
                // A pause where an inner stretch was cut; nothing at the edges.
                if !kept.isEmpty && j < samples.count { kept += [Float](repeating: 0, count: joinGapSamples) }
                i = j
            } else {
                kept.append(samples[i])
                i += 1
            }
        }
        guard removed > 0 else { return Trim(samples: samples, removed: 0, allNonverbal: false, labels: labels) }
        if speech.isEmpty && !guarded && kept.count < minKeptSamples {
            return Trim(samples: samples, removed: samples.count, allNonverbal: true, labels: labels)
        }
        return Trim(samples: kept, removed: removed, allNonverbal: false, labels: labels)
    }

    /// SoundAnalysis labels for 0.5 s windows with a 0.25 s hop; nil when the analyzer is unavailable.
    /// The last window is padded with silence: short questions and isolated coughs can be under 0.5 s.
    public static func windows(_ samples: [Float]) -> [Window]? {
        guard !samples.isEmpty,
              let format = AVAudioFormat(standardFormatWithSampleRate: Double(sampleRate), channels: 1),
              let request = try? SNClassifySoundRequest(classifierIdentifier: .version1) else { return nil }
        let count = max(windowSamples, ((samples.count + hopSamples - 1) / hopSamples) * hopSamples)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)),
              let destination = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = AVAudioFrameCount(count)
        samples.withUnsafeBufferPointer { destination.update(from: $0.baseAddress!, count: samples.count) }
        destination.advanced(by: samples.count).update(repeating: 0, count: count - samples.count)

        let analyzer = SNAudioStreamAnalyzer(format: format)
        let observer = Observer()
        request.windowDuration = CMTime(value: Int64(windowSamples), timescale: CMTimeScale(sampleRate))
        request.overlapFactor = 0.5
        do { try analyzer.add(request, withObserver: observer) } catch { return nil }
        analyzer.analyze(buffer, atAudioFramePosition: 0)
        analyzer.completeAnalysis()
        let found = observer.windows.filter { $0.start < samples.count }
        return found.isEmpty ? nil : found
    }

    private final class Observer: NSObject, SNResultsObserving, @unchecked Sendable {
        private let lock = NSLock()
        private var items: [Window] = []
        var windows: [Window] { lock.withLock { items } }

        func request(_ request: SNRequest, didProduce result: SNResult) {
            guard let r = result as? SNClassificationResult else { return }
            let start = Int((r.timeRange.start.seconds * Double(VocalSound.sampleRate)).rounded())
            let length = Int((r.timeRange.duration.seconds * Double(VocalSound.sampleRate)).rounded())
            let speech = r.classification(forIdentifier: "speech")?.confidence ?? 0
            let top = r.classifications.first { VocalSound.nonverbalClasses.contains($0.identifier) }
            let w = Window(start: start, end: start + max(length, VocalSound.windowSamples), speech: Float(speech),
                           nonverbal: Float(top?.confidence ?? 0), nonverbalClass: top?.identifier)
            lock.withLock { items.append(w) }
        }
    }
}
