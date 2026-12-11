import CopilotCore
import Foundation

/// `copilot-eval stt-cloud` (COPILOT-44 R-02…R-05): the same synthetic clips through Gemini Transcribe Live 1, Deepgram
/// Nova-3 and Groq Whisper, with and without a session vocabulary. Streaming candidates get 100 ms PCM16 chunks paced at
/// real time plus 300 ms of silence, then end-of-stream; Groq gets the WAV after the end. Latency = end of sent audio →
/// last final text. Keys from the environment only; texts are printed only with --verbose (synthetic clips only).
enum CloudSTTEval {
    struct Config {
        var candidates: [String]
        var sets: [String]
        var vocabModes: [String]
        var limit: Int?
        var speed: Double
        var verbose: Bool
        var report: Bool
        var date: String
        var list = false
    }

    struct Clip: Sendable {
        var set, id, language, condition, reference: String
        var samples: [Float]
        var terms: [String]
        var isNoise: Bool
        /// Session vocabulary for Gemini `customVocabulary` / Deepgram `keyterm`; nil — the set has no session context.
        var vocabulary: [String]?
        /// Session prompt for Groq Whisper (`RecognitionVocabulary.prompt`, as the app builds it).
        var groqPrompt: String?
    }

    struct Outcome: Sendable {
        var text = ""
        var latencyMs: Int?
        var failure: String?
        /// Server close reason (a short API message, never audio or text of the clip), for the first live runs.
        var closeReason: String?
    }

    static let allCandidates = ["gemini-live", "deepgram", "groq"]
    static let allSets = ["audio", "noisy", "nb-speech", "prompt", "noise"]
    static let keyNames = ["gemini-live": "GEMINI_API_KEY", "deepgram": "DEEPGRAM_API_KEY", "groq": "GROQ_API_KEY"]

    // MARK: - Run

    static func run(_ config: Config) async -> Int32 {
        if config.list {
            let clips = loadClips(config)
            var counts: [String: Int] = [:]
            for clip in clips { counts["\(clip.set) \(clip.language) \(clip.condition)", default: 0] += 1 }
            for (k, v) in counts.sorted(by: { $0.key < $1.key }) { print("stt-cloud: \(k) clips=\(v)") }
            print("stt-cloud: total clips=\(clips.count) audio_seconds=\(clips.reduce(0) { $0 + $1.samples.count } / 16_000)")
            return clips.isEmpty ? 2 : 0
        }
        let env = ProcessInfo.processInfo.environment
        var keys: [String: String] = [:]
        for name in config.candidates {
            guard let envName = keyNames[name] else { print("stt-cloud: unknown candidate \(name)"); return 64 }
            if let key = env[envName], !key.isEmpty { keys[name] = key } else { print("stt-cloud: \(name) NOT RUN — set \(envName)") }
        }
        guard !keys.isEmpty else { print("stt-cloud: NOT RUN — no key in the environment"); return 2 }
        let clips = loadClips(config)
        guard !clips.isEmpty else { print("stt-cloud: NOT RUN — no audio fixtures"); return 2 }
        let running = config.candidates.filter { keys[$0] != nil }
        print("stt-cloud: candidates=\(running.joined(separator: ",")) clips=\(clips.count) vocab=\(config.vocabModes.joined(separator: ",")) speed=\(config.speed)")

        var rows: [CloudSTTBench.Row] = []
        var reasons: [String: Int] = [:]
        let frames = FrameStats()
        let groqGate = Throttle(minInterval: 3.2)   // Groq free tier: 20 requests per minute
        let geminiKey = keys["gemini-live"], deepgramKey = keys["deepgram"], groqKey = keys["groq"]
        for (index, clip) in clips.enumerated() {
            for vocab in config.vocabModes {
                if vocab == "session" && clip.vocabulary == nil { continue }
                let terms = vocab == "session" ? (clip.vocabulary ?? []) : []
                let prompt = vocab == "session" ? clip.groqPrompt : nil
                let speed = config.speed
                async let g = maybe(geminiKey) { await gemini(clip, key: $0, vocabulary: terms, speed: speed, frames: frames) }
                async let d = maybe(deepgramKey) { await deepgram(clip, key: $0, vocabulary: terms, speed: speed) }
                async let q = maybe(groqKey) { await groq(clip, key: $0, prompt: prompt, gate: groqGate) }
                let results: [(String, Outcome?)] = [("gemini-live", await g), ("deepgram", await d), ("groq", await q)]
                for case let (name, outcome?) in results {
                    let row = makeRow(clip, candidate: name, vocab: vocab, outcome: outcome)
                    rows.append(row)
                    if let reason = outcome.closeReason { reasons["\(name) \(reason)", default: 0] += 1 }
                    if config.verbose {
                        let status = outcome.failure.map { "FAIL \($0)" } ?? "errors=\(row.errors)/\(row.referenceWords) terms=\(row.termHits)/\(row.terms) ms=\(row.latencyMs.map(String.init) ?? "-")"
                        print("\(clip.set)/\(clip.id) \(clip.condition) \(name) \(vocab) \(status) text=\(outcome.text)")
                    }
                }
            }
            if !config.verbose && (index + 1) % 10 == 0 { print("stt-cloud: \(index + 1)/\(clips.count) clips") }
        }
        let report = makeReport(rows, config: config, running: running, frames: frames.snapshot(), reasons: reasons)
        print(report)
        if config.report {
            let url = URL(fileURLWithPath: "evals/results/stt-cloud-\(config.date).md")
            do { try report.write(to: url, atomically: true, encoding: .utf8); print("stt-cloud: report → \(url.path)") }
            catch { print("stt-cloud: cannot write report: \(error)"); return 1 }
        }
        return 0
    }

    static func maybe(_ key: String?, _ body: @Sendable (String) async -> Outcome) async -> Outcome? {
        guard let key else { return nil }
        return await body(key)
    }

    static func makeRow(_ clip: Clip, candidate: String, vocab: String, outcome: Outcome) -> CloudSTTBench.Row {
        let tokens = WordErrorRate.words(outcome.text)
        return CloudSTTBench.Row(
            candidate: candidate, vocab: vocab, set: clip.set, clip: clip.id, language: clip.language, condition: clip.condition,
            referenceWords: clip.isNoise ? 0 : WordErrorRate.referenceWords(clip.reference),
            errors: clip.isNoise ? 0 : WordErrorRate.errors(reference: clip.reference, hypothesis: outcome.text),
            terms: clip.terms.count, termHits: clip.terms.filter { PromptBiasGuard.containsTerm($0, in: tokens) }.count,
            isNoise: clip.isNoise, noiseText: clip.isNoise && !tokens.isEmpty,
            latencyMs: outcome.failure == nil && !tokens.isEmpty ? outcome.latencyMs : nil, failure: outcome.failure)
    }

    // MARK: - Clips

    static func loadClips(_ config: Config) -> [Clip] {
        var clips: [Clip] = []
        func read(_ path: String) -> [Float]? {
            guard FileManager.default.fileExists(atPath: path) else { return nil }
            return try? AudioFileReader.read16kMono(URL(fileURLWithPath: path))
        }
        func take<T>(_ items: [T]) -> ArraySlice<T> { config.limit.map { items.prefix($0) } ?? items[...] }

        if config.sets.contains("audio") {
            let script = (try? String(contentsOfFile: "scripts/make-audio-fixtures.sh", encoding: .utf8)) ?? ""
            let regex = try! NSRegularExpression(pattern: #"^make\s+(\S+)\s+\S+\s+"(.*)"\s*$"#, options: .anchorsMatchLines)
            let ns = script as NSString
            let found = regex.matches(in: script, range: NSRange(location: 0, length: ns.length)).map {
                (ns.substring(with: $0.range(at: 1)), ns.substring(with: $0.range(at: 2)))
            }
            var n = 0
            for (name, text) in take(found) {
                guard let samples = read("evals/audio/\(name).wav") else { continue }
                clips.append(Clip(set: "audio", id: name, language: String(name.prefix(2)), condition: "clean", reference: text,
                                  samples: samples, terms: [], isNoise: false, vocabulary: nil, groqPrompt: nil))
                n += 1
            }
            if n == 0 { print("stt-cloud: set audio NOT RUN — run scripts/make-audio-fixtures.sh") }
        }

        if config.sets.contains("noisy") {
            // COPILOT-05 set: questions clean and over street noise, music, keyboard and German «TV» speech (10 dB).
            struct NoisyCase: Decodable { var file, lang, noise, text: String }
            let cases = (try? Data(contentsOf: URL(fileURLWithPath: "evals/filter/noisy-cases.json")))
                .flatMap { try? JSONDecoder().decode([NoisyCase].self, from: $0) } ?? []
            var n = 0
            for item in take(cases) {
                guard let samples = read("evals/audio/noisy/\(item.file)") else { continue }
                clips.append(Clip(set: "noisy", id: String(item.file.dropLast(4)), language: item.lang, condition: item.noise,
                                  reference: item.text, samples: samples, terms: [], isNoise: false, vocabulary: nil, groqPrompt: nil))
                n += 1
            }
            if n == 0 { print("stt-cloud: set noisy NOT RUN — run python3 -I scripts/make-noisy-fixtures.py") }
        }

        struct NBEntry: Decodable { var id: String; var language: String?; var text: String? }
        struct NBBank: Decodable { var subject: String; var questions: [String]; var ownerTerms: [String] }
        struct NBSet: Decodable { var noise: [NBEntry]; var speech: [NBEntry]; var bank: [String: NBBank] }
        let nb = (try? Data(contentsOf: URL(fileURLWithPath: "evals/noise-bench/cases.json"))).flatMap { try? JSONDecoder().decode(NBSet.self, from: $0) }
        func nbSession(_ language: String) -> ([String], String) {
            guard let bank = nb?.bank[language] else { return ([], "") }
            let cards = bank.questions.enumerated().map { BankCard(id: "c\($0.offset)", questions: [$0.element], answer: "") }
            let prompt = GroqWhisperRecognizer.clipPromptToWhisperBudget(RecognitionVocabulary.prompt(
                cards: cards, sessionSubject: bank.subject, ownerTerms: bank.ownerTerms, language: language))
            return (bank.ownerTerms + [bank.subject], prompt)
        }
        if config.sets.contains("nb-speech"), let nb {
            var n = 0
            for entry in take(nb.speech) {
                guard let language = entry.language, let text = entry.text,
                      let samples = read("evals/audio/noise-bench/\(entry.id).wav") else { continue }
                let (vocab, prompt) = nbSession(language)
                clips.append(Clip(set: "nb-speech", id: entry.id, language: language, condition: "clean", reference: text,
                                  samples: samples, terms: [], isNoise: false, vocabulary: vocab, groqPrompt: prompt))
                n += 1
            }
            if n == 0 { print("stt-cloud: set nb-speech NOT RUN — run scripts/replay-vocal-noise.sh") }
        }
        if config.sets.contains("noise"), let nb {
            var n = 0
            for entry in take(nb.noise) {
                guard let samples = read("evals/audio/noise-bench/\(entry.id).wav") else { continue }
                let (vocab, prompt) = nbSession("uk")
                clips.append(Clip(set: "noise", id: entry.id, language: "uk", condition: "noise", reference: "",
                                  samples: samples, terms: [], isNoise: true, vocabulary: vocab, groqPrompt: prompt))
                n += 1
            }
            if n == 0 { print("stt-cloud: set noise NOT RUN — run scripts/replay-vocal-noise.sh") }
        }

        if config.sets.contains("prompt") {
            struct PromptCase: Decodable { var id, language, subject, previous, text: String; var terms, bank: [String] }
            struct PromptSet: Decodable { var fillers: [String: [String]]; var ownerTerms: [String: [String]]?; var cases: [PromptCase] }
            var n = 0
            for path in ["evals/stt-prompt/cases.json", "evals/stt-prompt/it-cases.json"] {
                guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
                      let set = try? JSONDecoder().decode(PromptSet.self, from: data) else { continue }
                for item in take(set.cases) {
                    guard let clean = read("evals/audio/stt-prompt/\(item.id).wav") else { continue }
                    let owner = set.ownerTerms?[item.language] ?? []
                    let cards = (item.bank + (set.fillers[item.language] ?? [])).enumerated().map {
                        BankCard(id: "c\($0.offset)", questions: [$0.element], answer: "")
                    }
                    let prompt = GroqWhisperRecognizer.clipPromptToWhisperBudget(RecognitionVocabulary.prompt(
                        cards: cards, sessionSubject: item.subject, recentTopics: [item.previous], ownerTerms: owner,
                        language: item.language))
                    for (condition, samples) in [("clean", clean), ("noisy", noisy(clean))] {
                        clips.append(Clip(set: "prompt", id: item.id, language: item.language, condition: condition,
                                          reference: item.text, samples: samples, terms: item.terms, isNoise: false,
                                          vocabulary: owner + [item.subject], groqPrompt: prompt))
                    }
                    n += 1
                }
            }
            if n == 0 { print("stt-cloud: set prompt NOT RUN — run python3 -I scripts/make-prompt-fixtures.py (and --cases evals/stt-prompt/it-cases.json)") }
        }
        return clips
    }

    /// White noise at SNR 6 dB, the same generator as `copilot-eval stt-prompt`.
    static func noisy(_ samples: [Float]) -> [Float] {
        let rms = sqrt(samples.reduce(0) { $0 + $1 * $1 } / Float(max(1, samples.count)))
        let noiseRMS = rms / powf(10, 6 / 20)
        var state: UInt32 = 12_345
        return samples.map { s in
            state = state &* 1_664_525 &+ 1_013_904_223
            let u = Float(state >> 8) / Float(1 << 24) * 2 - 1
            return s + u * noiseRMS * sqrtf(3)
        }
    }

    // MARK: - Candidates

    static let chunk = 1_600                 // 100 ms at 16 kHz
    static let tailSilence = 4_800           // 300 ms

    static func chunks(_ samples: [Float]) -> [Data] {
        let padded = samples + [Float](repeating: 0, count: tailSilence)
        return stride(from: 0, to: padded.count, by: chunk).map {
            PCM16WAVEncoder.pcm16LE(Array(padded[$0..<min($0 + chunk, padded.count)]), normalize: false)
        }
    }

    static func now() -> UInt64 { DispatchTime.now().uptimeNanoseconds }
    static func ms(_ from: UInt64, _ to: UInt64) -> Int { to > from ? Int((to - from) / 1_000_000) : 0 }

    /// Sends chunks at real time (scaled by `speed`) from `start`.
    static func pace(_ task: URLSessionWebSocketTask, _ data: [Data], speed: Double, encode: (Data) -> URLSessionWebSocketTask.Message) async throws {
        let start = now()
        for (i, bytes) in data.enumerated() {
            let due = start + UInt64(Double(i) * 100_000_000 / speed)
            let current = now()
            if due > current { try await Task.sleep(nanoseconds: due - current) }
            try await task.send(encode(bytes))
        }
    }

    static func closeReason(_ task: URLSessionWebSocketTask) -> String? {
        task.closeReason.map { CloudStreamingSession.closeCategory($0) }
    }

    static func failureCode(_ task: URLSessionWebSocketTask, fallback: String) -> String {
        if let http = task.response as? HTTPURLResponse, http.statusCode != 101 { return "http_\(http.statusCode)" }
        if task.closeCode != .invalid { return "ws_\(task.closeCode.rawValue)" }
        return fallback
    }

    static func gemini(_ clip: Clip, key: String, vocabulary: [String], speed: Double, frames: FrameStats) async -> Outcome {
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let task = session.webSocketTask(with: GeminiLiveProtocol.makeRequest(key: key))
        task.resume()
        let state = StreamState()
        let receiver = Task {
            while !Task.isCancelled {
                guard let message = try? await task.receive() else {
                    state.close(failure: failureCode(task, fallback: "receive_failed"))
                    return
                }
                let data: Data = switch message {
                case .string(let s): Data(s.utf8)
                case .data(let d): d
                @unknown default: Data()
                }
                let parsed = GeminiLiveProtocol.parse(data)
                frames.record(parsed, keys: topLevelKeys(data))
                for frame in parsed {
                    switch frame {
                    case .setupComplete: state.setReady()
                    case .final(let text): state.addFinal(text)
                    case .turnComplete: state.turnComplete()
                    case .error(let code): state.fail("api_" + (Int(code.prefix(while: { $0.isNumber })).map(String.init) ?? "error"))
                    case .interim, .goAway, .other: state.touch()
                    }
                }
            }
        }
        defer { receiver.cancel(); task.cancel(with: .normalClosure, reason: nil) }
        do {
            try await task.send(.string(GeminiLiveProtocol.setupMessage(language: clip.language, vocabulary: vocabulary)))
            guard await state.waitReady(timeout: 10) else {
                return Outcome(failure: state.failure ?? failureCode(task, fallback: "setup_timeout"), closeReason: closeReason(task))
            }
            try await pace(task, chunks(clip.samples), speed: speed) { .string(GeminiLiveProtocol.audioMessage(pcm16: $0)) }
            let end = now()
            state.markEnd(end)
            try await task.send(.string(GeminiLiveProtocol.audioStreamEndMessage()))
            await state.waitDone(idle: 2.5, timeout: 15)
            if let failure = state.failure { return Outcome(failure: failure, closeReason: closeReason(task)) }
            return Outcome(text: state.text, latencyMs: state.lastFinalAt.map { ms(end, $0) })
        } catch {
            return Outcome(failure: state.failure ?? failureCode(task, fallback: "send_failed"), closeReason: closeReason(task))
        }
    }

    static func deepgram(_ clip: Clip, key: String, vocabulary: [String], speed: Double) async -> Outcome {
        guard let url = DeepgramProtocol.makeURL(language: clip.language, keywords: vocabulary) else { return Outcome(failure: "bad_url") }
        var request = URLRequest(url: url)
        request.setValue("Token \(key)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 10
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let task = session.webSocketTask(with: request)
        task.resume()
        let state = StreamState()
        state.setReady()
        let receiver = Task {
            while !Task.isCancelled {
                guard let message = try? await task.receive() else {
                    state.close(failure: failureCode(task, fallback: "receive_failed"),
                                normalAfterEnd: task.closeCode == .normalClosure)
                    return
                }
                let data: Data = switch message {
                case .string(let s): Data(s.utf8)
                case .data(let d): d
                @unknown default: Data()
                }
                switch DeepgramProtocol.parse(data) {
                case .transcript(let text, let isFinal, _, _) where isFinal && !text.isEmpty: state.addFinal(text)
                case .error: state.fail("api_error")
                default: state.touch()
                }
            }
        }
        defer { receiver.cancel(); task.cancel(with: .normalClosure, reason: nil) }
        do {
            try await pace(task, chunks(clip.samples), speed: speed) { .data($0) }
            let end = now()
            state.markEnd(end)
            // CloseStream: Deepgram flushes the last finals, sends metadata and closes the socket.
            try await task.send(.string(#"{"type":"CloseStream"}"#))
            await state.waitDone(idle: 3, timeout: 10)
            if let failure = state.failure { return Outcome(failure: failure, closeReason: closeReason(task)) }
            return Outcome(text: state.text, latencyMs: state.lastFinalAt.map { ms(end, $0) })
        } catch {
            return Outcome(failure: state.failure ?? failureCode(task, fallback: "send_failed"), closeReason: closeReason(task))
        }
    }

    static func groq(_ clip: Clip, key: String, prompt: String?, gate: Throttle) async -> Outcome {
        let wav = PCM16WAVEncoder.wav16kMono(clip.samples, normalize: true)
        for attempt in 0..<2 {
            await gate.wait()
            let request = GroqWhisperRecognizer.makeMultipartRequest(wav: wav, key: key, language: clip.language, prompt: prompt, timeout: 20)
            let start = now()
            do {
                let (data, response) = try await URLSession.shared.data(for: request)
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                if status == 429 && attempt == 0 {
                    let retry = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "retry-after").flatMap(Double.init) ?? 20
                    try? await Task.sleep(nanoseconds: UInt64(min(60, retry) * 1_000_000_000))
                    continue
                }
                guard status == 200, let result = GroqWhisperRecognizer.parseResponse(data) else { return Outcome(failure: "http_\(status)") }
                return Outcome(text: result.text, latencyMs: ms(start, now()))
            } catch {
                return Outcome(failure: (error as? URLError).map { "url_\($0.code.rawValue)" } ?? "network")
            }
        }
        return Outcome(failure: "http_429")
    }

    static func topLevelKeys(_ data: Data) -> [String] {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return ["<non-json>"] }
        var keys: [String] = []
        for (k, v) in json {
            if let inner = v as? [String: Any], !inner.isEmpty { keys += inner.keys.map { "\(k).\($0)" } } else { keys.append(k) }
        }
        return keys
    }

    // MARK: - Report

    static func makeReport(_ rows: [CloudSTTBench.Row], config: Config, running: [String], frames: [String: Int],
                           reasons: [String: Int]) -> String {
        var lines = ["# stt-cloud \(config.date) (COPILOT-44)", "",
                     "Synthetic clips only; numbers and synthetic ids only. Candidates: \(running.joined(separator: ", ")). Sets: \(config.sets.joined(separator: ", ")). Speed \(config.speed)×.", "",
                     "| Candidate | Vocab | Slice | Clips | Fail | WER | Terms | Noise→text | p50 ms | p90 ms |",
                     "|---|---|---|---|---|---|---|---|---|---|"]
        func line(_ name: String, _ vocab: String, _ slice: String, _ s: CloudSTTBench.Summary) -> String {
            "| \(name) | \(vocab) | \(slice) | \(s.clips) | \(s.failures) | " + (s.words > 0 ? String(format: "%.1f%%", s.wer * 100) : "-") +
                " | \(s.termHits)/\(s.terms) | \(s.noiseText)/\(s.noiseClips) | \(s.p50Ms.map(String.init) ?? "-") | \(s.p90Ms.map(String.init) ?? "-") |"
        }
        let slices: [(String, (CloudSTTBench.Row) -> Bool)] = [
            ("uk+ru", { ["uk", "ru"].contains($0.language) }),
            ("uk", { $0.language == "uk" && !$0.isNoise }),
            ("ru", { $0.language == "ru" }),
            ("en", { $0.language == "en" }),
            ("uk+ru clean", { ["uk", "ru"].contains($0.language) && $0.condition == "clean" }),
            ("uk+ru noisy", { ["uk", "ru"].contains($0.language) && $0.condition == "noisy" }),
            ("uk+ru foreign speech", { ["uk", "ru"].contains($0.language) && $0.condition == "tv-10db" }),
            ("noise only", { $0.isNoise }),
        ]
        for name in running {
            for vocab in config.vocabModes {
                let mine = rows.filter { $0.candidate == name && $0.vocab == vocab }
                for (slice, keep) in slices {
                    let part = mine.filter(keep)
                    if !part.isEmpty { lines.append(line(name, vocab, slice, CloudSTTBench.summarize(part))) }
                }
            }
        }
        var failureCounts: [String: Int] = [:]
        for row in rows { if let f = row.failure { failureCounts["\(row.candidate) \(f)", default: 0] += 1 } }
        lines += ["", "## Failures", ""]
        lines += failureCounts.isEmpty ? ["none"] : failureCounts.sorted { $0.key < $1.key }.map { "- \($0.key): \($0.value)" }
        lines += ["", "## Close reasons (diagnostic categories)", ""]
        lines += reasons.isEmpty ? ["none"] : reasons.sorted { $0.key < $1.key }.map { "- \($0.key): \($0.value)" }
        lines += ["", "## Gemini frames seen (field names, counts)", ""]
        lines += frames.isEmpty ? ["none"] : frames.sorted { $0.key < $1.key }.map { "- `\($0.key)`: \($0.value)" }

        // R-05 decision.
        let vocab = config.vocabModes.contains("session") ? "session" : "none"
        func summary(_ name: String, _ v: String, _ keep: (CloudSTTBench.Row) -> Bool) -> CloudSTTBench.Summary? {
            let part = rows.filter { $0.candidate == name && $0.vocab == v && keep($0) }
            return part.isEmpty ? nil : CloudSTTBench.summarize(part)
        }
        let ukru: (CloudSTTBench.Row) -> Bool = { ["uk", "ru"].contains($0.language) }
        let en: (CloudSTTBench.Row) -> Bool = { $0.language == "en" }
        lines += ["", "## R-05 decision (vocab \(vocab))", ""]
        guard let candidate = summary("gemini-live", vocab, ukru) else {
            lines.append("NOT DECIDED — Gemini Live was not run.")
            return lines.joined(separator: "\n")
        }
        guard let baseName = CloudSTTBench.baseline(deepgram: summary("deepgram", vocab, ukru), groq: summary("groq", vocab, ukru)),
              let base = summary(baseName, vocab, ukru) else {
            lines.append("NOT DECIDED — no working baseline (Deepgram and Groq both missing or failing).")
            return lines.joined(separator: "\n")
        }
        let empty = CloudSTTBench.Summary(clips: 0, failures: 0, words: 0, errors: 0, terms: 0, termHits: 0, noiseClips: 0, noiseText: 0, p50Ms: nil, p90Ms: nil)
        let decision = CloudSTTBench.decide(candidate: candidate, baseline: base,
                                            candidateEN: summary("gemini-live", "none", en) ?? empty,
                                            baselineEN: summary(baseName, "none", en) ?? empty)
        lines.append("Baseline: \(baseName). Verdict: **\(decision.adopt ? "ADOPT" : "REJECT")**" +
                     (decision.reasons.isEmpty ? "" : " — failed: \(decision.reasons.joined(separator: ", "))") + ".")
        return lines.joined(separator: "\n")
    }
}

// MARK: - Helpers

/// State of one streaming clip, shared between the sender and the receive loop.
final class StreamState: @unchecked Sendable {
    private let lock = NSLock()
    private var finals: [String] = []
    private var ready = false, closed = false, complete = false
    private var endAt: UInt64?
    private var lastFrameAt = CloudSTTEval.now()
    private var finalAt: UInt64?
    private var errorCode: String?

    var lastFinalAt: UInt64? { lock.withLock { finalAt } }
    var failure: String? { lock.withLock { errorCode } }

    var text: String { lock.withLock { finals.joined(separator: " ") } }

    func setReady() { lock.withLock { ready = true; lastFrameAt = CloudSTTEval.now() } }
    func touch() { lock.withLock { lastFrameAt = CloudSTTEval.now() } }
    func close(failure: String, normalAfterEnd: Bool = false) {
        lock.withLock {
            if !complete && !(normalAfterEnd && endAt != nil) && errorCode == nil { errorCode = failure }
            closed = true
        }
    }
    func markEnd(_ t: UInt64) { lock.withLock { endAt = t; lastFrameAt = t } }
    func fail(_ code: String) { lock.withLock { if errorCode == nil { errorCode = code }; closed = true } }
    func addFinal(_ text: String) {
        lock.withLock {
            finals = CloudSTTBench.mergeFinal(finals, text)
            let t = CloudSTTEval.now()
            finalAt = t; lastFrameAt = t
        }
    }
    /// Only a turn end after the end of the audio finishes the clip: server VAD may close a turn at a pause mid-clip.
    func turnComplete() { lock.withLock { lastFrameAt = CloudSTTEval.now(); if endAt != nil { complete = true } } }

    func waitReady(timeout: Double) async -> Bool {
        let deadline = CloudSTTEval.now() + UInt64(timeout * 1e9)
        while CloudSTTEval.now() < deadline {
            let (r, c) = lock.withLock { (ready, closed) }
            if r { return true }
            if c { return false }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        return false
    }

    func waitDone(idle: Double, timeout: Double) async {
        let deadline = CloudSTTEval.now() + UInt64(timeout * 1e9)
        while CloudSTTEval.now() < deadline {
            let (done, last) = lock.withLock { (complete || closed, lastFrameAt) }
            if done || CloudSTTEval.now() > last + UInt64(idle * 1e9) { return }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        lock.withLock { if errorCode == nil && finals.isEmpty { errorCode = "timeout" } }
    }
}

final class FrameStats: @unchecked Sendable {
    private let lock = NSLock()
    private var counts: [String: Int] = [:]
    func record(_ frames: [GeminiLiveProtocol.Frame], keys: [String]) {
        lock.withLock {
            for frame in frames {
                let name: String = switch frame {
                case .setupComplete: "setupComplete"
                case .interim: "interim"
                case .final: "final"
                case .turnComplete: "turnComplete"
                case .goAway: "goAway"
                case .error: "error"
                case .other: "other"
                }
                counts["frame " + name, default: 0] += 1
            }
            for key in keys { counts["key " + key, default: 0] += 1 }
        }
    }
    func snapshot() -> [String: Int] { lock.withLock { counts } }
}

actor Throttle {
    private let minInterval: Double
    private var last: UInt64 = 0
    init(minInterval: Double) { self.minInterval = minInterval }
    func wait() async {
        let gap = UInt64(minInterval * 1e9)
        let current = CloudSTTEval.now()
        let due = last == 0 ? current : last + gap
        last = max(current, due)
        if due > current { try? await Task.sleep(nanoseconds: due - current) }
    }
}
