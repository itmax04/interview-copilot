import CopilotCore
import SwiftUI

/// Models — ID моделей, порядок цепочки, таймаут первого токена (R-09, R-18).
/// Основное (COPILOT-10): тема окон и язык интерфейса. Оверлей на звонке всегда темный — так он читается поверх видео.
struct GeneralSettingsView: View {
    @Bindable var model: AppModel

    var body: some View {
        Form {
            Section {
                Picker("Тема", selection: $model.settings.theme) {
                    Text("Как в системе").tag(AppTheme.system)
                    Text("Светлая").tag(AppTheme.light)
                    Text("Темная").tag(AppTheme.dark)
                }
                .pickerStyle(.segmented)
                Text("Оверлей на звонке всегда темный — так он читается поверх видео.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section {
                Picker("Язык интерфейса", selection: $model.settings.interfaceLanguage) {
                    Text("Как в системе").tag(InterfaceLanguage.system)
                    Text("Русский").tag(InterfaceLanguage.ru)
                    Text("English").tag(InterfaceLanguage.en)
                }
                .pickerStyle(.segmented)
                Text("Разбор после звонка и ответы «Спросить ИИ» — тоже на этом языке. Подсказки на звонке — на языке собеседника.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section {
                // COPILOT-37 R-20: версия, номер сборки и коммит — чтобы сопоставлять журналы и сессии с ревизией.
                LabeledContent("Версия", value: AppBuildInfo.current.display)
                    .textSelection(.enabled)
            }
        }
        .formStyle(.grouped)
    }
}

struct ModelsSettingsView: View {
    @Bindable var model: AppModel
    var stylePreviewContext: () -> StylePreview.Context? = { nil }
    @State private var stylePreview: StylePreview?

    var body: some View {
        Form {
            Section {
                ForEach(ProviderID.allCases, id: \.self) { p in
                    if let warning = model.modelWarning(p) {
                        Label(warning, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.caption)
                    }
                }
            }
            // COPILOT-09 R-12: стиль ответа по умолчанию; в мастере сессии его можно сменить только на один звонок.
            Section("Стиль ответа по умолчанию") {
                HStack {
                    Text(model.settings.answerStyle.summary)
                    Spacer()
                    Button("Настроить…") {
                        if let context = stylePreviewContext() {
                            stylePreview = StylePreview(style: model.settings.answerStyle, context: context)
                        }
                    }
                }
            }
            // COPILOT-36 R-08: насколько строго подсказка следует инструкциям и материалам (общий уровень).
            Section("Насколько строго следовать инструкциям и материалам") {
                Picker("Насколько строго следовать инструкциям и материалам", selection: $model.settings.adherenceLevel) {
                    ForEach(AdherenceLevel.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                Text(model.settings.adherenceLevel.caption)
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Section("ID моделей") {
                TextField("Gemini", text: $model.settings.modelIDs.gemini)
                TextField("Gemini (запасная)", text: $model.settings.modelIDs.geminiBackup)
                TextField("DeepSeek", text: $model.settings.modelIDs.deepseek)
                TextField("Anthropic", text: $model.settings.modelIDs.anthropic)
                TextField("Groq", text: $model.settings.modelIDs.groq)
                TextField("Groq (запасная)", text: $model.settings.modelIDs.groqBackup)
                TextField("Cerebras", text: $model.settings.modelIDs.cerebras)
                TextField("Свой API", text: $model.settings.modelIDs.custom)
            }
            Section("Цепочка автоперехода") {
                ForEach(Array(model.settings.chain.enumerated()), id: \.element) { index, provider in
                    HStack {
                        Text("\(index + 1). \(provider.displayName)")
                        Spacer()
                        Button { move(index, by: -1) } label: { Image(systemName: "chevron.up") }
                            .buttonStyle(.borderless)
                            .disabled(index == 0)
                            .accessibilityLabel("Выше")
                        Button { move(index, by: 1) } label: { Image(systemName: "chevron.down") }
                            .buttonStyle(.borderless)
                            .disabled(index == model.settings.chain.count - 1)
                            .accessibilityLabel("Ниже")
                    }
                }
                Picker("Сильная модель (\(model.settings.hotkey(.strongModel).displayString), скриншот)", selection: $model.settings.strongProvider) {
                    ForEach(ProviderID.allCases, id: \.self) { Text($0.displayName).tag($0) }
                }
            }
            Section {
                Stepper(value: $model.settings.firstTokenTimeout, in: AppSettings.firstTokenTimeoutRange, step: 0.5) {
                    Text("Таймаут первого токена: \(model.settings.firstTokenTimeout, specifier: "%.1f") с")
                }
                Stepper(value: $model.settings.hedgeAfter, in: AppSettings.hedgeAfterRange, step: 0.5) {
                    Text(model.settings.hedgeAfter > 0
                         ? "Параллельный запрос через: \(model.settings.hedgeAfter, specifier: "%.1f") с"
                         : "Параллельный запрос: выключен")
                }
                Text("Если модель молчит это время, тот же запрос сразу уходит следующей в цепочке; показывается ответ той, что ответила первой. 0 — строго по очереди.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .sheet(isPresented: Binding(get: { stylePreview != nil }, set: { if !$0 { stylePreview = nil } })) {
            if let stylePreview {
                AnswerStyleEditor(preview: stylePreview, saveTitle: "Сохранить",
                                  onSave: { model.settings.answerStyle = $0; self.stylePreview = nil },
                                  onCancel: { self.stylePreview = nil })
            }
        }
    }

    private func move(_ index: Int, by delta: Int) {
        var chain = model.settings.chain
        let target = index + delta
        guard chain.indices.contains(target) else { return }
        chain.swapAt(index, target)
        model.settings.chain = chain
    }
}

/// Audio — источник, язык, порог паузы T (R-01, R-03, R-05).
struct AudioSettingsView: View {
    @Bindable var model: AppModel

    var body: some View {
        Form {
            Picker("Источник звука", selection: sourceBinding) {
                Text("Auto (Zoom → Chrome → Telegram)").tag(0)
                Text("Весь системный звук").tag(1)
                Text("Микрофон Mac (самопроверка, без созвона)").tag(3)
                if case .app(_, let name) = model.settings.audioSource { Text(name).tag(2) }
            }
            Picker("Язык", selection: $model.settings.language) {
                ForEach(RecognitionLanguage.allCases, id: \.self) { Text($0.menuTitle).tag($0) }
            }
            Text("Для Whisper выбор известного языка помогает распознаванию. Для Parakeet язык задаёт метку расшифровки, текст остаётся мультиязычным.")
                .font(.footnote).foregroundStyle(.secondary)
            Picker("Движок распознавания", selection: $model.settings.recognitionBackend) {
                Text("Parakeet v3 — локально").tag(RecognitionBackend.parakeet)
                Text("Whisper — локально").tag(RecognitionBackend.whisper)
            }
            if model.settings.recognitionBackend == .whisper {
                Picker("Модель распознавания", selection: $model.settings.whisperModel) {
                    Text("Whisper large-v3-turbo").tag("ggml-large-v3-turbo-q5_0.bin")
                    Text("Whisper medium").tag("ggml-medium-q5_0.bin")
                    Text("Whisper small").tag("ggml-small-q5_1.bin")
                    if !["ggml-large-v3-turbo-q5_0.bin", "ggml-medium-q5_0.bin", "ggml-small-q5_1.bin"].contains(model.settings.whisperModel) {
                        Text(model.settings.whisperModel).tag(model.settings.whisperModel)
                    }
                }
                Toggle("Точный итоговый текст", isOn: $model.settings.recognitionAccuracy)
                Text("Итог распознаётся с полным контекстом. Предварительный текст появляется раньше; итог может занять больше времени.")
                    .font(.footnote).foregroundStyle(.secondary)
            } else {
                Text("Распознаёт русский, украинский и английский без отдельного определения языка. Аудио обрабатывается на Mac.")
                    .font(.footnote).foregroundStyle(.secondary)
                Toggle("Украинский итог — через Whisper turbo", isOn: $model.settings.ukrainianWhisperFinal)
                Toggle("Уточнять через Whisper и русский/английский (термины, имена)", isOn: $model.settings.whisperReviseAllLanguages)
                Text("Подсказка запускается сразу по быстрому тексту Parakeet. Через 2–3 с строку в расшифровке заменяет текст Whisper large-v3-turbo с закреплённым языком: украинский не сползает в русский, термины пишутся правильно. Нужен файл модели turbo; если Mac тормозит на созвоне — выключите второй переключатель.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Toggle("Облачное распознавание речи на канале вопросов (Gemini / Deepgram / Speechmatics / Groq Whisper)", isOn: $model.settings.cloudSTTEnabled)
            Toggle("Подсказывать распознаванию формулировки из базы вопросов", isOn: $model.settings.recognitionPromptFromBank)
            Text("Передаёт предметные термины и лексику вашего профиля (кириллица + английские IT-термины) в облачное и локальное распознавание.")
                .font(.footnote).foregroundStyle(.secondary)
            VStack(alignment: .leading) {
                Text("Пауза конца вопроса T: \(model.settings.pauseThresholdMs) мс")
                Slider(value: pauseBinding, in: Double(AppSettings.pauseThresholdRange.lowerBound)...Double(AppSettings.pauseThresholdRange.upperBound), step: 50)
            }
            VStack(alignment: .leading) {
                Text("Пауза после вопроса со знаком «?»: \(model.settings.questionPauseMs) мс")
                Slider(value: questionPauseBinding, in: Double(AppSettings.questionPauseRange.lowerBound)...Double(AppSettings.questionPauseRange.upperBound), step: 50)
            }
            Picker("Точный вопрос (+2 с)", selection: $model.settings.preciseQuestion) {
                Text("Авто (экзамен)").tag(PreciseQuestionMode.auto)
                Text("Включено").tag(PreciseQuestionMode.on)
                Text("Выключено").tag(PreciseQuestionMode.off)
            }
            Text("Подсказка ждёт повторное распознавание Whisper: текст вопроса точнее, первый токен позже ≈ на 2 с. Только для украинского.")
                .font(.footnote).foregroundStyle(.secondary)
            Toggle("Фильтр языка: чужой язык — серым, английские термины сохраняются", isOn: $model.settings.languageFilter)
            Text("Українська или Русский — проходят оба языка; English — только английский; Auto — украинский, русский, английский. В звонке целая английская фраза интервьюера проходит; в микрофоне — только термины. Серую строку можно нажать (или \(model.settings.hotkey(.answerNow).displayString)), чтобы ответить.")
                .font(.footnote).foregroundStyle(.secondary)
            if model.settings.languageFilter && model.settings.recognitionBackend == .whisper && model.settings.language != .auto {
                // Живой тест H-1 (2026-10-23): английское видео при Whisper + «Українська» стало украинским текстом.
                Label("С Whisper и выбранным языком любая речь записывается этим языком — английское видео станет «украинским» текстом, и фильтр его не увидит. Для фильтра выберите движок Parakeet.",
                      systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange).font(.footnote)
            }
            Toggle("Нейросетевой детектор речи (Silero): шум без речи не становится репликой", isOn: $model.settings.neuralSpeechGate)
            Text("Нужна модель Silero VAD (scripts/fetch-filter-models.py). Конец фразы не замедляет: проверяется уже закрытая реплика.")
                .font(.footnote).foregroundStyle(.secondary)
            VoiceSettingsSection(model: model)
            Toggle("Начинать ответ заранее, не дожидаясь паузы", isOn: $model.settings.speculativeAnswers)
            Text("Модель получает вопрос, как только готов его текст. Если собеседник продолжил, запрос отменяется и уходит заново — запросов к модели становится немного больше.")
                .font(.footnote).foregroundStyle(.secondary)
            Toggle("Проверять вопрос по черновому тексту, не дожидаясь итога распознавания", isOn: $model.settings.checkOnPartial)
            Text("Проверка «вопрос или нет» стартует по строке «Слышу», пока облачное распознавание ещё доделывает фразу. Ответ строится по итоговому тексту: если он отличается, проверка повторяется.")
                .font(.footnote).foregroundStyle(.secondary)
            Toggle("Не склеивать отдельные вопросы в один", isOn: $model.settings.separateQuestions)
            Text("Законченный вопрос со знаком «?» начинает новый ход, а не дописывается к прошлому. Выключите, если вопрос часто разрывается паузой посередине.")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
    }

    private var sourceBinding: Binding<Int> {
        Binding {
            switch model.settings.audioSource {
            case .auto: 0
            case .allSystem: 1
            case .app: 2
            case .microphone: 3
            }
        } set: { tag in
            switch tag {
            case 0: model.settings.audioSource = .auto
            case 1: model.settings.audioSource = .allSystem
            case 3: model.settings.audioSource = .microphone
            default: break
            }
        }
    }

    private var pauseBinding: Binding<Double> {
        Binding { Double(model.settings.pauseThresholdMs) } set: { model.settings.pauseThresholdMs = Int($0) }
    }

    private var questionPauseBinding: Binding<Double> {
        Binding { Double(model.settings.questionPauseMs) } set: { model.settings.questionPauseMs = Int($0) }
    }
}

/// Bank — порог совпадения (R-07).
struct BankSettingsView: View {
    @Bindable var model: AppModel

    var body: some View {
        Form {
            VStack(alignment: .leading) {
                Text("Порог совпадения с карточкой: \(Int((model.settings.bankThreshold * 100).rounded()))%")
                Slider(value: $model.settings.bankThreshold, in: AppSettings.bankThresholdRange, step: 0.01)
            }
            Text("Ниже порога показывается «Нет в базе» и три ближайшие карточки.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
    }
}

/// Privacy — фильтр личных данных и срок хранения истории (R-12, R-19).
struct PrivacySettingsView: View {
    @Bindable var model: AppModel
    @State private var audioStats: (count: Int, bytes: Int) = (0, 0)
    @State private var confirmDeleteAudio = false
    @State private var audioDeleteError: String?

    var body: some View {
        Form {
            Toggle("Удалять email, телефоны и ссылки из профиля перед отправкой в модель", isOn: $model.settings.piiFilterEnabled)
            Stepper(value: $model.settings.historyRetentionDays, in: AppSettings.retentionRange) {
                Text("Хранить историю сессий: \(model.settings.historyRetentionDays) дн.")
            }
            Toggle("Сохранять аудио вопросов на этом Mac", isOn: $model.settings.saveQuestionAudio)
            Text("Хранится только звук собеседника из звонка, это чужие голоса. В режиме «Микрофон» аудио не сохраняется: в нём ваш голос. Файлы лежат в папке приложения, не попадают в резервные копии и удаляются автоматически через указанный срок.")
                .font(.footnote).foregroundStyle(.secondary)
            Toggle("Сохранять и отброшенный шум (для настройки фильтра)", isOn: $model.settings.saveDiscardedAudio)
            Text("Кашель, шмыганье и фразы, которые фильтр отбросил. Рядом с каждым файлом — только числа: причина, длительность и громкость, без текста.")
                .font(.footnote).foregroundStyle(.secondary)
            Stepper(value: $model.settings.questionAudioRetentionDays, in: AppSettings.questionAudioRetentionRange) {
                Text("Хранить аудио вопросов: \(model.settings.questionAudioRetentionDays) дн.")
            }
            HStack {
                Text("Сохранено: \(audioStats.count) шт., \(ByteCountFormatter.string(fromByteCount: Int64(audioStats.bytes), countStyle: .file))")
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Удалить сохранённое аудио", role: .destructive) { confirmDeleteAudio = true }
                    .disabled(audioStats.count == 0 && audioStats.bytes == 0)
            }
            .confirmationDialog("Удалить всё сохранённое аудио вопросов?", isPresented: $confirmDeleteAudio) {
                Button("Удалить", role: .destructive) {
                    do { try QuestionAudioStore().deleteAll() } catch { audioDeleteError = L("Не удалось удалить аудио: %@", error.localizedDescription) }
                    audioStats = QuestionAudioStore().stats()
                }
            } message: { Text("Это действие нельзя отменить.") }
            .alert(audioDeleteError ?? "", isPresented: Binding(get: { audioDeleteError != nil }, set: { if !$0 { audioDeleteError = nil } })) {
                Button("OK") { audioDeleteError = nil }
            }
        }
        .formStyle(.grouped)
        .onAppear { audioStats = QuestionAudioStore().stats() }
    }
}

/// Panel — непрозрачность, шрифт, ширина (R-16).
struct PanelSettingsView: View {
    @Bindable var model: AppModel

    var body: some View {
        Form {
            VStack(alignment: .leading) {
                Text("Непрозрачность: \(Int((model.settings.panelOpacity * 100).rounded()))%")
                Slider(value: $model.settings.panelOpacity, in: AppSettings.panelOpacityRange, step: 0.01)
            }
            Picker("Размер шрифта", selection: $model.settings.panelFontSize) {
                ForEach(PanelFontSize.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            VStack(alignment: .leading) {
                Text("Ширина панели: \(Int(model.settings.panelWidth)) pt")
                Slider(value: $model.settings.panelWidth, in: AppSettings.panelWidthRange, step: 10)
            }
        }
        .formStyle(.grouped)
    }
}

/// Hotkeys — R-17: глобальные сочетания, переназначение, предупреждение, если сочетание занято.
struct HotkeysSettingsView: View {
    @Bindable var model: AppModel
    /// Для снимков интерфейса: подменяет состояние разрешения «Мониторинг ввода».
    var accessOverride: AnswerKeyMonitor.Access?
    let failures: () -> [HotkeyAction: String]
    @State private var recording: HotkeyAction?
    @State private var monitor: Any?
    @State private var problems: [HotkeyAction: String] = [:]
    @State private var needsModifier = false

    var body: some View {
        Form {
            AnswerKeySettingsSection(model: model, accessOverride: accessOverride, functionKeyFailure: problems[.answerKey])
            Section {
                // Клавиша ответа — своя секция выше; в общем списке сочетаний её нет.
                ForEach(HotkeyAction.allCases.filter { $0 != .answerKey }, id: \.self) { action in
                    let isRecording = recording == action
                    let buttonTitle = isRecording ? "Отмена" : "Изменить"
                    let value = isRecording ? L("Нажмите сочетание…") : model.settings.hotkey(action).displayString
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(action.title)
                                .accessibilityHidden(true)
                            Spacer()
                            Text(verbatim: value)
                                .monospaced()
                                .foregroundStyle(isRecording ? .orange : .primary)
                                .accessibilityHidden(true)
                            Button(buttonTitle) { toggleRecording(action) }
                                .buttonStyle(.bordered)
                                .accessibilityLabel(L("%@: %@", L(buttonTitle), L(action.title)))
                                .accessibilityValue(Text(verbatim: value))
                        }
                        if let problem = isRecording && needsModifier ? "Нужен модификатор ⌃, ⌥ или ⌘" : problems[action] {
                            Label(problem, systemImage: "exclamationmark.triangle.fill")
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }
                    }
                }
                HStack {
                    Spacer()
                    Button("Сбросить на ⌃⌥") {
                        stopRecording()
                        model.settings.hotkeys = [:]
                        refresh()
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear(perform: refresh)
        .onChange(of: model.settings.answerKeyChoice) { refresh() }
        .onChange(of: model.settings.answerFunctionKeyCode) { refresh() }
        .onDisappear(perform: stopRecording)
    }

    private func refresh() {
        // Регистрация происходит после сохранения настроек; даём ей завершиться.
        DispatchQueue.main.async { problems = failures() }
    }

    private func toggleRecording(_ action: HotkeyAction) {
        if recording == action {
            stopRecording()
            return
        }
        stopRecording()
        recording = action
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { // Esc — отмена
                stopRecording()
                return nil
            }
            var mods: UInt32 = 0
            if event.modifierFlags.contains(.control) { mods |= 0x1000 }
            if event.modifierFlags.contains(.option) { mods |= 0x0800 }
            if event.modifierFlags.contains(.shift) { mods |= 0x0200 }
            if event.modifierFlags.contains(.command) { mods |= 0x0100 }
            let binding = HotkeyBinding(keyCode: UInt32(event.keyCode), modifiers: mods)
            if binding.isValidGlobal {
                model.settings.hotkeys[action] = binding
                stopRecording()
                refresh()
            } else {
                needsModifier = true
            }
            return nil
        }
    }

    private func stopRecording() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        recording = nil
        needsModifier = false
    }
}

/// Budget — месячный лимит на платных провайдеров (R-18, R-20).
struct BudgetSettingsView: View {
    @Bindable var model: AppModel

    var body: some View {
        Form {
            Section {
                TextField(value: $model.settings.monthlyBudgetUSD, format: .number.precision(.fractionLength(2))) {
                    Text(verbatim: L("Месячный лимит, $"))
                }
                .multilineTextAlignment(.trailing)
            }
            if model.settings.paidProvidersSuspended {
                HStack {
                    Text("Лимит достигнут: платные провайдеры выключены.")
                        .foregroundStyle(.orange)
                    Spacer()
                    Button("Включить снова") { model.settings.paidProvidersSuspended = false }
                }
            }
            Text("Gemini Free продолжает работать после достижения лимита.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
    }
}
