import Foundation
import Testing
@testable import CopilotCore

@Suite("COPILOT-27 P-02 — pre-VAD normalization, redecode language & Cyrillic vocabulary")
struct ParakeetParitySTTTests {
    final class RecordingMultilingualRecognizer: SpeechRecognizer, @unchecked Sendable {
        let nativeMultilingual = true
        private let lock = NSLock()
        private(set) var transcribeCalls: [(language: String?, prompt: String?, reduced: Bool)] = []
        private(set) var reviseCalls: [(language: String?, prompt: String?)] = []
        var fastText = "Что такое цивильное право"
        var revisedText = "Що таке цивільне право?"

        func transcribe(_ samples: [Float], language: String?, prompt: String?, reducedContext: Bool) throws -> Transcription {
            lock.withLock { transcribeCalls.append((language, prompt, reducedContext)) }
            return Transcription(text: fastText, language: language ?? "ru", languageProbabilities: [:],
                                 audioSeconds: Double(samples.count) / 16_000, elapsedMs: 10, noSpeechProbability: 0,
                                 averageTokenProbability: 0.9)
        }

        func detectLanguage(_ samples: [Float]) throws -> (String, [String: Float]) { ("uk", ["uk": 1]) }
        func cancel() {}

        func revisionNeeded(_ first: Transcription, language: String?) -> Bool {
            HybridRecognizer.needsUkrainian(language: language, text: first.text)
        }

        func revise(_ samples: [Float], language: String?, prompt: String?) throws -> Transcription? {
            lock.withLock { reviseCalls.append((language, prompt)) }
            return Transcription(text: revisedText, language: language ?? "uk", languageProbabilities: [:],
                                 audioSeconds: Double(samples.count) / 16_000, elapsedMs: 25, noSpeechProbability: 0,
                                 averageTokenProbability: 0.95)
        }
    }

    @Test("R-01: quiet call speech (-52 dBFS) is normalized to 0.5 peak before Silero VAD while sub-silence stays untouched")
    func preVADNormalizationBoostsQuietSpeechOnly() {
        let quietSpeech = EnergyVADTests.tone(ms: 600, amplitude: 0.0025) // ~ -52 dBFS
        let boosted = SileroSpeechGate.normalizedForVAD(quietSpeech)
        let peak = boosted.map { abs($0) }.max() ?? 0
        #expect(peak > 0.09 && peak <= 0.51)

        let deepSilence = [Float](repeating: 0.00005, count: 16_000) // ~ -86 dBFS < WhisperEngine.silenceDB (-68)
        let unboosted = SileroSpeechGate.normalizedForVAD(deepSilence)
        #expect((unboosted.map { abs($0) }.max() ?? 0) < 0.001)
    }

    @Test("R-02: whole-question redecode and Whisper revision preserve explicit 'uk' language and vocabulary prompt even without Ukrainian letters")
    func redecodePreservesExplicitLanguageAndVocabularyPrompt() async {
        let buffer = AudioRingBuffer(seconds: 30)
        let rec = RecordingMultilingualRecognizer()
        let sink = EventSink()
        var cfg = StreamingTranscriber.Config()
        cfg.hintWaitsForWhisper = true
        let t = StreamingTranscriber(recognizer: rec, buffer: buffer, config: cfg) { sink.add($0) }
        t.setLanguage("uk")
        t.setPromptProvider { lang in lang == "uk" ? "цивільне право, договір страхування" : nil }

        func feed(_ samples: [Float]) {
            var i = 0
            while i < samples.count {
                let chunk = Array(samples[i..<min(i + 320, samples.count)])
                buffer.append(chunk)
                t.process(chunk)
                i += 320
            }
        }

        feed(EnergyVADTests.noise(ms: 300, amplitude: 0.0005))
        feed(EnergyVADTests.tone(ms: 1400, amplitude: 0.25))
        feed(EnergyVADTests.noise(ms: 600, amplitude: 0.0005))
        _ = await sink.waitFor { $0.contains { if case .final = $0 { true } else { false } } }

        let redecoded = await t.redecodeQuestion(utterances: [1], turn: 1, provisional: "Что такое цивильное право", release: true)
        #expect(redecoded?.text == "Що таке цивільне право?")
        #expect(rec.transcribeCalls.last?.language == "uk")
        #expect(rec.transcribeCalls.last?.prompt?.contains("цивільне право") == true)
        #expect(rec.reviseCalls.last?.language == "uk")
        #expect(rec.reviseCalls.last?.prompt?.contains("договір страхування") == true)
    }

    @Test("R-02/R-03: RecognitionVocabulary extracts both Ukrainian Cyrillic domain terms and English technical terms")
    func vocabularyIncludesCyrillicAndLatinTerms() {
        let materials = [
            "Договір страхування та страхова виплата у цивільному праві. Договір страхування укладається письмово.",
            "Страхова виплата здійснюється страховиком."
        ]
        let extra = ["Досвід роботи з PostgreSQL, Kubernetes та SwiftUI."]
        let kws = RecognitionVocabulary.keywords(cards: [], materials: materials, extraTexts: extra, language: "uk")
        #expect(kws.contains("PostgreSQL"))
        #expect(kws.contains("Kubernetes"))
        #expect(kws.contains { $0.contains("страхування") })

        let prompt = RecognitionVocabulary.prompt(cards: [], materials: materials, extraTexts: extra, language: "uk")
        #expect(prompt.contains("PostgreSQL"))
        #expect(prompt.contains("страхування"))
    }
}
