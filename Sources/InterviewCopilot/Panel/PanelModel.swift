import CopilotCore
import Foundation
import Observation

/// Состояние живого оверлея — R-16, COPILOT-09 R-07…R-11, R-17.
@MainActor
@Observable
final class PanelModel {
    /// Общее состояние слушания. Ответы — отдельно, в `history` (они живут и после конца сессии).
    enum State: Equatable {
        case idle            // «Выберите источник»
        case listening
        case paused
        case error(String)
        case noPermission
        case downloading(Double)
        /// Сессии нет — приложение не слушает (COPILOT-09 R-02).
        case noSession
    }

    /// Распознавание вопроса (R-08, решение владельца Q4) — переходы и показ в `QuestionDetection` (CopilotCore, AC-04).
    typealias Detection = QuestionDetection

    /// Режим поля чата (R-10).
    enum ChatMode: String, CaseIterable {
        case question = "Вопрос"
        case refine = "Уточнить ответ"
        case session = "На всю сессию"
    }

    struct Line: Identifiable, Equatable {
        let id: Int
        let text: String
        /// Отфильтровано (COPILOT-05 R-06): «язык de» — серым, по клику — ответ.
        var filtered: String? = nil
        /// Предварительный текст фразы (COPILOT-15 R-04): приглушённый стиль до итогового текста вопроса.
        var provisional = false
    }

    var state: State = .idle
    var sourceName: String?
    var detection: Detection = .idle
    /// COPILOT-32 R-07: плашка проверки вопроса последнего автоматического хода; nil — нет плашки.
    var questionCheck: QuestionCheckStatus?
    /// Расшифровка собеседника (последние 6) и текущая частичная.
    var lines: [Line] = []
    var partial: String?
    var transcriptExpanded = false

    /// Ответы сессии с историей ←/→ (R-09).
    var history = AnswerHistory()
    var strongModelAvailable = false
    var strongModelName = "Claude"
    var strongModelHint = "Нет ключа Anthropic"

    // Внешний вид (R-16, R-18 Panel, COPILOT-09 R-11).
    var baseFontSize: Double = 14
    var zoom: Double = 1
    var fontSize: Double { (baseFontSize * zoom).rounded() }
    var hotkeys: [HotkeyAction: HotkeyBinding] = [:]
    var collapsed = false

    /// ⌘-сочетания, которые не удалось зарегистрировать (заняты другим приложением) — для них подсказка ⌃⌥.
    var sessionHotkeysFailed: Set<HotkeyAction> = []

    /// Подсказка клавиши: в сессии — ⌘-схема (Q10), вне сессии и если ⌘ занято — ⌃⌥.
    func hotkey(_ action: HotkeyAction) -> String {
        if sessionActive, !sessionHotkeysFailed.contains(action), let b = HotkeyBinding.sessionDefaults[action] { return b.displayString }
        return (hotkeys[action] ?? HotkeyBinding.defaults[action] ?? HotkeyBinding(keyCode: 0, modifiers: 0)).displayString
    }

    func setTranscript(_ finals: [ListeningController.TranscriptLine], partial: String?) {
        lines = finals.suffix(6).map { Line(id: $0.id, text: $0.text, filtered: $0.filtered, provisional: $0.provisional) }
        self.partial = partial
    }

    /// Непрерывная живая строка собеседника (как в ParakeetAI, COPILOT-27 R-11): предыдущие слова не исчезают, когда начинается следующая фраза.
    var tickerText: String {
        var chunks = lines.filter { $0.filtered == nil }.map(\.text)
        if let partial, !partial.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            chunks.append(partial)
        }
        return chunks.joined(separator: "  ·  ")
    }

    // Задача со скриншота (COPILOT-09 R-15): миниатюры снимков; голосовые уточнения относятся к ней.
    var taskImages: [Data] = []
    var taskSolved = false
    /// Условие задачи из решения (P05: «Two Sum — найти пару с суммой target»).
    var taskTitle: String?
    var onCloseTask: (() -> Void)?

    // Самопроверка (COPILOT-06/07).
    var ownerAnswering = false
    var selfTest = false

    // Сессия (COPILOT-09 R-02, R-05).
    var sessionActive = false
    var sessionTimer: String?
    var planNotice: String?
    var callDetected: String?
    var autoGenerate = true
    /// Режим источника звука в 1 клик (COPILOT-27 R-06): Звонок / Микрофон / Весь Mac.
    var quickAudioMode: QuickAudioMode = .call
    var onSelectAudioMode: ((QuickAudioMode) -> Void)?
    /// Короткий бейдж активного движка STT («Deepgram», «Speechmatics», «Groq Cloud», «Local»).
    var activeSTTBadge = "Local"
    /// Указания на сессию, добавленные из чата (видны значками, снимаются кликом).
    var sessionNotes: [String] = []

    // Звук (R-08): уровни для индикаторов и «не слышу звонок».
    var micLevel: Float = -120
    var callLevel: Float = -120
    /// Секунд без сигнала звонка во время сессии; nil — сигнал есть или проверка неуместна.
    var callSilentSeconds: Int?
    /// Системный микрофон по умолчанию замьючен в macOS (`kAudioDevicePropertyMute == 1`).
    var micHardwareMuted = false
    var onUnmuteMic: (() -> Void)?
    /// COPILOT-16 R-06: «Слушаю весь звук Mac…»; `allSystemCallApp` — имя запущенного приложения звонка для «Только звонок».
    var allSystemNoticeVisible = false
    var allSystemCallApp: String?
    var onAllSystemCallOnly: (() -> Void)?
    var onDismissAllSystem: (() -> Void)?
    /// COPILOT-16 R-05: микрофон ≥ 10 с даёт цифровой ноль при выключенном mute; имя входа — для подсказки.
    var micSilent = false
    var micSilentDevice: String?
    /// COPILOT-16 R-04: две английские фразы подряд отброшены в сессии на uk/ru — подсказка «Разрешить английский».
    var englishNoticeVisible = false
    var onAllowEnglish: (() -> Void)?

    // Чат (R-10).
    var chatOpen = false
    var chatMode: ChatMode = .question
    var chatText = ""

    // Приватность (R-17).
    var hiddenFromCapture = false
    var visibilityResult: String?
    var checkingVisibility = false
    /// Метка для проверки видимости: на долю секунды оверлей заливается контрольным цветом.
    var visibilityProbe = false

    // Действия — подключает AppDelegate.
    var onCopy: (() -> Void)?
    var onAnswerFiltered: ((String) -> Void)?
    /// COPILOT-23 R-13/R-14: клик по фразе расшифровки — ответить на неё версией показанного вопроса.
    var onAnswerPhrase: ((String) -> Void)?
    var onStrongModel: (() -> Void)?
    var onOpenSettings: (() -> Void)?
    var onRetry: (() -> Void)?
    var onOpenPermissions: (() -> Void)?
    var onCreateSession: (() -> Void)?
    /// Быстрый старт в 1 клик без 3-шагового мастера: сразу слушает любой звонок на Mac + микрофон.
    var quickSessionType: SessionType = .interview
    var quickProfileID: String = ""
    var quickSubject: String = ""
    var quickProfiles: [ProfileInfo] = []
    var onQuickStart: ((SessionType, String?) -> Void)?
    var onEndSession: (() -> Void)?
    var onStartDetectedCall: (() -> Void)?
    var onDismissDetectedCall: (() -> Void)?
    var onAnswerNow: (() -> Void)?
    var onScreenshot: (() -> Void)?
    var onToggleChat: (() -> Void)?
    var onChatSubmit: ((String, ChatMode) -> Void)?
    var onQuickRefine: ((String) -> Void)?
    var onClearTranscript: (() -> Void)?
    var onRetryAnswer: ((Int) -> Void)?
    var onRemoveSessionNote: ((Int) -> Void)?
    var onToggleAuto: (() -> Void)?
    var onSelectLanguage: ((RecognitionLanguage) -> Void)?
    var language: RecognitionLanguage = .uk
    var onZoom: ((Int) -> Void)?
    var onNextScreen: (() -> Void)?
    var onToggleCollapse: (() -> Void)?
    var onHidePanel: (() -> Void)?
    var onTogglePrivate: (() -> Void)?
    var onCheckVisibility: (() -> Void)?
    var onOwnerAnswer: (() -> Void)?
    /// «Микрофон выкл.» (COPILOT-18): приложение игнорирует микрофон владельца. Не путать с `micHardwareMuted` (mute macOS).
    var ownerMicOff = false
    /// Кнопка доступна: сессия на созвоне со звуком приложения/системы (в самопроверке и тестовом звонке микрофон — единственный вход).
    var ownerMicAvailable = false
    /// COPILOT-23 R-13: фразы кликабельны только в живой сессии без паузы и не в тестовом звонке.
    var phraseClickEnabled = false
    var onToggleOwnerMic: (() -> Void)?
    /// COPILOT-21 R-01: кнопка «Пауза» видна в живой сессии, но не в тестовом звонке. Состояние паузы — `state == .paused`.
    var pauseAvailable = false
    var onTogglePause: (() -> Void)?
    /// «Уточнение голосом» взведено: следующая фраза владельца уточняет вопрос (COPILOT-18 D9).
    var voiceClarifyArmed = false
    var onVoiceClarify: (() -> Void)?

    // Голосовой ввод вопроса (COPILOT-23): состояние для поля чата; вид — P-04.
    var voiceAvailability: VoiceQuestionAvailability = .hidden
    var voiceRecording = false
    var voiceDecoding = false
    var voiceStartedAt: Date?
    var voiceNotice: String?
    /// COPILOT-26 R-10: «Слышу: …» — текст, который уйдёт при нажатии (ручной режим; пусто — строки нет). Рисует P-06.
    var heardText = ""
    /// COPILOT-26 R-04: notice на 2 с (нажатие без нового текста), показывается на месте строки «Слышу».
    var answerNotice: String?
    /// COPILOT-26 R-09: нажатие ждёт конца фразы («Жду конца фразы…»).
    var answerWaiting = false
    /// COPILOT-26 R-09: клавиша на кейкапе кнопки («⌥» или выбранная F-клавиша); пусто — клавиша выключена.
    var answerKeyLabel = "⌥"
    /// COPILOT-26 R-12: название клавиши ответа для текстов («⌥ справа», «F5»); nil — клавиша выключена.
    var answerKeyName: String?
    /// COPILOT-26 R-09, R-11f: кнопки «Ответить» нет в ИИ-собеседовании (mock).
    var answerButtonHidden = false
    /// Ручной режим: «Ответить» — главное действие, «Слышу» видна (R-09, R-10). Автоматический режим — прежний вид.
    var manualAnswer: Bool { !autoGenerate && !answerButtonHidden }
    /// R-10: строка «Слышу» / notice; только в живой сессии без паузы, не в mock, не в автоматическом режиме.
    var heardLine: (text: String, isNotice: Bool)? {
        guard sessionActive, !collapsed, !paused, manualAnswer else { return nil }
        if let n = answerNotice { return (n, true) }
        return heardText.isEmpty ? nil : (heardText, false)
    }
    /// R-09: причина недоступности кнопки (пауза, запись голоса); nil — доступна.
    var answerBlockedReason: String? {
        if paused { return L("На паузе") }
        if voiceRecording || voiceDecoding { return L("Идёт запись голоса") }
        return nil
    }
    var onVoiceToggle: (() -> Void)?
    var onVoiceStop: (() -> Void)?
    var onVoiceSend: (() -> Void)?
    var onVoiceCancel: (() -> Void)?

    /// COPILOT-21 R-02: действие доступно (на паузе — только заметка «Сессия»).
    var paused: Bool { state == .paused }
    func allows(_ action: PauseGate.Action) -> Bool { PauseGate.allows(action, paused: paused) }
    /// Подсказка кнопки: на паузе у заблокированной — «На паузе», иначе обычная.
    func help(_ action: PauseGate.Action, _ normal: String) -> String { allows(action) ? normal : L("На паузе") }

    func selectPrevious() { history.selectPrevious() }
    func selectNext() { history.selectNext() }
}
