import Foundation
import Testing
@testable import CopilotCore

@Suite("COPILOT-44 R-01 — Gemini Transcribe Live 1 protocol")
struct GeminiLiveProtocolTests {
    private func json(_ text: String) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
    }

    @Test("Endpoint and request: Live API WebSocket, key in a header, never in the URL")
    func request() throws {
        let request = GeminiLiveProtocol.makeRequest(key: "test-key")
        let url = try #require(request.url)
        #expect(url.scheme == "wss")
        #expect(url.host == "generativelanguage.googleapis.com")
        #expect(url.path.hasSuffix("BidiGenerateContent"))
        #expect(url.query == nil)
        #expect(request.value(forHTTPHeaderField: "x-goog-api-key") == "test-key")
        #expect(GeminiLiveProtocol.model == "gemini-transcribe-live-1")
    }

    @Test("Language codes: uk/ru/en → BCP-47, anything else → auto (nil)")
    func languageCodes() {
        #expect(GeminiLiveProtocol.languageCode("uk") == "uk-UA")
        #expect(GeminiLiveProtocol.languageCode("RU") == "ru-RU")
        #expect(GeminiLiveProtocol.languageCode("en") == "en-US")
        #expect(GeminiLiveProtocol.languageCode(nil) == nil)
        #expect(GeminiLiveProtocol.languageCode("auto") == nil)
    }

    @Test("Vocabulary: trimmed, empty dropped, de-duplicated case-insensitively, order kept, capped")
    func vocabulary() {
        let list = GeminiLiveProtocol.vocabulary(["  кешування ", "", "Kafka", "kafka", "кешування", "Docker"])
        #expect(list == ["кешування", "Kafka", "Docker"])
        let many = (0..<1_500).map { "term\($0)" }
        #expect(GeminiLiveProtocol.vocabulary(many).count == GeminiLiveProtocol.maxVocabulary)
        #expect(GeminiLiveProtocol.maxVocabulary == 1_000)
        #expect(GeminiLiveProtocol.vocabulary(many, limit: 100).count == 100)
    }

    @Test("Setup message: model, TEXT modality, input transcription with language and vocabulary")
    func setupMessage() throws {
        let message = try json(GeminiLiveProtocol.setupMessage(language: "uk", vocabulary: ["кешування", "Kafka"]))
        let setup = try #require(message["setup"] as? [String: Any])
        #expect(setup["model"] as? String == "models/gemini-transcribe-live-1")
        let generation = try #require(setup["generationConfig"] as? [String: Any])
        #expect(generation["responseModalities"] as? [String] == ["TEXT"])
        let transcription = try #require(setup["inputAudioTranscription"] as? [String: Any])
        #expect(transcription["languageCodes"] as? [String] == ["uk-UA"])
        #expect(transcription["customVocabulary"] as? [String] == ["кешування", "Kafka"])
    }

    @Test("Setup message: auto language and no vocabulary leave the fields out")
    func setupMessageMinimal() throws {
        let message = try json(GeminiLiveProtocol.setupMessage(language: nil, vocabulary: []))
        let setup = try #require(message["setup"] as? [String: Any])
        let transcription = try #require(setup["inputAudioTranscription"] as? [String: Any])
        #expect(transcription["languageCodes"] == nil)
        #expect(transcription["customVocabulary"] == nil)
    }

    @Test("Audio message: base64 PCM16 at 16 kHz in realtimeInput.audio")
    func audioMessage() throws {
        let pcm = Data([0x01, 0x00, 0xFF, 0x7F])
        let message = try json(GeminiLiveProtocol.audioMessage(pcm16: pcm))
        let input = try #require(message["realtimeInput"] as? [String: Any])
        let audio = try #require(input["audio"] as? [String: Any])
        #expect(audio["mimeType"] as? String == "audio/pcm;rate=16000")
        #expect(audio["data"] as? String == pcm.base64EncodedString())
    }

    @Test("Audio stream end message finalizes the turn")
    func streamEnd() throws {
        let message = try json(GeminiLiveProtocol.audioStreamEndMessage())
        let input = try #require(message["realtimeInput"] as? [String: Any])
        #expect(input["audioStreamEnd"] as? Bool == true)
    }

    @Test("Parse: setupComplete, interim, final, turnComplete, goAway, error, other")
    func parse() {
        func frames(_ s: String) -> [GeminiLiveProtocol.Frame] { GeminiLiveProtocol.parse(Data(s.utf8)) }
        #expect(frames(#"{"setupComplete":{}}"#) == [.setupComplete])
        #expect(frames(#"{"serverContent":{"interimInputTranscription":{"text":"Що таке"}}}"#) == [.interim("Що таке")])
        #expect(frames(#"{"serverContent":{"inputTranscription":{"text":" Що таке кешування? "}}}"#) == [.final("Що таке кешування?")])
        #expect(frames(#"{"serverContent":{"inputTranscription":{"text":"Так."},"turnComplete":true}}"#) == [.final("Так."), .turnComplete])
        #expect(frames(#"{"serverContent":{"turnComplete":true}}"#) == [.turnComplete])
        #expect(frames(#"{"goAway":{"timeLeft":"50s"}}"#) == [.goAway])
        #expect(frames(#"{"error":{"code":429,"message":"quota","status":"RESOURCE_EXHAUSTED"}}"#) == [.error("429 RESOURCE_EXHAUSTED")])
        #expect(frames(#"{"usageMetadata":{}}"#) == [.other])
        #expect(frames("not json") == [.other])
    }

    @Test("Parse: snake_case field names (SDK spelling) are accepted too")
    func parseSnakeCase() {
        let frames = GeminiLiveProtocol.parse(Data(#"{"server_content":{"interim_input_transcription":{"text":"a"},"input_transcription":{"text":"b"},"turn_complete":true}}"#.utf8))
        #expect(frames == [.interim("a"), .final("b"), .turnComplete])
        #expect(GeminiLiveProtocol.parse(Data(#"{"setup_complete":{}}"#.utf8)) == [.setupComplete])
    }

    @Test("Parse: an empty final is not a final")
    func emptyFinal() {
        #expect(GeminiLiveProtocol.parse(Data(#"{"serverContent":{"inputTranscription":{"text":"  "}}}"#.utf8)) == [.other])
    }
}

@Suite("COPILOT-44 R-02/R-05 — Cloud STT bench statistics and decision rule")
struct CloudSTTBenchTests {
    private func row(_ candidate: String, vocab: String = "session", language: String = "uk", words: Int = 10, errors: Int = 1,
                     terms: Int = 1, hits: Int = 1, noise: Bool = false, noiseText: Bool = false, latency: Int? = 400,
                     failure: String? = nil) -> CloudSTTBench.Row {
        CloudSTTBench.Row(candidate: candidate, vocab: vocab, set: "prompt", clip: "c", language: language, condition: "clean",
                          referenceWords: words, errors: errors, terms: terms, termHits: hits, isNoise: noise,
                          noiseText: noiseText, latencyMs: latency, failure: failure)
    }

    @Test("Merge finals: segments are joined, a cumulative final replaces the buffer")
    func mergeFinals() {
        var acc: [String] = []
        acc = CloudSTTBench.mergeFinal(acc, "Що таке")
        acc = CloudSTTBench.mergeFinal(acc, "кешування?")
        #expect(acc.joined(separator: " ") == "Що таке кешування?")
        acc = CloudSTTBench.mergeFinal(acc, "Що таке кешування? І навіщо?")
        #expect(acc.joined(separator: " ") == "Що таке кешування? І навіщо?")
    }

    @Test("Percentile: nearest rank, nil when empty")
    func percentile() {
        #expect(CloudSTTBench.percentile([], 0.9) == nil)
        #expect(CloudSTTBench.percentile([5, 1, 3], 0.5) == 3)
        #expect(CloudSTTBench.percentile(Array(1...10), 0.9) == 9)
    }

    @Test("Summary: failures excluded from WER and latency, counted apart; noise clips feed noise→text only")
    func summary() {
        let s = CloudSTTBench.summarize([
            row("g", errors: 2, latency: 300),
            row("g", errors: 0, latency: 500),
            row("g", errors: 9, latency: nil, failure: "ws_1011"),
            row("g", words: 0, errors: 0, terms: 0, hits: 0, noise: true, noiseText: true, latency: nil),
        ])
        #expect(s.clips == 4)
        #expect(s.failures == 1)
        #expect(s.words == 20)
        #expect(s.errors == 2)
        #expect(abs(s.wer - 0.1) < 1e-9)
        #expect(s.terms == 2 && s.termHits == 2)
        #expect(s.noiseClips == 1 && s.noiseText == 1)
        #expect(s.p90Ms == 500)
    }

    private func summary(wer errors: Int, hits: Int = 10, noise: Int = 0, p90: Int = 500, failures: Int = 0) -> CloudSTTBench.Summary {
        CloudSTTBench.Summary(clips: 20, failures: failures, words: 100, errors: errors, terms: 10, termHits: hits,
                              noiseClips: 6, noiseText: noise, p50Ms: p90, p90Ms: p90)
    }

    @Test("Decision: adopt only when every R-05 condition holds")
    func decideAdopt() {
        let base = summary(wer: 20), en = summary(wer: 10)
        let d = CloudSTTBench.decide(candidate: summary(wer: 16), baseline: base, candidateEN: summary(wer: 11), baselineEN: en)
        #expect(d.adopt)
        #expect(d.reasons.isEmpty)
    }

    @Test("Decision: each failed condition is named")
    func decideReject() {
        let base = summary(wer: 20), en = summary(wer: 10)
        func reasons(_ c: CloudSTTBench.Summary, en cEN: CloudSTTBench.Summary? = nil) -> [String] {
            CloudSTTBench.decide(candidate: c, baseline: base, candidateEN: cEN ?? summary(wer: 10), baselineEN: en).reasons
        }
        #expect(reasons(summary(wer: 18)) == ["wer"])                  // 10 % better, 15 % needed
        #expect(reasons(summary(wer: 16, hits: 9)) == ["terms"])
        #expect(reasons(summary(wer: 16, noise: 1)) == ["noise"])
        #expect(reasons(summary(wer: 16, p90: 801)) == ["latency"])
        #expect(reasons(summary(wer: 16), en: summary(wer: 12)) == ["en"]) // 20 % worse in en
        #expect(reasons(summary(wer: 16, failures: 3)) == ["failures"])     // > 10 % of clips failed
    }

    @Test("Baseline choice: Deepgram when it works, else Groq")
    func baselineChoice() {
        let ok = summary(wer: 20), broken = summary(wer: 20, failures: 20)
        #expect(CloudSTTBench.baseline(deepgram: ok, groq: ok) == "deepgram")
        #expect(CloudSTTBench.baseline(deepgram: broken, groq: ok) == "groq")
        #expect(CloudSTTBench.baseline(deepgram: nil, groq: ok) == "groq")
        #expect(CloudSTTBench.baseline(deepgram: nil, groq: nil) == nil)
    }
}
