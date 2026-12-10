import Foundation
import Testing
@testable import CopilotCore

/// COPILOT-05: фильтр языка (R-05), словарь терминов (Q9), проверка речи перед распознаванием (R-02).
@Suite("Фильтр языка — COPILOT-05 R-05")
struct LanguageGateTests {
    let uk = LanguageGate(setting: .uk)
    let ru = LanguageGate(setting: .ru)
    let en = LanguageGate(setting: .en)
    let auto = LanguageGate(setting: .auto)

    @Test(arguments: [
        // S-02, AC-02: английские термины внутри фразы на выбранном языке сохраняются.
        "Как вы настраивали CI/CD и code review в GitLab?",
        "Розкажіть, як ви використовували Kubernetes і Docker у production.",
        "Какой у вас опыт с SwiftUI, Combine и async await?",
        "Чи працювали ви з REST API та GraphQL?",
        "Почему вы выбрали MVVM, а не VIPER?",
    ])
    func slavicPhrasesWithTermsPass(text: String) {
        for gate in [uk, ru, auto] {
            for channel in [LanguageGate.Channel.call, .mic, .allSystem] { #expect(gate.check(text, channel: channel) == .keep) }
        }
    }

    @Test func ukrainianAndRussianAreOneGroup() {
        // Q7: выбран украинский — русский проходит, и наоборот.
        #expect(uk.check("Расскажите о вашем последнем проекте.", channel: .mic) == .keep)
        #expect(ru.check("Розкажіть про ваш останній проєкт.", channel: .mic) == .keep)
    }

    @Test func foreignLanguageIsDropped() {
        // S-01: немецкий из ТВ — серым в любом канале.
        let de = "Heute Abend gibt es in den Nachrichten einen Bericht über das Wetter in Berlin."
        #expect(uk.check(de, channel: .mic) == .drop(language: "de"))
        #expect(uk.check(de, channel: .call) == .drop(language: "de"))
        #expect(auto.check(de, channel: .allSystem) == .drop(language: "de"))
        let fr = "Bonjour à tous, aujourd'hui nous allons parler de la météo et du sport."
        if case .drop = ru.check(fr, channel: .mic) {} else { Issue.record("французский должен отбрасываться") }
    }

    @Test func englishPhraseRulesDoNotDependOnChannel() {
        // COPILOT-16 R-01 (AC-02): целиком английская фраза при uk/ru отбрасывается в любом канале, включая звонок.
        let phrase = "Let's continue in English. Tell me about your last project."
        for channel in [LanguageGate.Channel.call, .mic, .allSystem] {
            #expect(ru.check(phrase, channel: channel) == .drop(language: "en"))
            #expect(uk.check(phrase, channel: channel) == .drop(language: "en"))
            // English и Auto — английский разрешён.
            #expect(en.check(phrase, channel: channel) == .keep)
            #expect(auto.check(phrase, channel: channel) == .keep)
        }
    }

    @Test func pseudoEnglishOnCallIsDropped() {
        // R-02: немецкая речь, распознанная как английские слова, в звонке отбрасывается тем же правилом.
        let text = "So we have a bit of the time and you can come with me."
        #expect(uk.check(text, channel: .call) == .drop(language: "en"))
        #expect(ru.check(text, channel: .call) == .drop(language: "en"))
    }

    @Test func termAndShortPhrasesPassOnCall() {
        // Правила терминов и коротких фраз остаются и в звонке.
        #expect(ru.check("Pull request and code review", channel: .call) == .keep)
        #expect(uk.check("Kubernetes Deployment", channel: .call) == .keep)
        #expect(uk.check("Yes, exactly.", channel: .call) == .keep)
        #expect(ru.check("Okay thanks", channel: .call) == .keep)
        #expect(ru.check("I really love watching football matches", channel: .call) == .drop(language: "en"))
    }

    @Test func shortEnglishTermPhrasesPassInMic() {
        // Q9: целиком английская фраза ≤ 4 слов из терминов — проходит.
        #expect(ru.check("Pull request and code review", channel: .mic) == .keep)
        #expect(uk.check("Yes, exactly.", channel: .mic) == .keep)
        #expect(ru.check("REST API", channel: .mic) == .keep)
        // Пятое слово или не-термин — уже обычная английская речь.
        #expect(ru.check("I really love watching football matches", channel: .mic) == .drop(language: "en"))
    }

    @Test func slavicSpeechIsDroppedWhenEnglishChosen() {
        #expect(en.check("Сегодня в новостях покажут погоду на завтра.", channel: .mic) == .drop(language: "uk/ru"))
        #expect(en.check("Сегодня в новостях покажут погоду на завтра.", channel: .call) == .drop(language: "uk/ru"))
    }

    @Test func shortUncertainPhrasesAreKept() {
        // R-05: короче 3 слов — не отбрасываем (лучше пропустить шум, чем потерять вопрос).
        #expect(en.check("Ну да", channel: .mic) == .keep)
        #expect(uk.check("Guten Tag", channel: .mic) == .keep)
        #expect(uk.check("", channel: .mic) == .keep)
    }

    @Test func dictionaryLearnsTermsFromProfile() {
        var terms = TermDictionary()
        #expect(!terms.allTerms(["supercoolframework"]))
        terms.add(texts: ["Опыт: SuperCoolFramework, VIPER, Alamofire"])
        #expect(terms.allTerms(["supercoolframework", "alamofire"]))
        let gate = LanguageGate(setting: .ru, terms: terms)
        #expect(gate.check("SuperCoolFramework with Alamofire", channel: .mic) == .keep)
    }
}

@Suite("Ответ по отфильтрованной реплике — COPILOT-05 S-08")
struct FilteredTurnTests {
    @Test func forceTextFiresForcedTurn() {
        var d = TurnDetector()
        d.phraseFinal("Как вы тестируете код?", speechEnd: 1000)
        let turn = d.forceText("Let's continue in English, please.", at: 5000)
        #expect(turn.text == "Let's continue in English, please." && turn.forced)
        #expect(d.pendingText.isEmpty)
    }
}

@Suite("Проверка речи перед распознаванием — COPILOT-05 R-02")
struct SpeechGateTests {
    @Test func rejectedUtteranceIsDiscardedWithoutRecognition() async {
        let buffer = AudioRingBuffer(seconds: 30)
        let fake = FakeRecognizer()
        let sink = EventSink()
        var config = StreamingTranscriber.Config()
        config.partialInterval = 10   // без частичных прогонов: считаем только итог
        let t = StreamingTranscriber(recognizer: fake, buffer: buffer, config: config) { sink.add($0) }
        t.setLanguage("uk")
        t.setSpeechGate { _ in false }
        for chunk in [EnergyVADTests.noise(ms: 300, amplitude: 0.001), EnergyVADTests.tone(ms: 1500, amplitude: 0.3),
                      EnergyVADTests.noise(ms: 700, amplitude: 0.001)] {
            var i = 0
            while i < chunk.count {
                let part = Array(chunk[i..<min(i + 320, chunk.count)])
                buffer.append(part)
                t.process(part)
                i += 320
            }
        }
        #expect(await sink.waitFor { $0.contains { if case .discarded = $0 { true } else { false } } })
        #expect(!sink.events.contains { if case .final = $0 { true } else { false } })
        #expect(fake.transcribeCalls.isEmpty)
    }

    @Test func sileroSeparatesSpeechFromSilenceWhenInstalled() throws {
        guard SileroSpeechGate.isInstalled(in: AppPaths.models) else { return } // модель не установлена — проверка в eval `filter`
        let gate = try SileroSpeechGate.load(from: AppPaths.models)
        let silence = [Float](repeating: 0, count: 16_000 * 2)
        #expect(gate.speechProbability(silence) < 0.5)
        let speechURL = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("evals/audio/ru-about-me.wav")
        let speech = try AudioFileReader.read16kMono(speechURL)
        #expect(gate.speechProbability(speech) >= 0.5)
    }
}

@Suite("Микрофон: шум комнаты и выдумки Whisper — COPILOT-05, живой лог 2026-10-23")
struct MicrophoneNoiseTests {
    /// Постоянный шум у микрофона −50 dBFS (комната). COPILOT-29 R-02: абсолютный пол −55 dBFS пропускает бормотание
    /// −43…−50 dBFS, а постоянный фон отсекает адаптивный порог «шум + 10 дБ», когда шум заполнил окно оценки (3 с).
    @Test func steadyRoomNoiseIsRejectedByAdaptiveFloorWithMicrophoneThreshold() {
        // Амплитуда ~0,0045 ≈ −47 dBFS по пику, RMS ≈ −50 dBFS: уровень шума комнаты из лога (−46…−58).
        let room = EnergyVADTests.tone(ms: 4000, amplitude: 0.0045)
        var micVAD = EnergyVAD(config: StreamingTranscriber.microphoneVAD)
        _ = micVAD.process(room)
        // Фон длится дольше окна шума: он больше не речь.
        #expect(!micVAD.process(EnergyVADTests.tone(ms: 1500, amplitude: 0.0045)).contains(true))
        // Голос рядом с микрофоном (−25…−30 dBFS) по-прежнему речь.
        #expect(micVAD.process(EnergyVADTests.tone(ms: 1000, amplitude: 0.05)).contains(true))
    }

    @Test func whisperHallucinationsAreDroppedOnlyWhenShort() {
        #expect(HallucinationFilter.isLikely("Дякую!", audioSeconds: 0.9))
        #expect(HallucinationFilter.isLikely("  Спасибо за просмотр. ", audioSeconds: 1.5))
        #expect(HallucinationFilter.isLikely("Thank you.", audioSeconds: 0.7))
        #expect(HallucinationFilter.isLikely("Продолжение следует...", audioSeconds: 2))
        // Длинная реплика или «спасибо» внутри фразы — настоящая речь.
        #expect(!HallucinationFilter.isLikely("Дякую!", audioSeconds: 3.5))
        #expect(!HallucinationFilter.isLikely("Спасибо, а теперь расскажите о себе", audioSeconds: 2))
        #expect(!HallucinationFilter.isLikely("", audioSeconds: 0.5))
    }

    /// COPILOT-31 retest: концовки роликов из нескольких слов приходили от Groq на отрезках 6,0 и 7,8 с —
    /// длиннее 2,5 с и порога «тихий короткий». Такую фразу целиком отбрасываем при любой длине.
    @Test func multiWordOutroIsDroppedOnLongClips() {
        #expect(HallucinationFilter.isLikely("Дякую за перегляд!", audioSeconds: 7.79))
        #expect(HallucinationFilter.isLikely("Дякую за перегляд!", audioSeconds: 6.01))
        #expect(HallucinationFilter.isLikely("Спасибо за просмотр.", audioSeconds: 12))
        #expect(HallucinationFilter.isLikely("Thanks for watching!", audioSeconds: 9))
        #expect(HallucinationFilter.isLikely("Продовження буде...", audioSeconds: 5))
        #expect(HallucinationFilter.isLikely("Підписуйтесь на канал", audioSeconds: 4))
        // Одно слово благодарности на длинном отрезке и вопрос, где фраза только часть, — речь.
        #expect(!HallucinationFilter.isLikely("Дякую!", audioSeconds: 7.79))
        #expect(!HallucinationFilter.isLikely("Thank you.", audioSeconds: 4))
        #expect(!HallucinationFilter.isLikely("Дякую за перегляд, а тепер скажіть, що таке позовна давність?", audioSeconds: 7.79))
        #expect(!HallucinationFilter.isLikely("Дякую за увагу до деталей: назвіть строки позовної давності", audioSeconds: 6))
    }

    /// COPILOT-31 retest 4: «увага на екран» — фраза-заполнитель трёх ретестов (1,1–2,2 с, не тихая), никогда не вопрос.
    @Test func attentionOnScreenFillerIsDroppedAtAnyLength() {
        for text in ["Увага на екран!", "увага на екран", "Внимание на экран.", "Внимание на экран!"] {
            for seconds in [1.13, 2.17, 6.0] {
                #expect(HallucinationFilter.isLikely(text, audioSeconds: seconds), "\(text) \(seconds)")
            }
        }
        #expect(!HallucinationFilter.isLikely("Увага на екран: що таке сервітут?", audioSeconds: 3))
        #expect(!HallucinationFilter.isLikely("Що видно на екрані?", audioSeconds: 2))
        #expect(!HallucinationFilter.isLikely("Увага", audioSeconds: 1))
    }

    /// COPILOT-45: на фоновой речи чужого языка Whisper пишет «конец брифинга»; фраза целиком — выдумка при любой длине.
    @Test func inventedBriefingClosingIsDroppedAtAnyLength() {
        for text in ["Кінець брифінгу.", "кінець брифінгу", "Кінець брифінґу!", "Конец брифинга.", "End of briefing.",
                     "End of the briefing", "Кінець брифінгу. Кінець брифінгу.", "Дякую за перегляд. Кінець брифінгу."] {
            for seconds in [0.9, 4.0, 12.0] {
                #expect(HallucinationFilter.isLikely(text, audioSeconds: seconds), "\(text) \(seconds)")
            }
        }
        // Настоящая фраза, где эти слова только часть, — речь.
        for text in ["Кінець брифінгу ми перенесли на п'ятницю.", "Що ви скажете в кінці брифінгу?",
                     "Кінець брифінгу. А тепер поясніть строки позовної давності.", "Конец брифинга был скомкан",
                     "At the end of the briefing we agreed on the budget.", "Брифінг"] {
            #expect(!HallucinationFilter.isLikely(text, audioSeconds: 2), "\(text)")
        }
    }

    /// COPILOT-31 retest 4: первый клип сессии (852 мс) Groq расшифровал одной точкой — итог без букв и цифр не речь.
    @Test func punctuationOnlyTextIsDropped() {
        for text in [".", "...", "…", "?", "!", " . ", "-", "—", "?!", "*"] {
            #expect(HallucinationFilter.isLikely(text, audioSeconds: 0.85), "\(text)")
            #expect(HallucinationFilter.isLikely(text, audioSeconds: 5), "\(text)")
        }
        #expect(!HallucinationFilter.isLikely("", audioSeconds: 0.85))      // пустой текст отсекается раньше
        for text in ["2?", "1990", "5.", "Ні.", "А?", "№ 3?"] {
            #expect(!HallucinationFilter.isLikely(text, audioSeconds: 0.85), "\(text)")
        }
    }

    /// COPILOT-31 retest 2: одиночное «спасибо» (4,95 и 5,25 с) и пометка смеха (3,0 с) прошли порог 2,5 с, но Groq
    /// сам пометил их неуверенными. С флагом неуверенности такие реплики отбрасываются при любой длине.
    @Test func lowConfidenceFillerIsDroppedAtAnyLength() {
        #expect(HallucinationFilter.isLikely("Дякую!", audioSeconds: 4.95, lowConfidence: true))
        #expect(HallucinationFilter.isLikely("Дякую!", audioSeconds: 5.25, lowConfidence: true))
        #expect(HallucinationFilter.isLikely("Сміх", audioSeconds: 3.01, lowConfidence: true))
        #expect(HallucinationFilter.isLikely("Thank you.", audioSeconds: 6, lowConfidence: true))
        // Уверенная расшифровка — прежний порог 2,5 с.
        #expect(!HallucinationFilter.isLikely("Дякую!", audioSeconds: 4.95))
        #expect(!HallucinationFilter.isLikely("Сміх", audioSeconds: 3.01, lowConfidence: false))
        // Неуверенный настоящий вопрос не трогаем.
        #expect(!HallucinationFilter.isLikely("Дякую, а що таке позовна давність?", audioSeconds: 4.95, lowConfidence: true))
        #expect(!HallucinationFilter.isLikely("А в чому полягає його суть?", audioSeconds: 3, lowConfidence: true))
    }
}

@Suite("Отпечаток голоса — COPILOT-05 R-03")
struct VoicePrintTests {
    @Test func savesLoadsAndDeletesWithoutAudio() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("voice-\(UUID().uuidString)/owner.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let print = VoicePrint(embedding: [0.6, 0.8], speechSeconds: 21, selfSimilarityMin: 0.9)
        try print.save(to: url)
        #expect(VoicePrint.load(from: url) == print)
        let json = try String(contentsOf: url, encoding: .utf8)
        #expect(!json.contains("samples") && !json.contains("audio"))   // звук образца не хранится
        VoicePrint.delete(at: url)
        #expect(VoicePrint.load(from: url) == nil)
    }

    @Test func personalThresholdFollowsSelfSimilarityWithinLimits() {
        #expect(VoicePrint(embedding: [1], speechSeconds: 20, selfSimilarityMin: 0.98).recommendedThreshold == 0.85)
        #expect(abs(VoicePrint(embedding: [1], speechSeconds: 20, selfSimilarityMin: 0.80).recommendedThreshold - 0.72) < 0.001)
        #expect(VoicePrint(embedding: [1], speechSeconds: 20, selfSimilarityMin: 0.50).recommendedThreshold == 0.55)
    }

    @Test func oldFileWithoutCalibrationStillLoads() throws {
        let json = #"{"embedding":[1,0],"createdAt":0,"speechSeconds":12}"#
        let print = try JSONDecoder().decode(VoicePrint.self, from: Data(json.utf8))
        #expect(print.selfSimilarityMin == 1 && print.recommendedThreshold == 0.85)
    }

    @Test func gateBoxIsSilentWhenInactiveOrWithoutPrint() {
        let box = VoiceGateBox()
        #expect(box.check([Float](repeating: 0.1, count: 32_000)) == nil)
        box.update { $0.active = true }
        #expect(box.check([Float](repeating: 0.1, count: 32_000)) == nil)   // нет модели и образца — не отбрасываем
    }

    @Test func foreignVoiceReplacesFinal() async {
        let buffer = AudioRingBuffer(seconds: 30)
        let fake = FakeRecognizer()
        let sink = EventSink()
        var config = StreamingTranscriber.Config()
        config.partialInterval = 10
        let t = StreamingTranscriber(recognizer: fake, buffer: buffer, config: config) { sink.add($0) }
        t.setLanguage("uk")
        t.setVoiceGate { _ in VoiceVerdict(similarity: 0.41, accepted: false) }
        for chunk in [EnergyVADTests.noise(ms: 300, amplitude: 0.001), EnergyVADTests.tone(ms: 1500, amplitude: 0.3),
                      EnergyVADTests.noise(ms: 700, amplitude: 0.001)] {
            var i = 0
            while i < chunk.count {
                let part = Array(chunk[i..<min(i + 320, chunk.count)])
                buffer.append(part)
                t.process(part)
                i += 320
            }
        }
        #expect(await sink.waitFor { $0.contains { if case .foreignVoice(_, "привіт", 0.41, _) = $0 { true } else { false } } })
        #expect(!sink.events.contains { if case .final = $0 { true } else { false } })
    }

    @Test func campPlusSeparatesOwnerFromOtherVoiceWhenInstalled() throws {
        guard VoiceEmbedder.isInstalled(in: AppPaths.models) else { return } // модель не установлена — проверка в eval `voice`
        let embedder = try VoiceEmbedder.load(from: AppPaths.models)
        let audio = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("evals/audio")
        func read(_ name: String) throws -> [Float] { try AudioFileReader.read16kMono(audio.appendingPathComponent(name)) }
        // Milena: образец из двух фраз; своя третья фраза против Samantha.
        let sample = try read("ru-about-me.wav") + read("ru-weakness.wav") + read("test-call/ru-negation.wav")
        let print = try #require(embedder.makePrint(from: sample))
        let own = try #require(embedder.similarity(of: read("test-call/ru-technical.wav"), to: print))
        let other = try #require(embedder.similarity(of: read("en-why-company.wav"), to: print))
        #expect(own > other + 0.1)
    }
}

@Suite("Шумоподавление микрофона — COPILOT-05 R-04")
struct EnhancerTests {
    @Test func offByDefaultAfterMeasurement() {
        #expect(!AppSettings().micNoiseSuppression)   // eval enhance: с LocalVQE ошибок больше
        #expect(EnhancerBox().enhance([0.1, 0.2]) == nil)
    }

    @Test func enhancedAudioGoesToRecognizer() async {
        let buffer = AudioRingBuffer(seconds: 30)
        let fake = FakeRecognizer()
        let sink = EventSink()
        var config = StreamingTranscriber.Config()
        config.partialInterval = 10
        let t = StreamingTranscriber(recognizer: fake, buffer: buffer, config: config) { sink.add($0) }
        t.setLanguage("uk")
        t.setAudioEnhancer { samples in samples.map { $0 * 0.5 } }   // «очистка» вдвое тише — видно по пику
        for chunk in [EnergyVADTests.noise(ms: 300, amplitude: 0.001), EnergyVADTests.tone(ms: 1500, amplitude: 0.3),
                      EnergyVADTests.noise(ms: 700, amplitude: 0.001)] {
            var i = 0
            while i < chunk.count {
                let part = Array(chunk[i..<min(i + 320, chunk.count)])
                buffer.append(part)
                t.process(part)
                i += 320
            }
        }
        #expect(await sink.waitFor { $0.contains { if case .final = $0 { true } else { false } } })
        // Распознаватель получил очищенный звук: пик 0,15 вместо исходных 0,3.
        let peak = fake.transcribeCalls.last?.peak ?? 0
        #expect(peak > 0.14 && peak < 0.16)
    }
}

@Suite("Канал речи владельца — COPILOT-05 R-07")
struct OwnerChannelTests {
    /// Распознаватель, который всегда просит уточнение (как HybridRecognizer).
    final class RevisingRecognizer: SpeechRecognizer, @unchecked Sendable {
        var nativeMultilingual: Bool { true }
        func transcribe(_ samples: [Float], language: String?, prompt: String?, reducedContext: Bool) throws -> Transcription {
            Transcription(text: "я работал в банке", language: "ru", languageProbabilities: [:], audioSeconds: 1, elapsedMs: 1, noSpeechProbability: 0)
        }
        func detectLanguage(_ samples: [Float]) throws -> (String, [String: Float]) { ("ru", [:]) }
        func cancel() {}
        func revisionNeeded(_ first: Transcription, language: String?) -> Bool { true }
        func revise(_ samples: [Float], language: String?, prompt: String?) throws -> Transcription? { nil }
        func cancelRevision() {}
    }
}

/// COPILOT-37 R-18: чужая речь под подсказкой uk/ru приходит «числовым мусором» — такая фраза отбрасывается,
/// а настоящие фразы (с кириллицей, термины с версиями) остаются.
@Suite("Фильтр языка: числовой мусор — COPILOT-37 R-18")
struct NumericNoiseTests {
    @Test(arguments: ["80%, 60-1.", "Der 20-80-20.", "200, 12, 12, 4.", "1-2-20--"])
    func numbersInsteadOfWordsAreDropped(text: String) {
        for setting in [RecognitionLanguage.uk, .ru, .auto, .en] {
            #expect(LanguageGate(setting: setting).check(text, channel: .allSystem) == .drop(language: "?"))
        }
    }

    @Test(arguments: [
        "Python 3.11 and Java 17",
        "Расскажите про 3 проекта за 2 года и 5 ролей",
        "Нас 3, 5, 8 человек",
        "20 80",
        "Сколько будет 2 плюс 2",
        "Спасибо за 2024, 2025 и 2026 годы",
    ])
    func realPhrasesStay(text: String) {
        for setting in [RecognitionLanguage.uk, .ru, .auto] {
            #expect(LanguageGate(setting: setting).check(text, channel: .allSystem) == .keep)
        }
    }
}
