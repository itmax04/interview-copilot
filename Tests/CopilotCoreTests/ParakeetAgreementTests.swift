import Foundation
import Testing
@testable import CopilotCore

/// COPILOT-32 R-16: local Parakeet hearing almost nothing while the cloud Whisper returns a phrase = hallucination.
@Suite struct ParakeetAgreementTests {
    @Test func emptyOrOneShortLocalWordAgainstACloudPhraseIsAHallucination() {
        #expect(ParakeetAgreement.isHallucination(local: "", cloud: "Спасибо за внимание."))
        #expect(ParakeetAgreement.isHallucination(local: "  ", cloud: "Дякую за перегляд!"))
        #expect(ParakeetAgreement.isHallucination(local: "а", cloud: "Як справи у вас?"))
        #expect(ParakeetAgreement.isHallucination(local: "Мм.", cloud: "Звук виховування."))
    }

    @Test func agreementOrSingleWordCloudIsKept() {
        // One cloud word is not a phrase: «Почему?» must never be dropped by this rule.
        #expect(!ParakeetAgreement.isHallucination(local: "", cloud: "Почему?"))
        #expect(!ParakeetAgreement.isHallucination(local: "", cloud: "Що?"))
        // A real local word (more than three letters) is hearing something.
        #expect(!ParakeetAgreement.isHallucination(local: "чому", cloud: "А чому?"))
        #expect(!ParakeetAgreement.isHallucination(local: "що далі", cloud: "Що далі?"))
        #expect(!ParakeetAgreement.isHallucination(local: "Расскажите о себе", cloud: "Расскажите о себе."))
        // Punctuation is not a word on either side.
        #expect(!ParakeetAgreement.isHallucination(local: "", cloud: "… ?"))
    }

    @Test func wordsCountLettersOnly() {
        #expect(ParakeetAgreement.words("А чому?  — так.") == ["А", "чому", "так"])
        #expect(ParakeetAgreement.words("...").isEmpty)
    }
}

@Suite struct ParakeetAgreementTranscriberTests {
    /// Final (`reducedContext == false`) answers as the cloud; `reducedContext == true` is the local Parakeet pass.
    final class SplitRecognizer: SpeechRecognizer, @unchecked Sendable {
        private let lock = NSLock()
        var cloudText = "Как вас зовут сегодня."
        var localText = ""
        var cloud = true
        private var local = 0
        var localCalls: Int { lock.withLock { local } }
        func transcribe(_ samples: [Float], language: String?, prompt: String?, reducedContext: Bool) throws -> Transcription {
            if reducedContext { lock.withLock { local += 1 } }
            var t = Transcription(text: reducedContext ? localText : cloudText, language: language ?? "ru", languageProbabilities: [:],
                                  audioSeconds: Double(samples.count) / 16_000, elapsedMs: 1, noSpeechProbability: 0,
                                  averageTokenProbability: 0.9)
            t.isCloud = cloud && !reducedContext
            return t
        }
        func detectLanguage(_ samples: [Float]) throws -> (String, [String: Float]) { ("ru", ["ru": 0.99]) }
        func cancel() {}
    }

    final class Discards: @unchecked Sendable {
        let lock = NSLock()
        var items: [DiscardedAudio] = []
        func add(_ d: DiscardedAudio) { lock.withLock { items.append(d) } }
        var reasons: [String] { lock.withLock { items.map(\.reason) } }
    }

    func run(agreement: Bool, recognizer: SplitRecognizer) async -> (EventSink, Discards) {
        let buffer = AudioRingBuffer(seconds: 30)
        let sink = EventSink()
        let discards = Discards()
        var config = StreamingTranscriber.Config()
        config.partialInterval = 60          // no partials: only the final and the agreement pass call the engine
        config.parakeetAgreement = agreement
        let t = StreamingTranscriber(recognizer: recognizer, buffer: buffer, config: config) { sink.add($0) }
        t.setLanguage("ru")
        t.setDiscardedAudioSink { discards.add($0) }
        for chunk in [EnergyVADTests.noise(ms: 300, amplitude: 0.001), EnergyVADTests.tone(ms: 1_500, amplitude: 0.3),
                      EnergyVADTests.noise(ms: 700, amplitude: 0.001)] {
            var i = 0
            while i < chunk.count {
                let part = Array(chunk[i..<min(i + 320, chunk.count)])
                buffer.append(part)
                t.process(part)
                i += 320
            }
        }
        _ = await sink.waitFor { $0.contains { switch $0 { case .final, .discarded: true; default: false } } }
        return (sink, discards)
    }

    static func hasFinal(_ e: [TranscriptEvent]) -> Bool { e.contains { if case .final = $0 { true } else { false } } }

    @Test func cloudPhraseWithSilentParakeetIsDropped() async {
        let r = SplitRecognizer()
        let (sink, discards) = await run(agreement: true, recognizer: r)
        #expect(!Self.hasFinal(sink.events))
        #expect(discards.reasons == ["disagree"])
        #expect(r.localCalls == 1)
    }

    @Test func parakeetHearingTheWordsKeepsTheFinal() async {
        let r = SplitRecognizer()
        r.localText = "как вас зовут сегодня"
        let (sink, discards) = await run(agreement: true, recognizer: r)
        #expect(Self.hasFinal(sink.events))
        #expect(discards.reasons.isEmpty)
    }

    @Test func offMeansNoLocalPass() async {
        let r = SplitRecognizer()
        let (sink, _) = await run(agreement: false, recognizer: r)
        #expect(Self.hasFinal(sink.events))
        #expect(r.localCalls == 0)
    }

    @Test func localFinalIsNotCheckedAgainstItself() async {
        let r = SplitRecognizer()
        r.cloud = false
        let (sink, _) = await run(agreement: true, recognizer: r)
        #expect(Self.hasFinal(sink.events))
        #expect(r.localCalls == 0)
    }

    @Test func singleWordCloudFinalSkipsTheLocalPass() async {
        let r = SplitRecognizer()
        r.cloudText = "Почему?"
        let (sink, _) = await run(agreement: true, recognizer: r)
        #expect(Self.hasFinal(sink.events))
        #expect(r.localCalls == 0)
    }
}
