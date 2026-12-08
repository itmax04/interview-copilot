import Foundation
import Testing
@testable import CopilotCore

/// Real-time replay through the question VAD, partial decoder, final gate and Groq request builder.
/// Noise gets ordinary words if it reaches either decoder. For speech, decode the actual
/// submitted WAV with local Whisper so a canned HTTP response cannot mask clipped words.
struct VocalNoiseReplayTests {
    private final class Transport: HTTPTransport, @unchecked Sendable {
        let decoder: WhisperEngine?
        let language: String

        init(decoder: WhisperEngine?, language: String) {
            self.decoder = decoder
            self.language = language
        }

        private let lock = NSLock()
        private var calls = 0
        var count: Int { lock.withLock { calls } }

        func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
            lock.withLock { calls += 1 }
            var text = "ordinary words"
            if let decoder {
                let body = try #require(request.httpBody)
                let riff = try #require(body.range(of: Data("RIFF".utf8)))
                let length = body[riff.upperBound...].withUnsafeBytes {
                    Int(UInt32(littleEndian: $0.loadUnaligned(as: UInt32.self))) + 8
                }
                let wav = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
                defer { try? FileManager.default.removeItem(at: wav) }
                try body[riff.lowerBound..<(riff.lowerBound + length)].write(to: wav)
                let samples = try AudioFileReader.read16kMono(wav)
                text = try decoder.transcribeFinal(samples, language: language, prompt: nil, reducedContext: false).text
            }
            return (try JSONSerialization.data(withJSONObject: ["text": text]),
                    HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["VOCAL_NOISE_FIXTURES"] != nil))
    func replay() async throws {
        let path = try #require(ProcessInfo.processInfo.environment["VOCAL_NOISE_FIXTURES"])
        let dir = URL(fileURLWithPath: path)
        let silero = try SileroSpeechGate.load(from: AppPaths.models)
        let decoder = try WhisperEngine(modelPath: AppPaths.model("ggml-large-v3-q5_0.bin").path)
        for file in ["1-19111-A-24", "1-19118-A-24", "1-1791-A-26", "1-30039-A-26",
                     "1-18631-A-23", "1-30709-A-23", "question", "followup"] {
            let isQuestion = file == "question" || file == "followup"
            let samples = try AudioFileReader.read16kMono(dir.appendingPathComponent(file + ".wav"))
            let local = FakeRecognizer()
            local.text = "ordinary words"
            let language = file == "question" ? "ru" : "uk"
            let transport = Transport(decoder: isQuestion ? decoder : nil, language: language)
            let recognizer = GroqWhisperRecognizer(fallback: local, secrets: InMemorySecretStore([.groq: "test"]),
                                                    transport: transport, health: CloudSTTHealth(), timeoutSeconds: 30)
            let buffer = AudioRingBuffer(seconds: 30)
            let sink = EventSink()
            var config = StreamingTranscriber.Config()
            config.filterVocalNoise = true
            config.preRoll = 0.45
            config.vad.hangoverMs = 460
            let t = StreamingTranscriber(recognizer: recognizer, buffer: buffer, config: config) { sink.add($0) }
            t.setLanguage(language)
            t.speechLevel.record(dBFS: -27, durationMs: 2000)
            t.setPartialSpeechCheck { silero.isSpeech($0) }
            t.setSpeechGate(withLevel: { silero.accepts($0, cloudSTT: true, sessionSpeechDB: $1) })
            let audio = Array(repeating: Float.zero, count: 8000) + samples + Array(repeating: 0, count: 16000)
            for start in stride(from: 0, to: audio.count, by: 320) {
                let frame = Array(audio[start..<min(start + 320, audio.count)])
                buffer.append(frame)
                t.process(frame)
                try await Task.sleep(for: .milliseconds(20))
            }
            let closed = sink.events.filter { if case .speechEnded = $0 { true } else { false } }.count
            let drained = await sink.waitFor({ events in
                events.filter { switch $0 { case .final, .discarded: true; default: false } }.count == closed
            }, timeout: 35)
            #expect(drained)
            let partials = PromptBiasPartialTests.partials(sink.events).count
            let finals = sink.events.filter { if case .final = $0 { true } else { false } }.count
            print("replay \(file) db=\(EnergyVAD.rmsDB(samples[...])) segments=\(closed) partial=\(partials) final=\(finals) groq=\(transport.count)")
            if isQuestion {
                let spoken = sink.events.compactMap { event -> String? in
                    if case .final(_, let text, _, _, _) = event { return text }
                    return nil
                }.joined(separator: " ")
                let expected = file == "question" ? "Как вас зовут?" : "А чому?"
                #expect(WordErrorRate.words(spoken) == WordErrorRate.words(expected), "\(file)")
                #expect(transport.count == 1, "\(file)")
            } else {
                #expect(partials == 0 && finals == 0 && transport.count == 0, "\(file)")
            }
        }
    }
}
