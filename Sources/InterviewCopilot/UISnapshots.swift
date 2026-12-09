import AppKit
import CopilotCore
import SwiftUI
import WebKit

/// `--ui-snapshots <папка>`: снимки всех окон и состояний на синтетических данных — для исследования интерфейса
/// и редизайна (запрос владельца 2026-10-24). Рисуются настоящие представления приложения, без захвата звука,
/// микрофона и запросов к моделям: данные — во временной папке (`INTERVIEWCOPILOT_HOME`), настройки — в отдельном домене,
/// ключи — в памяти. Запуск из корня репозитория (синтетика из `profile.example/` и `evals/`).
@MainActor
enum UISnapshots {
    static func run(to dir: URL) -> Int32 {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("ic-ui-\(UUID().uuidString)")
        setenv("INTERVIEWCOPILOT_HOME", home.path, 1)
        defer { try? FileManager.default.removeItem(at: home) }
        let suite = "com.itmax04.interviewcopilot.ui-snapshots"
        UserDefaults().removePersistentDomain(forName: suite)
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let secrets = InMemorySecretStore()
        try? secrets.set("synthetic-key-0000", for: .groq)
        try? secrets.set("synthetic-key-0000", for: .gemini)
        try? secrets.set("synthetic-key-0001", for: .groq, slot: 2)   // второй ключ Groq — строка «Ключ 2»
        try? secrets.setSTT("synthetic-stt-0000", for: .deepgram)
        let model = AppModel(settingsStore: SettingsStore(defaults: UserDefaults(suiteName: suite)!), secrets: secrets)
        model.settings.onboardingCompleted = true
        let listening = ListeningController(model: model)
        let bank = BankController()
        bank.start(embeddingModel: "absent-for-snapshots.gguf", activeProfileID: nil)
        fillProfile(bank)
        var count = 0
        var expected = 0
        func shot<V: View>(_ name: String, _ size: NSSize, dark: Bool = false, _ view: V) {
            // Корень окна, как в приложении: язык интерфейса, а не системы (иначе литералы — из en.lproj на английской системе).
            expected += 1
            if render(view.localizedRoot(), size: size, dark: dark, to: dir.appendingPathComponent("\(name).png")) { count += 1 }
        }

        // Панель (R-16): все состояния.
        for (name, configure) in panelStates() {
            let pm = PanelModel()
            pm.hotkeys = model.settings.hotkeys
            configure(pm)
            shot("panel-\(name)", NSSize(width: 420, height: name == "answer-code" ? 660 : 540), dark: true,
                 PanelView(model: pm).background(Color(white: 0.13)))
        }

        // COPILOT-26 P-06: ручной режим на узком оверлее, на английском и на светлом фоне.
        for name in ["manual-ready", "manual-waiting", "manual-mic", "manual-notice",
                     "check-checking", "check-question", "check-incomplete", "check-not-question"] {
            guard let configure = panelStates().first(where: { $0.0 == name })?.1 else { continue }
            let pm = PanelModel(); pm.hotkeys = model.settings.hotkeys; configure(pm)
            shot("panel-\(name)-narrow", NSSize(width: 300, height: 200), dark: true, PanelView(model: pm).background(Color(white: 0.13)))
            shot("panel-\(name)-light", NSSize(width: 420, height: 200), dark: false, PanelView(model: pm).background(Color(white: 0.9)))
        }

        // Настройки — каждая вкладка.
        // P17: контейнер с разделами слева; длинная страница звука — выше.
        for t in SettingsTab.allCases {
            let name = t.rawValue.lowercased()
            shot("settings-\(name)", NSSize(width: 1000, height: t == .audio ? 1240 : 680),
                 SettingsView(model: model, hotkeyFailures: { [:] }, tab: t))
        }

        // COPILOT-26 P-07: строка «Клавиша ответа» в Settings → Hotkeys — все состояния.
        let savedChoice = model.settings.answerKeyChoice
        let hotkeyStates: [(String, AnswerKeyChoice, AnswerKeyMonitor.Access)] = [
            ("right-denied", .rightOption, .denied), ("right-granted", .rightOption, .granted),
            ("fkey", .functionKey, .unknown), ("off", .off, .unknown),
        ]
        for (name, choice, access) in hotkeyStates {
            model.settings.answerKeyChoice = choice
            shot("settings-hotkeys-\(name)", NSSize(width: 640, height: 420),
                 HotkeysSettingsView(model: model, accessOverride: access, failures: { [:] }).background(IC.background))
        }
        model.settings.answerKeyChoice = savedChoice

        // Окно «Профиль» — каждая вкладка.
        let preparer = QuestionPreparer(bank: bank, model: model)
        // P13: профиль — список профилей, шапка с бейджами, вкладки с иконками.
        let profileTabs: [(String, ProfileView.Tab)] = [("resume", .resume), ("facts", .facts), ("job", .job),
                                                        ("instructions", .instructions), ("terms", .terms), ("materials", .materials),
                                                        ("questions", .questions)]
        for (name, tab) in profileTabs {
            shot("profile-\(name)", NSSize(width: 1100, height: 720), ProfileView(bank: bank, preparer: preparer, tab: tab))
        }

        if let card = bank.cards.first(where: { $0.status == .draft }) {
            shot("profile-question-editor", NSSize(width: 420, height: 520), CardEditor(bank: bank, card: card, onDelete: {})
                .background(Color(nsColor: .windowBackgroundColor)))
        }

        // Страницы в браузере: ИИ-собеседование и тестовый звонок (начальное состояние, без локального сервера).
        for (name, path) in [("ai-interview", "Resources/Interviewer/index.html"), ("test-call", "Resources/TestCall/index.html")] {
            expected += 1
            if renderWeb(URL(fileURLWithPath: path), size: NSSize(width: 1100, height: 760), to: dir.appendingPathComponent("\(name).png")) { count += 1 }
        }

        // Мастер «Создать сессию» (COPILOT-09): три шага; проверка — на синтетических результатах, без захвата звука.
        var config = SessionConfig()
        config.profileID = bank.activeID
        config.company = "ФинБанк"
        config.jobDescription = "Senior iOS Engineer\n\nПлатёжный модуль на SwiftUI, код-ревью, менторство. 5+ лет iOS, Swift Concurrency."
        config.plannedMinutes = 60
        let wizard = SessionWizardModel(config: config, model: model, bank: bank, listening: listening)
        wizard.jobLink = "https://jobs.example.com/senior-ios"
        for step in SessionWizardModel.Step.allCases {
            wizard.step = step
            if step == .check { wizard.preflight = Preflight.evaluate(samplePreflight()) }
            shot("wizard-\(step.rawValue + 1)", NSSize(width: 900, height: 640), SessionWizardView(state: wizard))
        }

        // Стиль ответа (COPILOT-09 R-12): редактор с готовым предпросмотром — без запроса к модели.
        let styleContext = StylePreview.Context(settings: model.settings, secrets: model.secrets, profile: bank.profile, language: "uk")
        for (name, style, sample) in [
            ("style-editor", AnswerStyle.standard,
             "**7 років в iOS, останні 5 — у ФінБанку, 3 роки тімлідом.**\n- Мобільний банк на 1,2 млн користувачів\n- Перевів платежі на SwiftUI без зупинки релізів\n- Менторю трьох розробників"),
            ("style-editor-script", AnswerStyle(format: .script, length: .short, tone: .friendly),
             "Я iOS-розробник із семирічним досвідом, останні п'ять років — у ФінБанку, де три роки веду команду і перевів платежі на SwiftUI."),
        ] {
            let preview = StylePreview(style: style, context: styleContext)
            preview.showSnapshot(text: sample, source: "Groq · 1,1 с")
            for dark in [false, true] {
                shot(dark ? "dark-" + name : name, NSSize(width: 900, height: 600), dark: dark,
                     AnswerStyleEditor(preview: preview, onSave: { _ in }, onSaveDefault: { _ in }, onCancel: {})
                        .background(Color(nsColor: .windowBackgroundColor)))
            }
        }

        // История сессий.
        let store = SessionStore(directory: AppPaths.sessions)
        try? store.save(sampleSession(store))
        shot("history", NSSize(width: 980, height: 680), SessionHistoryView(controller: SessionController(store: store)))
        // Разбор (COPILOT-09 R-13, R-14): вкладки окна сессии и разбор в работе.
        var reviewed = sampleSession(store)
        for (name, tab) in [("history-transcript", SessionDetail.Tab.transcript), ("history-ask", .ask)] {
            shot(name, NSSize(width: 950, height: 820), SessionDetail(session: reviewed, reviews: nil, tab: tab, onDelete: {})
                .background(Color(nsColor: .windowBackgroundColor)))
        }
        shot("history-summary", NSSize(width: 950, height: 820), SessionDetail(session: reviewed, reviews: nil, onBack: {}, onDelete: {}))
        reviewed.review = SessionReview()
        reviewed.review?.status = .failed("Модели недоступны: Groq — лимит запросов (429)")
        reviewed.review?.comments = [sampleSession(store).review!.comments[0]]
        reviewed.review?.summary = nil
        shot("history-review-failed", NSSize(width: 950, height: 820), SessionDetail(session: reviewed, reviews: nil, onDelete: {})
            .background(Color(nsColor: .windowBackgroundColor)))

        // COPILOT-20 P-05: раздел «Перенос в профиль» — все состояния на синтетическом ИИ-собеседовании.
        let mock = mockSession(store)
        let profiles = [ProfileInfo(id: "p1", name: "iOS-разработчик"), ProfileInfo(id: "p2", name: "Тимлид")]
        for (name, preview, record) in carryoverStates(mock) {
            shot("carryover-\(name)", NSSize(width: 950, height: name == "proposals" ? 1900 : 1020), SessionDetail(
                session: record, reviews: nil, carryoverPreview: CarryoverPreview(profiles: profiles, blocked: preview.blocked, running: preview.running),
                onBack: {}, onDelete: {}).background(Color(nsColor: .windowBackgroundColor)))
        }

        // Главное окно (COPILOT-09 этап 6, P12): все разделы на синтетических данных.
        let ws = WorkspaceModel()
        ws.recognitionStatus = "Распознавание: Parakeet v3"
        ws.recognizerReady = true
        ws.selectedSession = reviewed.id
        for section in WorkspaceSection.allCases {
            ws.section = section
            let name = ["Сегодня": "today", "Сессии": "sessions", "Профили": "profiles", "ИИ-собеседование": "mock", "Настройки": "settings"][section.rawValue]!
            shot("workspace-\(name)", NSSize(width: 1180, height: 780),
                 WorkspaceView(workspace: ws, model: model, bank: bank, sessions: SessionController(store: store), reviews: nil, preparer: preparer))
        }

        // COPILOT-10: английский интерфейс (перевод — из en.lproj пакета или папки Resources проекта).
        L10n.loadTable(fallbackDirectory: URL(fileURLWithPath: "Resources"))
        UILanguage.shared.apply(.en)
        for name in ["manual-ready", "manual-heard", "manual-waiting", "manual-notice", "manual-empty", "manual-not-question",
                     "check-checking", "check-incomplete", "check-not-question"] {
            guard let configure = panelStates().first(where: { $0.0 == name })?.1 else { continue }
            let pm = PanelModel(); pm.hotkeys = model.settings.hotkeys; configure(pm)
            if name == "manual-notice" { pm.answerNotice = L("Нет нового текста от собеседника") }
            shot("panel-\(name)-en", NSSize(width: 420, height: 200), dark: true, PanelView(model: pm).background(Color(white: 0.13)))
        }
        UILanguage.shared.apply(.ru)
        UILanguage.shared.apply(.en)
        ws.recognitionStatus = L("Распознавание: %@", "Parakeet v3")
        for (name, section) in [("today", WorkspaceSection.today), ("sessions", .sessions), ("profiles", .profiles), ("mock", .mock)] {
            ws.section = section
            shot("en-workspace-\(name)", NSSize(width: 1180, height: 780),
                 WorkspaceView(workspace: ws, model: model, bank: bank, sessions: SessionController(store: store), reviews: nil, preparer: preparer).localizedRoot())
        }
        for t in [SettingsTab.general, .keys, .models] {
            shot("en-settings-\(t.rawValue.lowercased())", NSSize(width: 1000, height: 680),
                 SettingsView(model: model, hotkeyFailures: { [:] }, tab: t).localizedRoot())
        }
        for step in SessionWizardModel.Step.allCases {
            wizard.step = step
            if step == .check { wizard.preflight = Preflight.evaluate(samplePreflight()) }
            shot("en-wizard-\(step.rawValue + 1)", NSSize(width: 900, height: 640), SessionWizardView(state: wizard).localizedRoot())
        }
        model.settings.answerKeyChoice = .rightOption
        shot("en-settings-hotkeys-right-denied", NSSize(width: 640, height: 420),
             HotkeysSettingsView(model: model, accessOverride: .denied, failures: { [:] }).background(IC.background))
        for (name, preview, record) in carryoverStates(mock) where ["idle", "proposals"].contains(name) {
            shot("en-carryover-\(name)", NSSize(width: 950, height: name == "proposals" ? 1900 : 1020), SessionDetail(
                session: record, reviews: nil, carryoverPreview: CarryoverPreview(profiles: profiles, blocked: preview.blocked, running: preview.running),
                onBack: {}, onDelete: {}).localizedRoot())
        }
        shot("en-history-summary", NSSize(width: 950, height: 820),
             SessionDetail(session: sampleSession(store), reviews: nil, onBack: {}, onDelete: {}).localizedRoot())
        for (name, configure) in panelStates() where ["idle", "listening", "answer", "no-session"].contains(name) {
            let pm = PanelModel()
            pm.hotkeys = model.settings.hotkeys
            configure(pm)
            shot("en-panel-\(name)", NSSize(width: 420, height: 540), dark: true,
                 PanelView(model: pm).background(Color(white: 0.13)).localizedRoot())
        }
        let enOnboarding = OnboardingState(model: model, listening: listening, onFinish: {})
        shot("en-onboarding-1", NSSize(width: 860, height: 600), OnboardingView(state: enOnboarding).localizedRoot())
        // Страницы в браузере — как их отдает локальный сервер в английском интерфейсе.
        for (name, folder) in [("en-ai-interview", "Resources/Interviewer"), ("en-test-call", "Resources/TestCall")] {
            let resources = URL(fileURLWithPath: folder)
            expected += 1
            let page = home.appendingPathComponent("\(name).html")
            if let data = try? Data(contentsOf: resources.appendingPathComponent("index.html")),
               (try? localizedPage(data, resources: resources).write(to: page)) != nil,
               renderWeb(page, size: NSSize(width: 1100, height: 760), to: dir.appendingPathComponent("\(name).png")) { count += 1 }
        }
        UILanguage.shared.apply(.ru)
        ws.recognitionStatus = L("Распознавание: %@", "Parakeet v3")

        // COPILOT-10: темная тема окон.
        for (name, section) in [("today", WorkspaceSection.today), ("sessions", .sessions)] {
            ws.section = section
            shot("dark-workspace-\(name)", NSSize(width: 1180, height: 780), dark: true,
                 WorkspaceView(workspace: ws, model: model, bank: bank, sessions: SessionController(store: store), reviews: nil, preparer: preparer))
        }
        shot("dark-settings-general", NSSize(width: 1000, height: 680), dark: true, SettingsView(model: model, hotkeyFailures: { [:] }, tab: .general))
        wizard.step = .settings
        shot("dark-wizard-2", NSSize(width: 900, height: 640), dark: true, SessionWizardView(state: wizard))
        shot("dark-profile-resume", NSSize(width: 1100, height: 720), dark: true, ProfileView(bank: bank, preparer: preparer, tab: .resume))
        for (name, preview, record) in carryoverStates(mock) where ["running", "proposals"].contains(name) {
            shot("dark-carryover-\(name)", NSSize(width: 950, height: name == "proposals" ? 1900 : 1020), dark: true, SessionDetail(
                session: record, reviews: nil, carryoverPreview: CarryoverPreview(profiles: profiles, blocked: preview.blocked, running: preview.running),
                onBack: {}, onDelete: {}))
        }
        shot("dark-history-summary", NSSize(width: 950, height: 820), dark: true,
             SessionDetail(session: sampleSession(store), reviews: nil, onBack: {}, onDelete: {}))

        // Мастер первого запуска и разрешения.
        let onboarding = OnboardingState(model: model, listening: listening, onFinish: {})
        for step in OnboardingState.Step.allCases {
            onboarding.step = step
            shot("onboarding-\(step.rawValue + 1)", NSSize(width: 860, height: 600), OnboardingView(state: onboarding))
            if step == .key { shot("dark-onboarding-2", NSSize(width: 860, height: 600), dark: true, OnboardingView(state: onboarding)) }
        }
        shot("permissions", NSSize(width: 600, height: 420), PermissionsView(listening: listening).padding(20))

        print("ui-snapshots: \(count)/\(expected) PNG → \(dir.path)")
        return count == expected && expected > 0 ? 0 : 1
    }

    // MARK: Отрисовка

    private static func render<V: View>(_ view: V, size: NSSize, dark: Bool, to url: URL) -> Bool {
        let hosting = NSHostingView(rootView: view.frame(width: size.width, height: size.height, alignment: .topLeading))
        hosting.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: size.width, height: size.height),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = hosting
        window.orderFrontRegardless()
        // onAppear, загрузка текста и раскладка — несколько оборотов цикла.
        for _ in 0..<6 { RunLoop.main.run(until: Date().addingTimeInterval(0.08)); hosting.layoutSubtreeIfNeeded() }
        guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { return false }
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        window.orderOut(nil)
        guard let png = rep.representation(using: .png, properties: [:]) else { return false }
        return (try? png.write(to: url)) != nil
    }

    private static func renderWeb(_ url: URL, size: NSSize, to out: URL) -> Bool {
        let web = WKWebView(frame: NSRect(origin: .zero, size: size))
        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: size.width, height: size.height),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = web
        window.orderFrontRegardless()
        web.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        RunLoop.main.run(until: Date().addingTimeInterval(2))
        final class Box: @unchecked Sendable { var image: NSImage?; var done = false }
        let box = Box()
        web.takeSnapshot(with: nil) { image, _ in box.image = image; box.done = true }
        let deadline = Date().addingTimeInterval(5)
        while !box.done, Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        window.orderOut(nil)
        guard let tiff = box.image?.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else { return false }
        return (try? png.write(to: out)) != nil
    }

    // MARK: Синтетические данные

    /// Проверка перед стартом на синтетических результатах, без захвата звука.
    private static func samplePreflight() -> PreflightInput {
        var input = PreflightInput()
        input.micPeakDB = -28
        input.callSourceName = "Google Chrome"
        input.callPeakDB = -90
        input.recognizerReady = true
        input.recognizerStatus = L("Parakeet v3 + уточнение Whisper turbo")
        input.providersWithKeys = [.groq, .gemini]
        input.resumeCharacters = 1_900
        input.materials = 3
        input.questions = 9
        input.preparedQuestions = 1
        return input
    }

    private static func fillProfile(_ bank: BankController) {
        let example = URL(fileURLWithPath: "profile.example")
        func read(_ f: String) -> String { (try? String(contentsOf: example.appendingPathComponent(f), encoding: .utf8)) ?? "" }
        bank.renameActive(to: "Senior iOS — ФинБанк")
        bank.save(read("resume.md"), .resume)
        bank.save(read("stories.md"), .facts)
        bank.save(read("job.md"), .job)
        bank.save(read("terms.md"), .terms)   // COPILOT-32 R-17
        bank.save("Отвечай 2–3 предложениями, делай акцент на измеримых результатах.", .instructions)
        bank.saveGeneralInstructions("Не упоминай технологии, которых нет в резюме, как свой опыт.")
        if var cards = try? QuestionBankParser.load(example.appendingPathComponent("questions.yaml")) {
            cards = Array(cards.prefix(8))
            if cards.count > 3 { cards[2].status = .draft; cards[3].answer = ""; cards[3].status = .none; cards[3].questions = [cards[3].questions[0]] }
            cards[0].prepared = true
            bank.saveCards(cards + [BankCard(id: "q-new", questions: ["Как вы проводите код-ревью?"], answer: "")])
        }
        let docs = URL(fileURLWithPath: "evals/materials/docs")
        let files = (try? FileManager.default.contentsOfDirectory(at: docs, includingPropertiesForKeys: nil)) ?? []
        _ = bank.addMaterials(files.filter { $0.pathExtension == "md" }.sorted { $0.path < $1.path })
    }

    private static func sampleSession(_ store: SessionStore) -> SessionRecord {
        let start = Date(timeIntervalSince1970: 1_792_400_000)
        var s = store.newSession(source: "Google Chrome", at: start)
        s.endedAt = start.addingTimeInterval(1_900)
        s.utterances = [
            .init(id: 1, text: "Расскажите о себе.", language: "ru", at: start.addingTimeInterval(30)),
            .init(id: 2, text: "Как вы организуете тестирование?", language: "ru", at: start.addingTimeInterval(180)),
            .init(id: 3, text: "Tell me about a conflict in your team.", language: "en", at: start.addingTimeInterval(420)),
        ]
        s.turns = [
            .init(id: 1, question: "Расскажите о себе.", answer: "**7 лет в iOS, 3 года тимлидом.**\n- Мобильный банк на 1,2 млн пользователей\n- 70% экранов на SwiftUI",
                  source: "groq", model: "openai/gpt-oss-120b", cardID: nil, forced: false, cardShownMs: nil, firstTokenMs: 1180,
                  inputTokens: 1420, outputTokens: 160, at: start.addingTimeInterval(32)),
            .init(id: 2, question: "Как вы организуете тестирование?", answer: "• Unit-тесты на бизнес-логику\n• Snapshot-тесты экранов\n• Покрытие ~70%",
                  source: "bank", model: nil, cardID: "testing", forced: false, cardShownMs: 640, firstTokenMs: nil,
                  inputTokens: nil, outputTokens: nil, at: start.addingTimeInterval(182)),
            .init(id: 3, question: "Tell me about a conflict in your team.", answer: "**We disagreed on the API format.**\n- Aligned on a shared call\n- Fixed the contract in OpenAPI",
                  source: "gemini", model: "gemini-flash-lite-latest", cardID: nil, forced: true, cardShownMs: nil, firstTokenMs: 1490,
                  inputTokens: 1610, outputTokens: 140, at: start.addingTimeInterval(424)),
        ]
        s.exchanges = [
            SessionExchange(id: 1, question: "Расскажите о себе.", answer: ["Я iOS-разработчик, семь лет опыта, последние три года — тимлид."],
                            hint: "**7 лет в iOS, 3 года тимлидом.**\n- Мобильный банк на 1,2 млн пользователей", askedAt: start.addingTimeInterval(30), turnID: 1),
            SessionExchange(id: 2, question: "Как вы организуете тестирование?", answer: ["Unit и snapshot тесты, покрытие около семидесяти процентов."],
                            hint: "• Unit-тесты на бизнес-логику\n• Snapshot-тесты экранов", askedAt: start.addingTimeInterval(180), turnID: 2),
            SessionExchange(id: 3, question: "Tell me about a conflict in your team.", askedAt: start.addingTimeInterval(420), turnID: 3),
        ]
        s.ownerUtterances = [
            .init(id: 1, text: "Я iOS-разработчик, семь лет опыта, последние три года — тимлид.", language: "", at: start.addingTimeInterval(41)),
            .init(id: 2, text: "Unit и snapshot тесты, покрытие около семидесяти процентов.", language: "", at: start.addingTimeInterval(195)),
        ]
        var c = SessionConfig()
        c.company = "ФинБанк"
        c.plannedMinutes = 45
        s.config = c
        var review = SessionReview()
        review.status = .done
        review.comments = [
            ReviewComment(exchangeID: 1, good: "Сразу назван стаж и роль — коротко и по делу.", missing: "Нет результата: чем команда гордится.",
                          better: "Я iOS-разработчик, семь лет опыта, три года веду команду; за это время мы [результат]."),
            ReviewComment(exchangeID: 2, good: "Есть уровни тестов и цифра покрытия.", missing: "Не сказано, как тесты встроены в CI.",
                          better: "Unit-тесты на бизнес-логику и snapshot на экраны, покрытие около 70%; всё запускается в CI на каждый PR."),
        ]
        review.summary = ReviewSummary(overview: "Ровное начало: опыт и тестирование описаны уверенно. На вопрос о конфликте ответа не было — его стоит подготовить.",
                                       topics: ["Опыт и роль", "Тестирование", "Работа в команде"],
                                       strengths: ["Короткие ответы с цифрами"], weaknesses: ["Нет историй в формате STAR", "Конфликт — без ответа"],
                                       nextSteps: ["Подготовить 2 истории STAR: конфликт и провал", "Добавить результат к рассказу о себе"])
        review.chat = [ReviewQA(id: 1, question: "Где я отвечал слабее всего?",
                                answer: "На вопрос о конфликте в команде ответа нет. В рассказе о себе не хватило результата — чем закончились изменения.")]
        s.review = review
        return s
    }

    // MARK: COPILOT-20 — перенос в профиль (синтетические данные)

    /// ИИ-собеседование с готовым разбором: четыре ответа, к каждому комментарий.
    private static func mockSession(_ store: SessionStore) -> SessionRecord {
        var s = sampleSession(store)
        s.config?.type = .mock
        let start = s.startedAt
        s.exchanges[2] = SessionExchange(id: 3, question: "Расскажите о конфликте в команде.", answer: ["Мы спорили о формате API, созвонились и договорились."],
                                         askedAt: start.addingTimeInterval(420), turnID: 3)
        s.exchanges.append(SessionExchange(id: 4, question: "Как вы мотивируете команду?", answer: ["Раз в неделю провожу разбор целей и хвалю за результат."],
                                           askedAt: start.addingTimeInterval(600), turnID: nil))
        s.review?.comments.append(ReviewComment(exchangeID: 3, good: "Назван конфликт и итог.", missing: "Не сказано, чем закончилось.",
                                                better: "Мы спорили о формате API; после созвона зафиксировали контракт в OpenAPI."))
        s.review?.comments.append(ReviewComment(exchangeID: 4, good: "Есть регулярность.", missing: "Нет примера.",
                                                better: "Раз в неделю провожу разбор целей; на последнем разборе [пример]."))
        return s
    }

    private static func carryoverStates(_ mock: SessionRecord) -> [(String, CarryoverPreview, SessionRecord)] {
        func with(_ change: (inout SessionCarryover) -> Void) -> SessionRecord {
            var r = mock
            var c = SessionCarryover()
            c.targetProfileID = "p1"
            change(&c)
            r.carryover = c
            return r
        }
        var proposals = [
            CarryoverProposal(id: "b1", kind: .bank, exchangeID: 1,
                              fields: .init(questions: ["Расскажите о себе.", "Кратко представьтесь"],
                                            answer: "Я iOS-разработчик, семь лет опыта, последние три года — тимлид. Веду команду из пяти человек."),
                              merge: CarryoverMergeInfo(cardID: "q-1", score: 0.86, oldAnswer: "Семь лет в iOS, три года тимлидом.", oldStatus: .approved)),
            CarryoverProposal(id: "b2", kind: .bank, exchangeID: 2,
                              fields: .init(questions: ["Как вы организуете тестирование?"],
                                            answer: "Unit-тесты на бизнес-логику и snapshot на экраны, покрытие около 70%; всё запускается в CI на каждый PR.")),
            CarryoverProposal(id: "b4", kind: .bank, exchangeID: 4,
                              fields: .init(questions: ["Как вы мотивируете команду?", "Чем вы мотивируете людей?"],
                                            answer: "Раз в неделю провожу разбор целей; на последнем разборе [пример].")),
            CarryoverProposal(id: "f1", kind: .fact, exchangeID: 1, fields: .init(text: "Последние три года веду команду из пяти разработчиков.")),
            CarryoverProposal(id: "f2", kind: .fact, exchangeID: 2, fields: .init(text: "Покрытие тестами — около 70%, тесты запускаются в CI на каждый PR.")),
            CarryoverProposal(id: "s1", kind: .style, exchangeID: 0, fields: .init(text: "Добавляй к каждому ответу результат одной цифрой, если она есть в профиле.")),
        ]
        proposals[1].state = .accepted
        proposals[1].appliedProfileID = "p1"
        proposals[1].appliedAction = .newCard
        proposals[4].state = .rejected
        proposals[5].error = "Не удалось записать файл: нет доступа к папке профиля"
        return [
            ("idle", CarryoverPreview(), mock),
            ("live", CarryoverPreview(blocked: .live), mock),
            ("running", CarryoverPreview(running: true), with { $0.status = .running(done: 1, total: 3) }),
            ("failed", CarryoverPreview(), with {
                $0.status = .failed("Модели недоступны: Groq — лимит запросов (429)")
                $0.proposals = [proposals[1]]
            }),
            ("empty", CarryoverPreview(), with { $0.status = .done }),
            ("proposals", CarryoverPreview(), with {
                $0.status = .done
                $0.proposals = proposals
            }),
        ]
    }

    private static func panelStates() -> [(String, (PanelModel) -> Void)] {
        func listening(_ m: PanelModel) {
            m.sourceName = "Google Chrome"
            m.lines = [.init(id: 1, text: "Добрый день! Расскажите немного о себе."),
                       .init(id: 2, text: "Und dann haben wir das Meeting verschoben.", filtered: "язык de"),
                       .init(id: 3, text: "Какой у вас опыт со SwiftUI?")]
        }
        func session(_ m: PanelModel) {
            listening(m); m.state = .listening; m.sessionActive = true; m.sessionTimer = "12:40"
            m.micLevel = -32; m.callLevel = -24; m.activeSTTBadge = "Deepgram"
        }
        @discardableResult
        func answer(_ m: PanelModel, _ q: String, _ text: String, source: String, latency: Double) -> (entry: Int, version: Int) {
            let ids = m.history.begin(question: q, turnID: nil, kind: .hint)
            m.history.update(entry: ids.entry, version: ids.version) {
                $0.text = text; $0.source = source; $0.latency = latency; $0.status = .complete
            }
            return ids
        }
        let swiftUI = "**Пять лет со SwiftUI, перевёл 70% экранов банка без остановки релизов.**\n- Навигация на NavigationStack и координаторах\n- Состояние — @Observable, тяжёлые списки — LazyVStack\n- Snapshot-тесты на ключевые экраны"
        return [
            ("idle", { $0.state = .idle }),
            ("no-session", { $0.state = .noSession }),
            ("call-detected", { $0.state = .noSession; $0.callDetected = "Zoom" }),
            ("session-active", { m in
                listening(m); m.state = .listening; m.sessionActive = true; m.sessionTimer = "56:12"
                m.planNotice = "Осталось 4 мин по плану"
            }),
            // COPILOT-18: кнопка «Микрофон» между «Скриншот» и «Чат» — включён и выключен (красное состояние).
            ("mic-toggle-on", { m in session(m); m.ownerMicAvailable = true }),
            ("mic-toggle-off", { m in session(m); m.ownerMicAvailable = true; m.ownerMicOff = true; m.micLevel = -120 }),
            // COPILOT-18 D9: «Уточнить голосом» — взведено (акцент). При выключенном микрофоне кнопки нет (см. mic-toggle-off).
            ("voice-clarify-armed", { m in session(m); m.ownerMicAvailable = true; m.voiceClarifyArmed = true }),
            ("no-permission", { $0.state = .noPermission }),
            ("downloading", { $0.state = .downloading(0.42) }),
            ("listening", { m in listening(m); m.state = .listening; m.partial = "А как вы тестируете" }),
            ("detecting", { m in session(m); m.detection = .checking; m.partial = "Какой у вас опыт со SwiftUI" }),
            ("thinking", { m in
                session(m); m.detection = .detected
                answer(m, "Расскажите о себе.", "**7 лет в iOS, 3 года тимлидом.**\n- Мобильный банк на 1,2 млн пользователей", source: "Groq · \(AnswerController.kindTitle("generated"))", latency: 1.1)
                m.history.begin(question: "Какой у вас опыт со SwiftUI?", turnID: 2, kind: .hint)
            }),
            ("answer", { m in
                session(m); m.detection = .detected; m.strongModelAvailable = true; m.strongModelName = "Claude"
                answer(m, "Расскажите о себе.", "**7 лет в iOS, 3 года тимлидом.**", source: "Groq · \(AnswerController.kindTitle("generated"))", latency: 1.1)
                answer(m, "Эээ, какой у вас опыт со SwiftUI? И как вы тестируете?", swiftUI, source: "Groq · \(AnswerController.kindTitle("generated"))", latency: 1.2)
            }),
            // COPILOT-36 R-05: ⚠ «не из материалов» above a hint on a strict level.
            ("answer-not-from-materials", { m in
                session(m); m.detection = .detected
                let ids = answer(m, "Какой у вас опыт со SwiftUI?", swiftUI, source: "Groq · \(AnswerController.kindTitle("generated"))", latency: 1.2)
                m.history.update(entry: ids.entry, version: ids.version) { $0.notFromMaterials = true }
            }),
            ("answer-history", { m in
                session(m)
                answer(m, "Расскажите о себе.", "**7 лет в iOS, 3 года тимлидом.**\n- Мобильный банк на 1,2 млн пользователей", source: "Groq · \(AnswerController.kindTitle("generated"))", latency: 1.1)
                answer(m, "Какой у вас опыт со SwiftUI?", swiftUI, source: "Groq · \(AnswerController.kindTitle("generated"))", latency: 1.2)
                m.history.selectPrevious()
                answer(m, "Как вы организуете тестирование?", "• Unit-тесты на бизнес-логику", source: "Groq · \(AnswerController.kindTitle("generated"))", latency: 0.9)
            }),
            ("answer-versions", { m in
                session(m)
                let ids = answer(m, "Какой у вас опыт со SwiftUI?", swiftUI, source: "Groq · \(AnswerController.kindTitle("generated"))", latency: 1.2)
                if let v = m.history.beginVersion(of: ids.entry, kind: .refine, instruction: "короче") {
                    m.history.update(entry: ids.entry, version: v) {
                        $0.text = "**5 лет со SwiftUI, 70% экранов банка.**"; $0.source = "Groq · уточнение"; $0.latency = 0.8; $0.status = .complete
                    }
                }
            }),
            ("answer-code", { m in
                session(m)
                let ids = m.history.begin(question: "Скриншот задачи", turnID: nil, kind: .screenshot)
                m.history.update(entry: ids.entry, version: ids.version) {
                    $0.text = "1. **Task** — найти два числа с суммой target.\n2. **Approach** — словарь «значение → индекс».\n```swift\nfunc twoSum(_ nums: [Int], _ target: Int) -> [Int] {\n    var seen: [Int: Int] = [:]\n    for (i, n) in nums.enumerated() {\n        if let j = seen[target - n] { return [j, i] }\n        seen[n] = i\n    }\n    return []\n}\n```\n4. **Complexity** — O(n) времени, O(n) памяти."
                    $0.source = "Claude · strong"; $0.latency = 3.4; $0.status = .complete
                }
            }),
            ("bank-card", { m in
                session(m)
                let ids = m.history.begin(question: "Расскажите о себе.", turnID: 1, kind: .bank)
                m.history.update(entry: ids.entry, version: ids.version) {
                    $0.text = "• 7 лет в iOS, 3 года тимлидом команды из 4 человек\n• Мобильный банк на 1,2 млн пользователей, рейтинг 4,8"
                    $0.source = "Bank · about-me · 91%"; $0.latency = 0.6; $0.tags = ["S", "T", "A", "R"]; $0.status = .complete
                }
            }),
            ("no-match", { m in
                session(m)
                let ids = m.history.begin(question: "Какой у вас опыт со SwiftUI?", turnID: 1, kind: .bank)
                m.history.update(entry: ids.entry, version: ids.version) {
                    $0.source = "Нет в базе"; $0.status = .noMatch(["swiftui · 71%", "architecture · 66%", "testing · 52%"])
                }
            }),
            ("task", { m in
                session(m)
                let shot = (try? Data(contentsOf: URL(fileURLWithPath: "evals/fixtures/two-sum.png"))) ?? Data()
                m.taskImages = [shot, shot]
                m.taskSolved = true
                m.taskTitle = "найти индексы двух чисел с суммой target."
                let ids = m.history.begin(question: "Задача: найти индексы двух чисел с суммой target.", turnID: nil, kind: .screenshot)
                m.history.update(entry: ids.entry, version: ids.version) {
                    $0.text = "1. **Task** — найти индексы двух чисел с суммой target.\n2. **Approach** — словарь «значение → индекс», один проход.\n4. **Complexity** — O(n) времени, O(n) памяти."
                    $0.source = "Claude · screenshot"; $0.latency = 3.1; $0.status = .complete
                }
            }),
            ("answer-failed", { m in
                session(m)
                let ids = m.history.begin(question: "Какой у вас опыт со SwiftUI?", turnID: 1, kind: .hint)
                m.history.update(entry: ids.entry, version: ids.version) { $0.status = .failed("Все модели недоступны: Groq 429, Gemini — таймаут") }
            }),
            ("not-question", { m in session(m); m.detection = .notQuestion }),
            // COPILOT-32 R-07: плашка проверки вопроса.
            ("check-checking", { m in session(m); m.questionCheck = .checking }),
            ("check-question", { m in session(m); m.questionCheck = .question }),
            ("check-incomplete", { m in session(m); m.questionCheck = .incomplete }),
            ("check-not-question", { m in session(m); m.questionCheck = .notQuestion }),
            ("chat-open", { m in
                session(m); answer(m, "Какой у вас опыт со SwiftUI?", swiftUI, source: "Groq · \(AnswerController.kindTitle("generated"))", latency: 1.2)
                m.chatOpen = true; m.chatMode = .refine; m.chatText = "без Combine, только async/await"
            }),
            ("voice-idle", { m in
                session(m); answer(m, "Какой у вас опыт со SwiftUI?", swiftUI, source: "Groq · \(AnswerController.kindTitle("generated"))", latency: 1.2)
                m.chatOpen = true; m.chatMode = .question; m.voiceAvailability = .available
            }),
            ("voice-recording", { m in
                session(m); answer(m, "Какой у вас опыт со SwiftUI?", swiftUI, source: "Groq · \(AnswerController.kindTitle("generated"))", latency: 1.2)
                m.chatOpen = true; m.voiceAvailability = .available; m.voiceRecording = true
                m.voiceStartedAt = Date().addingTimeInterval(-12); m.callLevel = -33
            }),
            ("voice-empty-result", { m in
                session(m); m.chatOpen = true; m.chatMode = .question; m.voiceAvailability = .available
                m.voiceNotice = L("Речь собеседника не распознана")
            }),
            ("voice-disabled", { m in
                session(m); m.state = .paused; m.chatOpen = true; m.chatMode = .question; m.voiceAvailability = .disabled
            }),
            ("phrase-rows", { m in
                session(m); answer(m, "Какой у вас опыт со SwiftUI?", swiftUI, source: "Groq · \(AnswerController.kindTitle("generated"))", latency: 1.2)
                m.phraseClickEnabled = true; m.transcriptExpanded = true
                m.lines = [.init(id: 1, text: "Давайте перейдём к практике. Расскажите про архитектуру приложения. Как вы делили модули?"),
                           .init(id: 2, text: "А что с тестами? Какое покрытие у вас было?")]
            }),
            ("phrase-version", { m in
                session(m)
                let ids = answer(m, "Расскажите про архитектуру приложения. Как вы делили модули?", swiftUI, source: "Groq · \(AnswerController.kindTitle("generated"))", latency: 1.2)
                if let v = m.history.beginVersion(of: ids.entry, kind: .hint, instruction: L("Фраза: %@", "Как вы делили модули?")) {
                    m.history.update(entry: ids.entry, version: v) {
                        $0.text = "**Пакеты SwiftPM по фичам.**\n- Общее ядро и слой UI отдельно"; $0.source = "Groq · \(AnswerController.kindTitle("generated"))"; $0.latency = 0.9; $0.status = .complete
                    }
                }
                m.phraseClickEnabled = true; m.transcriptExpanded = true
                m.lines = [.init(id: 1, text: "Расскажите про архитектуру приложения. Как вы делили модули?")]
            }),
            ("session-notes", { m in
                session(m); m.sessionNotes = ["Отвечай на английском", "Не упоминай прошлую зарплату"]
                answer(m, "Tell me about a conflict in your team.", "**We disagreed on the API format.**\n- Aligned on a shared call", source: "Gemini · generated", latency: 1.5)
            }),
            ("call-silent", { m in session(m); m.callSilentSeconds = 14; m.callLevel = -120 }),
            ("collapsed", { m in session(m); m.collapsed = true }),
            ("call-offer", { m in m.state = .noSession; m.callDetected = "Zoom" }),
            ("zoomed", { m in
                session(m); m.zoom = 1.3
                answer(m, "Какой у вас опыт со SwiftUI?", swiftUI, source: "Groq · \(AnswerController.kindTitle("generated"))", latency: 1.2)
            }),
            ("private", { m in session(m); m.hiddenFromCapture = true; m.visibilityResult = "Не видно в захвате экрана · 24.10.2026, macOS 15.6" }),
            ("error", { $0.state = .error("Захват звука остановлен macOS. Пауза → Продолжить, чтобы включить снова.") }),
            ("paused", { $0.state = .paused; $0.sourceName = "Google Chrome" }),
            // COPILOT-26 P-06: «Ответить» (ручной режим), «Слышу», notice, ожидание конца фразы, недоступность, mock.
            ("manual-ready", { m in
                session(m); m.pauseAvailable = true; m.autoGenerate = false; m.answerKeyLabel = "⌥"
            }),
            ("manual-heard", { m in
                session(m); m.pauseAvailable = true; m.autoGenerate = false
                m.heardText = "…и как вы тогда делили модули приложения между командами, чтобы не мешать друг другу при релизах?"
            }),
            ("manual-heard-long", { m in
                session(m); m.pauseAvailable = true; m.autoGenerate = false
                m.heardText = "…расскажите пожалуйста подробно про архитектуру платёжного модуля и как вы организовали тестирование сетевого слоя на практике"
            }),
            ("manual-waiting", { m in
                session(m); m.pauseAvailable = true; m.autoGenerate = false; m.answerWaiting = true
                m.heardText = "…как вы делили модули приложения между командами"
            }),
            ("manual-notice", { m in
                session(m); m.pauseAvailable = true; m.autoGenerate = false; m.answerNotice = "Нет нового текста от собеседника"
            }),
            ("manual-paused", { m in
                session(m); m.state = .paused; m.pauseAvailable = true; m.autoGenerate = false; m.heardText = "не должна показываться"
            }),
            ("manual-voice", { m in
                session(m); m.pauseAvailable = true; m.autoGenerate = false; m.voiceRecording = true
            }),
            ("manual-fkey", { m in
                session(m); m.pauseAvailable = true; m.autoGenerate = false; m.answerKeyLabel = "F5"
            }),
            ("manual-mic", { m in
                session(m); m.pauseAvailable = true; m.autoGenerate = false; m.ownerMicAvailable = true; m.strongModelAvailable = true
                m.heardText = "Какой у вас опыт со SwiftUI?"
            }),
            // COPILOT-26 P-07: тексты с названием клавиши — пустая лента и плашка «Не вопрос».
            ("manual-empty", { m in
                session(m); m.pauseAvailable = true; m.autoGenerate = false; m.lines = []; m.partial = nil; m.answerKeyName = "⌥ справа"
            }),
            ("manual-empty-fkey", { m in
                session(m); m.pauseAvailable = true; m.autoGenerate = false; m.lines = []; m.partial = nil
                m.answerKeyLabel = "F5"; m.answerKeyName = "F5"
            }),
            ("manual-not-question", { m in
                session(m); m.pauseAvailable = true; m.autoGenerate = false; m.detection = .notQuestion; m.answerKeyName = "⌥ справа"
            }),
            ("manual-collapsed", { m in session(m); m.pauseAvailable = true; m.autoGenerate = false; m.collapsed = true }),
            ("auto-ready", { m in session(m); m.pauseAvailable = true; m.autoGenerate = true; m.heardText = "не должна показываться" }),
            ("mock-no-button", { m in session(m); m.pauseAvailable = true; m.autoGenerate = false; m.answerButtonHidden = true }),
            ("pause-button", { m in
                session(m); m.pauseAvailable = true
                answer(m, "Какой у вас опыт со SwiftUI?", swiftUI, source: "Groq · \(AnswerController.kindTitle("generated"))", latency: 1.2)
            }),
            ("pause-active", { m in
                session(m); m.state = .paused; m.pauseAvailable = true; m.ownerMicAvailable = true; m.strongModelAvailable = true
                m.chatOpen = true; m.chatMode = .question; m.chatText = "Расскажи про тесты"; m.voiceAvailability = .disabled
                m.lines = [.init(id: 1, text: "Расскажите про архитектуру приложения. Как вы делили модули?")]
                answer(m, "Какой у вас опыт со SwiftUI?", swiftUI, source: "Groq · \(AnswerController.kindTitle("generated"))", latency: 1.2)
            }),
            ("pause-collapsed", { m in session(m); m.state = .paused; m.pauseAvailable = true; m.collapsed = true }),
            ("self-test-answering", { m in
                m.sourceName = "Микрофон Mac"; m.state = .listening; m.selfTest = true; m.ownerAnswering = true
                m.lines = [.init(id: 1, text: "Над яким проєктом ви працювали останнім?")]
            }),
        ]
    }
}
