import Foundation
import Testing
@testable import CopilotCore

@Suite("COPILOT-27 P-03 — Cloud STT key slots, Deepgram/Speechmatics protocols, and Groq Whisper fallback")
struct CloudSTTTests {
    private struct StubTransport: HTTPTransport {
        let handler: @Sendable (URLRequest) throws -> (Data, HTTPURLResponse)
        func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
            try handler(request)
        }
    }

    @Test("R-04: STTProviderID key slots store, compact, and isolate from LLM ProviderID")
    func sttKeySlotsIsolationAndCompaction() throws {
        let store = InMemorySecretStore([.groq: "gsk_test1"])
        try store.setSTT("dg_key_1", for: .deepgram, slot: 1)
        try store.setSTT("dg_key_2", for: .deepgram, slot: 2)
        try store.setSTT("sm_key_1", for: .speechmatics, slot: 1)

        #expect(store.slots(.groq) == [1])
        #expect(store.sttSlots(.deepgram) == [1, 2])
        #expect(store.sttSlots(.speechmatics) == [1])
        #expect(try store.getSTT(.deepgram, slot: 2) == "dg_key_2")

        try store.deleteSTT(.deepgram, slot: 1)
        try store.compactSTTSlots(.deepgram)
        #expect(store.sttSlots(.deepgram) == [1])
        #expect(try store.getSTT(.deepgram, slot: 1) == "dg_key_2")
    }

    @Test("R-04: STTKeyVerifier validates Deepgram Token and Speechmatics Bearer headers")
    func sttKeyVerifierHeadersAndStatuses() async {
        let transport = StubTransport { req in
            let auth = req.value(forHTTPHeaderField: "Authorization") ?? ""
            let status: Int
            if req.url?.host == "api.deepgram.com" {
                status = auth == "Token valid_dg" ? 200 : 401
            } else {
                status = auth == "Bearer valid_sm" ? 200 : 403
            }
            let resp = HTTPURLResponse(url: req.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
            return (Data("{\"message\":\"bad\"}".utf8), resp)
        }
        let verifier = STTKeyVerifier(transport: transport)
        #expect(await verifier.verify(.deepgram, key: "valid_dg") == .ok(models: ["nova-3"]))
        if case .invalidKey(401, _) = await verifier.verify(.deepgram, key: "bad_dg") {} else {
            Issue.record("Expected 401 invalidKey for Deepgram")
        }
        #expect(await verifier.verify(.speechmatics, key: "valid_sm") == .ok(models: ["enhanced-rt"]))
        if case .invalidKey(403, _) = await verifier.verify(.speechmatics, key: "bad_sm") {} else {
            Issue.record("Expected 403 invalidKey for Speechmatics")
        }
    }

    @Test("R-05: PCM16WAVEncoder writes valid 44-byte RIFF/WAVE 16 kHz mono PCM16 payload")
    func wavEncoderProducesValidRIFFHeader() {
        let samples = [Float](repeating: 0.2, count: 1_600) // 100 ms @ 16 kHz
        let wav = PCM16WAVEncoder.wav16kMono(samples, normalize: false)
        #expect(wav.count == 44 + 3_200)
        #expect(String(data: wav.subdata(in: 0..<4), encoding: .ascii) == "RIFF")
        #expect(String(data: wav.subdata(in: 8..<12), encoding: .ascii) == "WAVE")
        #expect(String(data: wav.subdata(in: 36..<40), encoding: .ascii) == "data")
    }

    @Test("R-05: Deepgram Nova-3 URL includes language=uk and keyterm parameters, and frame parser handles interim & speech_final")
    func deepgramURLAndFrameParsing() {
        let url = DeepgramProtocol.makeURL(language: "uk", keywords: ["цивільне право", "Kubernetes"])
        let str = url?.absoluteString ?? ""
        #expect(str.contains("model=nova-3"))
        #expect(str.contains("language=uk"))
        #expect(str.contains("keyterm=Kubernetes"))

        let interimJSON = Data(#"{"type":"Results","is_final":false,"speech_final":false,"channel":{"alternatives":[{"transcript":"Що таке цивільне"}]}}"#.utf8)
        #expect(DeepgramProtocol.parse(interimJSON) == .transcript(text: "Що таке цивільне", isFinal: false, speechFinal: false, language: nil))

        let finalJSON = Data(#"{"type":"Results","is_final":true,"speech_final":true,"channel":{"alternatives":[{"transcript":"Що таке цивільне право?","languages":["uk"]}]}}"#.utf8)
        #expect(DeepgramProtocol.parse(finalJSON) == .transcript(text: "Що таке цивільне право?", isFinal: true, speechFinal: true, language: "uk"))
    }

    @Test("R-05: Speechmatics handshake embeds Ukrainian language + additional_vocab, and frame parser handles partials & finals")
    func speechmaticsHandshakeAndFrameParsing() {
        let msg = SpeechmaticsProtocol.startRecognitionMessage(language: "uk", keywords: ["договір найму", "лізинг"])
        #expect(msg.contains("\"StartRecognition\""))
        #expect(msg.contains("\"language\":\"uk\""))
        #expect(msg.contains("additional_vocab"))
        #expect(msg.contains("договір найму"))

        let partial = Data(#"{"message":"AddPartialTranscript","metadata":{"transcript":"Окремі види"}}"#.utf8)
        #expect(SpeechmaticsProtocol.parse(partial) == .partial("Окремі види"))

        let finalSeg = Data(#"{"message":"AddTranscript","metadata":{"transcript":"Окремі види договору найму."}}"#.utf8)
        #expect(SpeechmaticsProtocol.parse(finalSeg) == .finalSegment("Окремі види договору найму."))
    }

    @Test("R-05: GroqWhisperRecognizer rotates past 429 key to second Groq key, skips local Whisper revision, and falls back to local on failure")
    func groqWhisperMultiKeyRotationAndLocalFallback() throws {
        let store = InMemorySecretStore()
        try store.set("gsk_rate_limited", for: .groq, slot: 1)
        try store.set("gsk_good", for: .groq, slot: 2)

        let localFallback = FakeRecognizer()
        localFallback.text = "локальный резерв"
        let health = CloudSTTHealth()

        let transport = StubTransport { req in
            let auth = req.value(forHTTPHeaderField: "Authorization") ?? ""
            let bodyStr = String(data: req.httpBody ?? Data(), encoding: .isoLatin1) ?? ""
            #expect(bodyStr.contains("whisper-large-v3-turbo"))
            #expect(bodyStr.contains("name=\"language\"\r\n\r\nuk"))
            if auth == "Bearer gsk_rate_limited" {
                return (Data("{}".utf8), HTTPURLResponse(url: req.url!, statusCode: 429, httpVersion: nil, headerFields: nil)!)
            }
            let okData = Data(#"{"text":"Підстави для відмови у страховій виплаті"}"#.utf8)
            return (okData, HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }

        let groqSTT = GroqWhisperRecognizer(fallback: localFallback, secrets: store, transport: transport, health: health)
        let audio = EnergyVADTests.tone(ms: 800, amplitude: 0.1)

        // 1. Interim partial (reducedContext == true) uses local recognizer directly without spending cloud quota.
        let partial = try groqSTT.transcribe(audio, language: "uk", prompt: "страхування", reducedContext: true)
        #expect(partial.text == "локальный резерв")
        #expect(localFallback.transcribeCalls.count == 1)

        // 2. Final / whole-question (reducedContext == false) rotates from slot 1 (429) -> slot 2 (200 OK).
        let finalRes = try groqSTT.transcribe(audio, language: "uk", prompt: "страхування", reducedContext: false)
        #expect(finalRes.text == "Підстави для відмови у страховій виплаті")
        #expect(!groqSTT.revisionNeeded(finalRes, language: "uk"))
        #expect(localFallback.transcribeCalls.count == 1)

        // 3. When cloud fails completely, falls back cleanly to local recognizer without throwing.
        let failingTransport = StubTransport { req in
            throw URLError(.notConnectedToInternet)
        }
        let offlineSTT = GroqWhisperRecognizer(fallback: localFallback, secrets: store, transport: failingTransport, health: CloudSTTHealth())
        let offlineRes = try offlineSTT.transcribe(audio, language: "uk", prompt: nil, reducedContext: false)
        #expect(offlineRes.text == "локальный резерв")
        #expect(localFallback.transcribeCalls.count == 2)
    }
}
