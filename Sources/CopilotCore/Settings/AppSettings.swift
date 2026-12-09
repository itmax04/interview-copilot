import Foundation

/// Источник звука — R-01.
public enum AudioSourceSetting: Codable, Equatable, Sendable {
    /// Первое запущенное из zoom.us → Google Chrome → Telegram.
    case auto
    /// Конкретное приложение.
    case app(bundleID: String, name: String)
    /// Весь системный звук (кроме самого помощника).
    case allSystem
    /// Микрофон Mac — режим самопроверки: владелец сам задаёт вопросы голосом, без созвона (запрос владельца 2026-10-07).
    /// В этом режиме микрофон — «собеседник», поэтому определение речи владельца (R-02) не используется.
    case microphone
}

/// Клавиша ответа (COPILOT-26 R-08): одиночный правый ⌥, F-клавиша или выключено.
public enum AnswerKeyChoice: String, Codable, CaseIterable, Sendable {
    case rightOption, functionKey, off
}

/// Тема окон (COPILOT-10): как в системе, светлая или темная. Оверлей на звонке всегда темный.
public enum AppTheme: String, Codable, CaseIterable, Sendable {
    case system, light, dark
}

/// Язык интерфейса (COPILOT-10): как в системе, русский или английский. Подсказки на звонке — на языке собеседника.
public enum InterfaceLanguage: String, Codable, CaseIterable, Sendable {
    case system, ru, en

    /// Фактический язык: «как в системе» — русский, если первый язык macOS русский, украинский или белорусский, иначе английский.
    public func resolved(preferred: [String] = Locale.preferredLanguages) -> InterfaceLanguage {
        guard self == .system else { return self }
        let first = (preferred.first ?? "en").lowercased()
        return ["ru", "uk", "be"].contains { first.hasPrefix($0) } ? .ru : .en
    }
}

public enum PanelFontSize: String, Codable, CaseIterable, Sendable {
    case small = "S", medium = "M", large = "L"

    public var pointSize: Double {
        switch self {
        case .small: 12
        case .medium: 14
        case .large: 16
        }
    }
}

/// ID моделей провайдеров — R-09 (редактируются в Settings → Models). Проверяются по спискам моделей на P-07.
public struct ModelIDs: Codable, Equatable, Sendable {
    public var gemini = "gemini-3.8-flash"
    /// Запасная модель Gemini при 429/503 основной (P-07: gemini-3.8-flash отвечала 503 «high demand»); пусто — выключено.
    /// Flash-Lite: свой лимит запросов и первый токен ~0,7 с (замер P-07/P-08).
    public var geminiBackup = "gemini-flash-lite-latest"
    public var deepseek = "deepseek-flash"
    public var anthropic = "claude-sonnet-5-5"
    /// Groq: gpt-oss-120b — бесплатный тариф 1000 запросов в день (console.groq.com/docs/rate-limits, 2026-10-23).
    public var groq = "openai/gpt-oss-120b"
    /// Запасная модель Groq со своей отдельной корзиной TPM на бесплатном ключе (COPILOT-27 R-10); пусто — выключено.
    /// COPILOT-33 R-07: `llama-3.3-70b-versatile` и `qwen/qwen3.6-27b` сняты Groq (console.groq.com/docs/deprecations,
    /// проверено 2026-12-09); сохранённый снятый ID заменяется при чтении настроек.
    public var groqBackup = "openai/gpt-oss-20b"
    static let retiredGroqBackup: Set<String> = ["llama-3.3-70b-versatile", "llama-3.1-8b-instant", "qwen/qwen3.6-27b"]
    public var cerebras = "gpt-oss-120b"
    /// Свой API (COPILOT-04 R-06): ID модели у провайдера, например `openai/gpt-4o-mini` в OpenRouter. По умолчанию пусто.
    public var custom = ""
    /// COPILOT-32 R-05: маленькая быстрая модель Groq для проверки вопроса; пусто — проверка выключена.
    /// COPILOT-32 R-05: model for the question check. `llama-3.1-8b-instant` was shut down by Groq on 2026-08-16
    /// (replacement `openai/gpt-oss-20b`); a saved value of the retired ID is migrated on decode (H-03 retest).
    public var groqCheck = "openai/gpt-oss-20b"
    static let retiredGroqCheck: Set<String> = ["llama-3.1-8b-instant"]

    public init() {}

    enum CodingKeys: String, CodingKey { case gemini, geminiBackup, deepseek, anthropic, groq, groqBackup, cerebras, custom, groqCheck }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = ModelIDs()
        gemini = (try? c.decodeIfPresent(String.self, forKey: .gemini)) ?? d.gemini
        geminiBackup = (try? c.decodeIfPresent(String.self, forKey: .geminiBackup)) ?? d.geminiBackup
        deepseek = (try? c.decodeIfPresent(String.self, forKey: .deepseek)) ?? d.deepseek
        anthropic = (try? c.decodeIfPresent(String.self, forKey: .anthropic)) ?? d.anthropic
        groq = (try? c.decodeIfPresent(String.self, forKey: .groq)) ?? d.groq
        let backup = (try? c.decodeIfPresent(String.self, forKey: .groqBackup)) ?? d.groqBackup
        groqBackup = Self.retiredGroqBackup.contains(backup.trimmingCharacters(in: .whitespacesAndNewlines)) ? d.groqBackup : backup
        cerebras = (try? c.decodeIfPresent(String.self, forKey: .cerebras)) ?? d.cerebras
        custom = (try? c.decodeIfPresent(String.self, forKey: .custom)) ?? d.custom
        let check = (try? c.decodeIfPresent(String.self, forKey: .groqCheck)) ?? d.groqCheck
        groqCheck = Self.retiredGroqCheck.contains(check.trimmingCharacters(in: .whitespacesAndNewlines)) ? d.groqCheck : check
    }

    /// ID для запроса: без пробелов; пустое поле в настройках означает ID по умолчанию.
    public func effective(_ provider: ProviderID) -> String {
        let trimmed = self[provider].trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? ModelIDs()[provider] : trimmed
    }

    public subscript(provider: ProviderID) -> String {
        get {
            switch provider {
            case .gemini: gemini
            case .deepseek: deepseek
            case .anthropic: anthropic
            case .groq: groq
            case .cerebras: cerebras
            case .custom: custom
            }
        }
        set {
            switch provider {
            case .gemini: gemini = newValue
            case .deepseek: deepseek = newValue
            case .anthropic: anthropic = newValue
            case .groq: groq = newValue
            case .cerebras: cerebras = newValue
            case .custom: custom = newValue
            }
        }
    }
}

public enum RecognitionBackend: String, Codable, CaseIterable, Sendable {
    case parakeet, whisper
}

/// Все настройки приложения — R-18. Значения по умолчанию взяты из spec.md.
public struct AppSettings: Codable, Equatable, Sendable {
    // Models
    public var modelIDs = ModelIDs()
    /// Самые быстрые — первыми (R-36): Groq и Cerebras отвечают за доли секунды, Gemini Free бывает перегружен.
    /// Свой API (COPILOT-04 R-06) — в конце; без адреса и модели пропускается.
    public var chain: [ProviderID] = [.groq, .cerebras, .gemini, .deepseek, .anthropic, .custom]
    /// Параллельный запуск (R-36, COPILOT-27 R-10): если модель молчит столько секунд, запрос сразу уходит следующей; побеждает первая ответившая.
    public var hedgeAfter: Double = 1.2
    /// Сильная модель для ⌃⌥C и скриншотов (S-05, S-06).
    public var strongProvider: ProviderID = .anthropic
    /// Адрес своего OpenAI-совместимого API (COPILOT-04 R-06), например `https://openrouter.ai/api/v1`. Пусто — не используется.
    public var customBaseURL = ""
    /// Таймаут первого токена, с (R-09: 4 с).
    public var firstTokenTimeout: Double = 4

    // Audio
    /// Облачное распознавание речи на канале вопросов (COPILOT-27 R-05): Deepgram Nova-3 → Speechmatics → Groq Whisper → локальный резерв.
    public var cloudSTTEnabled = true
    public var cloudSTTChain: [STTProviderID] = [.deepgram, .speechmatics]
    public var recognitionBackend: RecognitionBackend = .parakeet
    /// Файл модели Whisper в `…/InterviewCopilot/models/`.
    public var whisperModel = AppSettings.defaultWhisperModel
    /// Полный акустический контекст для итогового текста; быстрый предварительный текст сохраняется.
    public var recognitionAccuracy = true
    /// Parakeet: итог украинской фразы распознаётся Whisper large-v3-turbo с закреплённым языком `uk`
    /// (Parakeet сползает в русский, COPILOT-03 R-35). Нужен файл модели turbo.
    public var ukrainianWhisperFinal = true
    /// Уточнять через Whisper и русский/английский итог — термины и имена (R-37). Подсказку не задерживает: она идёт по быстрому итогу.
    public var whisperReviseAllLanguages = true
    public var audioSource: AudioSourceSetting = .auto
    /// Подсказывать распознаванию формулировки и предметные термины профиля (COPILOT-27 R-02: включено по умолчанию).
    public var recognitionPromptFromBank = true
    public var language: RecognitionLanguage = .uk
    /// Порог паузы T, мс (R-05, COPILOT-15 R-09: 1000, было 700; диапазон 400–1500).
    public var pauseThresholdMs: Int = 1000
    /// Пауза после явного вопроса (фраза кончается «?»), мс; не больше T (COPILOT-04 R-02).
    public var questionPauseMs: Int = 600
    /// Опережающий запрос (COPILOT-04 R-01, COPILOT-27 R-10): по умолчанию выключен, чтобы не сжигать бесплатный TPM-лимит Groq на отменённые черновики.
    public var speculativeAnswers = false
    /// COPILOT-33 R-10: проверка вопроса стартует по потоковому тексту до облачного финала; по умолчанию выключено
    /// (включается владельцем после доказательств в handoff, AC-07/AC-09).
    public var checkOnPartial = false
    /// COPILOT-34 R-07: separate complete questions are not glued into one turn, auto-answer limited to once per chain.
    /// On by default (the old gluing is the defect); off restores the COPILOT-22 behaviour exactly.
    public var separateQuestions = true
    /// COPILOT-35 R-01/R-08: one narrow citation rule in every hint prompt (document and provision numbers only from the
    /// given data). On by default (the old prompts are the defect); off restores the `52a2012` prompts exactly.
    public var strictCitations = true
    /// COPILOT-36 R-01: Settings default adherence level («По умолчанию» = today). P-01 stub: not decoded yet (red test).
    public var adherenceLevel = AdherenceLevel.standard
    /// COPILOT-35 R-05/R-08: session terms from the materials / job description when the wizard field is empty (default on; off = only typed terms).
    public var autoSessionTerms = true
    /// Фильтр языка (COPILOT-27 R-03): выключен по умолчанию, чтобы украинские/смешанные реплики не пропадали серыми строками.
    public var languageFilter = false
    /// «Точный вопрос (+2 с)» (COPILOT-17 R-06): ждать Whisper перед подсказкой; auto — только экзамен; только для украинского.
    public var preciseQuestion: PreciseQuestionMode = .auto
    /// Сохранять звук вопросов собеседника на этом Mac (COPILOT-17 R-09); по умолчанию выключено.
    public var saveQuestionAudio = false
    public var questionAudioRetentionDays = 14
    /// COPILOT-32 R-12: сохранять и отброшенные сегменты (шум, мусорные итоги) рядом с аудио вопросов; по умолчанию выключено.
    public var saveDiscardedAudio = false
    public static let questionAudioRetentionRange = 1...90
    /// Нейросетевая проверка речи Silero (COPILOT-05 R-02): шум без речи не становится репликой. Нужна модель.
    public var neuralSpeechGate = true
    /// COPILOT-27 R-06: в режиме «Микрофон / Громкая связь» чужие голоса (экзаменатор в комнате или телефон) не блокируются.
    /// Фильтр «Только мой голос» остаётся только для ответа кандидата в ИИ-собеседовании, если включён вручную.
    public var ownerVoiceOnly = false
    /// Репетиция с собеседником в «Микрофон Mac»: чужой голос — вопросы и подсказки, голос владельца — ответы без ⌃⌥A.
    /// Выключено: по умолчанию вопросы читает сам владелец, чужие голоса — серым (COPILOT-05 Q13). Нужен образец голоса.
    public var rehearsalWithInterviewer = false
    /// Порог сходства с отпечатком голоса; 0 — персональный по образцу (`VoicePrint.recommendedThreshold`).
    public var ownerVoiceThreshold: Double = 0
    /// Шумоподавление реплики микрофона LocalVQE (COPILOT-05 R-04). Выключено: на eval `enhance` Parakeet с ним
    /// ошибается чаще (3,9% → 6,3% слов); для шума комнаты — системный Voice Isolation.
    public var micNoiseSuppression = false
    /// Расшифровывать речь владельца на созвоне и передавать модели как контекст (COPILOT-05 R-07, Q6):
    /// в панели и истории её нет; текст ответов уходит в модель вместе с вопросом.
    public var ownerSpeechContext = true
    /// Автоматическое «уточнение голосом» (COPILOT-18 D1): фраза владельца, похожая на повтор или поправку вопроса,
    /// запускает или меняет подсказку. По умолчанию выключено — речь владельца идёт только в память и историю как ответ.
    public var ownerVoiceClarification = false

    // Answer / Bank
    public var mode: AnswerMode = .bankAndHint
    /// Ответы с профилем (резюме, вакансия, истории, база) или «Без профиля» — модель отвечает сама (COPILOT-03 R-40).
    public var useProfile = true
    /// Активный профиль — папка в `profiles/` (COPILOT-08 R-01); nil или удалённый — первый по имени.
    public var activeProfileID: String?
    /// Последние настройки мастера сессии — по умолчанию для следующей (COPILOT-09 R-01).
    public var lastSessionConfig: SessionConfig?
    /// Настройки ответа по умолчанию (COPILOT-09 R-12): формат, длина, тон.
    public var answerStyle = AnswerStyle.standard
    /// Порог совпадения с карточкой (R-07: «по умолчанию 0,85, уточняется eval bank» → 0,74 по eval P-06, ADR-0001).
    public var bankThreshold: Double = 0.74
    /// Модель эмбеддингов в `…/models/` (ADR-0001 п. 6: bge-m3 по eval P-06).
    public var embeddingModel = AppSettings.defaultEmbeddingModel

    // Privacy
    public var piiFilterEnabled = true
    public var historyRetentionDays = 30

    // Panel
    public var panelOpacity: Double = 0.92
    public var panelFontSize: PanelFontSize = .medium
    /// Тема окон и язык интерфейса (COPILOT-10).
    public var theme: AppTheme = .system
    public var interfaceLanguage: InterfaceLanguage = .system
    /// P01: шире прежних 380 pt — кнопки действий с подсказками клавиш помещаются в строку.
    public var panelWidth: Double = 420
    /// Масштаб оверлея (COPILOT-09 R-11): меню «Крупнее / Мельче / Обычный размер».
    public var panelZoom: Double = 1
    /// «Скрывать при демонстрации экрана» (R-17) — без обещания невидимости: результат проверяется кнопкой.
    public var panelHiddenFromCapture = false

    // Hotkeys (R-17): переназначенные сочетания; отсутствующие — по умолчанию ⌃⌥.
    public var hotkeys: [HotkeyAction: HotkeyBinding] = [:]
    /// Клавиша ответа (COPILOT-26 R-08): правый ⌥ по умолчанию, F-клавиша или выключено. Старые файлы — по умолчанию.
    public var answerKeyChoice: AnswerKeyChoice = .rightOption
    /// Код F-клавиши (Carbon key code), если выбрана `.functionKey`; F5 по умолчанию.
    public var answerFunctionKeyCode: UInt32 = 96

    /// Название клавиши ответа для текстов (COPILOT-26 R-12): «⌥ справа», имя F-клавиши; `nil` при «Выкл.».
    public var answerKeyName: String? {
        switch answerKeyChoice {
        case .rightOption: L10n.t("⌥ справа")
        case .functionKey: HotkeyBinding(keyCode: answerFunctionKeyCode, modifiers: 0).displayString
        case .off: nil
        }
    }

    public func hotkey(_ action: HotkeyAction) -> HotkeyBinding {
        // Нет дефолта — только у клавиши ответа (COPILOT-26): пустое сочетание, Carbon его не регистрирует.
        hotkeys[action] ?? HotkeyBinding.defaults[action] ?? HotkeyBinding(keyCode: 0, modifiers: 0)
    }

    /// Мастер первого запуска пройден (S-09).
    public var onboardingCompleted = false

    // Budget
    public var monthlyBudgetUSD: Double = 5
    /// Ключ Gemini бесплатного тарифа — стоимость $0 (R-20).
    public var geminiFreeTier = true
    /// Платные провайдеры выключены после достижения лимита, пока владелец не подтвердит (R-18 Budget).
    public var paidProvidersSuspended = false

    /// Версия схемы настроек: при чтении старых значений по умолчанию они обновляются (см. `migrated()`).
    public var schemaVersion = AppSettings.currentSchema
    public static let currentSchema = 8

    public init() {}

    /// Обновление сохранённых значений, которые были прежними умолчаниями: порог базы 0,85 → 0,74 (eval P-06).
    public func migrated() -> AppSettings {
        var s = self
        if s.schemaVersion < 2 {
            if s.bankThreshold == 0.85 { s.bankThreshold = AppSettings().bankThreshold }
            s.schemaVersion = 2
        }
        if s.schemaVersion < 3 {
            if s.modelIDs.geminiBackup == "gemini-flash-latest" { s.modelIDs.geminiBackup = ModelIDs().geminiBackup }
            s.schemaVersion = 3
        }
        if s.schemaVersion < 4 {
            if s.whisperModel == "ggml-small-q5_1.bin" { s.whisperModel = AppSettings.defaultWhisperModel }
            s.schemaVersion = 4
        }
        if s.schemaVersion < 5 {
            if s.whisperModel == "ggml-medium-q5_0.bin" { s.whisperModel = AppSettings.defaultWhisperModel }
            s.schemaVersion = 5
        }
        if s.schemaVersion < 6 {
            // Быстрые провайдеры (R-36) — в начало сохранённой цепочки.
            s.chain = [.groq, .cerebras] + s.chain.filter { $0 != .groq && $0 != .cerebras }
            s.schemaVersion = 6
        }
        if s.schemaVersion < 7 {
            // COPILOT-15 R-09: пороги паузы выросли (700 → 1000, 350 → 600). Значения, выбранные владельцем, не трогаем.
            if s.pauseThresholdMs == 700 { s.pauseThresholdMs = AppSettings().pauseThresholdMs }
            if s.questionPauseMs == 350 { s.questionPauseMs = AppSettings().questionPauseMs }
            s.schemaVersion = 7
        }
        if s.schemaVersion < 8 {
            // COPILOT-27 R-02/R-03/R-06/R-10: украинский язык и словарь профиля по умолчанию, без отбрасывания реплик фильтром языка и чужого голоса в комнате, бережный расход Groq TPM.
            if s.language == .auto { s.language = .uk }
            if !s.recognitionPromptFromBank { s.recognitionPromptFromBank = true }
            if s.languageFilter { s.languageFilter = false }
            if s.ownerVoiceOnly { s.ownerVoiceOnly = false }
            if s.hedgeAfter == 1.5 { s.hedgeAfter = 1.2 }
            if s.speculativeAnswers { s.speculativeAnswers = false }
            s.schemaVersion = 8
        }
        return s
    }

    /// large-v3-turbo: локальный тест 2026-10-08 дал меньше ошибок, чем medium.
    public static let defaultWhisperModel = "ggml-large-v3-turbo-q5_0.bin"
    public static let defaultEmbeddingModel = "bge-m3-q8_0.gguf"
    public static let pauseThresholdRange = 400...1500
    public static let questionPauseRange = 200...1500
    public static let bankThresholdRange = 0.5...0.99
    public static let firstTokenTimeoutRange = 1.0...15.0
    public static let hedgeAfterRange = 0.0...10.0
    public static let retentionRange = 1...365
    public static let panelOpacityRange = 0.7...1.0
    /// Ширина оверлея: слайдер в настройках и размер, выбранный мышью (COPILOT-11 — окно тянется свободно).
    public static let panelWidthRange = 280.0...1000.0
    public static let panelZoomRange = 0.8...1.6
    public static let budgetRange = 0.0...1000.0

    /// Значения в допустимых диапазонах; цепочка без повторов и со всеми провайдерами.
    public func normalized() -> AppSettings {
        var s = self
        s.firstTokenTimeout = s.firstTokenTimeout.clamped(to: Self.firstTokenTimeoutRange)
        s.hedgeAfter = s.hedgeAfter.clamped(to: Self.hedgeAfterRange)
        s.pauseThresholdMs = s.pauseThresholdMs.clamped(to: Self.pauseThresholdRange)
        s.questionPauseMs = s.questionPauseMs.clamped(to: Self.questionPauseRange)
        s.bankThreshold = s.bankThreshold.clamped(to: Self.bankThresholdRange)
        s.historyRetentionDays = s.historyRetentionDays.clamped(to: Self.retentionRange)
        s.questionAudioRetentionDays = s.questionAudioRetentionDays.clamped(to: Self.questionAudioRetentionRange)
        s.panelOpacity = s.panelOpacity.clamped(to: Self.panelOpacityRange)
        s.panelWidth = s.panelWidth.clamped(to: Self.panelWidthRange)
        s.panelZoom = s.panelZoom.clamped(to: Self.panelZoomRange)
        s.monthlyBudgetUSD = s.monthlyBudgetUSD.clamped(to: Self.budgetRange)
        var seen = Set<ProviderID>()
        s.chain = s.chain.filter { seen.insert($0).inserted }
        s.chain += ProviderID.allCases.filter { !seen.contains($0) }
        var seenSTT = Set<STTProviderID>()
        s.cloudSTTChain = s.cloudSTTChain.filter { seenSTT.insert($0).inserted }
        s.cloudSTTChain += STTProviderID.allCases.filter { !seenSTT.contains($0) }
        return s
    }

    // Отсутствующие в сохранённом JSON поля получают значения по умолчанию: настройки переживают обновления приложения.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppSettings()
        func v<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            (try? c.decodeIfPresent(T.self, forKey: key)) ?? fallback
        }
        schemaVersion = v(.schemaVersion, 1)
        modelIDs = v(.modelIDs, d.modelIDs)
        chain = v(.chain, d.chain)
        hedgeAfter = v(.hedgeAfter, d.hedgeAfter)
        strongProvider = v(.strongProvider, d.strongProvider)
        customBaseURL = v(.customBaseURL, d.customBaseURL)
        firstTokenTimeout = v(.firstTokenTimeout, d.firstTokenTimeout)
        cloudSTTEnabled = v(.cloudSTTEnabled, d.cloudSTTEnabled)
        cloudSTTChain = v(.cloudSTTChain, d.cloudSTTChain)
        recognitionBackend = v(.recognitionBackend, d.recognitionBackend)
        whisperModel = v(.whisperModel, d.whisperModel)
        recognitionAccuracy = v(.recognitionAccuracy, d.recognitionAccuracy)
        ukrainianWhisperFinal = v(.ukrainianWhisperFinal, d.ukrainianWhisperFinal)
        whisperReviseAllLanguages = v(.whisperReviseAllLanguages, d.whisperReviseAllLanguages)
        audioSource = v(.audioSource, d.audioSource)
        recognitionPromptFromBank = v(.recognitionPromptFromBank, d.recognitionPromptFromBank)
        language = v(.language, d.language)
        pauseThresholdMs = v(.pauseThresholdMs, d.pauseThresholdMs)
        questionPauseMs = v(.questionPauseMs, d.questionPauseMs)
        speculativeAnswers = v(.speculativeAnswers, d.speculativeAnswers)
        checkOnPartial = v(.checkOnPartial, d.checkOnPartial)
        separateQuestions = v(.separateQuestions, d.separateQuestions)
        strictCitations = v(.strictCitations, d.strictCitations)
        autoSessionTerms = v(.autoSessionTerms, d.autoSessionTerms)
        languageFilter = v(.languageFilter, d.languageFilter)
        preciseQuestion = v(.preciseQuestion, d.preciseQuestion)
        saveQuestionAudio = v(.saveQuestionAudio, d.saveQuestionAudio)
        questionAudioRetentionDays = v(.questionAudioRetentionDays, d.questionAudioRetentionDays)
        saveDiscardedAudio = v(.saveDiscardedAudio, d.saveDiscardedAudio)
        neuralSpeechGate = v(.neuralSpeechGate, d.neuralSpeechGate)
        ownerVoiceOnly = v(.ownerVoiceOnly, d.ownerVoiceOnly)
        rehearsalWithInterviewer = v(.rehearsalWithInterviewer, d.rehearsalWithInterviewer)
        ownerVoiceThreshold = v(.ownerVoiceThreshold, d.ownerVoiceThreshold)
        micNoiseSuppression = v(.micNoiseSuppression, d.micNoiseSuppression)
        ownerSpeechContext = v(.ownerSpeechContext, d.ownerSpeechContext)
        ownerVoiceClarification = v(.ownerVoiceClarification, d.ownerVoiceClarification)
        mode = v(.mode, d.mode)
        useProfile = v(.useProfile, d.useProfile)
        activeProfileID = v(.activeProfileID, d.activeProfileID)
        lastSessionConfig = v(.lastSessionConfig, d.lastSessionConfig)
        answerStyle = v(.answerStyle, d.answerStyle)
        bankThreshold = v(.bankThreshold, d.bankThreshold)
        embeddingModel = v(.embeddingModel, d.embeddingModel)
        piiFilterEnabled = v(.piiFilterEnabled, d.piiFilterEnabled)
        historyRetentionDays = v(.historyRetentionDays, d.historyRetentionDays)
        panelOpacity = v(.panelOpacity, d.panelOpacity)
        panelFontSize = v(.panelFontSize, d.panelFontSize)
        theme = v(.theme, d.theme)
        interfaceLanguage = v(.interfaceLanguage, d.interfaceLanguage)
        panelWidth = v(.panelWidth, d.panelWidth)
        panelZoom = v(.panelZoom, d.panelZoom)
        panelHiddenFromCapture = v(.panelHiddenFromCapture, d.panelHiddenFromCapture)
        hotkeys = v(.hotkeys, d.hotkeys)
        answerKeyChoice = v(.answerKeyChoice, d.answerKeyChoice)
        answerFunctionKeyCode = v(.answerFunctionKeyCode, d.answerFunctionKeyCode)
        onboardingCompleted = v(.onboardingCompleted, d.onboardingCompleted)
        monthlyBudgetUSD = v(.monthlyBudgetUSD, d.monthlyBudgetUSD)
        geminiFreeTier = v(.geminiFreeTier, d.geminiFreeTier)
        paidProvidersSuspended = v(.paidProvidersSuspended, d.paidProvidersSuspended)
    }
}

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self { min(max(self, range.lowerBound), range.upperBound) }
}
