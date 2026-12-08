import Foundation
import Testing
@testable import CopilotCore

/// COPILOT-32 R-14, R-15: nonverbal windows are cut out of the segment; an all-nonverbal segment is dropped; speech
/// windows protect their samples. Synthetic windows and tones only (no SoundAnalysis in these tests).
@Suite struct VocalSoundTrimTests {
    typealias W = VocalSound.Window

    /// 0.5 s windows, 0.25 s hop over `count` samples; `kind(i)` labels window i.
    static func windows(count: Int, _ kind: (Int) -> String) -> [W] {
        stride(from: 0, to: count, by: 4_000).enumerated().map { i, start in
            switch kind(i) {
            case "speech": W(start: start, end: start + 8_000, speech: 0.9, nonverbal: 0.1, nonverbalClass: "sigh")
            case "other": W(start: start, end: start + 8_000, speech: 0.2, nonverbal: 0.1, nonverbalClass: "sigh")
            default: W(start: start, end: start + 8_000, speech: 0.1, nonverbal: 0.9, nonverbalClass: kind(i))
            }
        }
    }

    @Test func windowLabels() {
        #expect(W(start: 0, end: 1, speech: 0.9, nonverbal: 0.5).label == .speech)
        #expect(W(start: 0, end: 1, speech: 0.3, nonverbal: 0.6).label == .nonverbal)
        #expect(W(start: 0, end: 1, speech: 0.45, nonverbal: 0.35).label == .other)
        // Speech above its bar but a stronger nonverbal score: still nonverbal (a laugh over a word is not a question).
        #expect(W(start: 0, end: 1, speech: 0.55, nonverbal: 0.8).label == .nonverbal)
    }

    @Test func noNonverbalWindowKeepsAudioUnchanged() {
        let audio = [Float](repeating: 0.1, count: 24_000)
        let t = VocalSound.trim(audio, windows: Self.windows(count: audio.count) { _ in "speech" })
        #expect(t.samples == audio && t.removed == 0 && !t.allNonverbal && t.labels.isEmpty)
    }

    @Test func allNonverbalSegmentIsDropped() {
        let audio = [Float](repeating: 0.1, count: 32_000)
        // Breathing with a couple of unrelated windows (door, dog) — no speech anywhere.
        let t = VocalSound.trim(audio, windows: Self.windows(count: audio.count) { $0 % 4 == 3 ? "other" : "breathing" })
        #expect(t.allNonverbal)
        #expect(t.labels == ["breathing"])
    }

    /// Review P-06 #1: a question spoken while laughing — every window is labelled nonverbal, but speech ≥ 0.3 marks it
    /// voiced (bench: words under laughter 0.42–0.50). It is never dropped whole; a cough at 0.38 still is.
    @Test func questionUnderLaughterIsNotDroppedWhole() {
        let audio = [Float](repeating: 0.1, count: 32_000)
        let windows = stride(from: 0, to: audio.count, by: 4_000).map {
            W(start: $0, end: $0 + 8_000, speech: 0.45, nonverbal: 0.8, nonverbalClass: "laughter")
        }
        let t = VocalSound.trim(audio, windows: windows)
        #expect(!t.allNonverbal)
        #expect(t.samples == audio && t.removed == 0)
        let cough = stride(from: 0, to: audio.count, by: 4_000).map {
            W(start: $0, end: $0 + 8_000, speech: 0.38, nonverbal: 0.95, nonverbalClass: "cough")
        }
        #expect(VocalSound.trim(audio, windows: cough).allNonverbal)
    }

    @Test func coughBeforeQuestionIsCutAndQuestionKept() {
        // 1 s cough (2.0 → windows 0…3), then 2 s question.
        let cough = [Float](repeating: 0.5, count: 16_000)
        let question = (0..<32_000).map { Float(sin(Double($0) * 0.05)) * 0.2 }
        let audio = cough + question
        let windows = Self.windows(count: audio.count) { $0 < 3 ? "cough" : "speech" }
        let t = VocalSound.trim(audio, windows: windows)
        #expect(!t.allNonverbal && t.labels == ["cough"])
        // The cough stretch not covered by a speech window (0 ..< 12 000) is gone; the question is intact.
        #expect(t.removed == 12_000)
        #expect(Array(t.samples.suffix(question.count)) == question)
        #expect(t.samples.count == audio.count - 12_000)
    }

    @Test func coughInsideQuestionIsNeverCut() {
        // speech ×3, cough ×3, speech…: a mid-question stretch may hold words under the cough (R-15) — keep it.
        let audio = [Float](repeating: 0.2, count: 48_000)
        let t = VocalSound.trim(audio, windows: Self.windows(count: audio.count) { (3...5).contains($0) ? "cough" : "speech" })
        #expect(t.samples == audio && t.removed == 0 && !t.allNonverbal && t.labels == ["cough"])
    }

    @Test func laughterUnderQuestionKeepsEveryWord() {
        // Bench case m-uk-q3-…-under: the laughter wins some windows while the speech score stays 0.3–0.5.
        let audio = [Float](repeating: 0.2, count: 48_000)
        let scores: [(Float, Float)] = [(0.40, 0.42), (0.33, 0.54), (0.35, 0.64), (0.27, 0.30), (0.33, 0.35), (0.43, 0.35),
                                        (0.51, 0.32), (0.44, 0.38), (0.49, 0.33), (0.35, 0.46), (0.50, 0.29), (0.43, 0.33)]
        let windows = scores.enumerated().map { i, s in
            W(start: i * 4_000, end: i * 4_000 + 8_000, speech: s.0, nonverbal: s.1, nonverbalClass: "laughter")
        }
        let t = VocalSound.trim(audio, windows: windows)
        #expect(t.samples == audio && !t.allNonverbal)
    }

    @Test func coughUnderSpeechWindowsIsNotCut() {
        // A cough overlapping every speech window (under the question): speech protects every sample.
        let audio = [Float](repeating: 0.2, count: 24_000)
        var windows = Self.windows(count: audio.count) { _ in "speech" }
        windows.append(W(start: 4_000, end: 12_000, speech: 0.1, nonverbal: 0.9, nonverbalClass: "cough"))
        let t = VocalSound.trim(audio, windows: windows)
        #expect(t.samples == audio && t.removed == 0 && !t.allNonverbal)
    }

    @Test func mostlyOtherWithOneNonverbalWindowIsTrimmedNotDropped() {
        let audio = [Float](repeating: 0.2, count: 40_000)
        let t = VocalSound.trim(audio, windows: Self.windows(count: audio.count) { $0 == 0 ? "laughter" : "other" })
        #expect(!t.allNonverbal && t.removed == 8_000 && t.labels == ["laughter"])
    }

    @Test func coughAfterQuestionIsCut() {
        let audio = [Float](repeating: 0.2, count: 40_000)
        // speech windows 0…4 (to 24 000), then cough windows 5…9.
        let t = VocalSound.trim(audio, windows: Self.windows(count: audio.count) { $0 >= 5 ? "cough" : "speech" })
        #expect(!t.allNonverbal && t.removed == 16_000 && t.samples.count == 24_000)
    }

    @Test func unavailableClassifierKeepsAudio() {
        let audio = [Float](repeating: 0.2, count: 8_000)
        let t = VocalSound.trim(audio) { _ in nil }
        #expect(t.samples == audio && !t.allNonverbal)
    }

    @Test func trimmedPhraseIsJoinedFromStoredAudio() {
        let ring = AudioRingBuffer(seconds: 30)
        ring.append([Float](repeating: 0.3, count: 32_000))
        let ranges = QuestionAudioRange()
        ranges.record(utterance: 1, start: 0, end: 16_000, audio: [Float](repeating: 0.3, count: 16_000))
        ranges.record(utterance: 2, start: 16_000, end: 32_000, audio: [Float](repeating: 0.3, count: 16_000))
        #expect(ranges.audio(for: [1, 2], ring: ring)?.source == .ring)
        ranges.trim(utterance: 2, audio: [Float](repeating: 0.3, count: 4_000))
        let q = ranges.audio(for: [1, 2], ring: ring)
        #expect(q?.source == .joined)
        #expect(q?.samples.count == 16_000 + Int(QuestionAudioRange.gapSeconds * 16_000) + 4_000)
    }
}

/// R-14 wiring in `StreamingTranscriber`: partials and finals use the same trimmed audio.
@Suite struct VocalSoundTranscriberTests {
    final class Counter: @unchecked Sendable {
        let lock = NSLock()
        var n = 0
        var discarded: [DiscardedAudio] = []
        func hit() { lock.withLock { n += 1 } }
        var count: Int { lock.withLock { n } }
        func add(_ d: DiscardedAudio) { lock.withLock { discarded.append(d) } }
        var all: [DiscardedAudio] { lock.withLock { discarded } }
    }

    func make(filter: Bool, kind: @escaping @Sendable (Int) -> String, counter: Counter)
        -> (StreamingTranscriber, AudioRingBuffer, FakeRecognizer, EventSink) {
        let buffer = AudioRingBuffer(seconds: 30)
        let fake = FakeRecognizer()
        fake.text = "Как вас зовут"
        let sink = EventSink()
        var config = StreamingTranscriber.Config()
        config.partialInterval = 0.5
        config.filterVocalNoise = filter
        let t = StreamingTranscriber(recognizer: fake, buffer: buffer, config: config) { sink.add($0) }
        t.setLanguage("ru")
        t.setVocalClassifier { samples in
            counter.hit()
            return VocalSoundTrimTests.windows(count: samples.count, kind)
        }
        t.setDiscardedAudioSink { counter.add($0) }
        return (t, buffer, fake, sink)
    }

    func feed(_ t: StreamingTranscriber, _ buffer: AudioRingBuffer, toneMs: Int) {
        for chunk in [EnergyVADTests.noise(ms: 300, amplitude: 0.001), EnergyVADTests.tone(ms: toneMs, amplitude: 0.3),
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

    @Test func allNonverbalSegmentIsDroppedBeforeAnyDecode() async {
        let counter = Counter()
        let (t, buffer, fake, sink) = make(filter: true, kind: { _ in "cough" }, counter: counter)
        feed(t, buffer, toneMs: 1_500)
        #expect(await sink.waitFor { $0.contains { if case .discarded = $0 { true } else { false } } })
        #expect(!sink.events.contains { if case .final = $0 { true } else { false } })
        #expect(!sink.events.contains { if case .partial = $0 { true } else { false } })
        #expect(fake.transcribeCalls.isEmpty)
        #expect(counter.all.map(\.reason) == ["nonverbal"])
        #expect(counter.all.first?.classifierLabels == ["cough"])
    }

    @Test func coughBeforeQuestionIsCutAndTheQuestionDecoded() async {
        let counter = Counter()
        // Windows 0…2 cough, the rest speech: the decoder gets the segment without the cough.
        let (t, buffer, fake, sink) = make(filter: true, kind: { $0 < 3 ? "cough" : "speech" }, counter: counter)
        feed(t, buffer, toneMs: 2_500)
        #expect(await sink.waitFor { $0.contains { if case .final = $0 { true } else { false } } })
        let segment = buffer.endPosition   // upper bound of the phrase length
        let finalCall = fake.transcribeCalls.last { !$0.reducedContext }
        #expect(finalCall != nil)
        #expect((finalCall?.samples ?? Int(segment)) < Int(segment) - 11_000)
        #expect(counter.all.isEmpty)
    }

    @Test func offMeansNoClassifierCall() async {
        let counter = Counter()
        let (t, buffer, _, sink) = make(filter: false, kind: { _ in "cough" }, counter: counter)
        feed(t, buffer, toneMs: 1_500)
        #expect(await sink.waitFor { $0.contains { if case .final = $0 { true } else { false } } })
        #expect(counter.count == 0)
    }
}
