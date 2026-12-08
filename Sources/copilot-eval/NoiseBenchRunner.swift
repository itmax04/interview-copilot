import CopilotCore
import Foundation

/// COPILOT-32 R-13: `copilot-eval noise-bench` — размеченный набор через настоящий путь вопросов: `StreamingTranscriber`
/// (VAD и pre-roll как в приложении, Silero в облачном режиме, уровень речи сессии), `GroqWhisperRecognizer` (partial —
/// локально, итог — HTTP-запрос Groq). Groq подменён транспортом, который расшифровывает присланный WAV локальным
/// whisper-large-v3 (семейство модели Groq) с тем же `prompt` и языком и отвечает `verbose_json`: ключ и сеть не нужны,
/// а prompt действительно влияет на итог (R-20). Подача в реальном времени, кусками по 20 мс.
enum NoiseBenchRunner {
    /// Транспорт-«Groq»: считает вызовы и расшифровывает звук запроса локально.
    final class LocalGroq: HTTPTransport, @unchecked Sendable {
        let engine: WhisperEngine
        private let lock = NSLock()
        private var calls = 0
        init(engine: WhisperEngine) { self.engine = engine }
        var count: Int { lock.withLock { calls } }
        func reset() { lock.withLock { calls = 0 } }

        static func field(_ name: String, in body: Data) -> String? {
            let marker = Data("name=\"\(name)\"\r\n\r\n".utf8)
            guard let start = body.range(of: marker)?.upperBound,
                  let end = body.range(of: Data("\r\n--".utf8), in: start..<body.endIndex)?.lowerBound else { return nil }
            return String(decoding: body[start..<end], as: UTF8.self)
        }

        static func samples(in body: Data) -> [Float]? {
            guard let riff = body.range(of: Data("RIFF".utf8)),
                  let data = body.range(of: Data("data".utf8), in: riff.upperBound..<body.endIndex) else { return nil }
            let sizeAt = data.upperBound
            guard body.count >= sizeAt + 4 else { return nil }
            let size = body[sizeAt..<(sizeAt + 4)].withUnsafeBytes { Int(UInt32(littleEndian: $0.loadUnaligned(as: UInt32.self))) }
            let pcm = body[(sizeAt + 4)..<min(sizeAt + 4 + size, body.endIndex)]
            return pcm.withUnsafeBytes { raw in
                stride(from: 0, to: raw.count - 1, by: 2).map {
                    Float(Int16(littleEndian: raw.loadUnaligned(fromByteOffset: $0, as: Int16.self))) / 32768
                }
            }
        }

        func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
            lock.withLock { calls += 1 }
            let body = request.httpBody ?? Data()
            let samples = Self.samples(in: body) ?? []
            let language = Self.field("language", in: body)
            let prompt = Self.field("prompt", in: body)
            let r = try engine.transcribe(samples, language: language, prompt: prompt, reducedContext: false)
            let seconds = Double(samples.count) / 16_000
            let json: [String: Any] = [
                "text": r.text, "language": r.language,
                "segments": [["start": 0, "end": seconds, "avg_logprob": log(Double(max(r.averageTokenProbability, 1e-4))),
                              "no_speech_prob": Double(r.noSpeechProbability)]],
            ]
            return (try JSONSerialization.data(withJSONObject: json),
                    HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
    }

    final class Reasons: @unchecked Sendable {
        private let lock = NSLock()
        private var items: [String] = []
        func add(_ r: String) { lock.withLock { items.append(r) } }
        var all: [String] { lock.withLock { items } }
    }

    /// R-16 cost: one local Parakeet pass over the case audio (what the agreement check adds per cloud final of ≥ 2
    /// words): wall-clock ms and process CPU ms (all threads; the bench is idle otherwise; ANE time is not CPU).
    static func agreementCost(_ audio: [Float], language: String, engine: any SpeechRecognizer) -> (wallMs: Double, cpuMs: Double, localWords: Int)? {
        func cpu() -> Double {
            var u = rusage()
            getrusage(RUSAGE_SELF, &u)
            func ms(_ t: timeval) -> Double { Double(t.tv_sec) * 1000 + Double(t.tv_usec) / 1000 }
            return ms(u.ru_utime) + ms(u.ru_stime)
        }
        let c0 = cpu()
        let w0 = DispatchTime.now().uptimeNanoseconds
        guard let r = try? engine.transcribe(audio, language: language, prompt: nil, reducedContext: true) else { return nil }
        return (Double(DispatchTime.now().uptimeNanoseconds - w0) / 1_000_000, cpu() - c0, ParakeetAgreement.words(r.text).count)
    }

    final class Events: @unchecked Sendable {
        private let lock = NSLock()
        private var items: [TranscriptEvent] = []
        func add(_ e: TranscriptEvent) { lock.withLock { items.append(e) } }
        var all: [TranscriptEvent] { lock.withLock { items } }
    }

    struct Input { var id: String; var kind: NoiseBench.Kind; var language: String; var reference: String?; var audio: [Float] }

    /// Политики prompt: `none` — без prompt, `current` — как в приложении (банк + предмет), `terms` — плюс термины владельца.
    static func prompt(policy: String, bank: NoiseBench.BankSet?, language: String) -> String? {
        guard policy != "none", let bank else { return nil }
        let cards = bank.questions.enumerated().map { BankCard(id: "c\($0.offset)", questions: [$0.element], answer: "") }
        return RecognitionVocabulary.prompt(cards: cards, sessionSubject: bank.subject,
                                            ownerTerms: policy == "terms" ? bank.ownerTerms : [], language: language)
    }

    static func run(_ input: Input, partialEngine: any SpeechRecognizer, groq: LocalGroq, silero: SileroSpeechGate,
                    prompt: String?, classifier: Bool = false, agreement: Bool = false, verbose: Bool) async -> NoiseBench.Outcome {
        groq.reset()
        let recognizer = GroqWhisperRecognizer(fallback: partialEngine, secrets: InMemorySecretStore([.groq: "bench"]),
                                               transport: groq, health: CloudSTTHealth(), timeoutSeconds: 60)
        let buffer = AudioRingBuffer(seconds: 30)
        let events = Events()
        var config = StreamingTranscriber.Config()
        // Baseline: a fresh Config keeps the vocal-noise classifier off; `--classifier on` = the app (R-14).
        config.filterVocalNoise = classifier
        config.parakeetAgreement = agreement   // COPILOT-32 R-16 candidate (`--agreement on`)
        config.finalReducedContext = false     // «Точность распознавания» on (default)
        config.preRoll = 0.45                  // ListeningController.livePreRoll
        config.vad.hangoverMs = 460            // ListeningController.liveHangoverMs (call channel)
        let t = StreamingTranscriber(recognizer: recognizer, buffer: buffer, config: config) { events.add($0) }
        t.setLanguage(input.language)
        t.setPromptProvider { _ in prompt }
        t.speechLevel.record(dBFS: -27, durationMs: 2_000)   // an ongoing call: session speech level known
        t.setPartialSpeechCheck { silero.isSpeech($0) }
        t.setSpeechGate(withLevel: { silero.accepts($0, cloudSTT: true, sessionSpeechDB: $1) })
        let reasons = Reasons()
        t.setDiscardedAudioSink { reasons.add($0.reason) }
        let audio = [Float](repeating: 0, count: 8_000) + input.audio + [Float](repeating: 0, count: 24_000)
        let clock = ContinuousClock()
        let started = clock.now
        for (n, start) in stride(from: 0, to: audio.count, by: 320).enumerated() {
            let frame = Array(audio[start..<min(start + 320, audio.count)])
            buffer.append(frame)
            t.process(frame)
            try? await Task.sleep(until: started + .milliseconds(20 * (n + 1)), clock: clock)
        }
        // Drain: every closed phrase ends with a final, a discard or a foreign voice.
        let deadline = Date().addingTimeInterval(60)
        while Date() < deadline {
            let e = events.all
            let closed = e.filter { if case .speechEnded = $0 { true } else { false } }.count
            let done = e.filter { switch $0 { case .final, .discarded, .foreignVoice: true; default: false } }.count
            if done >= closed { break }
            try? await Task.sleep(for: .milliseconds(50))
        }
        let all = events.all
        let partials = all.filter { if case .partial = $0 { true } else { false } }.count
        let finals = all.compactMap { e -> String? in if case .final(_, let text, _, _, _) = e { return text }; return nil }
        let discarded = all.filter { if case .discarded = $0 { true } else { false } }.count
        var outcome = NoiseBench.Outcome(caseID: input.id, kind: input.kind, reference: input.reference, partials: partials,
                                         finals: finals, cloudCalls: groq.count, discarded: discarded)
        outcome.discardReasons = reasons.all
        if verbose {
            let s = outcome.score.map { String(format: " recall=%.2f extra=%d", $0.recall, $0.extraWords) } ?? ""
            print("case \(input.id) kind=\(input.kind.rawValue) db=\(String(format: "%.1f", EnergyVAD.rmsDB(input.audio[...]))) partials=\(partials) finals=\(finals.count) discarded=\(discarded)[\(reasons.all.joined(separator: ","))] cloud=\(groq.count)\(s) text=\(outcome.joined)")
        }
        return outcome
    }

    static func syntheticInputs(_ m: NoiseBench.Manifest, dir: URL, only: String?) throws -> [Input] {
        func read(_ id: String) throws -> [Float] {
            NoiseBench.activeRegion(try AudioFileReader.read16kMono(dir.appendingPathComponent(id + ".wav")))
        }
        var cache: [String: [Float]] = [:]
        func clip(_ id: String) throws -> [Float] {
            if let c = cache[id] { return c }
            let c = try read(id)
            cache[id] = c
            return c
        }
        return try m.cases.filter { only == nil || $0.id.contains(only!) }.map { c in
            let speech = try c.speech.map { NoiseBench.scaled(try clip($0), toDBFS: c.speechDBFS ?? -26) }
            let noise = try c.noise.map { NoiseBench.gained(try clip($0), dB: c.noiseGainDB ?? 0) }
            return Input(id: c.id, kind: c.kind, language: c.language, reference: m.speechClip(c.speech)?.text,
                         audio: NoiseBench.mix(speech: speech, noise: noise, place: c.place))
        }
    }

    /// Местный набор владельца (вне репозитория): `*-d<n>.wav` — отброшенные сегменты R-12 (шум), остальные WAV — звук
    /// вопросов COPILOT-17 (вопрос без эталона: потерян, если нет ни одного итога).
    static func localInputs(_ dir: URL, language: String) -> [Input] {
        let files = ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "wav" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        return files.compactMap { url in
            guard let audio = try? AudioFileReader.read16kMono(url), audio.count <= 16_000 * 25 else { return nil }
            let name = url.deletingPathExtension().lastPathComponent
            let isNoise = name.range(of: "-d[0-9]+$", options: .regularExpression) != nil
            return Input(id: name, kind: isNoise ? .noise : .question, language: language, reference: isNoise ? nil : "", audio: audio)
        }
    }
}
