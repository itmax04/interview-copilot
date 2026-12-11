import CopilotCore
import CopilotEmbeddings
import Foundation

setvbuf(stdout, nil, _IOLBF, 0)

// CLI для evals и замеров (evals/README.md).
//   copilot-eval stt <model.bin> <file.wav>... [--lang uk|ru|en] [--full-context] [--repeat N]
// Наборы `bank` и `turn` подключаются на P-05 и P-06.
var args = Array(CommandLine.arguments.dropFirst())

@MainActor func option(_ name: String) -> String? {
    guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
    let v = args[i + 1]
    args.removeSubrange(i...(i + 1))
    return v
}

@MainActor func flag(_ name: String) -> Bool {
    guard let i = args.firstIndex(of: name) else { return false }
    args.remove(at: i)
    return true
}

func fail(_ message: String, code: Int32 = 64) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    finish(code)
}

/// Выход без статических деструкторов: ggml-metal при выходе через exit() падает на освобождении устройства.
func finish(_ code: Int32) -> Never {
    fflush(stdout)
    _exit(code)
}

switch args.first {
case "stt", "stt-parakeet", "stt-hybrid":
    // stt-hybrid <parakeet-dir> <whisper.bin> <file.wav>… — итог как в приложении: украинский через Whisper uk (R-35).
    let useParakeet = args.first == "stt-parakeet" || args.first == "stt-hybrid"
    let hybridWhisper: String? = args.first == "stt-hybrid" && args.count > 2 ? args[2] : nil
    args.removeFirst()
    if hybridWhisper != nil { args.remove(at: 1) }
    let lang = option("--lang")
    if flag("--no-lang-hint") { ParakeetEngine.useLanguageHint = false }   // COPILOT-17 P-05: сравнение с подсказкой языка и без
    guard let repeats = Int(option("--repeat") ?? "1"), repeats > 0 else { fail("--repeat must be a positive integer") }
    let fullContext = flag("--full-context")
    // COPILOT-19 R-05: подсказка словаря из профиля (термины банка и вакансии) → Whisper initial_prompt. Текст подсказки не печатается.
    let vocabPrompt: String? = option("--vocab-profile").map { VocabularyPrompt.build(directory: URL(fileURLWithPath: $0)) }.flatMap { $0.isEmpty ? nil : $0 }
    guard args.count >= 2 else { fail("usage: copilot-eval stt <model.bin> <file.wav>... [--lang xx] [--full-context] [--repeat N] [--vocab-profile <dir>]") }
    let memBefore = ProcessMemory.footprintMB()
    let loadStart = Date()
    let engine: any SpeechRecognizer
    do {
        if useParakeet {
            let parakeet = try await ParakeetEngine.load(from: URL(fileURLWithPath: args[0]))
            if let hybridWhisper {
                engine = HybridRecognizer(primary: parakeet, loadVerifier: { try WhisperEngine(modelPath: hybridWhisper) })
            } else { engine = parakeet }
        }
        else { engine = try WhisperEngine(modelPath: args[0]) }
    } catch { fail("\(error)", code: 1) }
    print(String(format: "model=%@ load_ms=%.0f mem_after_load_mb=%.0f (before %.0f)",
                 (args[0] as NSString).lastPathComponent, Date().timeIntervalSince(loadStart) * 1000,
                 ProcessMemory.footprintMB(), memBefore))
    var peak = ProcessMemory.footprintMB()
    if let vocabPrompt { print("vocab_prompt_chars=\(vocabPrompt.count)") }
    for path in args.dropFirst() {
        let samples: [Float]
        do { samples = try AudioFileReader.read16kMono(URL(fileURLWithPath: path)) } catch { fail("\(path): \(error)", code: 1) }
        for _ in 0..<repeats {
            do {
                let r = try engine.transcribeFinal(samples, language: lang, prompt: vocabPrompt, reducedContext: !fullContext)
                peak = max(peak, ProcessMemory.footprintMB())
                let probs = r.languageProbabilities.sorted { $0.key < $1.key }
                    .map { String(format: "%@=%.2f", $0.key, $0.value) }.joined(separator: " ")
                print(String(format: "%@ audio_s=%.2f elapsed_ms=%.0f lang=%@ [%@] no_speech=%.2f avg_p=%.3f text=%@",
                             (path as NSString).lastPathComponent, r.audioSeconds, r.elapsedMs, r.language, probs,
                             r.noSpeechProbability, r.averageTokenProbability, r.text))
            } catch { fail("\(path): \(error)", code: 1) }
        }
    }
    print(String(format: "peak_mem_mb=%.0f", peak))
    finish(0)
case "stt-stream":
    // Потоковый прогон в реальном времени: файлы подаются кусками по 20 мс с паузой 1 с между ними,
    // меряется «конец фразы → итоговый текст» (синтетическая оценка AC-01).
    args.removeFirst()
    let lang = option("--lang")
    // --gain 0.033 — имитация тихого собеседника в Meet (−30 дБ).
    let gain = Float(option("--gain") ?? "1") ?? 1
    let usePrompt = flag("--prompt-bank")
    let useParakeet = flag("--parakeet")
    let fast = flag("--fast")
    guard args.count >= 2 else { fail("usage: copilot-eval stt-stream <model.bin> <file.wav>... [--lang xx] [--gain k]") }
    let engine: any SpeechRecognizer
    do {
        if useParakeet {
            let parakeet = try await ParakeetEngine.load(from: URL(fileURLWithPath: args[0]))
            // --hybrid <whisper.bin>: двухэтапный итог как в приложении (R-35, R-37).
            if let whisper = option("--hybrid") {
                engine = HybridRecognizer(primary: parakeet, loadVerifier: { try WhisperEngine(modelPath: whisper) })
            } else { engine = parakeet }
        }
        else { engine = try WhisperEngine(modelPath: args[0]) }
    } catch { fail("\(error)", code: 1) }
    let buffer = AudioRingBuffer(seconds: 30)
    final class Collector: @unchecked Sendable {
        let lock = NSLock()
        var latencies: [Double] = []
        var partials = 0
        var ended = 0
    }
    let collector = Collector()
    var config = StreamingTranscriber.Config()
    config.finalReducedContext = fast
    let transcriber = StreamingTranscriber(recognizer: engine, buffer: buffer, config: config) { event in
        switch event {
        case .speechEnded:
            collector.lock.withLock { collector.ended += 1 }
        case .partial:
            collector.lock.withLock { collector.partials += 1 }
        case .final(let u, let text, let language, let phraseEnd, let emitted):
            let ms = Double(emitted - phraseEnd) / 1e6
            collector.lock.withLock { collector.latencies.append(ms) }
            print(String(format: "final utt=%d lang=%@ phrase_end_to_final_ms=%.0f text=%@", u, language, ms, text))
        default: break
        }
    }
    transcriber.setLanguage(lang)
    if usePrompt, let cards = try? QuestionBankParser.load(URL(fileURLWithPath: "profile.example/questions.yaml")) {
        transcriber.setPromptProvider { language in RecognitionVocabulary.prompt(cards: cards, language: language) }
    }
    let silence = [Float](repeating: 0, count: 16_000)
    func play(_ samples: [Float]) {
        var i = 0
        let start = Date()
        while i < samples.count {
            let chunk = Array(samples[i..<min(i + 320, samples.count)])
            buffer.append(chunk)
            transcriber.process(chunk)
            i += 320
            let due = start.addingTimeInterval(Double(i) / 16_000)
            let wait = due.timeIntervalSinceNow
            if wait > 0 { Thread.sleep(forTimeInterval: wait) }
        }
    }
    play(silence)
    for path in args.dropFirst() {
        do { play(try AudioFileReader.read16kMono(URL(fileURLWithPath: path)).map { $0 * gain }) } catch { fail("\(path): \(error)", code: 1) }
        play(silence)
    }
    let deadline = Date().addingTimeInterval(30)
    while Date() < deadline && collector.lock.withLock({ collector.latencies.count < collector.ended }) {
        try? await Task.sleep(for: .milliseconds(20))
    }
    let pending = collector.lock.withLock { collector.ended - collector.latencies.count }
    let l = collector.lock.withLock { collector.latencies.sorted() }
    let median = l.isEmpty ? 0 : (l.count % 2 == 1 ? l[l.count / 2] : (l[l.count / 2 - 1] + l[l.count / 2]) / 2)
    print(String(format: "finals=%d partials=%d median_ms=%.0f max_ms=%.0f peak_mem_mb=%.0f",
                 l.count, collector.lock.withLock { collector.partials }, median, l.last ?? 0, ProcessMemory.footprintMB()))
    if pending > 0 { fail("stt-stream: \(pending) final result(s) did not arrive", code: 1) }
    finish(0)
case "filter-text":
    // Eval `filter` по тексту (COPILOT-05 R-05): evals/filter/text-cases.jsonl → совпадение с ожиданием, без моделей.
    args.removeFirst()
    let verbose = flag("--verbose")
    let path = args.first ?? "evals/filter/text-cases.jsonl"
    guard let raw = try? String(contentsOfFile: path, encoding: .utf8) else { fail("\(path): нет файла", code: 1) }
    let terms = TermDictionary()
    var total = 0, ok = 0
    var byTag: [String: (ok: Int, total: Int)] = [:]
    for line in raw.split(separator: "\n") where !line.isEmpty {
        guard let c = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: String],
              let text = c["text"], let setting = c["setting"].flatMap(RecognitionLanguage.init(rawValue:)),
              let channel = c["channel"].flatMap(LanguageGate.Channel.init(rawValue:)), let expect = c["expect"] else { fail("Invalid evaluation case or missing fixture", code: 1) }
        let verdict = LanguageGate(setting: setting, terms: terms).check(text, channel: channel)
        let got: String = if case .keep = verdict { "keep" } else { "drop" }
        total += 1
        let tag = c["tag"] ?? "-"
        var t = byTag[tag] ?? (0, 0)
        t.total += 1
        if got == expect { ok += 1; t.ok += 1 } else if verbose { print("FAIL [\(tag)] \(setting.rawValue)/\(channel.rawValue) expect=\(expect) got=\(got): \(text)") }
        byTag[tag] = t
    }
    for (tag, t) in byTag.sorted(by: { $0.key < $1.key }) { print("  \(tag): \(t.ok)/\(t.total)") }
    let passed = total > 0 && ok == total
    print("filter-text: cases=\(total) correct=\(ok) \(passed ? "PASS" : "FAIL")")
    finish(passed ? 0 : 1)
case "exam-followup":
    // Eval правила «Экзамен» (COPILOT-17 R-03/R-04): новая фраза-вопрос открывает новый билет, уточнение остаётся в билете. Без моделей.
    args.removeFirst()
    let verbose = flag("--verbose")
    let path = args.first ?? "evals/exam-followup/cases.jsonl"
    guard let raw = try? String(contentsOfFile: path, encoding: .utf8) else { fail("\(path): нет файла", code: 1) }
    var total = 0, ok = 0
    var byTag: [String: (ok: Int, total: Int)] = [:]
    for line in raw.split(separator: "\n") where !line.isEmpty {
        guard let c = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: String],
              let text = c["text"], let expect = c["expect"] else { fail("Invalid evaluation case or missing fixture", code: 1) }
        let got = FollowUpDetector.isExamFollowUp(text) ? "followup" : "new"
        total += 1
        let tag = c["tag"] ?? "-"
        var t = byTag[tag] ?? (0, 0)
        t.total += 1
        if got == expect { ok += 1; t.ok += 1 } else if verbose { print("FAIL [\(tag)] expect=\(expect) got=\(got): \(text)") }
        byTag[tag] = t
    }
    for (tag, t) in byTag.sorted(by: { $0.key < $1.key }) { print("  \(tag): \(t.ok)/\(t.total)") }
    let passed = total > 0 && ok == total
    print("exam-followup: cases=\(total) correct=\(ok) \(passed ? "PASS" : "FAIL")")
    finish(passed ? 0 : 1)
case "filter":
    // Eval `filter` по звуку (COPILOT-05 AC-01, AC-02, AC-04): Silero → Parakeet → фильтр языка, по одному файлу.
    // Упрощение: файл — одна реплика (сегментация энергетическим детектором здесь не участвует).
    args.removeFirst()
    let dir = URL(fileURLWithPath: option("--dir") ?? "evals/audio/filter")
    let useGate = !flag("--no-vad")
    let useLang = !flag("--no-lang")
    let threshold = Float(option("--vad-threshold") ?? "0.5") ?? 0.5
    let verbose = flag("--verbose")
    let manifest = args.first ?? "evals/filter/audio-cases.json"
    guard let data = FileManager.default.contents(atPath: manifest),
          let cases = (try? JSONSerialization.jsonObject(with: data)) as? [[String: String]], !cases.isEmpty else { fail("\(manifest): empty or invalid filter manifest", code: 1) }
    let engine: ParakeetEngine
    do { engine = try await ParakeetEngine.load(from: AppPaths.parakeetModels) } catch { fail("Parakeet: \(error)", code: 1) }
    let gate: SileroSpeechGate? = useGate ? (try? SileroSpeechGate.load(from: AppPaths.models, threshold: threshold)) : nil
    if useGate && gate == nil { fail("Silero не установлена: scripts/fetch-filter-models.py", code: 1) }
    let terms = TermDictionary()
    var foreign = (filtered: 0, total: 0), wanted = (lost: 0, total: 0), noise = (utterances: 0, total: 0)
    var termsKept = (ok: 0, total: 0), termsLatin = 0
    var vadMs: [Double] = []
    for c in cases {
        guard let file = c["file"], let expect = c["expect"], let setting = c["setting"].flatMap(RecognitionLanguage.init(rawValue:)),
              let channel = c["channel"].flatMap(LanguageGate.Channel.init(rawValue:)) else { fail("Invalid evaluation case or missing fixture", code: 1) }
        let samples: [Float]
        do { samples = try AudioFileReader.read16kMono(dir.appendingPathComponent(file)) } catch { fail("\(file): \(error)", code: 1) }
        var outcome = "keep"
        var prob: Float = 1
        var text = ""
        if let gate {
            let started = Date()
            let stats = gate.speechStats(samples)
            prob = stats.max
            vadMs.append(Date().timeIntervalSince(started) * 1000)
            if !SileroSpeechGate.isSpeech(stats) { outcome = "none" }
        }
        if outcome != "none" {
            text = (try? engine.transcribe(samples, language: setting.whisperCode, prompt: nil, reducedContext: false).text) ?? ""
            if text.trimmingCharacters(in: .whitespaces).isEmpty
                || HallucinationFilter.isLikely(text, audioSeconds: Double(samples.count) / 16_000) { outcome = "none" }
            else if useLang, case .drop = LanguageGate(setting: setting, terms: terms).check(text, channel: channel) { outcome = "drop" }
        }
        switch expect {
        case "drop": foreign.total += 1; if outcome != "keep" { foreign.filtered += 1 }
        case "keep": wanted.total += 1; if outcome != "keep" { wanted.lost += 1 }
        case "none": noise.total += 1; if outcome != "none" { noise.utterances += 1 }
        default: fail("Unknown filter expectation", code: 1)
        }
        if c["tag"] == "terms" {
            // AC-02 — фильтр не отбросил вопрос с терминами. Латиница в тексте — свойство распознавания (справочно).
            termsKept.total += 1
            if outcome == "keep" { termsKept.ok += 1 }
            if text.unicodeScalars.contains(where: { $0.value < 0x80 && CharacterSet.letters.contains($0) }) { termsLatin += 1 }
        }
        let ok = (expect == outcome) || (expect == "drop" && outcome == "none")
        if !ok || verbose {
            print("\(ok ? "ok  " : "FAIL") \(file) expect=\(expect) got=\(outcome) vad=\(String(format: "%.2f", prob)) text=\(text.prefix(70))")
        }
    }
    let foreignRate = foreign.total == 0 ? 1 : Double(foreign.filtered) / Double(foreign.total)
    let lostRate = wanted.total == 0 ? 0 : Double(wanted.lost) / Double(wanted.total)
    let pass = foreignRate >= 0.9 && lostRate <= 0.05 && noise.utterances <= 1 && termsKept.ok == termsKept.total
    print(String(format: "filter: vad=%@ lang=%@ AC-01 foreign_filtered=%d/%d (%.0f%%, ≥90%%) wanted_lost=%d/%d (%.0f%%, ≤5%%) · AC-02 terms_kept=%d/%d (latin_in_text=%d) · AC-04 noise_utterances=%d/%d (≤1) · vad_ms_median=%.0f %@",
                 useGate ? "on" : "off", useLang ? "on" : "off", foreign.filtered, foreign.total, foreignRate * 100,
                 wanted.lost, wanted.total, lostRate * 100, termsKept.ok, termsKept.total, termsLatin, noise.utterances, noise.total,
                 vadMs.sorted().dropFirst(vadMs.count / 2).first ?? 0, pass ? "PASS" : "FAIL"))
    finish(pass ? 0 : 1)
case "enhance":
    // Eval `enhance` (COPILOT-05 R-04): ошибки Parakeet по словам на шумных фразах с LocalVQE и без.
    args.removeFirst()
    let dir = URL(fileURLWithPath: option("--dir") ?? "evals/audio/noisy")
    let verbose = flag("--verbose")
    let manifest = args.first ?? "evals/filter/noisy-cases.json"
    guard let data = FileManager.default.contents(atPath: manifest),
          let cases = (try? JSONSerialization.jsonObject(with: data)) as? [[String: String]] else { fail("\(manifest): нет манифеста (scripts/make-noisy-fixtures.py)", code: 1) }
    let engine: ParakeetEngine
    do { engine = try await ParakeetEngine.load(from: AppPaths.parakeetModels) } catch { fail("Parakeet: \(error)", code: 1) }
    let enhancer: SpeechEnhancer
    do { enhancer = try SpeechEnhancer.load(from: AppPaths.models) } catch { fail("LocalVQE: \(error) (scripts/fetch-filter-models.py)", code: 1) }
    var raw: [String: (errors: Int, words: Int)] = [:], clean: [String: (errors: Int, words: Int)] = [:]
    var msPerSecond: [Double] = []
    for c in cases {
        guard let file = c["file"], let text = c["text"], let noise = c["noise"], let lang = c["lang"],
              let samples = try? AudioFileReader.read16kMono(dir.appendingPathComponent(file)) else { fail("Invalid evaluation case or missing fixture", code: 1) }
        let started = Date()
        guard let enhanced = enhancer.enhance(samples) else { fail("\(file): LocalVQE не обработал", code: 1) }
        msPerSecond.append(Date().timeIntervalSince(started) * 1000 / (Double(samples.count) / 16_000))
        let a = (try? engine.transcribe(samples, language: lang, prompt: nil, reducedContext: false).text) ?? ""
        let b = (try? engine.transcribe(enhanced, language: lang, prompt: nil, reducedContext: false).text) ?? ""
        let ca = TranscriptComparison(reference: text, recognized: a), cb = TranscriptComparison(reference: text, recognized: b)
        raw[noise, default: (0, 0)].errors += ca.errors; raw[noise, default: (0, 0)].words += ca.referenceWords
        clean[noise, default: (0, 0)].errors += cb.errors; clean[noise, default: (0, 0)].words += cb.referenceWords
        if verbose { print("\(file): raw=\(ca.errors) vqe=\(cb.errors) · \(a.prefix(50)) | \(b.prefix(50))") }
    }
    var totalRaw = (0, 0), totalClean = (0, 0)
    for noise in raw.keys.sorted() {
        let r = raw[noise]!, e = clean[noise]!
        totalRaw = (totalRaw.0 + r.errors, totalRaw.1 + r.words); totalClean = (totalClean.0 + e.errors, totalClean.1 + e.words)
        print(String(format: "  %-13@ без LocalVQE %5.1f%% (%d/%d) · с LocalVQE %5.1f%% (%d/%d)", noise as NSString,
                     Double(r.errors) * 100 / Double(max(r.words, 1)), r.errors, r.words, Double(e.errors) * 100 / Double(max(e.words, 1)), e.errors, e.words))
    }
    guard !msPerSecond.isEmpty else { fail("Empty evaluation set", code: 1) }
    let better = totalClean.0 < totalRaw.0
    print(String(format: "enhance: WER без %.1f%% · с LocalVQE %.1f%% · %.0f мс на 1 с звука · %@",
                 Double(totalRaw.0) * 100 / Double(max(totalRaw.1, 1)), Double(totalClean.0) * 100 / Double(max(totalClean.1, 1)),
                 msPerSecond.sorted()[msPerSecond.count / 2], better ? "ЛУЧШЕ" : "НЕ ЛУЧШЕ"))
    finish(0)
case "memory":
    // Eval `memory` (COPILOT-06): находит ли поиск по истории нужный старый обмен (bge-m3), и не тянет ли лишнее.
    args.removeFirst()
    let verbose = flag("--verbose")
    let path = args.first ?? "evals/memory/session.json"
    guard let data = FileManager.default.contents(atPath: path),
          let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
          let exchanges = root["exchanges"] as? [[String: String]], let queries = root["queries"] as? [[String: Any]]
    else { fail("\(path): нет набора", code: 1) }
    let spec = EmbeddingModels.spec(for: AppSettings.defaultEmbeddingModel)
    let embedder: LlamaEmbedder
    do { embedder = try LlamaEmbedder(modelPath: AppPaths.model(spec.file).path, prefix: spec.prefix) } catch { fail("\(error)", code: 1) }
    let embed: @Sendable (String) -> [Float]? = { text in (try? embedder.embed([text]))?.first }
    var hits = 0, refs = 0, falseOld = 0, unrelated = 0
    for q in queries {
        guard let text = q["q"] as? String else { fail("Invalid evaluation case or missing fixture", code: 1) }
        // История к моменту вопроса: все 14 обменов; последние 4 идут в короткую память, остальное — поиск.
        let memory = InterviewMemory()
        let start = Date().addingTimeInterval(-40 * 60)
        for (i, e) in exchanges.enumerated() {
            memory.addQuestion(e["q"] ?? "", at: start.addingTimeInterval(Double(i) * 150))
            memory.addAnswer(e["a"] ?? "")
        }
        let context = memory.context(for: text, embed: embed)
        let found = context.earlier.map(\.question) + context.recent.map(\.question)
        if let expect = q["expect"] as? Int {
            refs += 1
            guard expect > 0, expect <= exchanges.count else { fail("Invalid exchange reference", code: 1) }
            let target = exchanges[expect - 1]["q"] ?? ""
            if found.contains(target) { hits += 1 }
            if verbose || !found.contains(target) { print("\(found.contains(target) ? "ok  " : "MISS") [\(context.backReference ? "отсылка" : "без отсылки")] \(text.prefix(60)) → \(context.earlier.map { $0.question.prefix(30) })") }
        } else {
            unrelated += 1
            if !context.earlier.isEmpty { falseOld += 1 }
            if verbose || !context.earlier.isEmpty { print("\(context.earlier.isEmpty ? "ok  " : "EXTRA") (новая тема) \(text.prefix(60)) → \(context.earlier.map { $0.question.prefix(30) })") }
        }
    }
    let pass = !queries.isEmpty && hits == refs && falseOld <= 1
    print("memory: возвраты к теме найдены \(hits)/\(refs) · новые темы с лишним старым \(falseOld)/\(unrelated) \(pass ? "PASS" : "FAIL")")
    finish(pass ? 0 : 1)
case "voice-enroll":
    // Образец голоса из файла (COPILOT-05 R-03): copilot-eval voice-enroll <файл 16 кГц моно> [--dry-run].
    // Сохраняет отпечаток туда же, куда и запись в Settings → Audio; звук не копируется.
    args.removeFirst()
    let dryRun = flag("--dry-run")
    guard let path = args.first else { fail("usage: copilot-eval voice-enroll <file.wav> [--dry-run]") }
    let samples: [Float]
    do { samples = try AudioFileReader.read16kMono(URL(fileURLWithPath: path)) } catch { fail("\(path): \(error)", code: 1) }
    let embedder: VoiceEmbedder
    do { embedder = try VoiceEmbedder.load(from: AppPaths.models) } catch { fail("CAM++: \(error) (scripts/fetch-filter-models.py)", code: 1) }
    guard let voicePrint = embedder.makePrint(from: samples) else { fail("мало речи в образце (нужно ≥ 5 с громче −45 dBFS)", code: 1) }
    print(String(format: "образец: %.1f с звука, %.1f с речи · разброс кусков %.2f · автопорог %.2f",
                 Double(samples.count) / 16_000, voicePrint.speechSeconds, voicePrint.selfSimilarityMin, voicePrint.recommendedThreshold))
    if dryRun { finish(0) }
    do { try voicePrint.save() } catch { fail("сохранение: \(error)", code: 1) }
    print("сохранено: \(VoicePrint.fileURL.path)")
    finish(0)
case "voice":
    // Eval `voice` (COPILOT-05 R-03, AC-03): отпечаток по образцу «владельца», сходство своих и чужих фраз.
    args.removeFirst()
    let dir = URL(fileURLWithPath: option("--dir") ?? "evals/audio/voice")
    let fixedThreshold = option("--threshold").flatMap(Float.init)  // по умолчанию — персональный порог по образцу
    let verbose = flag("--verbose")
    let manifest = args.first ?? "evals/filter/voice-cases.json"
    guard let data = FileManager.default.contents(atPath: manifest),
          let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
          let owners = root["owners"] as? [String: String], let tests = root["tests"] as? [[String: String]]
    else { fail("\(manifest): нет манифеста (scripts/make-voice-fixtures.py)", code: 1) }
    let embedder: VoiceEmbedder
    do { embedder = try VoiceEmbedder.load(from: AppPaths.models) } catch { fail("CAM++: \(error) (scripts/fetch-filter-models.py)", code: 1) }
    var thresholds: [Float] = []
    var own: [Float] = [], other: [Float] = [], cross: [Float] = []
    var accepted = 0, ownTotal = 0, rejected = 0, otherTotal = 0
    var embedMs: [Double] = []
    for (owner, file) in owners.sorted(by: { $0.key < $1.key }) {
        guard let sample = try? AudioFileReader.read16kMono(dir.appendingPathComponent(file)),
              let print_ = embedder.makePrint(from: sample) else { fail("\(owner): образец не обработан", code: 1) }
        let threshold = fixedThreshold ?? print_.recommendedThreshold
        thresholds.append(threshold)
        var line: [String] = []
        for t in tests {
            guard let f = t["file"], let speaker = t["speaker"], let samples = try? AudioFileReader.read16kMono(dir.appendingPathComponent(f)) else { fail("Invalid evaluation case or missing fixture", code: 1) }
            let started = Date()
            guard let sim = embedder.similarity(of: samples, to: print_) else { fail("Invalid evaluation case or missing fixture", code: 1) }
            embedMs.append(Date().timeIntervalSince(started) * 1000)
            if speaker == owner {
                if f.contains("cross") { cross.append(sim) } else { own.append(sim) }
                ownTotal += 1
                if sim >= threshold { accepted += 1 }
            } else {
                other.append(sim)
                otherTotal += 1
                if sim < threshold { rejected += 1 }
            }
            line.append(String(format: "%@=%.2f", f.replacingOccurrences(of: ".wav", with: ""), sim))
        }
        if verbose { print("owner \(owner) (\(String(format: "%.0f", print_.speechSeconds)) с, порог \(String(format: "%.2f", threshold)), разброс образца \(String(format: "%.2f", print_.selfSimilarityMin))): " + line.joined(separator: " ")) }
    }
    func stats(_ v: [Float]) -> String {
        guard !v.isEmpty else { return "—" }
        return String(format: "min %.2f · median %.2f · max %.2f", v.min()!, v.sorted()[v.count / 2], v.max()!)
    }
    print("  свой голос:              " + stats(own))
    print("  свой голос, другой язык: " + stats(cross))
    print("  чужие голоса:            " + stats(other))
    let acceptRate = ownTotal == 0 ? 0 : Double(accepted) / Double(ownTotal)
    let rejectRate = otherTotal == 0 ? 0 : Double(rejected) / Double(otherTotal)
    let pass = acceptRate >= 0.95 && rejectRate >= 0.9
    print(String(format: "voice: threshold=%@ AC-03 owner_accepted=%d/%d (%.0f%%, ≥95%%) others_rejected=%d/%d (%.0f%%, ≥90%%) embed_ms_median=%.0f %@",
                 thresholds.map { String(format: "%.2f", $0) }.joined(separator: "/"), accepted, ownTotal, acceptRate * 100, rejected, otherTotal, rejectRate * 100,
                 embedMs.sorted().dropFirst(embedMs.count / 2).first ?? 0, pass ? "PASS" : "FAIL"))
    finish(pass ? 0 : 1)
case "stt-dense":
    // Eval `stt-dense` (COPILOT-15 AC-01): dense questions cut like live VAD phrases; Parakeet on the chunks (today),
    // on the whole question (continuous audio) and on the chunks joined with 150 ms gaps (rehearsal routing).
    // Fixtures: scripts/make-dense-fixtures.py → evals/audio/stt-dense/. Usage: copilot-eval stt-dense [parakeet-dir] [fixtures-dir]
    args.removeFirst()
    let verbose = flag("--verbose")
    let modelDir = args.first.map { URL(fileURLWithPath: $0) } ?? AppPaths.models.appendingPathComponent("parakeet-tdt-0.6b-v3")
    let fixtures = URL(fileURLWithPath: args.dropFirst().first ?? "evals/audio/stt-dense")
    struct DenseItem: Decodable { var id: String; var lang: String; var text: String; var full: String; var chunks: [String] }
    guard let manifestData = try? Data(contentsOf: fixtures.appendingPathComponent("manifest.json")),
          let items = try? JSONDecoder().decode([DenseItem].self, from: manifestData)
    else { fail("stt-dense: NOT RUN — no fixtures; run scripts/make-dense-fixtures.py", code: 2) }
    guard FileManager.default.fileExists(atPath: modelDir.path) else { fail("stt-dense: NOT RUN — no Parakeet model at \(modelDir.path)", code: 2) }
    let engine: ParakeetEngine
    do { engine = try await ParakeetEngine.load(from: modelDir) } catch { fail("stt-dense: \(error)", code: 1) }
    func read(_ name: String) -> [Float] {
        do { return try AudioFileReader.read16kMono(fixtures.appendingPathComponent(name)) } catch { fail("\(name): \(error)", code: 1) }
    }
    func decode(_ samples: [Float]) -> (text: String, ms: Double) {
        do {
            let r = try engine.transcribe(samples, language: nil, prompt: nil, reducedContext: false)
            return (r.text, r.elapsedMs)
        } catch { fail("stt-dense: \(error)", code: 1) }
    }
    _ = decode(read(items[0].full))   // warm-up: the first Core ML call is slow
    let modes = ["chunks", "whole", "joined"]
    var errors = [String: [String: Int]](), words = [String: Int](), totalMs = [String: Double]()
    for item in items {
        let n = WordErrorRate.referenceWords(item.text)
        words[item.lang, default: 0] += n; words["all", default: 0] += n
        let gap = [Float](repeating: 0, count: 2400)   // 150 ms
        let pieces = item.chunks.map(read)
        var hyp = [String: (text: String, ms: Double)]()
        let parts = pieces.map(decode)
        hyp["chunks"] = (parts.map(\.text).joined(separator: " "), parts.reduce(0) { $0 + $1.ms })
        hyp["whole"] = decode(read(item.full))
        hyp["joined"] = decode(pieces.enumerated().flatMap { $0.offset == 0 ? $0.element : gap + $0.element })
        for mode in modes {
            let e = WordErrorRate.errors(reference: item.text, hypothesis: hyp[mode]!.text)
            errors[mode, default: [:]][item.lang, default: 0] += e
            errors[mode, default: [:]]["all", default: 0] += e
            totalMs[mode, default: 0] += hyp[mode]!.ms
            if verbose { print("\(item.id) \(mode) errors=\(e) ms=\(Int(hyp[mode]!.ms)) text=\(hyp[mode]!.text)") }
        }
    }
    func wer(_ mode: String, _ lang: String = "all") -> Double {
        Double(errors[mode]?[lang] ?? 0) / Double(max(1, words[lang] ?? 0))
    }
    for mode in modes {
        let perLang = ["uk", "ru", "en"].filter { words[$0] != nil }
            .map { String(format: "%@ %.1f%%", $0, wer(mode, $0) * 100) }.joined(separator: " ")
        print(String(format: "stt-dense: %@ WER %.1f%% (%d/%d words) [%@] decode_ms_per_question=%.0f", mode, wer(mode) * 100,
                     errors[mode]?["all"] ?? 0, words["all"] ?? 0, perLang, (totalMs[mode] ?? 0) / Double(items.count)))
    }
    let pass = wer("whole") <= 0.08 && wer("joined") <= 0.12 && wer("whole") <= wer("chunks") / 2
    print(String(format: "stt-dense: thresholds whole ≤ 8%%, joined ≤ 12%%, whole ≤ chunks/2 → %@", pass ? "PASS" : "FAIL"))
    finish(pass ? 0 : 1)
case "stt-prompt":
    // Eval `stt-prompt` (COPILOT-31 R-02): the same synthetic question decoded by local whisper-large-v3 (the model family
    // of Groq `whisper-large-v3`) with no prompt, the bank prompt of COPILOT-29 and the context-only prompt (previous
    // question + subject), clean and with white noise (SNR 6 dB). Bank intrusions = decoded words found only
    // from the prompt's bank part and is in neither the reference nor the context. «guarded» = the bank decode, replaced
    // by the no-prompt decode when it holds a bank-only word the no-prompt decode does not confirm.
    // Usage: copilot-eval stt-prompt [model.bin] [--verbose] [--cases <json>]. Audio: scripts/make-prompt-fixtures.py [--cases <json>].
    args.removeFirst()
    let verbose = flag("--verbose")
    let casesPath = option("--cases") ?? "evals/stt-prompt/cases.json"
    let modelPath = args.first ?? AppPaths.models.appendingPathComponent("ggml-large-v3-q5_0.bin").path
    let fixtures = URL(fileURLWithPath: "evals/audio/stt-prompt")
    struct PromptCase: Decodable { var id, kind, language, subject, previous, text: String; var terms, bank: [String] }
    struct PromptSet: Decodable { var fillers: [String: [String]]; var ownerTerms: [String: [String]]?; var cases: [PromptCase] }
    guard let setData = try? Data(contentsOf: URL(fileURLWithPath: casesPath)),
          let set = try? JSONDecoder().decode(PromptSet.self, from: setData) else { fail("stt-prompt: cannot read \(casesPath)", code: 1) }
    guard FileManager.default.fileExists(atPath: modelPath) else { fail("stt-prompt: NOT RUN — no model at \(modelPath)", code: 2) }
    guard FileManager.default.fileExists(atPath: fixtures.appendingPathComponent("\(set.cases[0].id).wav").path) else {
        fail("stt-prompt: NOT RUN — no audio; run scripts/make-prompt-fixtures.py", code: 2)
    }
    let engine: WhisperEngine
    do { engine = try WhisperEngine(modelPath: modelPath) } catch { fail("stt-prompt: \(error)", code: 1) }
    func noisy(_ samples: [Float]) -> [Float] {
        let rms = sqrt(samples.reduce(0) { $0 + $1 * $1 } / Float(max(1, samples.count)))
        let noiseRMS = rms / powf(10, 6 / 20)
        var state: UInt32 = 12_345
        return samples.map { s in
            state = state &* 1_664_525 &+ 1_013_904_223
            let u = Float(state >> 8) / Float(1 << 24) * 2 - 1   // uniform −1…1, RMS 1/√3
            return s + u * noiseRMS * sqrtf(3)
        }
    }
    func words(_ text: String) -> Set<String> { Set(WordErrorRate.words(text)) }
    // COPILOT-32 R-20: «terms» — bank prompt plus the synthetic owner term bank (`ownerTerms` in cases.json);
    // owner_intrusions = decoded owner-term words found in neither the reference nor the context, for every policy.
    // COPILOT-42 R-06: «it» — bank prompt plus `RecognitionVocabulary.cyrillicITTerms`; it_intrusions = decoded IT-list
    // words found in neither the reference nor the context (also on the legal set: generic terms must not leak there).
    let policies = ["none", "bank", "context", "guarded", "terms", "terms-guarded", "it"]
    var ownerIntrusions = [String: Int](), itIntrusions = [String: Int]()
    var errors = [String: Int](), intrusions = [String: Int](), termHits = [String: Int](), decoyHits = [String: Int]()
    var totalWords = 0, totalTerms = 0, guardRetries = 0, decodes = 0
    for condition in ["clean", "noisy"] {
        for item in set.cases {
            var samples: [Float]
            do { samples = try AudioFileReader.read16kMono(fixtures.appendingPathComponent("\(item.id).wav")) } catch { fail("\(item.id): \(error)", code: 1) }
            if condition == "noisy" { samples = noisy(samples) }
            let fillers = set.fillers[item.language] ?? []
            let questions = item.bank + fillers
            let cards = questions.enumerated().map { BankCard(id: "c\($0.offset)", questions: [$0.element], answer: "") }
            let prompts: [String: String?] = [
                "none": nil,
                "bank": GroqWhisperRecognizer.clipPromptToWhisperBudget(RecognitionVocabulary.prompt(
                    cards: cards, sessionSubject: item.subject, recentTopics: [item.previous], language: item.language)),
                "context": GroqWhisperRecognizer.clipPromptToWhisperBudget(RecognitionVocabulary.prompt(
                    cards: [], sessionSubject: item.subject, recentTopics: [item.previous], language: item.language)),
                "terms": GroqWhisperRecognizer.clipPromptToWhisperBudget(RecognitionVocabulary.prompt(
                    cards: cards, sessionSubject: item.subject, recentTopics: [item.previous],
                    ownerTerms: set.ownerTerms?[item.language] ?? [], language: item.language)),
                "it": GroqWhisperRecognizer.clipPromptToWhisperBudget(RecognitionVocabulary.prompt(
                    cards: cards, sessionSubject: item.subject, recentTopics: [item.previous],
                    itTerms: RecognitionVocabulary.cyrillicITTerms[item.language] ?? [], language: item.language)),
            ]
            var text = [String: String]()
            for policy in ["none", "bank", "context", "terms", "it"] {
                do {
                    text[policy] = try engine.transcribe(samples, language: item.language, prompt: prompts[policy]!, reducedContext: false).text
                    decodes += 1
                } catch { fail("stt-prompt: \(error)", code: 1) }
            }
            let bankPrompt = prompts["bank"]! ?? ""
            let bankOnly = PromptBiasGuard.bankOnlyWords(prompt: bankPrompt, cardQuestions: questions)
            let suspects = WordErrorRate.words(text["bank"]!).filter(bankOnly.contains)
            if !suspects.isEmpty { guardRetries += 1 }
            text["guarded"] = suspects.isEmpty || PromptBiasGuard.confirmed(suspects, by: text["none"]!) ? text["bank"]! : text["none"]!
            let owner = set.ownerTerms?[item.language] ?? []
            let termsOnly = PromptBiasGuard.bankOnlyWords(prompt: prompts["terms"]! ?? "", cardQuestions: questions + owner)
            let termSuspects = WordErrorRate.words(text["terms"]!).filter(termsOnly.contains)
            text["terms-guarded"] = termSuspects.isEmpty || PromptBiasGuard.confirmed(termSuspects, by: text["none"]!) ? text["terms"]! : text["none"]!
            let ownerWords = Set(owner.flatMap(WordErrorRate.words))
            let itWords = Set((RecognitionVocabulary.cyrillicITTerms[item.language] ?? []).flatMap(WordErrorRate.words))
            let reference = words(item.text), context = words(item.previous + " " + item.subject)
            let decoy = item.kind == "decoy" ? words(item.bank.joined(separator: " ")).subtracting(reference).subtracting(context) : []
            totalWords += WordErrorRate.referenceWords(item.text)
            totalTerms += item.terms.count
            for policy in policies {
                let hyp = text[policy]!
                let tokens = WordErrorRate.words(hyp)
                let hypWords = Set(tokens)
                errors[policy, default: 0] += WordErrorRate.errors(reference: item.text, hypothesis: hyp)
                let intruded = hypWords.subtracting(reference).subtracting(context).intersection(bankOnly)
                intrusions[policy, default: 0] += intruded.count
                ownerIntrusions[policy, default: 0] += hypWords.subtracting(reference).subtracting(context).intersection(ownerWords).count
                itIntrusions[policy, default: 0] += hypWords.subtracting(reference).subtracting(context).intersection(itWords).count
                decoyHits[policy, default: 0] += hypWords.intersection(decoy).count
                termHits[policy, default: 0] += item.terms.filter { PromptBiasGuard.containsTerm($0, in: tokens) }.count
                if verbose { print("\(condition) \(item.id) \(policy) errors=\(WordErrorRate.errors(reference: item.text, hypothesis: hyp)) intrusions=\(intruded.count) text=\(hyp)") }
            }
            if verbose { print("\(condition) \(item.id) prompt \(PromptFingerprint(bankPrompt).logFields) suspects=\(suspects.count)") }
        }
    }
    for policy in policies {
        print(String(format: "stt-prompt: %@ WER %.1f%% (%d/%d words) bank_intrusions=%d owner_intrusions=%d it_intrusions=%d decoy_words=%d term_hits=%d/%d", policy,
                     Double(errors[policy] ?? 0) / Double(max(1, totalWords)) * 100, errors[policy] ?? 0, totalWords,
                     intrusions[policy] ?? 0, ownerIntrusions[policy] ?? 0, itIntrusions[policy] ?? 0, decoyHits[policy] ?? 0, termHits[policy] ?? 0, totalTerms))
    }
    print("stt-prompt: decodes=\(decodes) guard_retries=\(guardRetries) cases=\(set.cases.count)×2")
    finish(0)
case "turn":
    // Eval `turn` (R-05): evals/turn/cases.jsonl → преждевременные/пропущенные ходы, задержка.
    args.removeFirst()
    let threshold = Double(option("--threshold-ms") ?? "1000") ?? 1000
    let verbose = flag("--verbose")
    var config = TurnDetector.Config(thresholdMs: threshold)
    if let q = option("--question-ms").flatMap(Double.init) { config.questionThresholdMs = q }
    config.questionStarters = flag("--question-starters")
    let path = args.first ?? "evals/turn/cases.jsonl"
    let cases: [TurnEval.Case]
    do { cases = try TurnEval.load(URL(fileURLWithPath: path)) } catch { fail("\(path): \(error)", code: 1) }
    let summary = TurnEval.run(cases, config: config)
    if verbose {
        for r in summary.results {
            print("\(r.id): expected=\(r.expected.map { String(Int($0)) } ?? "null") fired=\(r.firedAt.map { String(Int($0)) } ?? "none")\(r.forced ? " forced" : "") draft=\(r.draftAt.map { String(Int($0)) } ?? "none")")
        }
    }
    for r in summary.results where !r.problems.isEmpty {
        print("FAIL \(r.id): " + r.problems.joined(separator: "; "))
    }
    for r in summary.results where (r.premature || r.missed) && r.problems.isEmpty {
        print("FAIL \(r.id): expected=\(r.expected.map { String(Int($0)) } ?? "null") fired=\(r.firedAt.map { String(Int($0)) } ?? "none")\(r.premature ? " premature" : "")\(r.missed ? " missed" : "")")
    }
    print(String(format: "turn: cases=%d T=%.0fms premature=%d (%.1f%%, порог ≤10%%) missed=%d/%d (%.1f%%, порог ≤5%%) mean_latency_ms=%.0f %@",
                 summary.cases, threshold, summary.premature, summary.prematureRate * 100, summary.missed, summary.withExpected,
                 summary.missedRate * 100, summary.meanLatencyMs, summary.passed ? "PASS" : "FAIL"))
    // COPILOT-04 R-01, R-04: когда модель получает вопрос — по опережающему запросу или по ходу.
    print(String(format: "draft: hits=%d mean_start_ms=%.0f wasted_requests=%d (question_ms=%.0f, starters=%@)",
                 summary.draftHits, summary.meanDraftLatencyMs, summary.draftWasted, config.questionThresholdMs,
                 config.questionStarters ? "on" : "off"))
    finish(summary.passed ? 0 : 1)
case "exit-check":
    // Проверка выхода через exit() после освобождения моделей (как applicationWillTerminate в приложении).
    do {
        let e = try LlamaEmbedder(modelPath: AppPaths.model(AppSettings.defaultEmbeddingModel).path)
        _ = try e.embed(["проверка"])
        let w = try WhisperEngine(modelPath: AppPaths.model(AppSettings.defaultWhisperModel).path)
        _ = try w.transcribe([Float](repeating: 0.1, count: 16_000), language: "en", prompt: nil, reducedContext: true)
    } catch { fail("\(error)", code: 1) }
    print("models released, calling exit(0)")
    exit(0)
case "materials":
    // Eval `materials` (COPILOT-08 AC-05): нужный фрагмент синтетических конспектов (uk/ru/en) — в топ-4 при пороге;
    // вопросы не по материалам — без фрагментов. copilot-eval materials [--set it|law|tech] [--threshold 0.xx] [--sweep] [--verbose]
    // COPILOT-35 R-06: --set law|tech — юридические / технические конспекты (report-only); дополнительно — порог подсказки 0.52 и number_kept.
    args.removeFirst()
    let setName = option("--set") ?? "it"
    guard ["it", "law", "tech"].contains(setName) else { fail("Unknown --set \(setName) (it|law|tech)", code: 1) }
    let setDir = setName == "it" ? "evals/materials" : "evals/materials-\(setName)"
    let threshold = option("--threshold").flatMap(Double.init) ?? MaterialIndex.minScore
    let sweep = flag("--sweep")
    let verbose = flag("--verbose")
    // COPILOT-36 AC-03: --level free|standard|strict|materialsOnly — extra `materials-level` line with that level's R-06 hint budget.
    let level: AdherenceLevel? = option("--level").map { raw in
        guard let l = AdherenceLevel(rawValue: raw) else { fail("Unknown --level \(raw) (\(AdherenceLevel.allCases.map(\.rawValue).joined(separator: "|")))", code: 1) }
        return l
    }
    let spec = EmbeddingModels.spec(for: AppSettings.defaultEmbeddingModel)
    do {
        let embedder = try LlamaEmbedder(modelPath: AppPaths.model(spec.file).path, prefix: spec.prefix)
        let docs = URL(fileURLWithPath: "\(setDir)/docs")
        let files = try FileManager.default.contentsOfDirectory(at: docs, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "md" }.sorted { $0.path < $1.path }
            .map { (source: $0.lastPathComponent, text: try DocumentText.extract(from: $0)) }
        let t0 = Date()
        let index = try MaterialIndexBuilder(embedder: embedder, cacheURL: nil).build(files)
        let buildMs = Date().timeIntervalSince(t0) * 1000
        let lines = try String(contentsOf: URL(fileURLWithPath: "\(setDir)/cases.jsonl"), encoding: .utf8)
            .split(separator: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        var cases: [(q: String, expect: String?, number: String?, stt: Bool, vector: [Float])] = []
        for line in lines {
            guard let obj = try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any], let q = obj["q"] as? String else { fail("Invalid materials case", code: 1) }
            cases.append((q, obj["expect"] as? String, obj["number"] as? String, obj["stt"] as? Bool ?? false, try embedder.embed([q])[0]))
        }
        func score(_ t: Double) -> (hits: Int, related: Int, extra: Int, unrelated: Int) {
            var hits = 0, related = 0, extra = 0, unrelated = 0
            for c in cases {
                let found = index.search(c.vector, minScore: t)
                if let e = c.expect {
                    related += 1
                    if found.contains(where: { $0.text.contains(e) }) { hits += 1 }
                    else if verbose && t == threshold { print("  MISS \(c.q) → \(found.first.map { String($0.text.prefix(60)) } ?? "—")") }
                } else {
                    unrelated += 1
                    if !found.isEmpty {
                        extra += 1
                        if verbose && t == threshold { print(String(format: "  EXTRA %@ → %.2f %@", c.q, found[0].score, String(found[0].text.prefix(50)))) }
                    }
                }
            }
            return (hits, related, extra, unrelated)
        }
        if sweep {
            for t in stride(from: 0.30, through: 0.70, by: 0.05) {
                let r = score(t)
                print(String(format: "  threshold=%.2f found=%d/%d extra=%d/%d", t, r.hits, r.related, r.extra, r.unrelated))
            }
        }
        let r = score(threshold)
        // COPILOT-35 R-06: срез по порогу поиска (0.47) и порогу подсказки (0.52, PromptBuilder compactBudget): clean / garbled,
        // unrelated_with_fragments и number_kept — ожидаемый номер в тексте фрагмента после обрезки до 280 символов (matCharLimit).
        // number_kept считается тем же PromptBuilder.excerpt, что идёт в промпт (COPILOT-35 R-07).
        func gateLine(_ t: Double) -> String {
            var clean = (hit: 0, n: 0), garbled = (hit: 0, n: 0), extra = 0, unrelated = 0
            var numberCases = 0, numberInChunk = 0, numberKept = 0
            for c in cases {
                let found = index.search(c.vector, minScore: t)
                if let e = c.expect {
                    let chunk = found.first(where: { $0.text.contains(e) })
                    if c.stt { garbled.n += 1; if chunk != nil { garbled.hit += 1 } } else { clean.n += 1; if chunk != nil { clean.hit += 1 } }
                    if let num = c.number {
                        numberCases += 1
                        if let chunk, chunk.text.contains(num) {
                            numberInChunk += 1
                            if PromptBuilder.excerpt(chunk.text, maxChars: 280).contains(num) { numberKept += 1 }
                            else if verbose { print("  CLIPPED \(num) in «\(e.prefix(40))»") }
                        }
                    }
                } else {
                    unrelated += 1
                    if !found.isEmpty { extra += 1 }
                }
            }
            return String(format: "materials-gate set=%@ threshold=%.2f clean=%d/%d garbled=%d/%d found_in_top4=%d/%d unrelated_with_fragments=%d/%d number_kept=%d/%d (found with number: %d/%d)",
                          setName, t, clean.hit, clean.n, garbled.hit, garbled.n, clean.hit + garbled.hit, clean.n + garbled.n, extra, unrelated,
                          numberKept, numberInChunk, numberInChunk, numberCases)
        }
        print(gateLine(threshold))
        print(gateLine(0.52))
        // COPILOT-36 AC-03: what reaches the hint prompt on a level — gate 0.52, then PromptBuilder.materialBudget
        // (count and clip). in_prompt: the expected chunk is among the excerpts sent; number_kept: its number survives the clip
        // (denominator = found with number at the gate, as in the gate line).
        if let level {
            let gate = PromptBuilder.hintMaterialGate
            var inPrompt = 0, related = 0, numberFound = 0, numberKept = 0, extra = 0, unrelated = 0
            var budgets = Set<String>()
            for c in cases {
                let gated = index.search(c.vector, minScore: gate)
                let budget = PromptBuilder.materialBudget(level, topScore: gated.first?.score ?? 0)
                let shown = gated.prefix(budget.count)
                if !gated.isEmpty { budgets.insert("\(budget.count)×\(budget.chars)") }
                if let e = c.expect {
                    related += 1
                    let chunk = shown.first(where: { $0.text.contains(e) })
                    if chunk != nil { inPrompt += 1 } else if verbose, gated.contains(where: { $0.text.contains(e) }) { print("  CUT_BY_COUNT «\(e.prefix(40))»") }
                    if let num = c.number, gated.first(where: { $0.text.contains(e) })?.text.contains(num) == true {
                        numberFound += 1
                        if let chunk, PromptBuilder.excerpt(chunk.text, maxChars: budget.chars).contains(num) { numberKept += 1 }
                        else if verbose { print("  LEVEL_CLIPPED \(num) in «\(e.prefix(40))»") }
                    }
                } else {
                    unrelated += 1
                    if !gated.isEmpty { extra += 1 }
                }
            }
            print(String(format: "materials-level set=%@ level=%@ gate=%.2f budgets=%@ in_prompt=%d/%d unrelated_with_fragments=%d/%d number_kept=%d/%d",
                         setName, level.rawValue, gate, budgets.sorted().joined(separator: ","), inPrompt, related, extra, unrelated, numberKept, numberFound))
        }
        let pass = setName != "it" ? true : r.related > 0 && r.unrelated > 0 && Double(r.hits) >= 0.9 * Double(r.related) && r.extra * 8 <= r.unrelated * 3
        print(String(format: "materials: chunks=%d threshold=%.2f AC-05 found_in_top4=%d/%d (≥90%%) unrelated_with_fragments=%d/%d (≤3/8) index_ms=%.0f %@",
                     index.entries.count, threshold, r.hits, r.related, r.extra, r.unrelated, buildMs, setName != "it" ? "REPORT-ONLY" : (pass ? "PASS" : "FAIL")))
        finish(pass ? 0 : 1)
    } catch { fail("\(error)", code: 1) }
case "bank":
    // Eval `bank` (AC-04): evals/bank/cases.jsonl против profile.example/questions.yaml.
    //   copilot-eval bank [cases.jsonl] [--bank questions.yaml] [--model file.gguf] [--threshold 0.xx | --tune] [--sweep] [--verbose]
    // `--bank` (COPILOT-20 R-17) — другой файл карточек; по умолчанию profile.example/questions.yaml.
    // По умолчанию — конфигурация приложения: модель и порог из AppSettings.
    args.removeFirst()
    let modelFile = option("--model") ?? AppSettings.defaultEmbeddingModel
    let tune = flag("--tune")
    let fixedThreshold = option("--threshold").flatMap(Double.init) ?? (tune ? nil : AppSettings().bankThreshold)
    let sweep = flag("--sweep")
    let verbose = flag("--verbose")
    // COPILOT-08 AC-04: `--first-only` — у карточки только первая формулировка (как вопрос владельца до «Подготовить»).
    let firstOnly = flag("--first-only")
    let bankPath = option("--bank") ?? "profile.example/questions.yaml"
    let casesPath = args.first ?? "evals/bank/cases.jsonl"
    let spec = EmbeddingModels.spec(for: modelFile)
    let memBefore = ProcessMemory.footprintMB()
    let embedder: LlamaEmbedder
    do { embedder = try LlamaEmbedder(modelPath: AppPaths.model(spec.file).path, prefix: spec.prefix) } catch { fail("\(error)", code: 1) }
    do {
        let cards = try QuestionBankParser.load(URL(fileURLWithPath: bankPath))
            .map { firstOnly ? BankCard(id: $0.id, questions: Array($0.questions.prefix(1)), answer: $0.answer) : $0 }
        let builder = BankIndexBuilder(embedder: embedder, cacheDirectory: nil)
        let t0 = Date()
        let index = try builder.build(cards)
        let buildMs = Date().timeIntervalSince(t0) * 1000
        let cases = try BankEval.load(URL(fileURLWithPath: casesPath))
        let t1 = Date()
        let rows = try BankEval.rank(cases, index: index, builder: builder)
        let perQueryMs = Date().timeIntervalSince(t1) * 1000 / Double(max(1, cases.count))
        let range = stride(from: 0.50, through: 0.95, by: 0.01).map { ($0 * 100).rounded() / 100 }
        let summary = fixedThreshold.map { BankEval.summarize(rows, threshold: $0) } ?? BankEval.bestThreshold(rows, range: range)
        if sweep {
            for t in stride(from: 0.50, through: 0.95, by: 0.05) {
                let s = BankEval.summarize(rows, threshold: t)
                print(String(format: "  threshold=%.2f top1=%.1f%% false=%.1f%%", t, s.top1Accuracy * 100, s.falseMatchRate * 100))
            }
        }
        if verbose { summary.failures.forEach { print($0) } }
        let langs = summary.perLanguage.sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value.correct)/\($0.value.total)" }.joined(separator: " ")
        print(String(format: "bank: model=%@ cards=%d cases=%d threshold=%.2f top1=%.1f%% (%@) top3=%.1f%% false=%d/%d (%.1f%%) index_ms=%.0f query_ms=%.0f mem_mb=%.0f→%.0f %@",
                     spec.file, cards.count, cases.count, summary.threshold, summary.top1Accuracy * 100, langs,
                     summary.top3Accuracy * 100, summary.falseMatches, summary.outOfBank, summary.falseMatchRate * 100,
                     buildMs, perQueryMs, memBefore, ProcessMemory.footprintMB(), summary.passed ? "PASS" : "FAIL"))
        finish(summary.passed ? 0 : 1)
    } catch { fail("\(error)", code: 1) }
case "question-check":
    // Eval `question-check` (COPILOT-32 AC-02): every case of evals/question-check/cases.jsonl through the live Groq check.
    // Key from the GROQ_API_KEY environment variable only (this CLI is unsigned and does not read the Keychain); never printed.
    // Usage: copilot-eval question-check [--model <id>] [--verbose]. Without a key: NOT RUN (exit 2).
    args.removeFirst()
    let verbose = flag("--verbose")
    let modelID = option("--model") ?? ModelIDs().groqCheck
    let casesURL = URL(fileURLWithPath: option("--cases") ?? "evals/question-check/cases.jsonl")
    let cases: [QuestionCheckEval.Case]
    do { cases = try QuestionCheckEval.load(casesURL) } catch { fail("question-check: cannot read \(casesURL.path): \(error)", code: 1) }
    guard let key = ProcessInfo.processInfo.environment["GROQ_API_KEY"], !key.isEmpty else {
        fail("question-check: NOT RUN — set GROQ_API_KEY (model=\(modelID), cases=\(cases.count))", code: 2)
    }
    let checker = QuestionChecker(keys: { [key] }, model: modelID)
    var rows: [QuestionCheckEval.Row] = []
    for item in cases {
        var outcome = await checker.check(item.input)
        if outcome.result == .failOpen(.rateLimited) {
            // Free-tier TPM: wait out the window once instead of counting a rate limit as a model miss.
            try? await Task.sleep(for: .seconds(12))
            outcome = await QuestionChecker(keys: { [key] }, model: modelID).check(item.input)
        }
        rows.append(.init(item: item, outcome: outcome))
        if verbose {
            let verdict: String = switch outcome.result {
            case .verdict(let r): r.verdict.rawValue
            case .failOpen(let reason): "fail_open:" + reason.rawValue
            }
            print("\(item.id) expect=\(item.expect) got=\(verdict) ms=\(outcome.ms) novel=\(outcome.novelTerms) clean=\(rows.last?.clean ?? "")")
        }
    }
    let s = QuestionCheckEval.summarize(rows)
    print(String(format: "question-check: model=%@ cases=%d questions=%d/%d (%.1f%%) junk_rejected=%d/%d (%.1f%%) terms_kept=%d/%d no_invented=%d/%d guarded=%d fail_open=%d p50_ms=%d p90_ms=%d %@",
                 modelID, rows.count, s.questionsDetected, s.questions, s.questionRate * 100, s.junkRejected, s.junk, s.junkRate * 100,
                 s.termsKept, s.termCases, s.noInvented, s.inventCases, s.guarded, s.failOpen, s.p50Ms, s.p90Ms, s.passed ? "PASS" : "FAIL"))
    if !s.misses.isEmpty { print("misses: " + s.misses.joined(separator: " ")) }
    finish(s.passed ? 0 : 1)
case "stt-cloud":
    // Eval `stt-cloud` (COPILOT-44 R-02…R-05): Gemini Transcribe Live 1 vs Deepgram Nova-3 vs Groq Whisper on synthetic
    // clips, with and without the session vocabulary; numbers-only report and the R-05 decision. Keys only from
    // GEMINI_API_KEY / DEEPGRAM_API_KEY / GROQ_API_KEY (this CLI is unsigned and does not read the Keychain); never printed.
    // Usage: copilot-eval stt-cloud [--candidates gemini-live,deepgram,groq] [--sets audio,noisy,nb-speech,prompt,noise]
    //        [--vocab none,session] [--limit N] [--speed 1.0] [--verbose] [--report] [--date YYYY-MM-DD] [--list]
    args.removeFirst()
    let today: String = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }()
    let cloudConfig = CloudSTTEval.Config(
        candidates: option("--candidates")?.split(separator: ",").map(String.init) ?? CloudSTTEval.allCandidates,
        sets: option("--sets")?.split(separator: ",").map(String.init) ?? CloudSTTEval.allSets,
        vocabModes: option("--vocab")?.split(separator: ",").map(String.init) ?? ["none", "session"],
        limit: option("--limit").flatMap(Int.init),
        speed: option("--speed").flatMap(Double.init).map { max(0.25, min(4, $0)) } ?? 1,
        verbose: flag("--verbose"), report: flag("--report"), date: option("--date") ?? today, list: flag("--list"))
    finish(await CloudSTTEval.run(cloudConfig))
case "gluing":
    // COPILOT-41 R-06: the glued-word detector on evals/gluing/catalog.jsonl with the macOS spell checker (uk + ru).
    // Usage: copilot-eval gluing [--verbose] [--no-it-stems] [--keep-other-forms] [--cases <path>]. Synthetic catalog only.
    args.removeFirst()
    let verbose = flag("--verbose")
    let itStems = !flag("--no-it-stems")
    let casesURL = URL(fileURLWithPath: option("--cases") ?? "evals/gluing/catalog.jsonl")
    guard let text = try? String(contentsOf: casesURL, encoding: .utf8) else { fail("gluing: cannot read \(casesURL.path)", code: 1) }
    let lexicon = SystemSpellLexicon(languages: ["uk", "ru"])
    guard lexicon.languages.count == 2 else { fail("gluing: NOT RUN — the system spell checker has no uk/ru dictionary (\(lexicon.languages))", code: 2) }
    // COPILOT-42 R-03: the case language stands in for the session language (lead-ins without language letters).
    let detectors = ["uk", "ru"].reduce(into: [String: GluedWords]()) { out, lang in
        out[lang] = GluedWords(lexicon: lexicon, useITStems: itStems, splitOtherForms: !flag("--keep-other-forms"),
                               sessionLanguage: lang)
    }
    var rows: [GluedWordsEval.Row] = []
    let started = Date()
    for line in text.split(separator: "\n") {
        guard let item = try? GluedWordsCatalogCase.decode(String(line)) else { fail("gluing: bad line \(line)", code: 1) }
        rows.append(.init(item: item, result: (detectors[item.lang] ?? detectors["uk"]!).repair(item.text)))
    }
    let ms = Date().timeIntervalSince(started) * 1000
    let lines = GluedWordsEval.lines(rows)
    for l in lines {
        var out = "gluing \(l.lang) \(l.kind): total=\(l.total) exact=\(l.exact) changed=\(l.changed) marked=\(l.marked)"
        if l.suspectCases > 0 { out += " suspect_hit=\(l.suspectHit)/\(l.suspectCases)" }
        print(out)
    }
    if verbose {
        for r in rows where r.item.kind == "clean" || r.item.kind == "leadin-clean" ? (r.changed || r.marked) : !r.exact || (r.item.suspect != nil && !r.marked) {
            print("\(r.item.id): \(r.item.text) -> \(r.result.text) suspects=\(r.result.suspects)")
        }
    }
    let ok = GluedWordsEval.passed(lines)
    print(String(format: "gluing: cases=%d it_stems=%@ ms_per_case=%.2f %@", rows.count, itStems ? "on" : "off",
                 ms / Double(max(rows.count, 1)), ok ? "PASS" : "FAIL"))
    finish(ok ? 0 : 1)
case "latency":
    // COPILOT-33 R-02: per-stage hint latency from a unified-log export (numbers-only lines; `hint_timing`, or older
    // `turn_end` / `redecode` / `question_check` / `first_token`). Usage: copilot-eval latency [--log <file>]
    // (default evals/latency/fixture.log). Export a call with the WHOLE subsystem (provider 429 lines are not in the
    // `metrics` category): /usr/bin/log show --info --predicate 'subsystem == "com.itmax04.interviewcopilot"'
    // --start '…' --end '…' > evals/results/<name>.log (git-ignored).
    args.removeFirst()
    let path = option("--log") ?? "evals/latency/fixture.log"
    guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { fail("latency: cannot read \(path)", code: 1) }
    let report = LatencyReport.parse(text)
    print(report.render())
    finish(report.source == .empty ? 1 : 0)
case "noise-bench":
    // Eval `noise-bench` (COPILOT-32 R-13, AC-05, AC-10): noise → text and lost/damaged questions together.
    // Usage: copilot-eval noise-bench [--policy current|terms|none] [--classifier off|on] [--agreement off|on] [--only <substring>] [--verbose]
    //        [--local <dir> [--local-lang uk]] [--partial parakeet|whisper]. Fixtures: scripts/replay-vocal-noise.sh --fixtures.
    args.removeFirst()
    let verbose = flag("--verbose")
    let policy = option("--policy") ?? "current"
    guard ["current", "terms", "none"].contains(policy) else { fail("noise-bench: unknown --policy \(policy)") }
    // COPILOT-32 R-14 (AC-06): `on` = the app's vocal-noise window trimming; `off` = the AC-05 baseline.
    let classifier = option("--classifier") ?? "off"
    guard ["off", "on"].contains(classifier) else { fail("noise-bench: unknown --classifier \(classifier)") }
    // COPILOT-32 R-16 (AC-06): `on` = drop a cloud phrase local Parakeet does not hear (candidate, off in the app).
    let agreement = option("--agreement") ?? "off"
    guard ["off", "on"].contains(agreement) else { fail("noise-bench: unknown --agreement \(agreement)") }
    let manifest: NoiseBench.Manifest
    do { manifest = try NoiseBench.Manifest.load(URL(fileURLWithPath: "evals/noise-bench/cases.json")) } catch {
        fail("noise-bench: cannot read evals/noise-bench/cases.json: \(error)", code: 1)
    }
    let fixtures = URL(fileURLWithPath: "evals/audio/noise-bench")
    let groqModel = AppPaths.models.appendingPathComponent("ggml-large-v3-q5_0.bin").path
    guard FileManager.default.fileExists(atPath: groqModel) else { fail("noise-bench: NOT RUN — no model at \(groqModel)", code: 2) }
    guard SileroSpeechGate.isInstalled(in: AppPaths.models) else { fail("noise-bench: NOT RUN — Silero not installed", code: 2) }
    let parakeetDir = AppPaths.models.appendingPathComponent("parakeet-tdt-0.6b-v3")
    let usesParakeet = option("--partial") != "whisper" && FileManager.default.fileExists(atPath: parakeetDir.path)
    let partialEngine: any SpeechRecognizer
    let silero: SileroSpeechGate
    let groq: NoiseBenchRunner.LocalGroq
    do {
        silero = try SileroSpeechGate.load(from: AppPaths.models)
        groq = NoiseBenchRunner.LocalGroq(engine: try WhisperEngine(modelPath: groqModel))
        partialEngine = usesParakeet ? try await ParakeetEngine.load(from: parakeetDir)
            : try WhisperEngine(modelPath: AppPaths.model(AppSettings.defaultWhisperModel).path)
    } catch { fail("noise-bench: \(error)", code: 1) }
    print("noise-bench: partial engine=\(usesParakeet ? "parakeet" : "whisper-turbo") final=local whisper-large-v3 as Groq policy=\(policy) classifier=\(classifier) agreement=\(agreement)")
    var inputs: [NoiseBenchRunner.Input] = []
    if FileManager.default.fileExists(atPath: fixtures.appendingPathComponent("\(manifest.speech[0].id).wav").path) {
        do { inputs = try NoiseBenchRunner.syntheticInputs(manifest, dir: fixtures, only: option("--only")) } catch {
            fail("noise-bench: fixtures: \(error)", code: 1)
        }
    } else {
        print("noise-bench: synthetic NOT RUN — no fixtures; run scripts/replay-vocal-noise.sh --fixtures")
    }
    var outcomes: [NoiseBench.Outcome] = []
    for input in inputs {
        let p = NoiseBenchRunner.prompt(policy: policy, bank: manifest.bank[input.language], language: input.language)
        outcomes.append(await NoiseBenchRunner.run(input, partialEngine: partialEngine, groq: groq, silero: silero, prompt: p, classifier: classifier == "on", agreement: agreement == "on", verbose: verbose))
    }
    if !outcomes.isEmpty {
        let s = NoiseBench.summarize(outcomes)
        print(NoiseBench.report(s, policy: policy) + " [synthetic, \(outcomes.count) cases]")
        if !s.noiseIDs.isEmpty { print("noise-bench: noise with a final: " + s.noiseIDs.joined(separator: " ")) }
        if !s.lostIDs.isEmpty { print("noise-bench: lost: " + s.lostIDs.joined(separator: " ")) }
        if !s.damagedIDs.isEmpty { print("noise-bench: damaged: " + s.damagedIDs.joined(separator: " ")) }
        let disagree = outcomes.filter { $0.discardReasons.contains("disagree") }
        if agreement == "on" {
            let noiseHit = disagree.filter { $0.kind == .noise }.count
            print("noise-bench: agreement dropped \(disagree.reduce(0) { $0 + $1.discardReasons.filter { $0 == "disagree" }.count }) segments in \(disagree.count) cases (noise \(noiseHit), mix/question \(disagree.count - noiseHit))"
                  + (disagree.isEmpty ? "" : ": " + disagree.map(\.caseID).joined(separator: " ")))
            // Cost of one local pass per checked final: Parakeet over each question case's audio (≈ the phrase).
            var margin: [String] = []
            let costs: [(wallMs: Double, cpuMs: Double, seconds: Double)] = inputs.filter { $0.kind != .noise }.compactMap { input in
                guard let c = NoiseBenchRunner.agreementCost(input.audio, language: input.language, engine: partialEngine) else { return nil }
                if c.localWords <= 2 { margin.append("\(input.id)=\(c.localWords)") }
                return (c.wallMs, c.cpuMs, Double(input.audio.count) / 16_000)
            }
            // Margin: question audio where local Parakeet hears ≤ 2 words (0 or 1 short word would be dropped).
            print("noise-bench: agreement margin (questions with ≤ 2 local words): " + (margin.isEmpty ? "none" : margin.joined(separator: " ")))
            if !costs.isEmpty {
                let wall = costs.map { $0.wallMs }.sorted(), cpu = costs.map { $0.cpuMs }.sorted()
                let audioS = costs.reduce(0) { $0 + $1.seconds }
                func p(_ a: [Double], _ q: Double) -> Double { a[min(a.count - 1, Int(Double(a.count - 1) * q + 0.5))] }
                print(String(format: "noise-bench: agreement cost (local pass, %d phrases, %.1f s audio): wall p50 %.0f ms p90 %.0f ms max %.0f ms, CPU p50 %.0f ms p90 %.0f ms, CPU %.0f ms per audio second",
                             costs.count, audioS, p(wall, 0.5), p(wall, 0.9), wall.last!, p(cpu, 0.5), p(cpu, 0.9), cpu.reduce(0, +) / audioS))
            }
        }
    }
    if let local = option("--local") {
        let lang = option("--local-lang") ?? "uk"
        let localInputs = NoiseBenchRunner.localInputs(URL(fileURLWithPath: local), language: lang)
        if localInputs.isEmpty {
            print("noise-bench: local NOT RUN — no WAV files in the given folder")
        } else {
            var localOutcomes: [NoiseBench.Outcome] = []
            for input in localInputs {
                let p = NoiseBenchRunner.prompt(policy: policy, bank: manifest.bank[lang], language: lang)
                localOutcomes.append(await NoiseBenchRunner.run(input, partialEngine: partialEngine, groq: groq, silero: silero, prompt: p, classifier: classifier == "on", agreement: agreement == "on", verbose: false))
            }
            let noise = localOutcomes.filter { $0.kind == .noise }
            let questions = localOutcomes.filter { $0.kind == .question }
            print("noise-bench: local policy=\(policy) noise→text: final \(noise.filter { !$0.finals.isEmpty }.count)/\(noise.count), partial \(noise.filter { $0.partials > 0 }.count)/\(noise.count), cloud calls \(noise.reduce(0) { $0 + $1.cloudCalls }) | questions with no final \(questions.filter { $0.finals.isEmpty }.count)/\(questions.count)")
        }
    } else {
        print("noise-bench: local NOT RUN — no --local <dir> with the owner's recordings")
    }
    finish(0)
default:
    print("usage: copilot-eval <stt|bank|turn> [options]")
    exit(args.isEmpty ? 0 : 64)
}
