import Foundation

/// События распознавания речи собеседника (R-03).
public enum TranscriptEvent: Sendable, Equatable {
    /// Собеседник начал говорить (новая реплика).
    case speechStarted(utterance: Int)
    /// Собеседник замолчал (VAD); `at` — момент конца речи (`DispatchTime.uptimeNanoseconds`). Текст придёт в `final`.
    case speechEnded(utterance: Int, at: UInt64)
    /// Промежуточный текст текущей реплики (обновляется, пока человек говорит).
    case partial(utterance: Int, text: String)
    /// Итоговый текст реплики после паузы. `phraseEnd` — момент окончания речи, `emittedAt` — момент выдачи текста
    /// (оба — `DispatchTime.uptimeNanoseconds`); разница — метрика AC-01.
    case final(utterance: Int, text: String, language: String, phraseEnd: UInt64, emittedAt: UInt64)
    /// Реплика без текста (шум, тишина, ошибка распознавания): её итога ждать не нужно (R-38).
    case discarded(utterance: Int, phraseEnd: UInt64)
    /// Реплика сказана не владельцем (отпечаток голоса, COPILOT-05 R-03): вместо `final`, показывается серым.
    case foreignVoice(utterance: Int, text: String, similarity: Float, phraseEnd: UInt64)
    /// Кто сказал реплику — режим «Репетиция с собеседником» (`VoiceVerdict.routeBySpeaker`): `owner` — голос владельца,
    /// иначе чужой. Приходит до `final` этой реплики, только если проверка голоса дала вердикт.
    case speaker(utterance: Int, owner: Bool, similarity: Float)
}

/// Потоковое распознавание: VAD режет поток собеседника на реплики, пока человек говорит — частичный текст,
/// после паузы — итоговый (R-03). Звук только в памяти (R-04).
///
/// Язык: если задан — используется он; если Auto — определяется во время речи (с 1,2 с реплики).
/// Детектор whisper small путает украинский с русским (замер P-04: uk-фраза → ru 0,70–0,83), поэтому при выборе
/// между uk и ru фрагмент распознаётся на обоих языках и сравнивается средняя вероятность токенов. На коротком
/// звуке (≈2 с) сравнение тоже ошибается (живой замер P-05: 0,29 против 0,67 не в пользу верного uk), а с 3,5 с —
/// стабильно верно; поэтому сравнение повторяется по мере роста реплики (до 8 с) и решает самое длинное.
/// При почти равных вероятностях (< 0,02) берётся язык прошлой реплики. Уточнение прерывается, как только
/// фраза закончилась: итог распознаётся с уже известным языком (ADR-0001, AC-01).
public final class StreamingTranscriber: @unchecked Sendable {
    public struct Config: Sendable {
        /// Как часто обновлять частичный текст, с.
        public var partialInterval: Double = 0.8
        /// Итог использует полный контекст; частичный текст остаётся быстрым.
        public var finalReducedContext = false
        /// COPILOT-32 R-14: cut nonverbal windows (cough, breath, laughter…) out of the audio before a partial or final
        /// decode; an all-nonverbal segment is dropped (`filtered reason=nonverbal`).
        public var filterVocalNoise = false
        /// COPILOT-32 R-16 (candidate): after a cloud final of ≥ 2 words, decode the same audio locally (Parakeet, the
        /// partial path); if it hears nothing or one short word, drop the final (`filtered reason=disagree`).
        public var parakeetAgreement = false
        /// С какой длины реплики определять язык, с.
        public var languageDetectAfter: Double = 1.2
        /// Уточнять язык, пока уверенность ниже порога, каждые `languageRefineStep` с звука, но не дольше `languageRefineUntil`.
        public var languageConfidence: Float = 0.9
        public var languageRefineStep: Double = 1.0
        public var languageRefineUntil: Double = 8
        /// Закреплять язык разговора после двух уверенных реплик и пропускать детектор (~1,5 с на medium, не прерывается).
        /// Собеседование обычно идёт на одном языке; при смене языка уверенность падает и закрепление снимается.
        /// Если язык известен заранее, надёжнее выбрать его в меню Language.
        public var stickyLanguage = true
        /// При разнице вероятностей uk/ru меньше этой — берётся язык прошлой реплики.
        public var ukRuTie: Float = 0.02
        /// Сколько звука брать до начала речи (VAD срабатывает с задержкой «атаки»), с.
        public var preRoll: Double = 0.3
        /// COPILOT-15 R-14, вариант B (по умолчанию выключен): вопрос хода ждёт Whisper turbo целиком.
        public var hintWaitsForWhisper = false
        /// Предельная длина реплики: whisper работает окнами по 30 с, буфер — 30 с (R-04).
        public var maxUtterance: Double = 25
        /// VAD собеседника: звук Meet бывает очень тихим (живой созвон H-4: речь −47…−53 dBFS при фоне −85…−90),
        /// поэтому абсолютный порог ниже, чем по умолчанию, а основную работу делает порог «шум + 10 дБ».
        public var vad: EnergyVAD.Config = {
            var c = EnergyVAD.Config()
            c.minSpeechDB = -62
            c.hangoverMs = 350
            return c
        }()

        public init() {}
    }

    private let recognizer: SpeechRecognizer
    private let config: Config
    private let onEvent: @Sendable (TranscriptEvent) -> Void
    private let buffer: AudioRingBuffer
    private let work = DispatchQueue(label: "com.itmax04.interviewcopilot.stt", qos: .userInitiated)
    private let lock = NSLock()
    /// Границы и звук закрытых фраз: из них строится звук хода для повторного распознавания (COPILOT-15 R-02).
    public let questionRanges = QuestionAudioRange()
    private var redecoderWaitsForWhisper: Bool?
    private var redecoderBudget: Double?
    private var redecoderStore: QuestionRedecoder?
    private var redecoder: QuestionRedecoder {
        lock.withLock {
            if let r = redecoderStore { return r }
            let r = QuestionRedecoder(recognizer: recognizer, config: QuestionRedecoder.Config(
                waitsForWhisper: redecoderWaitsForWhisper ?? config.hintWaitsForWhisper,
                whisperBudget: redecoderBudget ?? QuestionRedecoder.Config.whisperBudget))
            redecoderStore = r
            return r
        }
    }

    /// COPILOT-17 R-09: звук итогового вопроса хода (только канал собеседника): (звук, ход, мс распознавания, язык).
    private var questionAudioSink: (@Sendable (QuestionAudio, Int, Int, String) -> Void)?
    public func setQuestionAudioSink(_ sink: (@Sendable (QuestionAudio, Int, Int, String) -> Void)?) {
        lock.withLock { questionAudioSink = sink }
    }

    /// COPILOT-32 R-12: звук сегментов, которые конвейер отбросил (`filtered reason=…`), и мусорных итогов — для стенда.
    private var discardedAudioSink: (@Sendable (DiscardedAudio) -> Void)?
    public func setDiscardedAudioSink(_ sink: (@Sendable (DiscardedAudio) -> Void)?) {
        lock.withLock { discardedAudioSink = sink }
    }

    /// Мусорный итог, отброшенный после распознавания (например, фильтр языка): звук фразы — в `discardedAudioSink`.
    public func reportJunkFinal(utterance u: Int, reason: String) {
        guard let sink = lock.withLock({ discardedAudioSink }),
              let audio = questionRanges.audio(for: [u], ring: buffer) else { return }
        sink(DiscardedAudio(utterance: u, reason: reason, samples: audio.samples))
    }

    private func reportDiscarded(_ u: Int, reason: String, audio: [Float], labels: [String]? = nil) {
        guard !audio.isEmpty, let sink = lock.withLock({ discardedAudioSink }) else { return }
        sink(DiscardedAudio(utterance: u, reason: reason, samples: audio, classifierLabels: labels))
    }

    /// COPILOT-32 R-14: window labels for `Config.filterVocalNoise` (SoundAnalysis by default; tests inject their own).
    private var vocalClassifier: @Sendable ([Float]) -> [VocalSound.Window]? = { VocalSound.windows($0) }
    public func setVocalClassifier(_ classify: @escaping @Sendable ([Float]) -> [VocalSound.Window]?) {
        lock.withLock { vocalClassifier = classify }
    }

    /// The same decision for partials and finals (R-15); nil when the classifier is off.
    private func vocalTrim(_ audio: [Float]) -> VocalSound.Trim? {
        guard config.filterVocalNoise, !audio.isEmpty else { return nil }
        let classify = lock.withLock { vocalClassifier }
        return VocalSound.trim(audio, classify: classify)
    }

    /// COPILOT-17 R-06: ожидание Whisper задаётся при старте сессии и не меняется посреди неё.
    public func setHintWaitsForWhisper(_ on: Bool, budget: Double? = nil) {
        lock.withLock { redecoderWaitsForWhisper = on; redecoderBudget = budget; redecoderStore = nil }
    }
    private var redecodeCache: [(utterances: [Int], waited: Bool, result: QuestionRedecode)] = []
    /// Звук последних вопросов для фонового прохода Whisper по истории (R-07): живёт дольше `release` хода, не больше трёх.
    private var historyAudio: [(utterances: [Int], audio: QuestionAudio, isCloud: Bool)] = []
    /// Фразы, уже распознанные облачным STT (COPILOT-28 R-03): для одиночной фразы не делаем второй холостой HTTP-вызов redecode и не перезаписываем локальным 5-битным Whisper.
    private var cloudFinals: [(utterance: Int, transcription: Transcription)] = []
    /// Идущие повторные распознавания по списку фраз (не больше четырёх); очищается на паузе вместе с эпохой.
    private var redecodeInFlight: [(id: UUID, utterances: [Int], waits: Bool, task: Task<QuestionRedecode?, Never>)] = []
    private var historyPass: HistoryPassScheduler!
    private var onHistoryText: (@Sendable (_ turn: Int, _ utterances: [Int], _ oldText: String, _ result: Transcription, _ audioSeconds: Double) -> Void)?

    // Состояние под lock.
    private var vad: EnergyVAD
    private var utterance = 0
    private var utteranceStart: Int64?
    private var language: String?           // настройка: nil = Auto
    private var utteranceLanguage: String?   // язык текущей реплики
    private var utteranceLanguageConfidence: Float = 0
    private var languageDetectedAtLength: Double = 0
    /// Текущая реплика славянская (детектор уже отработал) — дальше сравниваем только uk и ru, без детектора.
    private var utteranceSlavic = false
    private var lastLanguage: String?
    /// Язык разговора: после двух уверенных реплик подряд на одном языке определение языка пропускается
    /// (на модели medium детектор занимает ~1,5 с и задерживает итог), пока уверенность распознавания не упадёт.
    private var sessionLanguage: String?
    private var languageStreak: (code: String, count: Int)?
    private var utteranceUsesSessionLanguage = false
    private var lowConfidenceStreak = 0
    private var partialBusy = false
    /// Что сейчас распознаётся: прерывать можно только частичный прогон, итог чужой реплики — нельзя.
    private var runningPartial = false
    /// Номер «эпохи»: пауза увеличивает его, и итоги, поставленные в очередь до паузы, не выдаются (S-08).
    private var epoch = 0
    private var lastPartialAt: Int64 = 0
    private var paused = false

    public init(recognizer: SpeechRecognizer, buffer: AudioRingBuffer, config: Config = Config(),
                onEvent: @escaping @Sendable (TranscriptEvent) -> Void) {
        self.recognizer = recognizer
        self.buffer = buffer
        self.config = config
        self.onEvent = onEvent
        self.vad = EnergyVAD(config: config.vad)
        self.historyPass = HistoryPassScheduler(
            isBusy: { [weak self] in self?.lock.withLock { self?.utteranceStart != nil } ?? true },
            run: { [weak self] job in
                guard let self else { return nil }
                let target = job.language ?? HybridRecognizer.revisionLanguage(language: nil, text: job.oldText)
                return try? self.recognizer.revise(job.audio.samples, language: target, prompt: self.prompt(for: target))
            },
            apply: { [weak self] job, result in
                guard let handler = self?.lock.withLock({ self?.onHistoryText }) else { return }
                handler(job.turn, job.utterances, job.oldText, result, job.audio.seconds)
            })
    }

    /// Результат фонового прохода по истории: (номер хода, фразы части хода, текст части в памяти, уточнённый текст). Только память,
    /// история и отчёт; подсказку и ход он не меняет (COPILOT-15 R-07).
    public func setHistoryHandler(_ handler: (@Sendable (_ turn: Int, _ utterances: [Int], _ oldText: String, _ result: Transcription, _ audioSeconds: Double) -> Void)?) {
        lock.withLock { onHistoryText = handler }
    }

    /// После хода: поставить проход Whisper по звуку вопроса. Нет звука, фраза уже из облака или распознаватель не уточняет — ничего не делает.
    public func submitHistoryPass(utterances: [Int], turn: Int, text: String) {
        let (entry, language, allCloud) = lock.withLock {
            let hit = historyAudio.first { $0.utterances == utterances }
            let cloud = !utterances.isEmpty && utterances.allSatisfy { u in cloudFinals.contains { $0.utterance == u } }
            return (hit, self.language ?? self.lastLanguage, cloud)
        }
        guard let entry, !entry.isCloud, !allCloud else { return }
        let audio = entry.audio
        let probe = Transcription(text: text, language: language ?? "", languageProbabilities: [:], audioSeconds: audio.seconds,
                                  elapsedMs: 0, noSpeechProbability: 0)
        guard recognizer.revisionNeeded(probe, language: language) else { return }
        historyPass.submit(turn: turn, utterances: utterances, audio: audio, language: language, oldText: text)
    }

    public var historyPassStats: HistoryPassScheduler.Stats { historyPass.stats }

    /// Язык из настроек (R-03): "uk" / "ru" / "en" или nil — Auto.
    /// Подсказка распознаванию (initial prompt whisper) для языка: словарь из базы вопросов и предыдущие реплики.
    /// Помогает на терминах и именах при сжатом звуке созвона (H-4, решение владельца — вариант 1).
    public func setPromptProvider(_ provider: (@Sendable (String) -> String?)?) {
        lock.withLock { promptProvider = provider }
    }

    private var promptProvider: (@Sendable (String) -> String?)?

    /// Детектор для источника «Микрофон Mac» (COPILOT-05): шум комнаты у микрофона −46…−58 dBFS, голос рядом −25…−30 dBFS.
    /// Порог −62 dBFS (тихий звук Meet) открывал реплики на шуме, и Whisper превращал их в слова («Дякую!»).
    /// COPILOT-29 R-02: −45 dBFS резал бормотание и безударные окончания (−41…−48 dBFS в комнате −70 dBFS), поэтому
    /// абсолютный пол −55 dBFS, а над постоянным шумом комнаты порог поднимает адаптивный `noiseFloor + margin`.
    public static let microphoneVAD: EnergyVAD.Config = {
        var c = Config().vad
        c.minSpeechDB = -55
        return c
    }()

    /// Сменить детектор речи (источник звука сменился): незаконченная реплика отбрасывается.
    public func setVADConfig(_ vadConfig: EnergyVAD.Config, source: ResolvedAudioSource? = nil) {
        lock.withLock {
            vad = EnergyVAD(config: vadConfig)
            utteranceStart = nil
            if source == nil || source != calibratedSource {
                sourceSpeechLevel = SpeechLevelTracker()
            }
            calibratedSource = source
        }
    }

    /// Проверка «в реплике есть речь» перед распознаванием итога (COPILOT-05 R-02); nil — без проверки.
    public func setSpeechGate(_ gate: (@Sendable ([Float]) -> Bool)?) {
        guard let gate else { return setSpeechGate(withLevel: nil) }
        setSpeechGate(withLevel: { @Sendable samples, _ in gate(samples) })
    }

    /// То же с уровнем речи сессии (COPILOT-31 R-06): второй аргумент — `speechLevel.level` (nil — ещё не известен).
    public func setSpeechGate(withLevel gate: (@Sendable ([Float], Float?) -> Bool)?) {
        lock.withLock { speechGate = gate }
    }

    private var speechGate: (@Sendable ([Float], Float?) -> Bool)?

    /// COPILOT-31 R-05: уровень речи этого канала — медиана dBFS последних выданных итогов.
    private var calibratedSource: ResolvedAudioSource?
    private var sourceSpeechLevel = SpeechLevelTracker()
    public var speechLevel: SpeechLevelTracker { lock.withLock { sourceSpeechLevel } }

    public func resetSessionSpeechLevel() {
        lock.withLock { sourceSpeechLevel = SpeechLevelTracker() }
    }

    /// COPILOT-31 R-04: проверка «это речь» для серого partial (Silero `isSpeech`); nil — только правило «тихий короткий».
    public func setPartialSpeechCheck(_ check: (@Sendable ([Float]) -> Bool)?) {
        lock.withLock { partialSpeechCheck = check }
    }

    private var partialSpeechCheck: (@Sendable ([Float]) -> Bool)?
    /// Реплика, чей partial уже прошёл проверку речи: дальше её partial не проверяются.
    private var partialPassedUtterance: Int?

    /// COPILOT-31 R-04: показывать ли partial. Распознавание и определение языка уже прошли — подавляется только показ.
    private func partialAllowed(_ u: Int, audio: [Float], text: String) -> Bool {
        let seconds = Double(audio.count) / Double(buffer.sampleRate)
        if HallucinationFilter.isLikely(text, audioSeconds: seconds, isPartial: true) { return false }
        let (passed, check) = lock.withLock { (partialPassedUtterance == u, partialSpeechCheck) }
        if passed { return true }
        let durationMs = Int(seconds * 1000)
        let energy = audio.isEmpty ? -120 : EnergyVAD.rmsDB(audio[...])
        if SpeechLevel.isQuietShort(durationMs: durationMs, energyDB: energy, sessionSpeechDB: speechLevel.level) { return false }
        if let check, !check(audio) { return false }
        lock.withLock { partialPassedUtterance = u }
        return true
    }

    /// Проверка голоса владельца (COPILOT-05 R-03): сходство с отпечатком и решение; nil — реплика не проверяется
    /// (короче 1 с или ошибка модели). Без проверки — nil.
    public typealias VoiceCheck = @Sendable ([Float]) -> VoiceVerdict?

    public func setVoiceGate(_ check: VoiceCheck?) {
        lock.withLock { voiceGate = check }
    }

    private var voiceGate: VoiceCheck?

    /// Очистка звука закрытой реплики перед распознаванием (COPILOT-05 R-04); nil — без очистки.
    public func setAudioEnhancer(_ enhancer: (@Sendable ([Float]) -> [Float]?)?) {
        lock.withLock { audioEnhancer = enhancer }
    }

    private var audioEnhancer: (@Sendable ([Float]) -> [Float]?)?
    private var recentFinals: [(language: String, text: String)] = []

    func prompt(for language: String?) -> String? {
        guard let language else { return nil }
        let (provider, recent) = lock.withLock { (promptProvider, recentFinals) }
        var parts: [String] = []
        if let base = provider?(language), !base.isEmpty { parts.append(base) }
        // Предыдущие реплики в подсказку не добавляются: на сжатом звуке whisper начинал их повторять (замер P-12).
        _ = recent
        let joined = parts.joined(separator: " ")
        return joined.isEmpty ? nil : GroqWhisperRecognizer.clipPromptToWhisperBudget(joined)
    }

    public func setLanguage(_ code: String?) {
        lock.withLock {
            language = code
            sessionLanguage = nil
            languageStreak = nil
        }
    }

    /// Пауза (S-08): незавершённая реплика отбрасывается, ничего не распознаётся.
    /// `cancelRecognizer: false` — пауза канала владельца (COPILOT-18): движок общий с каналом интервьюера, его текущий прогон не трогаем.
    public func setPaused(_ value: Bool, cancelRecognizer: Bool = true) {
        let cancel = lock.withLock { () -> Bool in
            paused = value
            utteranceStart = nil
            vad.reset()
            if value { epoch += 1; redecodeInFlight.removeAll(); cloudFinals.removeAll(); historyAudio.removeAll() }
            return value
        }
        if cancel {
            if cancelRecognizer {
                recognizer.cancel()
                recognizer.cancelRevision()
            }
            historyPass.reset()
        }
    }

    private struct FinalRequest: Sendable {
        let utterance: Int
        let audio: [Float]
        let language: String?
        let languageWasExplicit: Bool
        let usesSessionLanguage: Bool
        let phraseEnd: UInt64
        let epoch: Int
        // Queued decodes keep the calibration of the source that supplied their samples.
        let speechLevel: SpeechLevelTracker
    }

    /// Новые сэмплы собеседника. Буфер пополняет вызывающий код.
    public func process(_ samples: [Float]) {
        let sr = Double(buffer.sampleRate)
        var events: [TranscriptEvent] = []
        var finals: [FinalRequest] = []
        var partialRequest: (Int, Int64, Int64, Bool)?
        let now = DispatchTime.now().uptimeNanoseconds

        lock.lock()
        if paused { lock.unlock(); return }
        let end = buffer.endPosition
        let blockStart = end - Int64(samples.count)
        func finish(at boundary: Int64, from start: Int64) {
            let lag = Double(end - boundary) / sr + Double(config.vad.hangoverMs) / 1000
            let lagNs = UInt64(max(0, lag) * 1_000_000_000)
            let phraseEnd = now > lagNs ? now - lagNs : now
            // Сохраняем звук и язык сейчас: очередь может ждать дольше срока кольцевого буфера.
            let phraseAudio = buffer.read(from: start, to: boundary)
            questionRanges.record(utterance: utterance, start: start, end: boundary, audio: phraseAudio)
            finals.append(FinalRequest(utterance: utterance, audio: phraseAudio,
                                       language: language ?? utteranceLanguage, languageWasExplicit: language != nil,
                                       usesSessionLanguage: utteranceUsesSessionLanguage,
                                       phraseEnd: phraseEnd, epoch: epoch, speechLevel: sourceSpeechLevel))
            events.append(.speechEnded(utterance: utterance, at: phraseEnd))
        }
        for change in vad.processEvents(samples) {
            let boundary = blockStart + Int64(change.sampleOffset)
            if change.isSpeech {
                utterance += 1
                utteranceStart = max(buffer.startPosition, boundary - Int64(config.preRoll * sr))
                utteranceUsesSessionLanguage = language == nil && sessionLanguage != nil
                utteranceLanguage = language ?? sessionLanguage
                utteranceLanguageConfidence = utteranceLanguage == nil ? 0 : 1
                languageDetectedAtLength = 0
                utteranceSlavic = false
                if utteranceUsesSessionLanguage, sessionLanguage == "uk" || sessionLanguage == "ru" {
                    utteranceSlavic = true
                    utteranceLanguageConfidence = 0.5
                }
                lastPartialAt = boundary
                events.append(.speechStarted(utterance: utterance))
            } else if let start = utteranceStart {
                finish(at: boundary, from: start)
                utteranceStart = nil
            }
        }
        if let start = utteranceStart {
            let length = Double(end - start) / sr
            if length >= config.maxUtterance {
                finish(at: end, from: start)
                utterance += 1
                utteranceStart = end
                lastPartialAt = end
                events.append(.speechStarted(utterance: utterance))
            } else if !partialBusy, Double(end - lastPartialAt) / sr >= config.partialInterval {
                partialBusy = true
                lastPartialAt = end
                let needsLanguage = language == nil && length >= config.languageDetectAfter
                    && (utteranceLanguage == nil
                        || (utteranceLanguageConfidence < config.languageConfidence
                            && length <= config.languageRefineUntil
                            && length - languageDetectedAtLength >= config.languageRefineStep))
                partialRequest = (utterance, start, end, needsLanguage)
            }
        }
        lock.unlock()

        for event in events { onEvent(event) }
        if !finals.isEmpty, lock.withLock({ runningPartial }) { recognizer.cancel() }
        for request in finals {
            work.async { [weak self] in self?.runFinal(request) }
        }
        if let (u, start, end, needsLanguage) = partialRequest {
            work.async { [weak self] in self?.runPartial(utterance: u, from: start, to: end, detectLanguage: needsLanguage) }
        }
    }

    private func currentLanguage(for u: Int) -> String? {
        lock.withLock { u == utterance ? utteranceLanguage : nil }
    }

    private func runPartial(utterance u: Int, from start: Int64, to end: Int64, detectLanguage: Bool) {
        lock.withLock { runningPartial = true }
        defer { lock.withLock { partialBusy = false; runningPartial = false } }
        // Реплика уже закрыта — частичный текст не нужен.
        guard lock.withLock({ u == utterance && utteranceStart != nil }) else { return }
        var audio = buffer.read(from: start, to: end)
        // R-14/R-15: the partial hears the same trimmed audio as the final; an all-nonverbal stretch shows nothing.
        if let trim = vocalTrim(audio) {
            guard !trim.allNonverbal else { return }
            audio = trim.samples
        }
        guard !isClosed(u) else { return }
        if recognizer.nativeMultilingual {
            let specified = lock.withLock { language }
            guard let result = try? recognizer.transcribe(audio, language: specified, prompt: nil, reducedContext: true),
                  !isClosed(u), !result.text.isEmpty else { return }
            lock.withLock {
                guard u == utterance else { return }
                utteranceLanguage = result.language
                utteranceLanguageConfidence = 1
            }
            guard partialAllowed(u, audio: audio, text: result.text),
                  lock.withLock({ u == utterance && utteranceStart != nil }) else { return }
            onEvent(.partial(utterance: u, text: result.text))
            return
        }
        var resolved: Transcription?
        let slavicKnown = lock.withLock { utteranceSlavic }
        if detectLanguage, let r = resolveLanguage(audio, skipDetector: slavicKnown, isCancelled: { [weak self] in
            self?.isClosed(u) ?? true
        }) {
            resolved = r.transcription
            lock.withLock {
                guard u == utterance else { return }
                languageDetectedAtLength = Double(audio.count) / Double(buffer.sampleRate)
                if let delta = r.ukMinusRu {
                    // uk/ru: решает самое длинное сравнение; продолжаем уточнять до languageRefineUntil.
                    utteranceSlavic = true
                    utteranceLanguage = abs(delta) < config.ukRuTie ? (lastLanguage ?? r.code) : r.code
                    utteranceLanguageConfidence = 0.5
                } else {
                    utteranceLanguage = r.code
                    utteranceLanguageConfidence = r.confidence
                }
            }
            if let resolvedText = resolved, resolvedText.language != currentLanguage(for: u) { resolved = nil }
        }
        guard !isClosed(u) else { return }
        let lang = currentLanguage(for: u) ?? lock.withLock({ lastLanguage })
        guard let lang else { return } // язык ещё не известен — ждём определения
        let result: Transcription
        if let resolved, resolved.language == lang {
            result = resolved
        } else {
            guard let r = try? recognizer.transcribe(audio, language: lang, prompt: prompt(for: lang), reducedContext: true) else { return }
            result = r
        }
        guard lock.withLock({ u == utterance && utteranceStart != nil }), !result.text.isEmpty,
              partialAllowed(u, audio: audio, text: result.text),
              // Проверка речи может занять время: реплика могла закрыться, пока она шла (review N1).
              lock.withLock({ u == utterance && utteranceStart != nil }) else { return }
        onEvent(.partial(utterance: u, text: result.text))
    }

    struct LanguageGuess {
        var code: String
        var confidence: Float
        /// Для выбора uk/ru: средняя вероятность токенов uk минус ru; nil — язык не славянский.
        var ukMinusRu: Float?
        var transcription: Transcription?
    }

    /// Реплика закрыта (собеседник замолчал) или началась новая — частичные прогоны больше не нужны.
    private func isClosed(_ u: Int) -> Bool {
        lock.withLock { u != utterance || utteranceStart == nil }
    }

    /// Язык фрагмента: детектор whisper, а при выборе между uk и ru — сравнение уверенности распознавания на обоих.
    /// `skipDetector` — реплика уже известна как славянская: только сравнение uk/ru (быстрее, прерывается `cancel`).
    func resolveLanguage(_ audio: [Float], skipDetector: Bool, isCancelled: () -> Bool = { false }) -> LanguageGuess? {
        let code: String
        let probs: [String: Float]
        if skipDetector {
            (code, probs) = ("uk", ["uk": 0.5, "ru": 0.5])
        } else {
            guard let detected = try? recognizer.detectLanguage(audio) else { return nil }
            (code, probs) = detected
        }
        guard !isCancelled() else { return nil }
        let slavic = (probs["uk"] ?? 0) + (probs["ru"] ?? 0)
        guard code == "uk" || code == "ru" || slavic > (probs["en"] ?? 0) else {
            return LanguageGuess(code: code, confidence: probs[code] ?? 0, ukMinusRu: nil, transcription: nil)
        }

        guard let uk = try? recognizer.transcribe(audio, language: "uk", prompt: nil, reducedContext: true), !isCancelled(),
              let ru = try? recognizer.transcribe(audio, language: "ru", prompt: nil, reducedContext: true)
        else { return nil }
        let winner = uk.averageTokenProbability >= ru.averageTokenProbability ? uk : ru
        let margin = abs(uk.averageTokenProbability - ru.averageTokenProbability)
        Log.stt.info("lang resolve audio_ms=\(audio.count / 16) detector=\(code, privacy: .public) p_uk=\(probs["uk"] ?? 0, format: .fixed(precision: 2)) p_ru=\(probs["ru"] ?? 0, format: .fixed(precision: 2)) tok_uk=\(uk.averageTokenProbability, format: .fixed(precision: 3)) tok_ru=\(ru.averageTokenProbability, format: .fixed(precision: 3)) -> \(winner.language, privacy: .public)")
        return LanguageGuess(code: winner.language, confidence: margin >= 0.05 ? 1 : 0.5,
                             ukMinusRu: uk.averageTokenProbability - ru.averageTokenProbability, transcription: winner)
    }

    private func discard(_ u: Int, _ phraseEnd: UInt64, reason: String? = nil, audio: [Float] = [], labels: [String]? = nil) {
        if let reason { reportDiscarded(u, reason: reason, audio: audio, labels: labels) }
        questionRanges.drop(utterance: u)
        onEvent(.discarded(utterance: u, phraseEnd: phraseEnd))
    }

    /// Повторное распознавание вопроса целиком по звуку фраз `utterances` (COPILOT-15 R-01…R-05). nil — звука нет,
    /// не уложились в бюджет или ошибка: вызывающий берёт текст фраз. Результат кэшируется по списку фраз, чтобы
    /// опережающий запрос и ход получили один и тот же текст. `release` — после хода звук фраз освобождается (R-02).
    public func redecodeQuestion(utterances: [Int], turn: Int, provisional: String, release: Bool = false,
                                 budget: Double? = nil) async -> QuestionRedecode? {
        // Кэш и «уже идёт» проверяются под одним lock: второй вызов с тем же списком фраз (ход во время опережающего
        // прогона) ждёт идущий, а не запускает Parakeet второй раз. Звук освобождает только вызов с `release`, и только
        // после результата: прогон забрал звук при старте. Общий `Task` не наследует отмену ожидающего.
        // COPILOT-17 R-07: ожидание Whisper только у хода (`release`); черновик его не ждёт и не отравляет кэш — запись без
        // ожидания не годится ходу, который ждёт, а запись с ожиданием годится всем.
        if utterances.count == 1, let single = utterances.first,
           let cloud = lock.withLock({ cloudFinals.last(where: { $0.utterance == single })?.transcription }) {
            let trimmed = cloud.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                if release, turn >= 0 {
                    let sink = lock.withLock { questionAudioSink }
                    if let sink, let audio = questionRanges.audio(for: utterances, ring: buffer) {
                        sink(audio, turn, Int(cloud.elapsedMs), cloud.language)
                    }
                }
                if release { questionRanges.release(utterances: utterances) }
                return QuestionRedecode(text: trimmed, language: cloud.language, source: .joined,
                                        audioMs: Int(cloud.audioSeconds * 1000), decodeMs: 0, isCloud: true)
            }
        }
        let waits = release && redecoder.waitsForWhisper
        let work: Task<QuestionRedecode?, Never> = lock.withLock {
            if let hit = redecodeCache.first(where: { $0.utterances == utterances && ($0.waited || !waits) })?.result { return Task { hit } }
            if let flight = redecodeInFlight.first(where: { $0.utterances == utterances && ($0.waits || !waits) }) { return flight.task }
            let id = UUID()
            let task = Task<QuestionRedecode?, Never> { [self] in
                let r = await runRedecode(utterances: utterances, turn: turn, provisional: provisional, waits: waits, budget: budget)
                lock.withLock {
                    if let r {
                        redecodeCache.append((utterances, waits, r))
                        if redecodeCache.count > 4 { redecodeCache.removeFirst() }
                    }
                    redecodeInFlight.removeAll { $0.id == id }
                }
                return r
            }
            if redecodeInFlight.count < 4 { redecodeInFlight.append((id, utterances, waits, task)) } // предел: сверх него не склеиваем
            return task
        }
        let result = await work.value
        if let result, result.isCloud {
            lock.withLock {
                if let idx = historyAudio.lastIndex(where: { $0.utterances == utterances }) {
                    historyAudio[idx].isCloud = true
                }
            }
        }
        if release, turn >= 0, let result {
            let (audio, sink) = lock.withLock { (historyAudio.last { $0.utterances == utterances }?.audio, questionAudioSink) }
            if let audio, let sink { sink(audio, turn, result.decodeMs, result.language) }
        }
        if release { questionRanges.release(utterances: utterances) }
        return result
    }

    private func runRedecode(utterances: [Int], turn: Int, provisional: String, waits: Bool, budget: Double?) async -> QuestionRedecode? {
        guard let audio = questionRanges.audio(for: utterances, ring: buffer) else {
            Log.metrics.notice("redecode_failed turn=\(turn) reason=no_audio")
            return nil
        }
        let (explicit, last) = lock.withLock { () -> (String?, String?) in
            historyAudio.append((utterances, audio, false))
            if historyAudio.count > 3 { historyAudio.removeFirst() }
            return (self.language, self.lastLanguage)
        }
        // COPILOT-27 R-02: явно заданный язык сессии (например, uk) сохраняется при перераспознавании всего вопроса.
        let language = explicit ?? (recognizer.nativeMultilingual ? nil : last)
        let promptText = prompt(for: language ?? last)
        return await redecoder.run(audio, language: language, prompt: promptText, turn: turn,
                                   provisionalWords: provisional.split { $0.isWhitespace }.count, waits: waits, budget: budget)
    }

    private func runFinal(_ request: FinalRequest) {
        let u = request.utterance
        let scheduledEpoch = request.epoch
        let phraseEnd = request.phraseEnd
        defer { historyPass.kick() }   // движок свободен: ожидающий проход по истории может стартовать
        guard lock.withLock({ epoch == scheduledEpoch && !paused }) else { return }
        var audio = request.audio
        if let trim = vocalTrim(audio) {
            let labels = trim.labels.joined(separator: ",")
            if trim.allNonverbal {
                Log.metrics.notice("filtered reason=nonverbal utt=\(u) audio_ms=\(audio.count / 16) labels=\(labels, privacy: .public)")
                discard(u, phraseEnd, reason: "nonverbal", audio: audio, labels: trim.labels)
                return
            }
            if trim.removed > 0 {
                Log.metrics.notice("vocal_trim utt=\(u) audio_ms=\(audio.count / 16) removed_ms=\(trim.removed / 16) labels=\(labels, privacy: .public)")
                audio = trim.samples
                questionRanges.trim(utterance: u, audio: audio)   // the turn redecode hears the trimmed phrase too
            }
        }
        if !audio.isEmpty, let enhance = lock.withLock({ audioEnhancer }), let cleaned = enhance(audio) { audio = cleaned }
        guard !audio.isEmpty else {
            discard(u, phraseEnd)
            return
        }
        // COPILOT-05 R-02: нейросетевая проверка — шум без речи не распознаётся и не становится репликой.
        if let gate = lock.withLock({ speechGate }), !gate(audio, request.speechLevel.level) {
            Log.metrics.notice("filtered reason=vad utt=\(u) audio_ms=\(audio.count / 16)")
            discard(u, phraseEnd, reason: "vad", audio: audio)
            return
        }
        var lang = recognizer.nativeMultilingual && !request.languageWasExplicit ? nil : request.language
        if lang == nil && !recognizer.nativeMultilingual {
            // Короткая реплика: язык не успели определить во время речи.
            if let known = lock.withLock({ lastLanguage }) {
                lang = known // короткая реплика — язык прошлой, без лишних прогонов
            } else if Double(audio.count) / Double(buffer.sampleRate) >= 1.0, let r = resolveLanguage(audio, skipDetector: false) {
                if let delta = r.ukMinusRu, abs(delta) < config.ukRuTie {
                    lang = lock.withLock { lastLanguage } ?? r.code
                } else {
                    lang = r.code
                }
            } else {
                lang = lock.withLock { lastLanguage }
            }
        }
        do {
            let result = try finalTranscription(audio, language: lang, epoch: scheduledEpoch)
            let seconds = Double(audio.count) / Double(buffer.sampleRate)
            // Выдумки Whisper на тишине и шуме («Дякую!», «Спасибо за просмотр») — как отброшенный шум (COPILOT-05).
            if HallucinationFilter.isLikely(result.text, audioSeconds: seconds, lowConfidence: result.isLowConfidence) {
                Log.metrics.notice("filtered reason=hallucination utt=\(u) audio_ms=\(Int(seconds * 1000))")
                discard(u, phraseEnd, reason: "hallucination", audio: audio)
                return
            }
            lock.withLock {
                lastLanguage = result.language
                guard language == nil, u == utterance || utteranceStart == nil else { return }
                if request.usesSessionLanguage {
                    // Две длинные реплики подряд с низкой уверенностью — возможно, собеседник сменил язык: снова определяем.
                    if seconds >= 1.5 && result.averageTokenProbability < 0.7 {
                        lowConfidenceStreak += 1
                        if lowConfidenceStreak >= 1 {
                            sessionLanguage = nil
                            languageStreak = nil
                            lowConfidenceStreak = 0
                        }
                    } else {
                        lowConfidenceStreak = 0
                    }
                } else if seconds >= 1.5 && result.averageTokenProbability >= 0.75 {
                    let count = languageStreak?.code == result.language ? (languageStreak?.count ?? 0) + 1 : 1
                    languageStreak = (result.language, count)
                    // Язык разговора — после двух уверенных реплик подряд. Для uk/ru он только отменяет детектор
                    // (сравнение uk/ru остаётся): иначе в смешанном разговоре украинские фразы шли на русском (замер P-12).
                    if count >= 2 && config.stickyLanguage { sessionLanguage = result.language }
                }
            }
            // Тишина и шум: whisper иногда «слышит» речь там, где её нет.
            guard !result.text.isEmpty, result.noSpeechProbability < 0.8 else {
                if !result.text.isEmpty {
                    // COPILOT-30 R-04: облачный no_speech_prob теперь доходит сюда — видно в логе, если отбросит речь.
                    Log.metrics.notice("filtered reason=no_speech utt=\(u) audio_ms=\(Int(seconds * 1000)) no_speech=\(result.noSpeechProbability, format: .fixed(precision: 2))")
                }
                // Без этого события определение хода ждало бы итог шума до следующей фразы (R-38).
                discard(u, phraseEnd, reason: result.text.isEmpty ? "empty" : "no_speech", audio: audio)
                return
            }
            guard lock.withLock({ epoch == scheduledEpoch && !paused }) else { return }
            if config.parakeetAgreement, result.isCloud, ParakeetAgreement.needsCheck(cloud: result.text) {
                // Local pass on the same audio (`reducedContext` = the partial engine, no prompt). Fail-open on error.
                let started = DispatchTime.now().uptimeNanoseconds
                if let local = try? recognizer.transcribe(audio, language: result.language, prompt: nil, reducedContext: true) {
                    let localMs = Int((DispatchTime.now().uptimeNanoseconds - started) / 1_000_000)
                    let localWords = ParakeetAgreement.words(local.text).count
                    let cloudWords = ParakeetAgreement.words(result.text).count
                    if ParakeetAgreement.isHallucination(local: local.text, cloud: result.text) {
                        Log.metrics.notice("filtered reason=disagree utt=\(u) audio_ms=\(Int(seconds * 1000)) local_words=\(localWords) cloud_words=\(cloudWords) local_ms=\(localMs)")
                        discard(u, phraseEnd, reason: "disagree", audio: audio)
                        return
                    }
                    Log.metrics.notice("agreement_ok utt=\(u) local_words=\(localWords) cloud_words=\(cloudWords) local_ms=\(localMs)")
                }
                guard lock.withLock({ epoch == scheduledEpoch && !paused }) else { return }
            }
            // R-03: чужой голос — серой строкой, без хода и подсказки. В репетиции с собеседником — обычным итогом
            // с пометкой говорящего: вопрос или ответ выбирает приложение.
            var speaker: (owner: Bool, similarity: Float)?
            if let check = lock.withLock({ voiceGate }), let verdict = check(audio) {
                if verdict.routeBySpeaker {
                    speaker = (verdict.accepted, verdict.similarity)
                    Log.metrics.notice("voice_speaker utt=\(u) owner=\(verdict.accepted) similarity=\(verdict.similarity, format: .fixed(precision: 2)) audio_ms=\(Int(seconds * 1000))")
                } else if !verdict.accepted {
                    Log.metrics.notice("filtered reason=voice utt=\(u) similarity=\(verdict.similarity, format: .fixed(precision: 2)) audio_ms=\(Int(seconds * 1000))")
                    reportDiscarded(u, reason: "voice", audio: audio)
                    questionRanges.drop(utterance: u)
                    onEvent(.foreignVoice(utterance: u, text: result.text, similarity: verdict.similarity, phraseEnd: phraseEnd))
                    return
                } else {
                    // Сходство принятых реплик — чтобы видеть обе стороны порога на живом голосе.
                    Log.metrics.notice("voice_ok utt=\(u) similarity=\(verdict.similarity, format: .fixed(precision: 2)) audio_ms=\(Int(seconds * 1000))")
                }
            }
            lock.withLock {
                recentFinals.append((result.language, result.text))
                if recentFinals.count > 6 { recentFinals.removeFirst() }
                if result.isCloud {
                    cloudFinals.append((u, result))
                    if cloudFinals.count > 16 { cloudFinals.removeFirst() }
                }
            }
            let emitted = DispatchTime.now().uptimeNanoseconds
            Log.metrics.notice("transcript_final utt=\(u) lang=\(result.language, privacy: .public) audio_ms=\(Int(result.audioSeconds * 1000)) stt_ms=\(Int(result.elapsedMs)) phrase_end_to_final_ms=\(Int((emitted - phraseEnd) / 1_000_000))")
            if let speaker { questionRanges.setRoute(utterance: u, owner: speaker.owner) }
            if let speaker { onEvent(.speaker(utterance: u, owner: speaker.owner, similarity: speaker.similarity)) }
            // COPILOT-31 R-05: уровень речи — по звуку, который видел детектор речи (после очистки).
            request.speechLevel.record(dBFS: EnergyVAD.rmsDB(audio[...]), durationMs: Int(seconds * 1000))
            onEvent(.final(utterance: u, text: result.text, language: result.language, phraseEnd: phraseEnd, emittedAt: emitted))
        } catch {
            Log.stt.error("final transcription failed: \(String(describing: error), privacy: .public)")
            discard(u, phraseEnd)
        }
    }

    /// Итог фразы с повтором после чужой отмены. `cancel()` адресован частичному прогону, но попадает и в итог:
    /// движок один на два канала (собеседник и владелец), а между проверкой `runningPartial` и отменой очередь успевает
    /// перейти к итогу. Без повтора такая фраза терялась целиком (`discarded`). Пауза отменяет по-настоящему — её
    /// отличает эпоха.
    private func finalTranscription(_ audio: [Float], language: String?, epoch scheduledEpoch: Int) throws -> Transcription {
        var attempt = 0
        while true {
            do {
                return try recognizer.transcribe(audio, language: language, prompt: prompt(for: language),
                                                 reducedContext: config.finalReducedContext)
            } catch {
                attempt += 1
                guard Self.isCancellation(error), attempt < 3,
                      lock.withLock({ epoch == scheduledEpoch && !paused }) else { throw error }
                Log.stt.info("final transcription hit by a stray cancel, retry \(attempt)")
            }
        }
    }

    static func isCancellation(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        if case WhisperError.cancelled = error { return true }
        return false
    }
}
