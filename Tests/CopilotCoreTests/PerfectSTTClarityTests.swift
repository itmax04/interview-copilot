import Foundation
import Testing
@testable import CopilotCore

/// COPILOT-29 — чистое распознавание тихой, невнятной и слитной речи (AC-01…AC-05). Все данные синтетические.
@Suite("COPILOT-29 — perfect STT clarity (AC-01…AC-05)")
struct PerfectSTTClarityTests {
    private static let sr: Float = 16_000

    private static func sine(_ hz: Float, amplitude: Float, seconds: Double) -> [Float] {
        let n = Int(Double(sr) * seconds)
        return (0..<n).map { amplitude * sin(2 * .pi * hz * Float($0) / sr) }
    }

    /// Амплитуда частоты `hz` (Гёрцель) на отрезке.
    private static func magnitude(_ x: ArraySlice<Float>, hz: Double) -> Double {
        let w = 2 * Double.pi * hz / Double(sr)
        let coeff = 2 * cos(w)
        var s1 = 0.0, s2 = 0.0
        for v in x {
            let s0 = Double(v) + coeff * s1 - s2
            s2 = s1
            s1 = s0
        }
        return sqrt(max(0, s1 * s1 + s2 * s2 - coeff * s1 * s2))
    }

    /// THD по гармоникам 2…8 основного тона.
    private static func thd(_ x: ArraySlice<Float>, fundamental: Double) -> Double {
        let h1 = magnitude(x, hz: fundamental)
        var sum = 0.0
        for k in 2...8 where Double(k) * fundamental < Double(sr) / 2 {
            let h = magnitude(x, hz: Double(k) * fundamental)
            sum += h * h
        }
        return sqrt(sum) / max(h1, 1e-12)
    }

    private struct StubTransport: HTTPTransport {
        let handler: @Sendable (URLRequest) throws -> (Data, HTTPURLResponse)
        func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) { try handler(request) }
    }

    private final class LocalStub: SpeechRecognizer, @unchecked Sendable {
        let nativeMultilingual = true
        func transcribe(_ samples: [Float], language: String?, prompt: String?, reducedContext: Bool) throws -> Transcription {
            Transcription(text: "локально", language: language ?? "uk", languageProbabilities: [:],
                          audioSeconds: Double(samples.count) / 16_000, elapsedMs: 1, noSpeechProbability: 0)
        }
        func detectLanguage(_ samples: [Float]) throws -> (String, [String: Float]) { ("uk", ["uk": 1]) }
        func cancel() {}
    }

    private final class Calls: @unchecked Sendable {
        private let lock = NSLock()
        private var bodies: [String] = []
        func add(_ b: String) { lock.withLock { bodies.append(b) } }
        var all: [String] { lock.withLock { bodies } }
    }

    private static func ok(_ req: URLRequest, _ json: String) -> (Data, HTTPURLResponse) {
        (Data(json.utf8), HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }

    // MARK: AC-01 — линейный SpeechClarityProcessor

    @Test("AC-01: a pure 900 Hz sine stays a sine (THD < 1 %), quiet or loud, with no per-sample saturation")
    func clarityProcessorIsLinear() {
        for amplitude: Float in [0.02, 0.3, 0.95] {
            let input = Self.sine(900, amplitude: amplitude, seconds: 1.0)
            let out = SpeechClarityProcessor.enhance(input)
            let body = out[1_600..<(1_600 + 14_400)]   // 0.9 s = 810 целых периодов, после разгона фильтра
            #expect(Self.thd(body, fundamental: 900) < 0.01, "amplitude \(amplitude)")
            let peak = body.map(abs).max() ?? 0
            #expect(peak <= SpeechClarityProcessor.targetPeak + 0.002)
            // Линейно: тихий синус поднят до целевого пика (+24 дБ хватает для 0.02 → 0.32 и выше).
            #expect(peak >= min(SpeechClarityProcessor.targetPeak, amplitude * SpeechClarityProcessor.maxGain) * 0.97)
        }
        // Старый tanh-лимитер у громкого синуса давал гармоники; теперь выход — отфильтрованный вход, умноженный на одно
        // число (отношение постоянно, сатурации нет; сравнение с выходом ФВЧ, чтобы не мешал его фазовый сдвиг).
        let loud = Self.sine(900, amplitude: 0.95, seconds: 0.5)
        let out = SpeechClarityProcessor.enhance(loud)
        let hp = SpeechClarityProcessor.highPassBiquad(loud)
        let ratios = (0..<out.count).compactMap { abs(hp[$0]) > 0.3 ? out[$0] / hp[$0] : nil }
        #expect((ratios.max() ?? 0) - (ratios.min() ?? 1) < 0.01)
    }

    @Test("AC-01: quiet speech next to a lone loud click is raised by a smooth gain envelope without clipping or distortion")
    func burstUsesGainEnvelope() {
        var mixed = Self.sine(900, amplitude: 0.04, seconds: 1.2)
        for i in 3_200..<3_330 { mixed[i] = i % 2 == 0 ? 0.92 : -0.92 }   // щелчок 8 мс на 0.2 с
        let out = SpeechClarityProcessor.enhance(mixed)
        #expect((out.map(abs).max() ?? 1) <= SpeechClarityProcessor.targetPeak + 0.002)
        let body = out[9_600..<(9_600 + 7_200)]   // 0.6…1.05 с: огибающая восстановилась (релиз 80 мс)
        #expect((body.map(abs).max() ?? 0) > 0.6)
        #expect(Self.thd(body, fundamental: 900) < 0.01)
        // Перед щелчком усиление опускается плавно (атака с упреждением), без ступеньки до 0.
        let gains = SpeechClarityProcessor.gainCurve(SpeechClarityProcessor.highPassBiquad(mixed))
        #expect(gains[3_000] > gains[3_200])
        #expect(gains[3_150] > gains[3_200] && gains[3_150] < gains[3_000])
    }

    @Test("AC-01: the 70 Hz biquad removes infrasound rumble and DC but passes speech")
    func biquadHighPass() {
        let rumble = Self.sine(25, amplitude: 0.35, seconds: 1).map { $0 + 0.2 }
        let hp = SpeechClarityProcessor.highPassBiquad(rumble)
        #expect((hp[4_000...].map(abs).max() ?? 1) < 0.06)
        let speech = SpeechClarityProcessor.highPassBiquad(Self.sine(900, amplitude: 0.04, seconds: 1))
        #expect((speech[4_000...].map(abs).max() ?? 0) > 0.039)
    }

    // MARK: AC-02 — тихая речь проходит VAD и Silero

    @Test("AC-02: −48 dBFS mumble over a −70 dBFS room opens the microphone VAD (the old −45 dBFS floor cut it)")
    func quietSpeechPassesMicrophoneVAD() {
        // Шум комнаты: равномерный шум RMS ≈ −70 dBFS; речь: тон RMS ≈ −48 dBFS.
        let room = EnergyVADTests.noise(ms: 3_000, amplitude: 0.00055)
        let mumble = EnergyVADTests.tone(ms: 1_600, amplitude: 0.0056)
        #expect(abs(EnergyVAD.rmsDB(mumble[...]) - (-48)) < 1)
        var vad = EnergyVAD(config: StreamingTranscriber.microphoneVAD)
        _ = vad.process(room)
        let states = vad.process(mumble)
        #expect(states.contains(true))
        #expect(states.suffix(10).allSatisfy { $0 })   // фраза не рвётся посередине
        var old = StreamingTranscriber.microphoneVAD
        old.minSpeechDB = -45
        var oldVAD = EnergyVAD(config: old)
        _ = oldVAD.process(room)
        #expect(!oldVAD.process(mumble).contains(true))
        #expect(StreamingTranscriber.microphoneVAD.minSpeechDB == -55)
    }

    @Test("AC-02: Silero policy keeps long low-probability speech with cloud STT and drops only short non-speech noise")
    func softSileroPolicy() {
        #expect(SileroSpeechGate.defaultThreshold == 0.35)
        // Пять сегментов из живого лога (0.78–1.78 с) с невысокой вероятностью Silero — с облачным STT остаются.
        for ms in [780, 1_780, 1_660, 840, 960] {
            #expect(SileroSpeechGate.accepts((max: 0.2, speechChunks: 0), durationMs: ms, energyDB: -47, cloudSTT: true))
        }
        // Короткий шум без речи — отбрасывается и с облаком.
        #expect(!SileroSpeechGate.accepts((max: 0.12, speechChunks: 0), durationMs: 420, energyDB: -64, cloudSTT: true))
        #expect(SileroSpeechGate.accepts((max: 0.27, speechChunks: 0), durationMs: 420, energyDB: -64, cloudSTT: true))
        // Локально: один кусок ≥ 0.38 — речь (раньше нужно было 2 куска ≥ 0.5 или 0.78).
        #expect(SileroSpeechGate.accepts((max: 0.4, speechChunks: 1), durationMs: 700, energyDB: -50, cloudSTT: false))
        #expect(!SileroSpeechGate.accepts((max: 0.3, speechChunks: 0), durationMs: 1_700, energyDB: -50, cloudSTT: false))
    }

    // MARK: AC-03 — склейка вместо секунд тишины

    @Test("AC-03: a 4.2 s silence between phrases is replaced by a 160 ms gap (.joined), short pauses still read the ring")
    func longSilenceIsJoined() {
        let ring = AudioRingBuffer(seconds: 30, sampleRate: 16_000)
        ring.append([Float](repeating: 0.01, count: 16_000 * 12))
        let range = QuestionAudioRange()
        func phrase(_ u: Int, _ a: Double, _ b: Double) {
            let s = Int64(a * 16_000), e = Int64(b * 16_000)
            range.record(utterance: u, start: s, end: e, audio: ring.read(from: s, to: e))
        }
        phrase(1, 1.0, 1.6)   // «А…»
        phrase(2, 5.8, 8.0)   // 4.2 с тишины, затем «…друга стаття?»
        let audio = range.audio(for: [1, 2], ring: ring)
        #expect(audio?.source == .joined)
        #expect(audio?.samples.count == Int(0.6 * 16_000) + Int(2.2 * 16_000) + Int(QuestionAudioRange.gapSeconds * 16_000))
        #expect(QuestionAudioRange.gapSeconds == 0.16)
        phrase(3, 8.4, 9.0)   // пауза 0.4 с — естественная, из кольца целиком
        #expect(range.audio(for: [2, 3], ring: ring)?.source == .ring)
    }

    // MARK: AC-04 — связный prompt и verbose_json

    @Test("AC-04: the Whisper prompt is 1–3 sentences: previous question, subject and whole card phrases, ≤ 420 UTF-8 bytes")
    func coherentPrompt() {
        let questions = [
            "Перша стаття Конституції України", "Принцип верховенства права", "Повноваження Верховної Ради України",
            "Кримінальна відповідальність неповнолітніх", "Порядок внесення змін до Конституції",
            "Конституційний Суд України та його повноваження", "Права і свободи людини і громадянина",
            "Президент України як глава держави", "Місцеве самоврядування в Україні", "Судова влада та правосуддя",
        ]
        let cards = questions.enumerated().map { BankCard(id: "q-\($0.offset)", questions: [$0.element], answer: "Синтетична відповідь.") }
        let prompt = RecognitionVocabulary.prompt(cards: cards, sessionSubject: "Конституційне право України",
                                                  recentTopics: ["Загальні засади", "Перша стаття Конституції України"],
                                                  language: "uk")
        #expect(prompt.hasPrefix("Попереднє питання: Перша стаття Конституції України."))
        #expect(prompt.contains("Предмет: Конституційне право України."))
        #expect(prompt.contains("Ключові терміни: "))
        #expect(prompt.hasSuffix("."))
        #expect(prompt.utf8.count <= 420)
        #expect(prompt.split(separator: ".").count <= 3)
        #expect(prompt.contains("верховенства права"))
        #expect(prompt.contains(" та ") || prompt.contains("Загальні засади"))
        // Ни одно слово не обрезано: каждое слово prompt есть в исходных текстах или в подписях.
        let source = (questions + ["Конституційне право України", "Загальні засади", "Попереднє питання Предмет Ключові терміни та"])
            .joined(separator: " ").lowercased()
        for word in prompt.lowercased().split(whereSeparator: { !$0.isLetter && $0 != "-" && $0 != "'" }) {
            #expect(source.contains(word), "\(word)")
        }
        // Нет «рваного списка» одиночных прилагательных.
        #expect(!prompt.contains(", кримінальна,"))

        // Русская и английская сессии — подписи на языке сессии.
        let ru = RecognitionVocabulary.prompt(cards: [], sessionSubject: "Уголовное право", recentTopics: ["Состав преступления"], language: "ru")
        #expect(ru == "Предыдущий вопрос: Состав преступления. Предмет: Уголовное право.")
        let en = RecognitionVocabulary.prompt(cards: [], sessionSubject: "Distributed systems", recentTopics: ["CAP theorem"], language: "en")
        #expect(en == "Previous question: CAP theorem. Subject: Distributed systems.")
    }

    @Test("AC-04: the Groq clip keeps whole sentences and stays within 420 bytes")
    func clipKeepsSentences() {
        let long = (1...12).map { "Речення номер \($0) про апеляційне провадження." }.joined(separator: " ")
        let clipped = GroqWhisperRecognizer.clipPromptToWhisperBudget(long)
        #expect(GroqWhisperRecognizer.maxPromptUTF8Bytes == 420)
        #expect(clipped.utf8.count <= 420)
        #expect(clipped.hasSuffix("провадження."))
        // Точки внутри терминов не режут предложение; «?» не получает лишнюю точку.
        let dotted = String(repeating: "Досвід з Node.js та Swift 5.9 у продакшені? ", count: 12)
        let cut = GroqWhisperRecognizer.clipPromptToWhisperBudget(dotted)
        #expect(cut.contains("Node.js") && !cut.contains("Node. js") && !cut.contains("?."))
        #expect(cut.utf8.count <= 420)
    }

    @Test("AC-04: verbose_json is requested and parsed (duration-weighted avg_logprob, compression, no_speech)")
    func verboseJSONParsing() throws {
        let req = GroqWhisperRecognizer.makeMultipartRequest(wav: Data([0, 1]), key: "gsk_test", language: "uk", prompt: "Тест.")
        let body = String(decoding: req.httpBody ?? Data(), as: UTF8.self)
        #expect(body.contains("name=\"response_format\"\r\n\r\nverbose_json"))
        #expect(body.contains("name=\"temperature\"\r\n\r\n0"))
        #expect(body.contains("name=\"language\"\r\n\r\nuk"))

        let json = #"{"text":"А друга стаття?","segments":[{"start":0,"end":1,"avg_logprob":-0.2,"compression_ratio":1.1,"no_speech_prob":0.01},{"start":1,"end":4,"avg_logprob":-0.6,"compression_ratio":1.3,"no_speech_prob":0.05}]}"#
        let r = try #require(GroqWhisperRecognizer.parseResponse(Data(json.utf8)))
        #expect(r.text == "А друга стаття?")
        #expect(abs((r.avgLogprob ?? 0) - (-0.5)) < 1e-9)   // (−0.2·1 + −0.6·3) / 4
        #expect(r.maxCompressionRatio == 1.3 && r.maxNoSpeechProb == 0.05)
        #expect(r.isLowConfidence)
        let plain = try #require(GroqWhisperRecognizer.parseResponse(Data(#"{"text":"ok"}"#.utf8)))
        #expect(plain.avgLogprob == nil && !plain.isLowConfidence)
        #expect(GroqWhisperRecognizer.WhisperResult(text: "x", avgLogprob: -0.3, maxCompressionRatio: 2.6).isLowConfidence)
    }

    @Test("AC-04: retry once with context on turbo, or without bank terms on the primary model", arguments: [false, true])
    func lowConfidenceRetry(contextOnly: Bool) throws {
        let store = InMemorySecretStore([.groq: "gsk_primary"])
        let audio = EnergyVADTests.tone(ms: 900, amplitude: 0.12)

        let prompt = contextOnly ? "Попереднє питання: Перша стаття Конституції України." : "Ключові терміни: конституція."
        let calls = Calls()
        let lowThenGood = StubTransport { req in
            let body = String(decoding: req.httpBody ?? Data(), as: UTF8.self)
            calls.add(body)
            if calls.all.count == 1 {
                return Self.ok(req, #"{"text":"НРВ, НВ","segments":[{"start":0,"end":1,"avg_logprob":-0.9,"compression_ratio":1.0,"no_speech_prob":0.1}]}"#)
            }
            return Self.ok(req, #"{"text":"А друга стаття?","segments":[{"start":0,"end":1,"avg_logprob":-0.15,"compression_ratio":1.0,"no_speech_prob":0.01}]}"#)
        }
        let rec = GroqWhisperRecognizer(fallback: LocalStub(), secrets: store, transport: lowThenGood, health: CloudSTTHealth())
        let res = try rec.transcribe(audio, language: "uk", prompt: prompt, reducedContext: false)
        #expect(res.text == "А друга стаття?")
        #expect(res.isCloud)
        #expect(calls.all.count == 2)
        let retry = try #require(calls.all.last)
        #expect(retry.contains("name=\"prompt\"") == contextOnly)
        if contextOnly { #expect(retry.contains(prompt)) }
        let model = contextOnly ? GroqWhisperRecognizer.turboFallbackModel : GroqWhisperRecognizer.defaultModel
        #expect(retry.contains("name=\"model\"\r\n\r\n\(model)\r\n"))

        let confidentCalls = Calls()
        let confident = StubTransport { req in
            confidentCalls.add(String(decoding: req.httpBody ?? Data(), as: UTF8.self))
            return Self.ok(req, #"{"text":"Перша стаття Конституції України","segments":[{"start":0,"end":1,"avg_logprob":-0.1,"compression_ratio":1.0,"no_speech_prob":0.01}]}"#)
        }
        let rec2 = GroqWhisperRecognizer(fallback: LocalStub(), secrets: store, transport: confident, health: CloudSTTHealth())
        _ = try rec2.transcribe(audio, language: "uk", prompt: "Тест.", reducedContext: false)
        #expect(confidentCalls.all.count == 1)
    }

    @Test("COPILOT-31 retest 2: the cloud transcription carries whether the first Groq decode was low-confidence")
    func cloudLowConfidenceFlag() throws {
        let store = InMemorySecretStore([.groq: "gsk_primary"])
        let audio = EnergyVADTests.tone(ms: 900, amplitude: 0.12)
        let unsure = StubTransport { req in
            Self.ok(req, #"{"text":"Дякую!","segments":[{"start":0,"end":1,"avg_logprob":-0.47,"compression_ratio":0.8,"no_speech_prob":0.09}]}"#)
        }
        let low = try GroqWhisperRecognizer(fallback: LocalStub(), secrets: store, transport: unsure, health: CloudSTTHealth())
            .transcribe(audio, language: "uk", prompt: "Тест.", reducedContext: false)
        #expect(low.isCloud && low.isLowConfidence)
        let sure = StubTransport { req in
            Self.ok(req, #"{"text":"Дякую!","segments":[{"start":0,"end":1,"avg_logprob":-0.1,"compression_ratio":1.0,"no_speech_prob":0.01}]}"#)
        }
        let high = try GroqWhisperRecognizer(fallback: LocalStub(), secrets: store, transport: sure, health: CloudSTTHealth())
            .transcribe(audio, language: "uk", prompt: "Тест.", reducedContext: false)
        #expect(high.isCloud && !high.isLowConfidence)
    }

    // MARK: AC-05 — слипшиеся доп. вопросы, активная тема, экзамен без ложного «—»

    @Test("AC-05: glued «Адруха» / «Адруга стаття» and ordinal transitions are follow-ups for both detectors")
    func gluedFollowUps() {
        #expect(FollowUpDetector.splitGluedConjunction("адруга стаття") == "а друга стаття")
        #expect(FollowUpDetector.splitGluedConjunction("адруха") == "а друга")
        #expect(FollowUpDetector.splitGluedConjunction("авцьому випадку") == "а в цьому випадку")
        #expect(FollowUpDetector.splitGluedConjunction("аякщо строк пропущено") == "а якщо строк пропущено")
        #expect(FollowUpDetector.splitGluedConjunction("адвокатура") == "адвокатура")
        #expect(FollowUpDetector.splitGluedConjunction("аварія на виробництві") == "аварія на виробництві")
        for text in ["Адруха", "Адруга?", "Адруга стаття", "А друга?", "Третій пункт", "Ачому?", "Аякщо"] {
            #expect(TurnDetector.isShortFollowUp(text), "\(text)")
            #expect(FollowUpDetector.isExamFollowUp(text), "\(text)")
        }
        #expect(FollowUpDetector.isFollowUp("Адруга стаття"))
        #expect(FollowUpDetector.isFollowUp("А в кримінальному праві?"))
        #expect(!FollowUpDetector.isFollowUp("А у вас был опыт с Kafka?"))
        #expect(!FollowUpDetector.isFollowUp("А в чем разница между TCP и UDP?"))
        #expect(!FollowUpDetector.isExamFollowUp("Перша стаття Конституції України"))
        #expect(!FollowUpDetector.isExamFollowUp("Треті особи в цивільному процесі"))
        #expect(!TurnDetector.isShortFollowUp("Добре"))
        #expect(FollowUpDetector.isShortQuestion("Адруга?") && !FollowUpDetector.isShortQuestion("Принцип верховенства права в Україні сьогодні"))
    }

    @Test("AC-05: a one-word glued follow-up «Адруха» becomes a turn after the full pause T")
    func gluedFollowUpFiresTurn() {
        var cfg = TurnDetector.Config(thresholdMs: 1000)
        cfg.allowShortFollowUps = true
        var d = TurnDetector(config: cfg)
        d.interviewerStartedSpeaking(at: 0)
        d.interviewerStoppedSpeaking(at: 600)
        d.phraseFinal("Адруха", speechEnd: 600)
        #expect(d.tick(at: 1_200) == nil)
        #expect(d.tick(at: 1_700)?.text == "Адруха")
    }

    @Test("AC-05: short questions always carry <active_topic>; compact history keeps 190 chars of the last suggestion")
    func shortQuestionKeepsTopic() {
        let topic = ActiveTopic(rootExchangeID: 1, rootEntryID: 1, rootQuestion: "Перша стаття Конституції України")
        let filler = String(repeating: "Україна є суверенна і незалежна держава. ", count: 4)
        let hint = String(filler.prefix(160)) + " МаркерСуті " + String(repeating: "хвіст ", count: 30)
        let memory = MemoryContext(recent: [.init(minutesAgo: 1, question: "Перша стаття Конституції України", answer: "", shownHint: hint)])
        func user(_ q: String, followUp: Bool) -> String {
            PromptBuilder.hintRequest(question: q, transcript: [], cards: [], baseCard: nil, profile: nil, redactPII: false,
                                      memory: memory, session: SessionPrompt(type: .exam),
                                      followUp: FollowUpContext(isFollowUp: followUp, activeTopic: topic)).messages[0].text
        }
        let short = user("Адруга?", followUp: false)
        #expect(short.contains("<active_topic>"))
        #expect(short.contains("it continues <active_topic>"))
        #expect(short.contains("МаркерСуті"))
        let long = user("Принцип верховенства права в сучасній Україні", followUp: false)
        #expect(!long.contains("<active_topic>"))
        #expect(user("А друга?", followUp: true).contains("short follow-up/interruption"))
    }

    @Test("AC-05: exam mode allows «—» only for connection checks and bare thanks, never for garbled subject fragments")
    func examNeverDashesSubjectMatter() {
        let req = PromptBuilder.hintRequest(question: "і всілякі кримінальні права", transcript: [], cards: [], baseCard: nil,
                                            profile: nil, redactPII: false, session: SessionPrompt(type: .exam))
        #expect(req.system.contains(PromptBuilder.examNoAnswerRule))
        #expect(PromptBuilder.examNoAnswerRule.contains("«Алло, мене чути?»"))
        #expect(PromptBuilder.examNoAnswerRule.contains("«і всілякі кримінальні права»"))
        #expect(!req.system.contains("a statement with no question or request"))
        let user = req.messages[0].text
        #expect(user.contains(PromptBuilder.examNonQuestionGate))
        #expect(user.contains(PromptBuilder.examUnforcedReminder))
        #expect(!user.contains(PromptBuilder.unforcedReminder))
        // Собеседование не изменилось: прежний список «не вопросов».
        let interview = PromptBuilder.hintRequest(question: "Розкажіть про Combine", transcript: [], cards: [], baseCard: nil,
                                                  profile: nil, redactPII: false, session: SessionPrompt(type: .interview))
        #expect(interview.system.contains("a statement with no question or request"))
        #expect(!interview.system.contains(PromptBuilder.examNoAnswerRule))
    }
}
