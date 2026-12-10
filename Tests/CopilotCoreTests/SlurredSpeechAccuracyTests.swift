import Foundation
import Testing
@testable import CopilotCore

@Suite("COPILOT-28 — точность распознавания и реконструкции нечёткой/быстрой речи (AC-01…AC-05)")
struct SlurredSpeechAccuracyTests {
    private struct StubTransport: HTTPTransport {
        let handler: @Sendable (URLRequest) throws -> (Data, HTTPURLResponse)
        func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
            try handler(request)
        }
    }

    private final class CountingLocalRecognizer: SpeechRecognizer, @unchecked Sendable {
        private let lock = NSLock()
        private var _transcribeCount = 0
        private var _reviseCount = 0
        var transcribeCount: Int { lock.withLock { _transcribeCount } }
        var reviseCount: Int { lock.withLock { _reviseCount } }
        let nativeMultilingual = true

        func transcribe(_ samples: [Float], language: String?, prompt: String?, reducedContext: Bool) throws -> Transcription {
            lock.withLock { _transcribeCount += 1 }
            return Transcription(text: "локальний черновик", language: language ?? "uk", languageProbabilities: [:],
                                 audioSeconds: Double(samples.count) / 16_000, elapsedMs: 5, noSpeechProbability: 0,
                                 averageTokenProbability: 0.72)
        }

        func detectLanguage(_ samples: [Float]) throws -> (String, [String: Float]) { ("uk", ["uk": 1]) }
        func cancel() {}
        func revisionNeeded(_ first: Transcription, language: String?) -> Bool { true }

        func revise(_ samples: [Float], language: String?, prompt: String?) throws -> Transcription? {
            lock.withLock { _reviseCount += 1 }
            return Transcription(text: "гірший 5-бітний перезапис", language: language ?? "uk", languageProbabilities: [:],
                                 audioSeconds: Double(samples.count) / 16_000, elapsedMs: 25, noSpeechProbability: 0,
                                 averageTokenProbability: 0.8)
        }
    }

    @Test("AC-01: SpeechClarityProcessor cuts 25 Hz rumble and boosts quiet speech despite a loud plosive spike without clipping")
    func speechClarityFilterRemovesRumbleAndBoostsQuietSpeechDespiteLoudSpike() {
        let sr: Float = 16_000
        let n = 16_000 // 1.0 s
        var rumbleOnly = [Float](repeating: 0, count: n)
        var speechOnly = [Float](repeating: 0, count: n)
        for i in 0..<n {
            let t = Float(i) / sr
            rumbleOnly[i] = 0.35 * sin(2 * .pi * 25 * t)
            speechOnly[i] = 0.04 * sin(2 * .pi * 900 * t)
        }
        let hpRumble = SpeechClarityProcessor.highPass80Hz(rumbleOnly, sampleRate: sr)
        let hpSpeech = SpeechClarityProcessor.highPass80Hz(speechOnly, sampleRate: sr)
        let rumblePeakAfter = hpRumble.dropFirst(800).map(abs).max() ?? 1
        let speechPeakAfter = hpSpeech.dropFirst(800).map(abs).max() ?? 0
        #expect(rumblePeakAfter < 0.13) // 25 Гц ослаблен более чем в 2.7 раза
        #expect(speechPeakAfter > 0.038) // 900 Гц проходит почти без потерь (> 95%)

        // Смешиваем тихую речь (0.04) с коротким громким взрывным пиком/вздохом (0.92 на 8 мс).
        var mixed = speechOnly
        for i in 200..<328 { mixed[i] = (i % 2 == 0) ? 0.92 : -0.92 }
        let enhanced = SpeechClarityProcessor.enhance(mixed, sampleRate: sr)
        let bodyPeak = enhanced[2_000..<14_000].map(abs).max() ?? 0
        let overallPeak = enhanced.map(abs).max() ?? 0
        // Обычная пиковая нормализация дала бы прирост всего ~1.03x (bodyPeak ~0.041); перцентильная поднимает речь > 0.45 без клиппинга (< 1.0).
        #expect(bodyPeak > 0.45)
        #expect(overallPeak < 0.99)
    }

    @Test("AC-02: GroqWhisperRecognizer defaults to whisper-large-v3, clips Cyrillic prompt to <= 430 UTF-8 bytes (< 224 Whisper tokens), self-heals HTTP 400 without prompt, and falls back to turbo on 429")
    func groqWhisperUsesLargeV3ClipsPromptToTokenBudgetAndSelfHeals400And429() throws {
        #expect(GroqWhisperRecognizer.defaultModel == "whisper-large-v3")
        let store = InMemorySecretStore([.groq: "gsk_primary"])
        let local = CountingLocalRecognizer()
        let longPrompt = String(repeating: "апеляційне провадження, заочне рішення, ", count: 20) // ~1 480 байт UTF-8
        let clipped = GroqWhisperRecognizer.clipPromptToWhisperBudget(longPrompt)
        #expect(clipped.utf8.count <= GroqWhisperRecognizer.maxPromptUTF8Bytes)
        #expect(!clipped.isEmpty)

        final class SeenModels: @unchecked Sendable {
            private let lock = NSLock()
            var list: [String] = []
            var maxPromptUTF8 = 0
            func record(model: String, promptUTF8: Int) {
                lock.withLock { list.append(model); maxPromptUTF8 = max(maxPromptUTF8, promptUTF8) }
            }
        }
        let seen = SeenModels()
        let transport = StubTransport { req in
            let body = String(decoding: req.httpBody ?? Data(), as: UTF8.self)
            let isTurbo = body.contains("whisper-large-v3-turbo")
            let model = isTurbo ? "whisper-large-v3-turbo" : (body.contains("whisper-large-v3") ? "whisper-large-v3" : "other")
            var pBytes = 0
            if let r = body.range(of: "name=\"prompt\"\r\n\r\n"),
               let end = body[r.upperBound...].range(of: "\r\n--Boundary-") {
                pBytes = String(body[r.upperBound..<end.lowerBound]).utf8.count
            }
            seen.record(model: model, promptUTF8: pBytes)
            if model == "whisper-large-v3" {
                return (Data("{}".utf8), HTTPURLResponse(url: req.url!, statusCode: 429, httpVersion: nil, headerFields: nil)!)
            }
            let ok = Data(#"{"text":"Заочне рішення та його перегляд"}"#.utf8)
            return (ok, HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }

        let recognizer = GroqWhisperRecognizer(fallback: local, secrets: store, transport: transport, health: CloudSTTHealth())
        let audio = EnergyVADTests.tone(ms: 900, amplitude: 0.12)
        let res = try recognizer.transcribe(audio, language: "uk", prompt: longPrompt, reducedContext: false)
        #expect(res.isCloud == true)
        #expect(res.text == "Заочне рішення та його перегляд")
        #expect(seen.list == ["whisper-large-v3", "whisper-large-v3-turbo"])
        #expect(seen.maxPromptUTF8 > 200 && seen.maxPromptUTF8 <= GroqWhisperRecognizer.maxPromptUTF8Bytes)
        #expect(local.transcribeCount == 0)

        // Самовосстановление при HTTP 400 на prompt: мгновенный повтор без prompt на том же ключе, без отката в локальный Whisper.
        let transport400 = StubTransport { req in
            let body = String(decoding: req.httpBody ?? Data(), as: UTF8.self)
            if body.contains("name=\"prompt\"") {
                return (Data("{}".utf8), HTTPURLResponse(url: req.url!, statusCode: 400, httpVersion: nil, headerFields: nil)!)
            }
            let ok = Data(#"{"text":"Ухвали суду"}"#.utf8)
            return (ok, HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        let rec400 = GroqWhisperRecognizer(fallback: local, secrets: store, transport: transport400, health: CloudSTTHealth())
        let healed = try rec400.transcribe(audio, language: "uk", prompt: "тест", reducedContext: false)
        #expect(healed.isCloud == true && healed.text == "Ухвали суду")
        #expect(local.transcribeCount == 0)
    }

    @Test("AC-02: Single cloud-decoded utterance skips duplicate redecode HTTP call (0 ms) and skips local 5-bit whisper_history overwrite")
    func singleCloudUtteranceSkipsDuplicateRedecodeAndLocalHistoryOverwrite() async throws {
        let store = InMemorySecretStore([.groq: "gsk_live"])
        let local = CountingLocalRecognizer()
        final class CloudCounter: @unchecked Sendable {
            private let lock = NSLock()
            private var n = 0
            func inc() -> Int { lock.withLock { n += 1; return n } }
            var value: Int { lock.withLock { n } }
        }
        let cloudCalls = CloudCounter()
        let transport = StubTransport { req in
            let idx = cloudCalls.inc()
            let payload = Data("{\"text\":\"Хід номер \(idx)\"}".utf8)
            return (payload, HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        let recognizer = GroqWhisperRecognizer(fallback: local, secrets: store, transport: transport, health: CloudSTTHealth())
        let buffer = AudioRingBuffer(seconds: 30)
        let sink = EventSink()
        var cfg = StreamingTranscriber.Config()
        cfg.partialInterval = 60
        let t = StreamingTranscriber(recognizer: recognizer, buffer: buffer, config: cfg) { sink.add($0) }
        t.setLanguage("uk")

        func feed(_ samples: [Float]) {
            var i = 0
            while i < samples.count {
                let part = Array(samples[i..<min(i + 320, samples.count)])
                buffer.append(part)
                t.process(part)
                i += 320
            }
        }
        feed(EnergyVADTests.noise(ms: 300, amplitude: 0.001))
        feed(EnergyVADTests.tone(ms: 1_200, amplitude: 0.25))
        feed(EnergyVADTests.noise(ms: 650, amplitude: 0.001))

        #expect(await sink.waitFor { $0.contains { if case .final = $0 { true } else { false } } })
        #expect(cloudCalls.value == 1)

        // Одиночная облачная фраза: redecodeQuestion мгновенно возвращает уже готовый текст без второго HTTP-вызова.
        let redecoded = await t.redecodeQuestion(utterances: [1], turn: 1, provisional: "Хід номер 1", release: true)
        #expect(redecoded?.text == "Хід номер 1")
        #expect(redecoded?.decodeMs == 0)
        #expect(redecoded?.isCloud == true)
        #expect(cloudCalls.value == 1)

        // Фоновый проход локального 5-битного Whisper не запускается для облачной реплики.
        t.submitHistoryPass(utterances: [1], turn: 1, text: "Хід номер 1")
        try? await Task.sleep(for: .milliseconds(120))
        #expect(local.reviseCount == 0)
        #expect(t.historyPassStats.started == 0 && t.historyPassStats.applied == 0)
    }

    @Test("AC-03: Full-bank RecognitionVocabulary covers late cards (#85 of 90), SessionConfig.subject, and LiveSessionVocabulary topics")
    func fullBankVocabularyCoversCard85SessionSubjectAndLiveSessionTopics() throws {
        var cards: [BankCard] = []
        for i in 1...90 {
            let term: String
            switch i {
            case 85: term = "апеляційне-оскарження"
            case 88: term = "зустрічне-забезпечення"
            default: term = "загальне-поняття-\(i % 12)"
            }
            cards.append(BankCard(
                id: "q-\(i)",
                questions: ["Розкажіть, будь ласка, що ви знаєте про \(term) у правовій системі?"],
                answer: "Визначення терміна \(term)."
            ))
        }
        let live = LiveSessionVocabulary()
        live.reset(subject: "Цивільний процес")
        live.recordTopic("**Судові ухвали**")
        let snap = live.snapshot()

        let prompt = RecognitionVocabulary.prompt(
            cards: cards,
            materials: ["Касаційна скарга подається безпосередньо до суду касаційної інстанції. Касаційна скарга має вимоги."],
            sessionSubject: snap.subject,
            recentTopics: snap.recentTopics,
            language: "uk"
        )
        #expect(prompt.count <= 360)
        #expect(GroqWhisperRecognizer.clipPromptToWhisperBudget(prompt).utf8.count <= GroqWhisperRecognizer.maxPromptUTF8Bytes)
        #expect(prompt.contains("Цивільний процес"))
        #expect(prompt.contains("Судові ухвали"))
        #expect(prompt.contains("апеляційне-оскарження"))
        #expect(prompt.contains("зустрічне-забезпечення"))

        // Проверка сериализации и сохранения `subject` в `defaultsForNext()`.
        var cfg = SessionConfig()
        cfg.type = .exam
        cfg.subject = "Цивільне та процесуальне право"
        cfg.company = "Вимкнено"
        let encoded = try JSONEncoder().encode(cfg)
        let decoded = try JSONDecoder().decode(SessionConfig.self, from: encoded)
        #expect(decoded.subject == "Цивільне та процесуальне право")
        #expect(decoded.defaultsForNext().subject == "Цивільне та процесуальне право")
        #expect(decoded.defaultsForNext().company.isEmpty)
    }

    @Test("AC-04: FollowUpDetector.isExamFollowUp starts a new ticket on standalone 2–7 word nominal topics while keeping short interruptions")
    func examFollowUpDetectorStartsNewTicketOnStandaloneNominalTopics() {
        let standaloneTickets = [
            "Ухвали суду.",
            "Ціна позову.",
            "Позовна давність.",
            "Заочне рішення та його перегляд.",
            "Звучне рішення та його прагляд.",
            "Повноваження суду апеляційної інстанції.",
            "Судові рішення та їх види.",
            "Порядок розгляду цивільних справ.",
            "Зустрічне забезпечення позову.",
            "Які бувають принципи судочинства?",
            "Ще таки юридична особа.",
        ]
        for ticket in standaloneTickets {
            #expect(FollowUpDetector.isExamFollowUp(ticket) == false, "Expected NEW ticket for: \(ticket)")
        }

        let genuineFollowUps = [
            "А винятки?",
            "Яка стаття?",
            "Строки?",
            "Повноваження?",
            "Яка форма?",
            "Коли подається?",
            "Чи оскаржується?",
            "А оскарження?",
            "Чому саме так?",
            "А в цьому випадку?",
            "Назвіть їх.",
        ]
        for fu in genuineFollowUps {
            #expect(FollowUpDetector.isExamFollowUp(fu) == true, "Expected FOLLOW-UP for: \(fu)")
        }
    }

    @Test("AC-05: PromptBuilder enforces phonetic reconstruction, compound ticket coverage, RAG score gating, and compact Cyrillic token budget")
    func promptBuilderPhoneticReconstructionCompoundTicketAndCompactCyrillicBudget() {
        let noisyCards = [
            CardScore(card: BankCard(id: "relevant", questions: ["Що таке заочне рішення?"], answer: "Ухвалюється за відсутності відповідача."), score: 0.71),
            CardScore(card: BankCard(id: "unrelated-1", questions: ["Що таке спадкування?"], answer: "Перехід прав та обов'язків."), score: 0.54),
            CardScore(card: BankCard(id: "unrelated-2", questions: ["Договір підряду"], answer: "Виконання робіт."), score: 0.49),
        ]
        let mixedMaterials = [
            MaterialHit(source: "cpk.md", text: "Зустрічне забезпечення застосовується судом одночасно із забезпеченням позову.", score: 0.61),
            MaterialHit(source: "noise.md", text: "Непов'язаний фрагмент з низькою схожістю.", score: 0.45),
        ]
        let memory = MemoryContext(
            recent: (1...4).map {
                .init(minutesAgo: $0, question: "Попереднє питання \($0)", answer: "",
                      shownHint: "**Тема \($0)**\n" + String(repeating: "Довгий текст попередньої відповіді. ", count: 10))
            },
            earlier: [.init(minutesAgo: 20, question: "Старе питання", answer: "Стара відповідь")]
        )
        let session = SessionPrompt(type: .exam, subject: "Цивільне процесуальне право")
        let req = PromptBuilder.hintRequest(
            question: "Ціна посту – документи до позовної заяви.",
            transcript: (1...6).map { "Репліка співрозмовника номер \($0)" },
            cards: noisyCards,
            baseCard: nil,
            profile: Profile(name: "Exam"),
            redactPII: true,
            answerLanguage: "uk",
            memory: memory,
            materials: mixedMaterials,
            session: session,
            followUp: FollowUpContext(isFollowUp: false, transcriptUnclear: true)
        )
        #expect(req.system.contains("Phonetic & domain ASR reconstruction"))
        #expect(req.system.contains("Compound / multi-part tickets"))
        #expect(req.system.contains("<session_subject>Цивільне процесуальне право</session_subject>"))
        #expect(!req.system.contains("⚠️"))

        let user = req.messages[0].text
        #expect(!user.contains("<stt_warning>"))
        #expect(user.contains("id=\"relevant\""))
        #expect(!user.contains("id=\"unrelated-1\""))
        #expect(!user.contains("id=\"unrelated-2\""))
        #expect(user.contains("cpk.md"))
        #expect(!user.contains("noise.md"))
        #expect(!user.contains("<earlier_in_interview>"))
        #expect(!user.contains("Репліка співрозмовника номер 2"))
        #expect(user.contains("Репліка співрозмовника номер 6"))

        // Даже со всеми блоками украинский экзаменационный запрос компактный (~1 800–2 100 токенов).
        #expect(user.count < 3_900)
        #expect(req.system.count + user.count < 9_200)  // COPILOT-35 P-06: +~0.45k chars of citation rule + reminder (was 8_400); COPILOT-39 +~280 misheard-question note (was 8_900)
    }

    @Test("AC-05: ReconstructedHeading extracts standalone bold headings and refineRoot updates card title & follow-up rootTitle")
    func reconstructedHeadingExtractsStandaloneBoldTitlesAndUpdatesHistory() {
        let streamed = "**Заочне рішення та його перегляд**\nЗаочне рішення ухвалюється судом у разі неявки відповідача."
        #expect(ReconstructedHeading.extract(from: streamed, requireNewline: true) == "Заочне рішення та його перегляд")
        #expect(ReconstructedHeading.extract(from: "**Незавершений заголовок без переносу**", requireNewline: true) == nil)
        #expect(ReconstructedHeading.extract(from: "**Завершений без переносу**", requireNewline: false) == "Завершений без переносу")

        // Исключения: «—», «❓», инлайн-примеры и инлайн-выделения не считаются заголовком темы.
        #expect(ReconstructedHeading.extract(from: "—\n") == nil)
        #expect(ReconstructedHeading.extract(from: "❓ Що таке позов?\nВідповідь") == nil)
        #expect(ReconstructedHeading.extract(from: "**Приклад:** Позивач подав заяву про перегляд.\n- Пункт") == nil)
        #expect(ReconstructedHeading.extract(from: "**Так**, я працював із цією технологією.\n- Пункт") == nil)

        var history = AnswerHistory()
        let root = history.begin(question: "Звучне рішення та його прагляд.", turnID: 10, kind: .hint)
        let fu = history.begin(question: "А строки перегляду?", turnID: 11, kind: .hint,
                               rootEntryID: root.entry, rootTitle: history.entry(root.entry)?.title)
        history.refineRoot(entry: root.entry, question: "Заочне рішення та його перегляд")
        #expect(history.entry(root.entry)?.title == "Заочне рішення та його перегляд")
        #expect(history.entry(fu.entry)?.rootTitle == "Заочне рішення та його перегляд")
    }
}
