import AppKit
import CopilotCore

@main
@MainActor
enum InterviewCopilotMain {
    static func main() {
        // Служебный режим для scripts/build-app.sh: отрисовать иконку приложения в .iconset.
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--export-iconset"), i + 1 < args.count {
            do {
                try ParrotIcon.exportIconset(to: URL(fileURLWithPath: args[i + 1]))
                exit(0)
            } catch {
                FileHandle.standardError.write(Data("export-iconset: \(error)\n".utf8))
                exit(1)
            }
        }

        if let i = args.firstIndex(of: "--smoke-screenshot"), i + 1 < args.count {
            setvbuf(stdout, nil, _IOLBF, 0)
            exit(SmokeTest.screenshot(path: args[i + 1]))
        }
        if let i = args.firstIndex(of: "--ui-snapshots"), i + 1 < args.count {
            setvbuf(stdout, nil, _IOLBF, 0)
            NSApplication.shared.setActivationPolicy(.accessory)
            exit(UISnapshots.run(to: URL(fileURLWithPath: args[i + 1])))
        }
        if let i = args.firstIndex(of: "--smoke-memory") {
            setvbuf(stdout, nil, _IOLBF, 0)
            exit(SmokeTest.memory(runs: (i + 1 < args.count ? Int(args[i + 1]) : nil) ?? 3))
        }
        if let i = args.firstIndex(of: "--smoke-task"), i + 1 < args.count {
            setvbuf(stdout, nil, _IOLBF, 0)
            exit(SmokeTest.task(path: args[i + 1]))
        }
        if args.contains("--smoke-review") {
            setvbuf(stdout, nil, _IOLBF, 0)
            exit(SmokeTest.review())
        }
        if args.contains("--smoke-carryover") {
            setvbuf(stdout, nil, _IOLBF, 0)
            exit(SmokeTest.carryover())
        }
        if args.contains("--smoke-session") {
            setvbuf(stdout, nil, _IOLBF, 0)
            exit(SmokeTest.session())
        }
        if args.contains("--smoke-prepare") {
            setvbuf(stdout, nil, _IOLBF, 0)
            exit(SmokeTest.prepare())
        }
        if args.contains("--smoke-panel-resize") {
            setvbuf(stdout, nil, _IOLBF, 0)
            NSApplication.shared.setActivationPolicy(.accessory)
            exit(SmokeTest.panelResize())
        }
        if let i = args.firstIndex(of: "--smoke-question-check") {
            setvbuf(stdout, nil, _IOLBF, 0)
            exit(SmokeTest.questionCheck(cases: i + 1 < args.count ? args[i + 1] : "evals/question-check/cases.jsonl"))
        }
        if args.contains("--smoke-llm") {
            setvbuf(stdout, nil, _IOLBF, 0)
            exit(SmokeTest.run())
        }

        let app = NSApplication.shared
        let delegate = AppDelegate(testCallOnly: args.contains("--test-call"), openInterviewer: args.contains("--ai-interview"),
                                   openSettings: args.contains("--settings"), openProfile: args.contains("--profile"))
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let testCallOnly: Bool
    private let openInterviewer: Bool
    /// `--settings`: открыть настройки (вкладка Keys) сразу при запуске — ввод ключей без мыши и меню.
    private let openSettings: Bool
    /// `--profile`: открыть окно «Профиль» при запуске (COPILOT-08) — загрузка резюме без мыши и меню.
    private let openProfile: Bool
    init(testCallOnly: Bool = false, openInterviewer: Bool = false, openSettings: Bool = false, openProfile: Bool = false) {
        self.testCallOnly = testCallOnly
        self.openInterviewer = openInterviewer && !testCallOnly
        self.openSettings = openSettings
        self.openProfile = openProfile
        super.init()
    }
    private let model = AppModel()
    private lazy var testCall = TestCallController(listening: listening)
    // «Без профиля» (R-40): интервьюер не видит резюме и вакансию и задаёт общие вопросы.
    private lazy var interviewer = InterviewerController(listening: listening, model: model, profile: { [bank, model] in
        model.settings.useProfile ? bank.profile : Profile(name: MenuLayout.noProfileTitle)
    })
    private lazy var listening = ListeningController(model: model)
    private var menuBar: MenuBarController?
    private lazy var settingsWindow = SettingsWindowController(model: model, hotkeyFailures: { [weak self] in
        self?.hotkeys?.failures ?? [:]
    }, stylePreviewContext: { [weak self] in
        guard let self else { return nil }
        // Ответ по умолчанию (R-12) — предпросмотр по активному профилю, как собеседование.
        return StylePreview.Context(settings: self.model.settings, secrets: self.model.secrets,
                                    profile: self.model.settings.useProfile ? self.bank.profile : nil,
                                    generalInstructions: self.bank.generalInstructions,
                                    language: self.model.settings.language.whisperCode ?? "uk")
    })
    /// Главное окно (COPILOT-09 этап 6, P12): «Сегодня», «Сессии», «Профили», «ИИ-собеседование», «Настройки».
    private let workspaceModel = WorkspaceModel()
    private lazy var workspace = WorkspaceWindowController(
        workspace: workspaceModel, model: model, bank: bank, sessions: sessions, reviews: reviews, carryover: carryover,
        hotkeyFailures: { [weak self] in self?.hotkeys?.failures ?? [:] },
        stylePreviewContext: { [weak self] in
            guard let self else { return nil }
            return StylePreview.Context(settings: self.model.settings, secrets: self.model.secrets,
                                        profile: self.model.settings.useProfile ? self.bank.profile : nil,
                                        generalInstructions: self.bank.generalInstructions,
                                        language: self.model.settings.language.whisperCode ?? "uk")
        })
    private lazy var permissionsWindow = PermissionsWindowController(listening: listening)
    private lazy var onboarding: OnboardingWindowController = makeOnboarding()

    private func makeOnboarding() -> OnboardingWindowController {
        OnboardingWindowController(model: model, listening: listening) { [weak self] in
            self?.onboarding.close()
            self?.listening.enterStandby()
            self?.bank.retryEmbedderIfMissing()   // модель эмбеддингов могла быть скачана только что
        }
    }
    private let panelModel = PanelModel()
    private lazy var panel = PanelController(model: panelModel)
    private lazy var turns = TurnController(thresholdMs: model.settings.pauseThresholdMs)
    private let bank = BankController()
    private lazy var answers = AnswerController(model: model, bank: bank, panel: panelModel)
    private let sessions = SessionController()
    private lazy var reviews = ReviewController(store: sessions.store, model: model, bank: bank)
    private lazy var carryover = CarryoverController(store: sessions.store, model: model, bank: bank)
    private lazy var historyWindow = SessionHistoryWindowController(sessions: sessions, reviews: reviews, carryover: carryover)
    private lazy var profileWindow = ProfileWindowController(bank: bank, model: model)
    /// Живая сессия и мастер «Создать сессию» (COPILOT-09).
    private let liveSession = LiveSessionController()
    private lazy var wizard = SessionWizardController(model: model, bank: bank, listening: listening) { [weak self] config in
        self?.startSession(config)
    }
    private lazy var usage: UsageMeter = {
        let url = Bundle.main.url(forResource: "pricing", withExtension: "json")
            ?? URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Resources/pricing.json")
        let pricing = (try? Pricing.load(url)) ?? Pricing.empty
        return UsageMeter(pricing: pricing, storage: AppPaths.root.appendingPathComponent("usage.json"))
    }()
    private var hotkeys: HotkeyCenter?
    /// Клавиша ответа (COPILOT-26 R-07): монитор правого ⌥ на время сессии; ставится в `sessionStarted`, снимается в `sessionEnded`.
    private var answerKeyMonitor: AnswerKeyMonitor?
    private var answerNoticeTask: Task<Void, Never>?
    private var lastSettings: AppSettings?

    func applicationWillTerminate(_ notification: Notification) {
        // Модели освобождаются до выхода: иначе ggml-metal падает в статических деструкторах.
        testCall.stopServer()
        interviewer.stopServer()
        sessions.finish()
        restoreSourceAfterMicFallback()   // COPILOT-37 F5: выход посреди звонка
        bank.shutdown()
        listening.shutdown()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Log.app.notice("\(AppBuildInfo.current.logLine, privacy: .public)")   // COPILOT-37 R-20
        purgeQuestionAudio()
        // COPILOT-37 R-11: срок хранения истории — при запуске, а не только при старте следующей сессии.
        sessions.retentionDays = model.settings.historyRetentionDays
        sessions.applyRetention()
        // COPILOT-38 R-09: a review cut off by quitting the app right after End continues from where it stopped.
        for id in SessionRecord.interruptedReviews(sessions.store.list()) {
            Log.app.notice("review_resume reason=interrupted")
            reviews.start(id)
        }
        // Язык интерфейса (COPILOT-10) — до первого окна и меню: английская таблица из пакета, при запуске из `.build` — из Resources.
        L10n.loadTable(bundle: .main, fallbackDirectory: URL(fileURLWithPath: "Resources"))
        UILanguage.shared.apply(model.settings.interfaceLanguage)
        MainMenu.install()
        let menuBar = MenuBarController(onAction: { [weak self] action in self?.handle(action) })
        menuBar.sourceMenuData = { [weak self] in
            (self?.model.settings.audioSource ?? .auto, ListeningController.runningApps())
        }
        menuBar.onSelectSource = { [weak self] value in self?.micFallback.ownerChangedSource(); self?.model.settings.audioSource = value }
        menuBar.onSelectMode = { [weak self] mode in self?.model.settings.mode = mode }
        menuBar.onSelectLanguage = { [weak self] lang in self?.model.settings.language = lang }
        menuBar.onSelectUseProfile = { [weak self] use in self?.model.settings.useProfile = use }
        menuBar.onSelectProfile = { [weak self] id in
            self?.bank.select(id)
            self?.model.settings.useProfile = true
        }
        menuBar.onSelectStrongModel = { [weak self] p in self?.model.settings.strongProvider = p }
        menuBar.providersWithKeys = { [weak self] in
            Set(ProviderID.allCases.filter { self?.model.hasKey[$0] == true })
        }
        menuBar.strongProvider = { [weak self] in self?.model.settings.strongProvider ?? .anthropic }
        self.menuBar = menuBar

        hotkeys = HotkeyCenter { [weak self] action in self?.handle(action) }
        lastSettings = model.settings
        applyAppearance()
        applySettings(force: true)

        model.onChange = { [weak self] in self?.settingsChanged() }
        model.onSTTKeysChange = { [weak self] in self?.listening.cloudSTTSettingsChanged() }
        listening.onChange = { [weak self] in self?.refreshUI() }
        listening.onLevels = { [weak self] in
            guard let self, self.liveSession.isActive, self.panel.isVisible else { return }
            self.updateLevels()
        }
        listening.onTranscript = { [weak self] event in
            guard let self else { return }
            if self.testCall.active { self.testCall.handleTranscript(event); return }
            guard !self.testCallOnly else { return }
            // ИИ-собеседование: вопрос сверяется с текстом модели и при этом идёт в обычные подсказки, как на созвоне.
            if self.interviewer.active { self.interviewer.handleCallTranscript(event) }
            self.turns.handle(event)
            // Собеседник снова говорит — прежний статус распознавания устарел.
            if case .speechStarted = event, self.panelModel.detection != .idle {
                self.panelModel.detection = self.panelModel.detection.next(on: .speechStarted)
            }
            if case .final(let u, let text, let lang, _, _) = event {
                self.sessions.addUtterance(id: u, text: text, language: lang)
            }
        }
        listening.onOwnerSpeaking = { [weak self] speaking, t in
            guard let self, !self.testCall.active else { return }
            self.turns.ownerSpeaking(speaking, at: t)
        }
        testCall.onBegin = { [weak self] in
            self?.answers.cancel()
            self?.turns.stop()
        }
        testCall.onEnd = { [weak self] in
            guard let self else { return }
            if !self.testCallOnly, self.liveSession.isActive, !self.listening.isPaused { self.turns.start() }
            self.refreshUI()
        }
        testCall.onPermissions = { [weak self] in self?.permissionsWindow.show() }
        listening.onOwnerTranscript = { [weak self] event in self?.interviewer.handleOwnerTranscript(event) }
        interviewer.onOwnerAnswer = { [weak self] text in
            self?.memory.addAnswer(text)
            self?.saveMemory()
        }
        interviewer.onPermissions = { [weak self] in self?.permissionsWindow.show() }
        interviewer.onUsage = { [weak self] provider, modelID, u in self?.recordUsage(provider, modelID, u) }
        interviewer.onProviderError = { [weak self] provider, error in
            self?.usage.recordError(provider: provider, error: error)
            self?.refreshUI()
        }
        turns.onTurn = { [weak self] turn in self?.turnCompleted(turn) }
        turns.onHeardText = { [weak self] text in self?.panelModel.heardText = text }   // COPILOT-26 R-10
        turns.onNotice = { [weak self] text in self?.showAnswerNotice(text) }   // R-04: пустое ожидание
        turns.onPressWaiting = { [weak self] waiting in self?.panelModel.answerWaiting = waiting }   // R-09
        turns.onDraft = { [weak self] text, turnID in self?.draftReady(text, turnID: turnID) }
        turns.onDraftCancel = { [weak self] in self?.answers.cancelDraft() }
        turns.onPrecheck = { [weak self] text in
            guard let self else { return }
            self.questionGate.checker = self.questionChecker()
            self.questionGate.precheck(partial: text)
        }
        turns.onPrecheckCancel = { [weak self] in self?.questionGate.cancelPrecheck() }
        // COPILOT-15: вопрос хода — повторное распознавание звука целиком; текст фраз только предварительный.
        turns.redecode = { [weak self] utterances, turn, provisional in
            await self?.listening.redecodeQuestion(utterances: utterances, turn: turn, provisional: provisional)
        }
        turns.draftRedecode = { [weak self] utterances, turn in
            await self?.listening.redecodeQuestion(utterances: utterances, turn: turn, provisional: "", release: false)
        }
        turns.voiceRedecode = { [weak self] utterances in await self?.listening.redecodeVoiceQuestion(utterances: utterances) }
        turns.onVoiceChange = { [weak self] in self?.voiceStateChanged() }
        turns.onVoiceOutcome = { [weak self] outcome in self?.voiceOutcome(outcome) }
        turns.onQuestionText = { [weak self] utterances, text in self?.listening.replaceQuestionLines(utterances: utterances, with: text) }
        listening.onTranscriberReplaced = { [weak self] in self?.turns.transcriberReplaced() }
        turns.voiceRelease = { [weak self] utterances in self?.listening.releaseQuestionAudio(utterances: utterances) }
        listening.onFiltered = { [weak self] text in self?.turns.filtered(text) }
        // R-07: Whisper по звуку вопроса уточняет только память, историю и отчёт; показанная подсказка не меняется.
        // COPILOT-22 R-12: результат относится к одной части хода (`utterances`); у склеенного хода части приходят в любом порядке.
        listening.onHistoryText = { [weak self] turn, utterances, old, new, language, seconds in
            guard let self else { return }
            self.answers.refineTicketRoot(turn: turn, old: old, new: new, audioSeconds: seconds)
            self.memory.reviseText(old, to: new, scope: .questions)
            self.sessions.reviseQuestion(utterances: utterances, text: new, language: language)
            self.saveMemory()
        }
        // Образец голоса записан или удалён в настройках (COPILOT-05 R-03).
        NotificationCenter.default.addObserver(forName: ListeningController.voicePrintChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.listening.voiceSettingsChanged() }
        }
        panelModel.onAnswerFiltered = { [weak self] text in
            guard let self, self.pauseAllows(.chatQuestion) else { return }
            self.turns.answerFiltered(text)
        }
        // COPILOT-23 R-14: фраза — версия показанного вопроса; нет записи на экране — обычный новый вопрос (R-10). В тестовом звонке заблокировано.
        panelModel.onAnswerPhrase = { [weak self] text in
            guard let self, !self.testCall.active, !self.testCallOnly, self.liveSession.isActive, self.pauseAllows(.phraseClick),
                  self.turns.voicePhase == .idle, !self.turns.voiceDecoding else { return }
            if !self.answers.answerPhrase(text) { self.turns.answerFiltered(text) }
        }

        panelModel.onOpenSettings = { [weak self] in self?.workspace.show(.settings) }
        panelModel.onOpenPermissions = { [weak self] in self?.permissionsWindow.show() }
        panelModel.onRetry = { [weak self] in
            guard let self else { return }
            if self.liveSession.isActive { self.listening.start() } else { self.listening.enterStandby() }
        }
        panelModel.onCreateSession = { [weak self] in self?.showWizard() }
        panelModel.onQuickStart = { [weak self] type, profileID in self?.quickStartSession(type: type, profileID: profileID) }
        panelModel.onUnmuteMic = { [weak self] in
            DefaultInputMute.unmute()
            self?.panelModel.micHardwareMuted = DefaultInputMute.isMuted()
        }
        panelModel.onAllowEnglish = { [weak self] in
            self?.listening.allowEnglish()
            self?.panelModel.englishNoticeVisible = false
        }
        panelModel.onAllSystemCallOnly = { [weak self] in self?.listening.switchToCallOnly() }
        panelModel.onDismissAllSystem = { [weak self] in self?.listening.dismissAllSystemNotice() }
        panelModel.onEndSession = { [weak self] in self?.liveSession.end() }
        panelModel.onStartDetectedCall = { [weak self] in
            guard let self else { return }
            self.startSession(self.wizard.defaultConfig())
        }
        panelModel.onDismissDetectedCall = { [weak self] in self?.liveSession.dismissDetectedCall() }
        setupOverlayActions()
        // Ширина, выбранная мышью (COPILOT-11), — в настройки: слайдер и следующий запуск видят ее.
        panel.onResizedByUser = { [weak self] width in
            guard let self, abs(self.model.settings.panelWidth - width) > 1 else { return }
            self.model.settings.panelWidth = width
        }
        answers.onTaskChange = { [weak self] task in
            self?.panelModel.taskImages = task?.images ?? []
            self?.panelModel.taskSolved = task.map { !$0.solution.isEmpty } ?? false
            self?.panelModel.taskTitle = task?.statement
        }
        answers.onTopicReconstructed = { [weak self] rawQuestion, cleanHeading in
            guard let self else { return }
            self.sessionVocabulary.recordTopic(cleanHeading)
            if rawQuestion.trimmingCharacters(in: .whitespacesAndNewlines) != cleanHeading {
                self.memory.reviseText(rawQuestion, to: cleanHeading, scope: .questions)
                self.saveMemory()
            }
        }
        panelModel.onCloseTask = { [weak self] in self?.answers.clearTask() }
        liveSession.onStart = { [weak self] config in self?.sessionStarted(config) }
        liveSession.onEnd = { [weak self] config in self?.sessionEnded(config) }
        liveSession.onTick = { [weak self] in self?.refreshUI() }
        liveSession.runningApps = { ListeningController.runningApps().map(\.bundleID) }
        liveSession.detectionAllowed = { [weak self] in
            guard let self else { return false }
            return !self.testCall.active && !self.interviewer.active && self.model.settings.onboardingCompleted
        }
        answers.session = { [weak self] in
            guard let self, self.liveSession.isActive else { return nil }
            return self.liveSession.effectiveConfig
        }

        bank.onChange = { [weak self] in
            self?.updateRecognitionPrompt()
            self?.updateFilterTerms()
            self?.refreshUI()
        }
        // В промпт — только реплики интервьюера, прошедшие фильтры (серые строки COPILOT-05 не идут).
        answers.transcript = { [weak self] in self?.listening.transcript.filter { $0.filtered == nil }.map(\.text) ?? [] }
        answers.onUsage = { [weak self] provider, modelID, u in self?.recordUsage(provider, modelID, u) }
        answers.onProviderError = { [weak self] provider, error in
            self?.usage.recordError(provider: provider, error: error)
            self?.refreshUI()
        }
        answers.onAnswer = { [weak self] record in
            guard let self else { return }
            self.sessions.addAnswer(record)
            // COPILOT-06: подсказка — в обмен этого хода (замена ответа, если он не записан, и разбор после звонка).
            if !record.text.isEmpty, record.turn.id >= 0 { self.memory.setHint(record.text, forTurn: record.turn.id); self.saveMemory() }
        }
        // COPILOT-22 R-13: действия владельца заканчивают склейку; R-09: «—» на новой версии возвращает прежнюю подсказку в память.
        answers.onEndGlue = { [weak self] in self?.turns.endGlue() }
        answers.glueReason = { [weak self] in self?.turns.glueReason ?? "window" }
        answers.onGlueRestored = { [weak self] turn, hint in
            guard let self else { return }
            self.memory.setHint(hint, forTurn: turn.id)
            self.saveMemory()
        }
        answers.onNotAQuestion = { [weak self] turn in
            guard let self else { return }
            self.panelModel.detection = self.panelModel.detection.next(on: .notAQuestion)
            guard self.memory.dropUnanswered(turnID: turn.id) else { return }
            self.saveMemory()
        }
        // COPILOT-06: ответы владельца — в обменах памяти интервью (с привязкой к exchangeID при перебивании).
        answers.memory = memory
        answers.embed = { [weak self] in self?.bank.embedFunction }
        listening.currentExchangeID = { [weak self] in self?.memory.currentExchangeID }
        listening.onOwnerMicChanged = { [weak self] off in
            guard let self else { return }
            self.sessions.micMuteChanged(off: off)
            self.panelModel.ownerMicOff = off
            if off, self.voiceClarify.isArmed { self.voiceClarify.disarm(); self.voiceClarifyChanged() }   // D9: при выключенном микрофоне режим не живёт
            self.refreshUI()
        }
        listening.onOwnerSaid = { [weak self] text, exchangeID, interrupted in
            guard let self else { return }
            // Если владелец не был перебит, а сам повторил или уточнил вопрос — обновляем/создаём подсказку без кнопок.
            // COPILOT-18 D1: только если владелец включил «Уточнение голосом»; по умолчанию его речь — лишь ответ в памяти.
            // D9: одноразовое «Уточнение голосом» (кнопка / ⇧⌘U) обходит настройку, но только для одной следующей фразы.
            let forced = self.voiceClarify.consume(interrupted: interrupted)
            if forced { self.voiceClarifyChanged() }
            if forced || self.model.settings.ownerVoiceClarification, !interrupted, !self.testCall.active, !self.testCallOnly, self.liveSession.isActive,
               self.liveSession.config.type != .mock {
                let age = self.answers.lastQuestionAge, active = self.answers.hasActiveQuestion
                let decision = forced
                    ? OwnerQuestionDetector.detectForced(text: text, secondsSinceLastQuestion: age, hasActiveQuestion: active)
                    : OwnerQuestionDetector.detect(text: text, secondsSinceLastQuestion: age, hasActiveQuestion: active)
                if decision != .none {
                    Log.metrics.notice("owner_question_trigger decision=\(decision.logName, privacy: .public)")
                    if case .newQuestion(let q) = decision {
                        self.memory.addQuestion(q, turnID: nil)
                        self.saveMemory()
                    }
                    self.answers.handleOwnerQuestion(decision)
                    return
                }
            }
            self.memory.addAnswer(text, toExchangeID: exchangeID)
            self.sessions.addOwnerUtterance(text)
            self.saveMemory()
        }
        listening.onOwnerAnswerRevised = { [weak self] old, new, exchangeID in
            self?.memory.reviseAnswer(old, to: new, inExchangeID: exchangeID)
            self?.saveMemory()
        }
        if testCallOnly {
            listening.enterStandby()
            testCall.start()
            refreshUI()
            return
        }
        sessions.currentSource = { [weak self] in self?.listening.source.displayName }
        sessions.onStopAudioSaving = { [weak self] in self?.listening.stopSavingAudio() }   // COPILOT-37 N2
        bank.onActiveProfileChange = { [weak self] id in self?.model.settings.activeProfileID = id }
        bank.start(embeddingModel: model.settings.embeddingModel, activeProfileID: model.settings.activeProfileID)

        // COPILOT-09 R-02: без сессии приложение не слушает; модель распознавания загружается заранее.
        listening.enterStandby()
        liveSession.startTicking()
        model.verifyModelIDs()
        refreshUI()
        panel.show()
        onboarding.state.onProgress = { [weak self] progress in
            guard let self else { return }
            if let progress { self.panelModel.state = .downloading(progress) }
            else { self.updateListeningPanelState() }
        }
        onboarding.state.refresh()
        if !model.settings.onboardingCompleted || !onboarding.state.allModelsPresent {
            // S-09: мастер первого запуска (разрешения → ключ → модели).
            onboarding.show()
        } else if listening.phase == .noPermission {
            // AC-13: без разрешения — понятное состояние и инструкция, без падения.
            permissionsWindow.show()
        }
        reviews.activeSessionID = { [weak self] in self?.sessions.current?.id }
        carryover.activeSessionID = { [weak self] in self?.sessions.current?.id }
        carryover.sessionLive = { [weak self] in self?.liveSession.isActive ?? false }
        setupWorkspace()
        if openInterviewer { handle(MenuAction.aiInterview) }
        if openSettings { workspace.show(.settings) }
        if openProfile { workspace.show(.profiles) }
        // P12: главное окно — домашний экран; при первом запуске сначала мастер.
        if model.settings.onboardingCompleted, !openSettings, !openProfile, !openInterviewer { workspace.show(.today) }
    }

    private func recordUsage(_ provider: ProviderID, _ modelID: String, _ u: TokenUsage) {
        let s = model.settings
        if usage.record(provider: provider, model: modelID, usage: u, settings: s), !s.paidProvidersSuspended {
            // Лимит месяца: платные провайдеры выключаются до подтверждения владельцем (R-18 Budget).
            model.settings.paidProvidersSuspended = true
            Log.app.notice("monthly budget reached, paid providers suspended")
        }
        refreshUI()
    }

    private func settingsChanged() {
        applyAppearance()
        UILanguage.shared.apply(model.settings.interfaceLanguage)
        applySettings(force: false)
        refreshUI()
    }

    /// Тема окон (COPILOT-10): «как в системе» — appearance не задается; оверлей закреплен темным в PanelController.
    private func applyAppearance() {
        let wanted: NSAppearance? = switch model.settings.theme {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
        if NSApp.appearance?.name != wanted?.name { NSApp.appearance = wanted }
    }

    /// Глобальные сочетания. F-клавиша ответа (COPILOT-26 R-07) занимает клавишу во всех приложениях, поэтому регистрируется
    /// только на время живой сессии (review P-09 F6); правый ⌥ идёт через монитор сессии.
    private func registerGlobalHotkeys(inSession: Bool) {
        let s = model.settings
        var bindings = Dictionary(uniqueKeysWithValues: HotkeyAction.allCases.filter { $0 != .answerKey }.map { ($0, s.hotkey($0)) })
        if inSession, s.answerKeyChoice == .functionKey { bindings[.answerKey] = HotkeyBinding(keyCode: s.answerFunctionKeyCode, modifiers: 0) }
        hotkeys?.register(bindings)
        panelModel.sessionHotkeysFailed = Set(hotkeys?.sessionFailures ?? [])
    }

    private func applySettings(force: Bool) {
        let s = model.settings
        let old = lastSettings ?? s
        sessions.retentionDays = s.historyRetentionDays
        if liveSession.isActive, s.useProfile != old.useProfile { sessions.profileUseChanged(s.useProfile) }   // COPILOT-37 R-13
        // COPILOT-26 R-07: смена клавиши ответа во время сессии — монитор ⌥ ставится или снимается сразу.
        if liveSession.isActive, force || s.answerKeyChoice != old.answerKeyChoice {
            installAnswerKeyMonitor(for: liveSession.config)
        }
        if force || s.hotkeys != old.hotkeys || s.answerKeyChoice != old.answerKeyChoice || s.answerFunctionKeyCode != old.answerFunctionKeyCode {
            registerGlobalHotkeys(inSession: liveSession.isActive)
        }
        if !force && s.audioSource != old.audioSource { listening.sourceSettingChanged() }
        if !force && (s.recognitionBackend != old.recognitionBackend || s.whisperModel != old.whisperModel || s.recognitionAccuracy != old.recognitionAccuracy || s.ukrainianWhisperFinal != old.ukrainianWhisperFinal
            || s.whisperReviseAllLanguages != old.whisperReviseAllLanguages) {
            testCall.recognitionChanged()
            interviewer.recognitionChanged()
            listening.recognitionSettingsChanged()
        }
        if !force && s.language != old.language { listening.languageSettingChanged() }
        if !force && (s.cloudSTTEnabled != old.cloudSTTEnabled || s.cloudSTTChain != old.cloudSTTChain) {
            listening.cloudSTTSettingsChanged()
        }
        if force || s.neuralSpeechGate != old.neuralSpeechGate { listening.speechGateSettingChanged() }
        if force || s.ownerVoiceOnly != old.ownerVoiceOnly || s.ownerVoiceThreshold != old.ownerVoiceThreshold
            || s.rehearsalWithInterviewer != old.rehearsalWithInterviewer { listening.voiceSettingsChanged() }
        if force || s.micNoiseSuppression != old.micNoiseSuppression { listening.noiseSuppressionSettingChanged() }
        if !force && s.ownerSpeechContext != old.ownerSpeechContext { listening.ownerSpeechSettingChanged() }
        if force { updateFilterTerms() }
        if force || s.pauseThresholdMs != old.pauseThresholdMs || s.questionPauseMs != old.questionPauseMs {
            turns.setThreshold(s.pauseThresholdMs, questionMs: s.questionPauseMs)
        }
        turns.draftsEnabled = s.speculativeAnswers
        turns.precheckEnabled = s.checkOnPartial
        questionGate.checkOnPartial = s.checkOnPartial
        turns.setSeparateQuestions(s.separateQuestions)
        questionGate.separateQuestions = s.separateQuestions
        if !s.checkOnPartial { questionGate.cancelPrecheck() }
        CustomEndpoint.shared.update(from: s)   // адрес своего API для «Проверить» (COPILOT-04 R-06)
        if !s.speculativeAnswers { answers.cancelDraft() }
        if !force && s.embeddingModel != old.embeddingModel { bank.embeddingModelChanged(s.embeddingModel) }
        if force || s.recognitionPromptFromBank != old.recognitionPromptFromBank { updateRecognitionPrompt() }
        panel.apply(s)
        answers.refreshStrongModelAvailability()
        lastSettings = s
    }

    /// Словарь терминов фильтра языка: встроенный + слова латиницей из резюме, вакансии и базы (COPILOT-05 R-05).
    private func updateFilterTerms() {
        // COPILOT-32 R-18: + термины владельца (профиль и сессия).
        listening.setTerms(TermDictionary.forProfile(bank.profile, cards: bank.cards, sessionTerms: sessionVocabulary.snapshot().terms))
    }

    private func updateRecognitionPrompt() {
        let checkLanguage = model.settings.language == .auto ? "uk" : model.settings.language.rawValue
        let snapTopics = sessionVocabulary.snapshot()
        questionCheckAutoKeywords = RecognitionVocabulary.keywords(cards: bank.cards, materials: bank.materialTexts,
                                                                   extraTexts: [bank.profile.job, bank.profile.resume, bank.profile.stories],
                                                                   sessionSubject: snapTopics.subject, language: checkLanguage,
                                                                   maxCount: QuestionCheck.maxTerms)
        guard model.settings.recognitionPromptFromBank else {
            listening.setRecognitionPrompt(nil)
            listening.setRecognitionKeywords(nil)
            return
        }
        let cards = bank.cards
        let materials = bank.materialTexts
        let profile = bank.profile
        let extra = [profile.job, profile.resume, profile.stories]
        let vocab = sessionVocabulary
        listening.setRecognitionPrompt { language in
            let snap = vocab.snapshot()
            return RecognitionVocabulary.prompt(cards: cards, materials: materials, extraTexts: extra,
                                                sessionSubject: snap.subject, recentTopics: snap.recentTopics,
                                                language: language)
        }
        listening.setRecognitionKeywords { provider, language in
            let snap = vocab.snapshot()
            if provider == .geminiLive {
                return RecognitionVocabulary.geminiLive(terms: snap.terms + profile.terms, subject: snap.subject,
                                                        cards: cards, language: language)
            }
            return RecognitionVocabulary.keywords(cards: cards, materials: materials, extraTexts: extra,
                                                  sessionSubject: snap.subject, recentTopics: snap.recentTopics,
                                                  ownerTerms: profile.terms + snap.terms, language: language)
        }
    }

    private func refreshUI() {
        var state = model.menuState(listening: listening.listeningStatus, profileName: bank.profile.name,
                                    cardCount: bank.cards.count)
        state.bankError = bank.error
        state.profiles = bank.profiles
        state.activeProfileID = bank.activeID
        state.statusLine = usage.statusLine
        state.hotkeys = model.settings.hotkeys
        state.panelVisible = panel.isVisible
        state.selfTest = listening.source == .microphone && !testCall.active && !interviewer.active
        state.ownerAnswering = listening.ownerAnswering
        state.sessionActive = liveSession.isActive
        state.sessionTimer = liveSession.clock?.elapsedText()
        menuBar?.state = state

        workspaceModel.sessionActive = liveSession.isActive
        workspaceModel.sessionTimer = liveSession.clock?.elapsedText()
        workspaceModel.recognitionStatus = listening.sttStatus
        workspaceModel.recognizerReady = listening.recognizerLoaded
        panelModel.sessionActive = liveSession.isActive
        panelModel.sessionTimer = liveSession.clock?.elapsedText()
        panelModel.planNotice = liveSession.planNotice
        panelModel.callDetected = liveSession.detectedCall

        panelModel.sourceName = listening.source.displayName
        let allSystem = liveSession.isActive ? listening.allSystemNotice : nil
        if panelModel.allSystemNoticeVisible != (allSystem != nil) { panelModel.allSystemNoticeVisible = allSystem != nil }
        if panelModel.allSystemCallApp != allSystem?.callApp?.name { panelModel.allSystemCallApp = allSystem?.callApp?.name }
        panelModel.ownerAnswering = listening.ownerAnswering
        panelModel.ownerMicOff = listening.ownerMicOff
        panelModel.voiceClarifyArmed = voiceClarify.isArmed
        panelModel.voiceAvailability = voiceAvailability()
        panelModel.ownerMicAvailable = liveSession.isActive && liveSession.config.type != .mock && !testCall.active && !testCallOnly
            && listening.ownerMicSwitchAvailable
        panelModel.pauseAvailable = liveSession.isActive && !testCall.active && !testCallOnly
        panelModel.phraseClickEnabled = liveSession.isActive && !testCall.active && !testCallOnly && !listening.isPaused
            && turns.voicePhase == .idle && !turns.voiceDecoding   // F5: во время голосового вопроса клик по фразе не работает
        panelModel.quickProfiles = bank.profiles
        if panelModel.quickProfileID.isEmpty || !bank.profiles.contains(where: { $0.id == panelModel.quickProfileID }) {
            panelModel.quickProfileID = bank.activeID ?? bank.profiles.first?.id ?? ""
        }
        panelModel.selfTest = state.selfTest
        panelModel.setTranscript(listening.transcript, partial: listening.partialText)
        panelModel.answerButtonHidden = liveSession.isActive && liveSession.config.type == .mock   // R-11f
        panelModel.answerKeyLabel = answerKeyLabel()
        panelModel.answerKeyName = model.settings.answerKeyName
        panelModel.autoGenerate = liveSession.isActive ? liveSession.config.autoGenerate : (model.settings.lastSessionConfig?.autoGenerate ?? true)
        panelModel.language = model.settings.language
        panelModel.quickAudioMode = QuickAudioMode.from(model.settings.audioSource)
        panelModel.activeSTTBadge = listening.activeSTTBadge
        panelModel.sessionNotes = liveSession.notes
        // Ответы живут в истории панели и после конца сессии — общее состояние только про слушание.
        if let progress = onboarding.state.overallProgress {
            panelModel.state = .downloading(progress)
        } else {
            updateListeningPanelState()
        }
        updateLevels()
    }

    private func updateListeningPanelState() {
        switch listening.phase {
        case .noPermission: panelModel.state = .noPermission
        case .idle: panelModel.state = .idle
        case .paused: panelModel.state = .paused
        case .standby: panelModel.state = .noSession
        case .error(let message): panelModel.state = .error(message)
        case .listening: panelModel.state = .listening
        }
    }

    // MARK: Звук в оверлее (COPILOT-09 R-08)

    private var lastCallSignalAt = Date()
    private var muteCheckTick = 0
    private var micSilence = MicSilenceDetector()

    /// Уровни микрофона и звонка; «не слышу звонок N с» — только в сессии со звуком приложения (не в самопроверке).
    private func updateLevels() {
        // Шаг 3 дБ и запись только при изменении: шапка не перерисовывается 10 раз в секунду без нужды.
        // COPILOT-18: пока микрофон выключен в Copilot, индикатор молчит — приложение его не слышит.
        let mic = listening.ownerMicOff ? Float(-120) : (listening.micLevelDB / 3).rounded() * 3, call = (listening.levelDB / 3).rounded() * 3
        if panelModel.micLevel != mic { panelModel.micLevel = mic }
        if panelModel.callLevel != call { panelModel.callLevel = call }
        if panelModel.englishNoticeVisible != listening.englishNoticeVisible { panelModel.englishNoticeVisible = listening.englishNoticeVisible }
        // Раз в ~1 с проверяем, не замьючен ли микрофон системой macOS (kAudioDevicePropertyMute == 1).
        if liveSession.isActive, listening.phase == .listening {
            muteCheckTick += 1
            if muteCheckTick >= 10 {
                muteCheckTick = 0
                let muted = DefaultInputMute.isMuted()
                if panelModel.micHardwareMuted != muted { panelModel.micHardwareMuted = muted }
            }
        } else if panelModel.micHardwareMuted {
            panelModel.micHardwareMuted = false
            muteCheckTick = 0
        }
        // COPILOT-16 R-05: микрофон молчит (цифровой ноль) при выключенном mute — уведомление и одна запись в журнал за эпизод.
        let now = Double(DispatchTime.now().uptimeNanoseconds) / 1e9
        let active = liveSession.isActive && listening.micExpected
        if micSilence.update(levelDB: listening.micLevelDB, muted: panelModel.micHardwareMuted, active: active, now: now) {
            let device = DefaultInputMute.deviceName()
            panelModel.micSilentDevice = device
            Log.audio.notice("mic_silent seconds=\(Int(self.micSilence.silentSeconds)) device=\(device ?? "?", privacy: .private) muted=false")
        }
        if panelModel.micSilent != micSilence.isSilent { panelModel.micSilent = micSilence.isSilent }
        // Предупреждение «не слышу звонок» — только если пользователь явно выбрал конкретное приложение (.app),
        // а не универсальный авто-захват (где можно нажать «Быстрый старт» заранее, до открытия звонка).
        let explicitAppSource: Bool = if case .app = model.settings.audioSource { true } else { false }
        guard liveSession.isActive, listening.phase == .listening, explicitAppSource, liveSession.config.type != .mock else {
            if panelModel.callSilentSeconds != nil { panelModel.callSilentSeconds = nil }
            lastCallSignalAt = Date()
            return
        }
        if listening.levelDB > Preflight.callSignalDB { lastCallSignalAt = Date() }
        let silent = Int(Date().timeIntervalSince(lastCallSignalAt))
        let notice = silent >= 10 ? silent : nil
        if panelModel.callSilentSeconds != notice { panelModel.callSilentSeconds = notice }
    }

    private func turnCompleted(_ turn: Turn) {
        guard !testCall.active, !testCallOnly else { return }
        if turn.forced, panelModel.history.isRepeat(of: turn.text) {
            Log.app.info("turn \(turn.id) ignored: repeated Answer while the answer is still coming")
            return
        }
        panelModel.detection = panelModel.detection.next(on: .turnCompleted)
        // COPILOT-43: the review reads the repaired words, also of phrases the check never turns into a question.
        sessions.restoreQuestion(questionGate.repair?(turn.newPartText).text ?? turn.newPartText, turnID: turn.id,
                                 utterances: turn.utterances, continuation: false)
        // COPILOT-32 R-01, R-09: автоматический ход сначала проверяется (вопрос / жду продолжения / не вопрос);
        // ручной ход и ход без ключа Groq отвечаются сразу. Ответ — в `answerTurn`.
        if turn.manual || turn.forced {
            resetQuestionGate()   // владелец попросил ответ сам: ожидающий текст отвечен этим ходом
            answerTurn(questionGate.repaired(turn))   // COPILOT-41 R-05: no check, but the same repair and marks
            return
        }
        questionGate.checker = questionChecker()
        turns.setShortTurnsToCheck(questionGate.checker != nil)
        Task { @MainActor [weak self] in await self?.questionGate.submit(turn) }
    }

    /// COPILOT-32 R-05: проверка вопроса — маленькая модель Groq; нет ключа Groq или модель не задана — проверки нет.
    private func questionChecker() -> QuestionChecking? {
        let modelID = model.settings.modelIDs.groqCheck.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !modelID.isEmpty, model.secrets.contains(.groq) else { return nil }
        if let cached = cachedQuestionChecker, cached.model == modelID { return cached }
        let secrets = model.secrets
        let checker = QuestionChecker(keys: { secrets.keys(.groq).map(\.key) }, model: modelID)
        cachedQuestionChecker = checker
        return checker
    }

    /// Предмет и термины для проверки (R-19): термины владельца первыми, затем автоматические ключевые слова.
    private func questionCheckContext() -> QuestionCheckContext {
        let snap = sessionVocabulary.snapshot()
        let terms = RecognitionVocabulary.mergedTerms(profileTerms: bank.profile.terms, sessionTerms: snap.terms,
                                                      autoKeywords: questionCheckAutoKeywords)
        return QuestionCheckContext(subject: snap.subject, terms: QuestionCheck.cappedTerms(terms))
    }

    /// COPILOT-41 F-2: the detector (term sets) is rebuilt only when a term source changes, not on every precheck partial.
    private var cachedGluedWords: (sources: [[String]], detector: GluedWords)?

    private func gluedWords() -> GluedWords {
        // COPILOT-42 R-03: the session language picks «Що таке» / «Что такое» for a lead-in with no language letters.
        let language = model.settings.language == .ru ? "ru" : "uk"
        let sources = [bank.profile.terms, sessionVocabulary.snapshot().terms, questionCheckAutoKeywords, [language]]
        if let cached = cachedGluedWords, cached.sources == sources { return cached.detector }
        let detector = GluedWords(lexicon: SystemSpellLexicon.shared, terms: questionCheckContext().terms,
                                  sessionLanguage: language)
        cachedGluedWords = (sources, detector)
        return detector
    }

    /// R-07: плашка проверки; «Не вопрос» и «Вопрос» гаснут через 2 с, «Жду продолжения» держится до следующего хода.
    private func questionCheckStatusChanged(_ status: QuestionCheckStatus?) {
        questionStatusToken += 1
        panelModel.questionCheck = status
        guard status == .notQuestion || status == .question else { return }
        let token = questionStatusToken
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard let self, self.questionStatusToken == token else { return }
            self.panelModel.questionCheck = nil
        }
    }

    /// Ход, который нужно отвечать (вопрос после проверки, fail-open или ручной): память, история, проход Whisper, ответ.
    private func answerTurn(_ turn: Turn) {
        guard !testCall.active, !testCallOnly else { return }
        // Если владелец говорил и его прервали коротким вопросом — гарантируем сброс его речи в ПРЕДЫДУЩИЙ обмен
        // до добавления нового вопроса в память.
        listening.flushOwnerForInterruption()
        // COPILOT-43: …and the delivered (repaired / check-restored) question replaces them.
        sessions.restoreQuestion(turn.question, turnID: turn.id, utterances: turn.utterances, continuation: turn.isContinuation)
        if turn.isContinuation {
            // COPILOT-22 R-11: один обмен на ход — тот же обмен получает полный текст (или добавляется заново, если его убрало «—»);
            // записи хода в сессии переименовываются, пересобранная подсказка заменит их.
            memory.extendQuestion(turn.question, turnID: turn.id)
            sessions.retitleTurn(id: turn.id, question: turn.question)
        } else {
            memory.addQuestion(turn.question, turnID: turn.id)
        }
        turns.setAllowShortFollowUps(true)
        saveMemory()
        // Проход Whisper по звуку части хода (COPILOT-22 R-12): у продолжения `utterances` и `newPartText` — только новой части,
        // поэтому проход правит свой кусок склеенного вопроса и свои строки, а не затирает первую часть.
        if !turn.utterances.isEmpty {
            listening.submitHistoryPass(utterances: turn.utterances, turn: turn.id, text: turn.newPartText)
        }
        answers.handle(turn)
    }

    // MARK: Память интервью (COPILOT-06)

    let memory = InterviewMemory()
    let sessionVocabulary = LiveSessionVocabulary()
    /// COPILOT-32: проверка вопроса перед ответом.
    private lazy var questionGate: QuestionGate = {
        let gate = QuestionGate(checker: nil, context: { [weak self] in
            self?.questionCheckContext() ?? QuestionCheckContext(subject: "", terms: [])
        })
        gate.onAnswer = { [weak self] turn in self?.turns.markAnswered(turn.closesGlue, turnID: turn.id); self?.answerTurn(turn) }   // COPILOT-38 R-03
        gate.onStatus = { [weak self] status in self?.questionCheckStatusChanged(status) }
        gate.onNoAnswer = { [weak self] in self?.turns.markAnswered(false); self?.answers.cancelDraft() }   // R-02: черновик не забирается
        gate.silenceMs = { [weak self] in self?.turns.interviewerSilenceMs() }   // COPILOT-37 R-23
        // COPILOT-41: glued / split words repaired with the system uk + ru dictionaries before the check and the hint.
        if SystemSpellLexicon.shared.isAvailable {
            gate.repair = { [weak self] text in
                (self?.gluedWords() ?? GluedWords(lexicon: SystemSpellLexicon.shared)).repair(text)
            }
        }
        return gate
    }()
    private var cachedQuestionChecker: QuestionChecker?
    private var questionStatusToken = 0
    /// Автоматические ключевые слова для проверки вопроса — пересчитываются вместе со словарём распознавания.
    private var questionCheckAutoKeywords: [String] = []

    /// Clear, пауза, начало и конец сессии: ожидающий текст проверки забывается, плашка снимается (R-03).
    private func resetQuestionGate() {
        questionGate.reset()
        questionCheckStatusChanged(nil)
    }

    private func saveMemory() {
        sessions.updateExchanges(memory.all)
    }

    // MARK: Сессия (COPILOT-09 R-01, R-02, R-06)

    private func showWizard() {
        guard !liveSession.isActive else { panel.show(); return }
        wizard.show()
    }

    /// Старт из мастера или из предложения «Начать сессию?».
    private func startSession(_ config: SessionConfig) {
        guard !liveSession.isActive, !testCall.active || liveSession.phase == .ending else { return }
        liveSession.start(config)
    }

    /// Быстрый старт в 1 клик (без 3 шагов мастера): использует выбранный пользователем режим источника («Звонок» / «Микрофон» / «Весь Mac»).
    /// COPILOT-37 R-01: «Сохранять расшифровку» и «Разбор после End» берутся из последнего выбора мастера, а не включаются заново.
    /// COPILOT-37 R-04: без разрешения Screen Capture источник не подменяется микрофоном молча — владелец выбирает явно.
    private func quickStartSession(type: SessionType, profileID: String?) {
        switch QuickStartPlan.source(desired: panelModel.quickAudioMode, current: model.settings.audioSource,
                                     screenCaptureGranted: Permissions.screenCaptureGranted) {
        case .start(let source):
            model.settings.audioSource = source
        case .needsMicrophoneConsent:
            switch askMicrophoneInsteadOfCall() {
            case .useMicrophone:
                micFallback.begin(replacing: model.settings.audioSource)   // COPILOT-37 F5: только на этот звонок
                model.settings.audioSource = .microphone
                panelModel.quickAudioMode = .microphone
            case .openSettings:
                NSWorkspace.shared.open(Permissions.screenCaptureSettingsURL)
                Log.app.info("quick_start blocked reason=no_screen_capture choice=settings")
                return
            case .cancel:
                Log.app.info("quick_start blocked reason=no_screen_capture choice=cancel")
                return
            }
        }
        let config = QuickStartPlan.config(base: wizard.defaultConfig(), type: type, profileID: profileID ?? bank.activeID,
                                           subject: panelModel.quickSubject, language: model.settings.language)
        workspaceModel.quickSessionType = type
        panelModel.quickSessionType = type
        if let id = config.profileID { panelModel.quickProfileID = id }
        startSession(config)
        if !liveSession.isActive { restoreSourceAfterMicFallback() }
        panel.show()
    }

    /// COPILOT-37 F5: выбор «Слушать микрофон» действует до End; настройка источника не остаётся «Микрофоном».
    private var micFallback = MicrophoneFallback()
    private func restoreSourceAfterMicFallback() {
        guard let previous = micFallback.end(current: model.settings.audioSource) else { return }
        model.settings.audioSource = previous
        panelModel.quickAudioMode = QuickAudioMode.from(previous)
        Log.app.info("quick_start mic_fallback restored")
    }

    private enum MicrophoneFallbackChoice { case useMicrophone, openSettings, cancel }

    /// Нет доступа к звуку звонка: спросить, слушать ли микрофон. До ответа ничего не захватывается.
    private func askMicrophoneInsteadOfCall() -> MicrophoneFallbackChoice {
        let alert = NSAlert()
        alert.messageText = L("Нет доступа к звуку звонка")
        alert.informativeText = L("Без разрешения «Запись экрана и системного звука» приложение не слышит звонок. Можно слушать микрофон Mac вместо звука звонка: тогда ваш голос и всё, что слышно в комнате, станет каналом вопросов и при включённом облачном распознавании может уйти провайдеру распознавания. Микрофон — только на этот звонок: после End источник звука вернётся прежний.")
        alert.addButton(withTitle: L("Отмена"))
        alert.addButton(withTitle: L("Слушать микрофон"))
        alert.addButton(withTitle: L("Открыть настройки"))
        NSApp.activate()
        switch alert.runModal() {
        case .alertSecondButtonReturn: return .useMicrophone
        case .alertThirdButtonReturn: return .openSettings
        default: return .cancel
        }
    }

    /// Сессия начата: профиль, язык, память, история, слушание и ходы. Границы интервью теперь задаёт сессия
    /// (раньше — тишина 30 мин и смена приложения звонка, COPILOT-06 R-05).
    /// COPILOT-17 R-10: старые файлы звука вопросов удаляются всегда, даже при выключенном сохранении.
    private func purgeQuestionAudio() {
        let days = model.settings.questionAudioRetentionDays
        DispatchQueue.global(qos: .utility).async { QuestionAudioStore().purge(olderThanDays: days) }
    }

    private func sessionStarted(_ c: SessionConfig) {
        cancelScreenshotTask()
        if let id = c.profileID { bank.select(id) }
        model.settings.useProfile = c.type == .interview || c.type == .mock || c.type == .exam
        if model.settings.language != c.language { model.settings.language = c.language }
        model.settings.lastSessionConfig = c.defaultsForNext()
        panelModel.quickSubject = c.subject
        // COPILOT-35 R-05: пустое поле терминов → термины из материалов профиля (и вакансии); в лог — только число.
        let autoTermsOn = model.settings.autoSessionTerms
        let typedEmpty = c.terms.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let withJob = c.type == .interview || c.type == .mock
        let extracted = autoTermsOn && typedEmpty
            ? MaterialTerms.extract(materials: bank.materialTexts, subject: "", jobDescription: withJob ? c.applyingJob(to: bank.profile).job : "",
                                    language: c.language, ownerTerms: bank.profile.terms)
            : []
        let sessionTerms = SessionTerms.runtime(text: c.terms, isAuto: c.termsAuto, extracted: extracted, enabled: autoTermsOn)
        Log.metrics.notice("\(SessionTerms.logLine(auto: sessionTerms.auto), privacy: .public)")
        sessionVocabulary.reset(subject: c.subject, terms: sessionTerms.terms)
        Task.detached(priority: .utility) { SystemSpellLexicon.shared.warmUp() }   // COPILOT-41: first check loads the dictionaries
        updateRecognitionPrompt()
        updateFilterTerms()
        resetQuestionGate()
        panel.setInSession(true)
        listening.sessionStartedAt = Date()
        listening.resetOwnerMic()
        resetVoiceClarify()
        listening.setHintWaitsForWhisper(PreciseQuestionMode.waits(mode: model.settings.preciseQuestion, session: c.type, language: c.language))
        memory.reset()
        turns.endGlue()
        // COPILOT-27 R-07: отбрасываем пустой бэкченнел («добре, дякую», «ага») и поддерживаем короткие уточнения с первого же хода.
        turns.setAllowShortFollowUps(c.type == .exam || c.type == .interview)
        turns.setShortTurnsToCheck(questionChecker() != nil)   // COPILOT-32 P-08: 2 слова решает проверка
        answers.cancel()
        sessions.start(source: listening.source.displayName, retentionDays: model.settings.historyRetentionDays, config: c)
        // COPILOT-37 R-10: имена файлов аудио — от того же времени начала, что и запись истории (удаление одной сессии).
        if let started = sessions.current?.startedAt { listening.sessionStartedAt = started }
        sessions.profileUseChanged(model.settings.useProfile)   // R-13
        turns.autoEnabled = c.autoGenerate   // COPILOT-26: выключено = ручной режим (press)
        panelModel.history.clear()
        panelModel.detection = panelModel.detection.next(on: .reset)
        panelModel.micHardwareMuted = DefaultInputMute.isMuted()
        answers.clearTask()
        // ⌘-схема ParakeetAI — только на время сессии (Q10).
        panelModel.sessionHotkeysFailed = Set(hotkeys?.registerSession() ?? [])
        if c.type == .mock {
            // ИИ-собеседование само управляет звуком (вопрос — звук браузера, ответ — микрофон).
            turns.start()
            interviewer.onEnd = liveSession.mockEndHandler()
            interviewer.start()
        } else {
            listening.startSession()
            turns.start()
        }
        installAnswerKeyMonitor(for: c)
        registerGlobalHotkeys(inSession: true)
        panel.show()
        refreshUI()
    }

    private func sessionEnded(_ c: SessionConfig) -> Task<Void, Never> {
        cancelScreenshotTask()   // COPILOT-37 R-05: снимок, начатый до End, не уходит модели
        removeAnswerKeyMonitor()
        listening.setHintWaitsForWhisper(false)
        purgeQuestionAudio()
        hotkeys?.unregisterSession()
        registerGlobalHotkeys(inSession: false)
        panelModel.sessionHotkeysFailed = []
        answers.clearTask()
        if panelModel.chatOpen { panelModel.chatOpen = false; panel.setChatFocus(false) }
        panel.setInSession(false)
        panelModel.detection = panelModel.detection.next(on: .reset)
        turns.stop()
        answers.cancel()
        resetQuestionGate()
        let browserCleanup = c.type == .mock ? interviewer.close() : testCall.close()
        let standby = listening.enterStandby()
        resetVoiceClarify()
        listening.resetOwnerMic()      // после standby: канал владельца не включается на миг; отрезок закрывается до finish()
        let record = sessions.finish()
        restoreSourceAfterMicFallback()   // COPILOT-37 F5
        refreshUI()
        // Разбор (R-13, Q15): сразу после End в фоне; окно открывается на этой сессии — расшифровка видна сразу.
        if c.reviewAfterEnd, c.saveTranscript, let record, record.canBeReviewed, sessions.store.load(record.id) != nil {
            reviews.start(record.id)
            workspace.show(.sessions, select: record.id)
        }
        return Task {
            await browserCleanup?.value
            await standby.value
        }
    }

    /// Опережающий запрос (COPILOT-04 R-01): ответ готовится до истечения паузы, показывается при ходе с тем же текстом.
    private func draftReady(_ text: String, turnID: Int) {
        guard !testCall.active, !testCallOnly else { return }
        panelModel.detection = panelModel.detection.next(on: .draftReady)
        answers.prefetch(text, turnID: turnID)
    }

    private func handle(_ action: HotkeyAction) {
        if (testCall.active || testCallOnly) && [.answerNow, .strongModel, .screenshot].contains(action) { return }
        if let gated = PauseGate.action(for: action), !pauseAllows(gated, name: "\(action)") { return }
        switch action {
        case .answerNow: answerPressed(source: "chord")
        case .togglePanel: togglePanel()
        case .togglePause: togglePause()
        case .strongModel: answers.askStrongModel()
        case .ownerAnswer: toggleOwnerAnswering()
        case .toggleMic: toggleOwnerMic()
        case .voiceClarify: toggleVoiceClarify()
        case .voiceQuestion: toggleVoiceQuestion()
        case .answerKey: answerPressed(source: "key")   // COPILOT-26 R-07: F-клавиша (Carbon)
        case .screenshot: takeScreenshot()
        case .newSession: showWizard()
        case .chat: toggleChat()
        case .clearTranscript: clearTranscript()
        case .previousAnswer: panelModel.selectPrevious()
        case .nextAnswer: panelModel.selectNext()
        }
    }

    // MARK: Оверлей (COPILOT-09 R-07…R-11, R-17)

    private func toggleChat() {
        guard liveSession.isActive else { return }
        // COPILOT-23 R-07: закрытие чата (Esc, ⌃⌥Space, кнопка) во время записи — отмена записи.
        if panelModel.chatOpen, turns.voicePhase != .idle || turns.voiceDecoding { turns.cancelVoiceQuestion(reason: "chat_closed") }
        panelModel.chatOpen.toggle()
        if panelModel.chatOpen {
            panelModel.chatMode = panelModel.history.current == nil ? .question : .refine
            if panelModel.collapsed { panel.setCollapsed(false) }
        }
        panel.setChatFocus(panelModel.chatOpen)
    }

    // MARK: Голосовой ввод вопроса (COPILOT-23)

    private func voiceAvailability() -> VoiceQuestionAvailability {
        listening.voiceQuestionAvailability(sessionActive: liveSession.isActive, type: liveSession.config.type,
                                            testCall: testCall.active || testCallOnly)
    }

    /// ⌃⌥V или кнопка микрофона в поле чата: начать запись; во время записи — ■.
    private func toggleVoiceQuestion() {
        guard pauseAllows(.voiceQuestion, name: "voiceQuestion") else { return }
        guard voiceAvailability() == .available else {
            Log.app.info("voice_question_ignored reason=unavailable")
            return
        }
        switch turns.voicePhase {
        case .recording:
            turns.stopVoiceQuestion(send: false)
            return
        case .stopping:
            return
        case .idle:
            // Ревью N1: пока идёт распознавание прошлой записи, новая не начинается — и чат с режимами не трогаем.
            if turns.voiceDecoding { Log.app.info("voice_question_ignored reason=decoding"); return }
        }
        resetVoiceClarify()      // один голосовой режим за раз (R-11c)
        panelModel.voiceNotice = nil
        panelModel.chatMode = .question
        if !panelModel.chatOpen {
            panelModel.chatOpen = true
            if panelModel.collapsed { panel.setCollapsed(false) }
            panel.setChatFocus(true)
        }
        if turns.startVoiceQuestion() {
            panelModel.voiceStartedAt = Date()
        } else {
            Log.app.info("voice_question_ignored reason=not_listening")
        }
        voiceStateChanged()
    }

    private func voiceStateChanged() {
        panelModel.voiceRecording = turns.voicePhase == .recording
        panelModel.voiceDecoding = turns.voiceDecoding
        if !panelModel.voiceRecording { panelModel.voiceStartedAt = nil }
        refreshUI()
    }

    private func voiceOutcome(_ outcome: TurnController.VoiceOutcome) {
        switch outcome {
        case .empty:
            panelModel.voiceNotice = L("Речь собеседника не распознана")
        case .text(let text, let send):
            if send {
                panelModel.chatOpen = false
                panel.setChatFocus(false)
                turns.answerFiltered(text)     // R-10: тот же путь, что у вопроса из чата — новый ход, новая запись истории
            } else {
                panelModel.chatMode = .question
                panelModel.chatText = text
            }
        }
        refreshUI()
    }

    /// Отправка из чата: вопрос — как голосовой ход; уточнение — новая версия ответа; указание — до конца сессии.
    private func chatSubmit(_ text: String, mode: PanelModel.ChatMode) {
        // COPILOT-21 R-02: на паузе вопрос и уточнение не уходят (чат остаётся открытым, текст не теряется); заметка «Сессия» — без модели.
        switch mode {
        case .question: guard pauseAllows(.chatQuestion, name: "chatQuestion") else { return }
        case .refine: guard pauseAllows(.chatRefine, name: "chatRefine") else { return }
        case .session: break
        }
        switch mode {
        case .question:
            turns.answerFiltered(text)
        case .refine:
            answers.refine(text, label: String(text.prefix(24)), kind: .custom)
        case .session:
            liveSession.addNote(text)
        }
        Log.app.info("chat submit mode=\(mode.rawValue, privacy: .public)")
        panelModel.chatOpen = false
        panel.setChatFocus(false)
        refreshUI()
    }

    /// Clear (решение владельца Q13): строка расшифровки и «последние реплики» следующего ответа; память интервью
    /// и сохранённая расшифровка остаются.
    private func clearTranscript() {
        listening.clearTranscript()
        turns.clearPending()
        resetQuestionGate()
        answers.cancelDraft()
        answers.clearTask()
        panelModel.detection = panelModel.detection.next(on: .reset)
        Log.app.info("transcript cleared")
        refreshUI()
    }

    private func setupWorkspace() {
        let initialType = model.settings.lastSessionConfig?.type ?? .interview
        let quickType: SessionType = (initialType == .mock) ? .interview : initialType
        workspaceModel.quickSessionType = quickType
        panelModel.quickSessionType = quickType
        panelModel.quickSubject = model.settings.lastSessionConfig?.subject ?? ""
        panelModel.quickProfileID = bank.activeID ?? bank.profiles.first?.id ?? ""
        wizard.onTestCall = { [weak self] in self?.handle(MenuAction.practice) }
        workspaceModel.onQuickStart = { [weak self] type, profileID in self?.quickStartSession(type: type, profileID: profileID) }
        workspaceModel.onCreateSession = { [weak self] in self?.showWizard() }
        workspaceModel.onTestCall = { [weak self] in self?.handle(MenuAction.practice) }
        workspaceModel.onMock = { [weak self] in self?.handle(MenuAction.aiInterview) }
        workspaceModel.onShowPanel = { [weak self] in self?.panel.show() }
        workspaceModel.onEndSession = { [weak self] in self?.liveSession.end() }
        workspaceModel.onOpenPermissions = { [weak self] in self?.permissionsWindow.show() }
    }

    private func setupOverlayActions() {
        panelModel.onAnswerNow = { [weak self] in
            guard let self, self.pauseAllows(.answerNow) else { return }
            self.answerPressed(source: "button")   // COPILOT-26 R-09: «Ответить»
        }
        panelModel.onScreenshot = { [weak self] in self?.takeScreenshot() }
        panelModel.onToggleChat = { [weak self] in self?.toggleChat() }
        panelModel.onChatSubmit = { [weak self] text, mode in self?.chatSubmit(text, mode: mode) }
        panelModel.onQuickRefine = { [weak self] chip in
            guard let self, self.pauseAllows(.chatRefine) else { return }
            self.answers.refine(self.answers.quickRefinement(chip) ?? chip, label: L(chip).lowercased(), kind: RefineKind.forChip(chip))
        }
        panelModel.onClearTranscript = { [weak self] in self?.clearTranscript() }
        panelModel.onRetryAnswer = { [weak self] id in
            guard let self, self.pauseAllows(.chatQuestion) else { return }
            self.answers.retry(entry: id)
        }
        panelModel.onRemoveSessionNote = { [weak self] i in
            self?.liveSession.removeNote(at: i)
            self?.refreshUI()
        }
        panelModel.onToggleAuto = { [weak self] in
            guard let self else { return }
            if self.liveSession.isActive {
                self.liveSession.setAutoGenerate(!self.liveSession.config.autoGenerate)
                self.turns.autoEnabled = self.liveSession.config.autoGenerate
            } else {
                var c = self.model.settings.lastSessionConfig ?? SessionConfig()
                c.autoGenerate.toggle()
                self.model.settings.lastSessionConfig = c
            }
            self.refreshUI()
        }
        panelModel.onSelectLanguage = { [weak self] lang in self?.model.settings.language = lang }
        panelModel.onSelectAudioMode = { [weak self] mode in
            guard let self else { return }
            self.micFallback.ownerChangedSource()
            self.model.settings.audioSource = mode.setting(preserving: self.model.settings.audioSource)
        }
        panelModel.onZoom = { [weak self] step in
            guard let self else { return }
            let z = step == 0 ? 1 : self.model.settings.panelZoom + Double(step) * 0.1
            self.model.settings.panelZoom = min(max(z, AppSettings.panelZoomRange.lowerBound), AppSettings.panelZoomRange.upperBound)
        }
        panelModel.onNextScreen = { [weak self] in self?.panel.moveToNextScreen() }
        panelModel.onToggleCollapse = { [weak self] in
            guard let self else { return }
            // Свернутая панель прячет поле чата: без этого она оставалась окном с клавиатурой, а набор текста уходил
            // в пустоту вместо звонка (AC-09, COPILOT-13).
            if !self.panelModel.collapsed, self.panelModel.chatOpen {
                self.panelModel.chatOpen = false
                self.panel.setChatFocus(false)
            }
            self.panel.setCollapsed(!self.panelModel.collapsed)
        }
        panelModel.onHidePanel = { [weak self] in self?.togglePanel() }
        panelModel.onTogglePrivate = { [weak self] in
            guard let self else { return }
            self.model.settings.panelHiddenFromCapture.toggle()
            self.panelModel.visibilityResult = nil
        }
        panelModel.onCheckVisibility = { [weak self] in
            guard let self else { return }
            self.panelModel.checkingVisibility = true
            Task {
                self.panelModel.visibilityResult = await self.panel.checkVisibility()
                self.panelModel.checkingVisibility = false
            }
        }
        panelModel.onOwnerAnswer = { [weak self] in self?.toggleOwnerAnswering() }
        panelModel.onVoiceToggle = { [weak self] in self?.toggleVoiceQuestion() }
        panelModel.onVoiceStop = { [weak self] in self?.turns.stopVoiceQuestion(send: false) }
        panelModel.onVoiceSend = { [weak self] in self?.turns.stopVoiceQuestion(send: true) }
        panelModel.onVoiceCancel = { [weak self] in self?.turns.cancelVoiceQuestion(reason: "cancel") }
        panelModel.onToggleOwnerMic = { [weak self] in self?.toggleOwnerMic() }
        panelModel.onVoiceClarify = { [weak self] in self?.toggleVoiceClarify() }
        panelModel.onTogglePause = { [weak self] in self?.togglePause() }
    }

    /// ⇧⌘M (в сессии) / ⌃⌥M или кнопка «Микрофон» в оверлее: Copilot перестаёт слушать микрофон владельца и снова слушает (COPILOT-18).
    private func toggleOwnerMic() {
        guard liveSession.isActive, liveSession.config.type != .mock, !testCall.active, !testCallOnly,
              listening.toggleOwnerMic() != nil else {
            Log.app.info("owner mic toggle ignored: no call session")
            return
        }
        refreshUI()
    }

    // MARK: «Уточнение голосом» одним разом (COPILOT-18 D9)

    private var voiceClarify = VoiceClarifyArm()
    private var voiceClarifyTimer: Task<Void, Never>?

    /// ⇧⌘U (в сессии) / ⌃⌥U или кнопка: взвести («следующая моя фраза уточняет вопрос») или отменить. Выключенный микрофон не включается молча.
    private func toggleVoiceClarify() {
        guard pauseAllows(.voiceClarify, name: "voiceClarify") else { return }
        guard liveSession.isActive, liveSession.config.type != .mock, !testCall.active, !testCallOnly,
              listening.ownerMicSwitchAvailable else {
            Log.app.info("voice clarify ignored: no call session")
            return
        }
        if listening.ownerMicOff, !voiceClarify.isArmed {
            Log.app.info("voice clarify ignored: owner mic is off")
            return
        }
        let armed = voiceClarify.toggle(now: Date())
        Log.app.notice("voice clarify \(armed ? "armed" : "cancelled", privacy: .public)")
        voiceClarifyChanged()
    }

    /// Состояние изменилось: таймер самоотключения (15 с, пока владелец говорит — ждём конца фразы) и панель.
    private func voiceClarifyChanged() {
        voiceClarifyTimer?.cancel()
        voiceClarifyTimer = nil
        if voiceClarify.isArmed {
            voiceClarifyTimer = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(VoiceClarifyArm.timeoutSeconds))
                while !Task.isCancelled, let self, self.voiceClarify.isArmed {
                    if self.voiceClarify.expire(now: Date(), ownerSpeaking: self.listening.ownerSpeaking) {
                        Log.app.notice("voice clarify timed out")
                        self.voiceClarifyChanged()
                        return
                    }
                    try? await Task.sleep(for: .seconds(1))
                }
            }
        }
        refreshUI()
    }

    /// Начало и конец сессии: режим не переживает сессию.
    private func resetVoiceClarify() {
        guard voiceClarify.isArmed else { return }
        voiceClarify.disarm()
        voiceClarifyChanged()
    }

    /// ⌃⌥A или пункт меню «Сейчас отвечаю я» (самопроверка, COPILOT-06/07).
    private func toggleOwnerAnswering() {
        guard pauseAllows(.ownerAnswer, name: "ownerAnswer") else { return }
        if !listening.toggleOwnerAnswering() { Log.app.info("owner answer ignored: not self-test source") }
        refreshUI()
    }

    /// ⌃⌥S — снимок задачи → сильная модель (без ключа Anthropic — Gemini), S-06.
    /// COPILOT-37 R-05: задача привязана к эпохе сессии (`ScreenshotRunner`): после End / паузы / новой сессии ничего не уходит.
    private func takeScreenshot() {
        guard pauseAllows(.screenshot, name: "screenshot") else { return }
        let settings = model.settings
        let secrets = model.secrets
        let language = listening.transcript.last?.language ?? settings.language.whisperCode
        panel.show()
        let started = TurnController.now()
        screenshots.start(
            capture: { try await ScreenshotService.captureDisplayUnderCursor() },
            prepare: {
                await Task.detached {   // чтение Keychain — не на главном потоке
                    ChainFactory.strong(settings: settings, secrets: secrets, providers: ChainFactory.providers(), fallbackToGemini: true)
                }.value
            },
            allowed: { [weak self] in self?.pauseAllows(.screenshot, name: "screenshot") ?? false },
            send: { [weak self] jpeg, chain in
                guard let self else { return }
                Log.metrics.notice("screenshot_captured bytes=\(jpeg.count) ms=\(Int(TurnController.now() - started))")
                guard let chain else {
                    self.screenshotFailed("Нет ключа ни для сильной модели, ни для Gemini")
                    return
                }
                self.answers.screenshot(jpeg, chain: chain, language: language)
            },
            failed: { [weak self] error in self?.screenshotFailed(L("Скриншот не получился: %@", "\(error)")) }
        )
    }

    private let screenshots = ScreenshotRunner<ProviderChain>()

    private func cancelScreenshotTask() { screenshots.cancel() }

    // MARK: Клавиша и кнопка ответа (COPILOT-26 R-01, R-04, R-07, R-11)

    /// Ставит монитор правого ⌥ на время сессии (R-07). Не ставится для mock, тестового звонка и F-клавиши.
    /// Без разрешения «Мониторинг ввода» монитор работает только в окнах приложения; состояние пишется в лог.
    private func installAnswerKeyMonitor(for c: SessionConfig) {
        removeAnswerKeyMonitor()
        guard c.type != .mock, !testCallOnly, model.settings.answerKeyChoice == .rightOption else { return }
        let monitor = AnswerKeyMonitor { [weak self] in self?.answerPressed(source: "key") }
        monitor.install()
        answerKeyMonitor = monitor
    }

    /// Надпись клавиши для кейкапа «Ответить» (R-09): «⌥» для правого ⌥, имя F-клавиши, пусто при «Выкл.».
    private func answerKeyLabel() -> String {
        switch model.settings.answerKeyChoice {
        case .rightOption: return "⌥"
        case .functionKey: return HotkeyBinding(keyCode: model.settings.answerFunctionKeyCode, modifiers: 0).displayString
        case .off: return ""
        }
    }

    private func removeAnswerKeyMonitor() {
        answerNoticeTask?.cancel()   // review F9: notice не переживает сессию
        panelModel.answerNotice = nil
        answerKeyMonitor?.remove()
        answerKeyMonitor = nil
    }

    /// Клавиша, кнопка или ⌃⌥↩. Автоматический режим — прежний `forceTurn`; ручной — `press` (R-02…R-05).
    /// Нажатие без нового текста показывает notice (R-04); ⌃⌥↩ в этом случае повторяет прошлый ход, как раньше.
    private func answerPressed(source: String) {
        guard answerPressAvailable(source: source) else { return }
        guard !turns.autoEnabled else { turns.forceTurn(); return }
        // ⌃⌥↩ без нового текста повторяет прошлый ход, но не во время ожидания конца фразы (review F1: иначе ход станет forced).
        let wasWaiting = turns.isPressWaiting
        if turns.press(source: source) == .nothingNew, !wasWaiting {
            if source == "chord" { turns.forceTurn() } else { showAnswerNotice(L("Нет нового текста от собеседника")) }
        }
    }

    /// R-11: нажатие доступно только в живой сессии без паузы, не в тестовом звонке, mock, при записи голоса;
    /// клавиша не срабатывает, пока в нашем текстовом поле идёт правка.
    private func answerPressAvailable(source: String) -> Bool {
        var reason: String?
        if !liveSession.isActive { reason = "no_session" }
        else if testCall.active || testCallOnly { reason = "test_call" }
        else if liveSession.config.type == .mock { reason = "mock" }
        else if listening.isPaused { reason = "paused" }
        else if turns.voicePhase != .idle || turns.voiceDecoding { reason = "voice" }
        else if source == "key", NSApp.keyWindow?.firstResponder is NSTextView { reason = "text_field" }
        if let reason {
            Log.app.notice("answer_press source=\(source, privacy: .public) action=ignored reason=\(reason, privacy: .public)")
            return false
        }
        return true
    }

    private func showAnswerNotice(_ text: String) {
        panelModel.answerNotice = text
        answerNoticeTask?.cancel()
        answerNoticeTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard !Task.isCancelled else { return }
            self?.panelModel.answerNotice = nil
        }
    }

    /// COPILOT-21 R-02: можно ли действие сейчас; на паузе — запись `pause_blocked` без текста.
    private func pauseAllows(_ action: PauseGate.Action, name: String? = nil) -> Bool {
        if PauseGate.allows(action, paused: listening.isPaused) { return true }
        Log.app.info("pause_blocked action=\(name ?? "\(action)", privacy: .public)")
        return false
    }

    /// Ошибка скриншота — в истории ответов отдельным вопросом с причиной, слушание не прерывается.
    private func screenshotFailed(_ reason: String) {
        let ids = panelModel.history.begin(question: "Скриншот задачи", turnID: nil, kind: .screenshot)
        panelModel.history.update(entry: ids.entry, version: ids.version) { $0.status = .failed(reason) }
    }

    private func togglePanel() {
        panel.toggle()
        refreshUI()
    }

    private func togglePause() {
        guard liveSession.isActive else { return }   // без сессии ставить на паузу нечего (COPILOT-09 R-02)
        guard listening.phase == .listening || listening.phase == .paused else { return }   // ошибка/нет доступа/ожидание: переключать нечего
        let pausing = !listening.isPaused
        listening.togglePause()
        sessions.pauseChanged(paused: pausing)
        interviewer.pauseChanged()   // R-04: страница собеседования замолкает, вопрос не запрашивается
        if pausing {
            // S-08: при паузе ничего не отправляется — текущая генерация отменяется.
            answers.cancel()
            resetQuestionGate()
            turns.stop()          // также отменяет запись голосового вопроса, распознавание и накопленное детектором (R-03)
            cancelScreenshotTask()
            resetVoiceClarify()   // Q1: «Уточнение голосом» на паузе снимается
            panelModel.voiceNotice = nil
            voiceStateChanged()
        } else if !testCall.active && !testCallOnly {
            turns.start()
        }
    }

    private func handle(_ action: MenuAction) {
        if (testCall.active || testCallOnly) && [.answerNow, .screenshot].contains(action) { return }
        switch action {
        case .answerNow: if !pauseAllows(.answerNow, name: "answerNow") { return }
        case .screenshot: if !pauseAllows(.screenshot, name: "screenshot") { return }
        case .ownerAnswer: if !pauseAllows(.ownerAnswer, name: "ownerAnswer") { return }
        default: break
        }
        switch action {
        case .practice:
            guard !interviewer.active, liveSession.phase != .ending,
                  !(liveSession.isActive && liveSession.config.type == .mock) else { return }
            testCall.start()
        case .aiInterview:
            // ИИ-собеседование — сессия типа Mock с последними настройками (COPILOT-09 R-06).
            guard !liveSession.isActive, !testCall.active || liveSession.phase == .ending else { return }
            var c = wizard.defaultConfig()
            c.type = .mock
            startSession(c)
        case .settings:
            workspace.show(.settings)
        case .quit:
            NSApp.terminate(nil)
        case .togglePause:
            togglePause()
        case .sessionHistory:
            workspace.show(.sessions)
        case .newSession:
            showWizard()
        case .endSession:
            liveSession.end()
        case .ownerAnswer:
            toggleOwnerAnswering()
        case .togglePanel:
            togglePanel()
        case .answerNow:
            answerPressed(source: "button")
        case .screenshot:
            takeScreenshot()
        case .listeningSource:
            permissionsWindow.show()
        case .questionBank:
            bank.openQuestions()
        case .editProfile, .profile:
            workspace.show(.profiles)
        case .mode, .models, .language, .status:
            // Подменю и строка статуса: выбор обрабатывает MenuBarController (onSelect…), здесь делать нечего.
            break
        }
    }
}
