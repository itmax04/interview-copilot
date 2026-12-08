import CopilotCore
import SwiftUI

/// Живой оверлей — COPILOT-09 R-07…R-11, R-17: панель действий, строка расшифровки, статус вопроса, карточка ответа
/// с историей, чат. Раскладка — по исследованию ParakeetAI, оформление — целевой стиль (`Theme`, тёмное стекло).
struct PanelView: View {
    @Bindable var model: PanelModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toolbar(model: model)
            if !model.collapsed {
                notes
                banners
                content
                Spacer(minLength: 0)
                if model.chatOpen { ChatField(model: model) }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 14)
        .foregroundStyle(.white)
        .font(.system(size: model.fontSize))
        .overlay(alignment: .bottomTrailing) { if !model.collapsed { ResizeGripMark().padding(5) } }
        .frame(minWidth: 280, maxWidth: .infinity, minHeight: model.collapsed ? 0 : 220, maxHeight: .infinity, alignment: .topLeading)
        // P00: темное стекло #16181D 82% поверх размытия окна.
        .background(ICDark.glass)
        .overlay {
            // Проверка видимости (R-17): контрольный цвет на долю секунды — по нему видно, попал ли оверлей в захват экрана.
            if model.visibilityProbe { Color(red: 1, green: 0, blue: 1) }
        }
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder private var notes: some View {
        if !model.sessionNotes.isEmpty {
            VStack(spacing: 6) {
                ForEach(Array(model.sessionNotes.enumerated()), id: \.offset) { i, note in
                    HStack(spacing: 8) {
                        Image(systemName: "info.circle.fill").foregroundStyle(IC.accent)
                        Text("На всю сессию: \(note)").lineLimit(1)
                        Spacer(minLength: 4)
                        Button { model.onRemoveSessionNote?(i) } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .bold)) }
                            .buttonStyle(.plain)
                            .help("Снять указание")
                            .accessibilityLabel("Снять указание: \(note)")
                    }
                    .font(.system(size: model.fontSize - 2, weight: .medium))
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .background(IC.accent.opacity(0.22), in: RoundedRectangle(cornerRadius: 9))
                    .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(IC.accent.opacity(0.45)))
                }
            }
        }
    }

    @ViewBuilder private var banners: some View {
        if let notice = model.planNotice {
            Banner(icon: "clock.badge.exclamationmark", text: notice, color: Theme.warn, size: model.fontSize)
        }
        if let silent = model.callSilentSeconds, silent >= 10 {
            AlertBox(icon: "speaker.slash.fill", text: L("Не слышу звонок %lld с — проверьте звук вкладки или источник", silent), size: model.fontSize)
        }
        if model.micHardwareMuted {
            HStack(spacing: 8) {
                Image(systemName: "mic.slash.fill").foregroundStyle(Theme.warn)
                Text("Микрофон выключен в macOS (Mute)")
                    .font(.system(size: max(12, model.fontSize - 2), weight: .medium))
                    .foregroundStyle(.primary)
                Spacer(minLength: 4)
                Button("Включить") { model.onUnmuteMic?() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Theme.warn.opacity(0.16), in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.warn.opacity(0.45), lineWidth: 1))
        }
        if model.micSilent && !model.micHardwareMuted {
            AlertBox(icon: "mic.slash", text: model.micSilentDevice.map {
                L("Микрофон не даёт звука (вход: %@). Возможно, микрофон занят другим приложением — проверьте вход в Системных настройках → Звук", $0)
            } ?? L("Микрофон не даёт звука. Возможно, микрофон занят другим приложением — проверьте вход в Системных настройках → Звук"), size: model.fontSize)
        }
        if model.allSystemNoticeVisible {
            HStack(spacing: 8) {
                Image(systemName: "speaker.wave.3").foregroundStyle(Theme.warn)
                Text("Слушаю весь звук Mac — видео и уведомления тоже попадут в расшифровку")
                    .font(.system(size: max(12, model.fontSize - 2), weight: .medium))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                if let app = model.allSystemCallApp {
                    Button("Только звонок") { model.onAllSystemCallOnly?() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .help(L("Слушать только %@ на эту сессию", app))
                }
                IconButton(symbol: "xmark", label: "Скрыть") { model.onDismissAllSystem?() }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Theme.warn.opacity(0.16), in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.warn.opacity(0.45), lineWidth: 1))
        }
        if model.englishNoticeVisible {
            HStack(spacing: 8) {
                Image(systemName: "character.bubble").foregroundStyle(Theme.warn)
                Text("Собеседник говорит по-английски?")
                    .font(.system(size: max(12, model.fontSize - 2), weight: .medium))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Button("Разрешить английский") { model.onAllowEnglish?() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Theme.warn.opacity(0.16), in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.warn.opacity(0.45), lineWidth: 1))
        }
        if model.ownerAnswering {
            Banner(icon: "mic.fill", text: L("Ваш ответ записывается — %@, чтобы закончить", model.hotkey(.ownerAnswer)), color: Theme.warn,
                   size: model.fontSize)
        }
    }

    @ViewBuilder private var content: some View {
        switch model.state {
        case .noSession:
            NoSessionView(model: model)
            if model.history.current != nil { AnswerCard(model: model) }
        case .idle:
            Message(icon: "ear", text: "Выберите источник: откройте созвон в Chrome, Zoom или Telegram или укажите приложение в меню Interview Copilot в строке меню.")
        case .noPermission:
            VStack(alignment: .leading, spacing: 10) {
                Message(icon: "lock.shield", text: "Нет разрешения «Запись экрана и системного звука» — без него слушать нельзя.")
                Button("Открыть Системные настройки") { model.onOpenPermissions?() }
            }
        case .downloading(let progress):
            VStack(alignment: .leading, spacing: 8) {
                Text("Загрузка моделей распознавания…")
                ProgressView(value: progress).accessibilityLabel("Прогресс загрузки \(Int(progress * 100)) процентов")
            }
        case .error(let message):
            VStack(alignment: .leading, spacing: 10) {
                Message(icon: "exclamationmark.triangle", text: message)
                HStack {
                    Button("Открыть настройки") { model.onOpenSettings?() }
                    Button("Повторить") { model.onRetry?() }
                }
            }
            if model.history.current != nil { AnswerCard(model: model) }
        case .listening, .paused:
            TranscriptStrip(model: model)
            if !model.taskImages.isEmpty { TaskChip(model: model) }
            StatusAndAutoBar(model: model)
            if model.history.current != nil { AnswerCard(model: model) }
        }
    }
}

/// Активная задача со скриншота (COPILOT-09 R-15, P05): миниатюры, «+ Добавить снимок», условие, ✕ — закрыть задачу.
private struct TaskChip: View {
    let model: PanelModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L("Активная задача · %lld %@", model.taskImages.count, model.taskImages.count == 1 ? L("снимок") : L("снимка")))
                    .font(.system(size: max(10, model.fontSize - 3))).foregroundStyle(ICDark.secondary)
                Spacer()
                Button { model.onCloseTask?() } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .bold)) }
                    .buttonStyle(.plain)
                    .foregroundStyle(.white.opacity(0.7))
                    .help("Закрыть задачу: вопросы больше не относятся к ней")
                    .accessibilityLabel("Закрыть задачу")
            }
            HStack(spacing: 8) {
                ForEach(Array(model.taskImages.enumerated()), id: \.offset) { _, data in
                    if let image = NSImage(data: data) {
                        Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                            .frame(width: 76, height: 46).clipShape(RoundedRectangle(cornerRadius: 6))
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(ICDark.stroke))
                            .accessibilityLabel("Снимок задачи")
                    }
                }
                if model.taskImages.count < 3 {
                    Button { model.onScreenshot?() } label: {
                        VStack(spacing: 2) {
                            Image(systemName: "plus")
                            Text("Добавить снимок").font(.system(size: 9))
                            Text(model.hotkey(.screenshot)).font(.system(size: 9)).foregroundStyle(ICDark.secondary)
                        }
                        .frame(width: 92, height: 46)
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(ICDark.stroke, style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
                    }
                    .buttonStyle(.plain)
                    .disabled(!model.allows(.screenshot))
                    .opacity(model.allows(.screenshot) ? 1 : 0.4)
                    .help(model.help(.screenshot, L("Снимок в течение 30 с — к этой же задаче")))
                }
                Spacer(minLength: 0)
            }
            if let title = model.taskTitle {
                Text(title).font(.system(size: model.fontSize, weight: .semibold)).lineLimit(2)
            } else {
                Text(model.taskSolved ? "Уточнения голосом — к этой задаче" : "Решаю…").font(.system(size: model.fontSize - 2))
                    .foregroundStyle(ICDark.secondary)
            }
        }
        .padding(12)
        .background(ICDark.surface, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(ICDark.stroke))
        .accessibilityElement(children: .contain)
    }
}

private struct Toolbar: View {
    let model: PanelModel

    /// P01: сверху — уровни микрофона и звонка, таймер, свернуть, меню, «Завершить»; ниже — действия с клавишами.
    /// P06: свернутый — одна строка: волны, действия иконками, таймер, развернуть, «Завершить».
    @ViewBuilder var body: some View {
        if model.collapsed && model.sessionActive { collapsedRow } else { fullBody }
    }

    private var collapsedRow: some View {
        HStack(spacing: 7) {
            LevelWave(level: model.micLevel, icon: "mic.fill", label: "Микрофон", silent: false)
            LevelWave(level: model.callLevel, icon: "speaker.wave.2.fill", label: "Звук звонка", silent: model.callSilentSeconds != nil)
            Spacer(minLength: 2)
            if model.pauseAvailable {
                IconButton(symbol: model.paused ? "play.fill" : "pause.fill",
                           label: "\(model.paused ? L("Продолжить") : L("Пауза")) \(model.hotkey(.togglePause))") { model.onTogglePause?() }
                    .foregroundStyle(model.paused ? AnyShapeStyle(IC.amber) : AnyShapeStyle(.foreground))
            }
            ForEach([("text.bubble", "Ответить", HotkeyAction.answerNow), ("crop", "Скриншот", .screenshot), ("bubble.left", "Чат", .chat)], id: \.1) { icon, title, action in
                if action == .chat, model.ownerMicAvailable {
                    IconButton(symbol: model.ownerMicOff ? "mic.slash.fill" : "mic.fill",
                               label: "\(model.ownerMicOff ? "Микрофон выкл." : "Микрофон") \(model.hotkey(.toggleMic))") { model.onToggleOwnerMic?() }
                        .foregroundStyle(model.ownerMicOff ? AnyShapeStyle(ICDark.red) : AnyShapeStyle(.foreground))
                }
                if action == .chat, model.ownerMicAvailable, !model.ownerMicOff {
                    IconButton(symbol: model.voiceClarifyArmed ? "waveform" : "mic.badge.plus",
                               label: "\(model.voiceClarifyArmed ? "Говорите…" : "Уточнить голосом") \(model.hotkey(.voiceClarify))", blockedHelp: L("На паузе")) { model.onVoiceClarify?() }
                        .disabled(!model.allows(.voiceClarify))
                        .foregroundStyle(model.voiceClarifyArmed ? AnyShapeStyle(ICDark.accent) : AnyShapeStyle(.foreground))
                }
                if !(action == .answerNow && model.answerButtonHidden) {
                    IconButton(symbol: icon, label: "\(title) \(action == .answerNow && model.manualAnswer ? model.answerKeyLabel : model.hotkey(action))", blockedHelp: L("На паузе")) {
                        switch action {
                        case .answerNow: model.onAnswerNow?()
                        case .screenshot: model.onScreenshot?()
                        default: model.onToggleChat?()
                        }
                    }
                    .disabled(action == .answerNow ? (!model.allows(.answerNow) || model.answerBlockedReason != nil) : action == .screenshot ? !model.allows(.screenshot) : false)
                    .foregroundStyle(action == .answerNow && model.manualAnswer ? AnyShapeStyle(ICDark.accent) : AnyShapeStyle(.foreground))
                }
            }
            if let timer = model.sessionTimer {
                Text(timer).font(.system(size: model.fontSize - 2, weight: .medium).monospacedDigit()).lineLimit(1).fixedSize()
            }
            IconButton(symbol: "arrow.up.left.and.arrow.down.right", label: "Развернуть") { model.onToggleCollapse?() }
            Button { model.onEndSession?() } label: {
                Circle().fill(.white).frame(width: 9, height: 9).frame(width: 30, height: 26)
                    .background(IC.red, in: RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
            .help("Завершить сессию")
            .accessibilityLabel("Завершить сессию")
        }
    }

    private var fullBody: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                if model.sessionActive {
                    LevelWave(level: model.micLevel, icon: "mic.fill", label: "Микрофон", silent: false)
                    Rectangle().fill(ICDark.divider).frame(width: 1, height: 18)
                    LevelWave(level: model.callLevel, icon: "speaker.wave.2.fill", label: "Звук звонка", silent: model.callSilentSeconds != nil)
                    Text(verbatim: model.activeSTTBadge)
                        .font(.system(size: max(9, model.fontSize - 4), weight: .semibold))
                        .foregroundStyle(model.activeSTTBadge == "Local" ? ICDark.secondary : IC.green)
                        .padding(.horizontal, 6).padding(.vertical, 3)
                        .background(ICDark.raised, in: Capsule())
                        .lineLimit(1).fixedSize()
                        .help(L("Активный движок распознавания: %@", model.activeSTTBadge))
                } else {
                    ICLogo(size: 22)
                    ICStatusPill(text: statusText, color: statusColor, size: max(10, model.fontSize - 3))
                }
                Spacer(minLength: 4)
                if model.sessionActive, let timer = model.sessionTimer {
                    Text(timer)
                        .font(.system(size: model.fontSize - 2, weight: .medium).monospacedDigit())
                        .lineLimit(1).fixedSize()
                        .foregroundStyle(.white.opacity(0.85))
                        .accessibilityLabel("Время сессии \(timer)")
                }
                IconButton(symbol: model.collapsed ? "chevron.down" : "minus", label: model.collapsed ? "Развернуть" : "Свернуть") {
                    model.onToggleCollapse?()
                }
                OverlayMenu(model: model)
                if model.sessionActive {
                    Button { model.onEndSession?() } label: {
                        HStack(spacing: 5) {
                            Circle().fill(.white).frame(width: 8, height: 8)
                            Text("Завершить").font(.system(size: model.fontSize - 2, weight: .semibold))
                        }
                        .padding(.horizontal, 9).padding(.vertical, 5)
                        .background(IC.red, in: RoundedRectangle(cornerRadius: 9))
                        .fixedSize()
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Завершить сессию")
                    .accessibilityHint("Приложение перестанет слушать")
                }
            }
            if model.sessionActive && model.paused && !model.collapsed {
                // COPILOT-21 R-01: строка статуса «Пауза». Цвет не единственный признак — текст и кнопка «Продолжить».
                HStack { ICStatusPill(text: "Пауза", color: IC.amber, size: max(10, model.fontSize - 3)); Spacer(minLength: 0) }
                    .accessibilityElement(children: .combine)
            }
            if model.sessionActive && !model.collapsed {
                actionRow
            }
        }
    }

    /// COPILOT-26 R-09 / COPILOT-27 R-07: «Ответить» работает и в автоответе (⌘↩), и в ручном режиме (⌥ / F-клавиша).
    @ViewBuilder private var answerButton: some View {
        let manual = model.manualAnswer
        let waiting = model.answerWaiting
        let keys = manual ? model.answerKeyLabel : model.hotkey(.answerNow)
        let blocked = model.answerBlockedReason
        let rule = L("Ответить на всё, что собеседник сказал с прошлого ответа")
        ICOverlayButton(title: waiting ? L("Жду конца фразы…") : L("Ответить"), icon: waiting ? "ellipsis" : "text.bubble",
                        keys: keys, size: model.fontSize, amber: waiting, primary: manual && !waiting, waiting: waiting) { model.onAnswerNow?() }
            .frame(minWidth: manual ? (waiting ? 180 : 110) : nil)
            .disabled(blocked != nil || !model.allows(.answerNow))
            .help(blocked ?? (waiting ? L("Нажмите ещё раз, чтобы ответить сразу") : keys.isEmpty ? rule : L("%@ (%@)", rule, keys)))
            .accessibilityLabel(waiting ? L("Жду конца фразы, нажмите ещё раз, чтобы ответить сразу")
                                : keys == "⌥" ? L("Ответить на вопрос, нажмите правый Option")
                                : keys.isEmpty ? L("Ответить на вопрос") : L("Ответить на вопрос, %@", keys))
            .accessibilityHint(blocked ?? "")
    }

    private var actionRow: some View {
        HStack(spacing: 6) {
            if !model.answerButtonHidden { answerButton }
            ICOverlayButton(title: "Скриншот", icon: "crop", keys: model.hotkey(.screenshot), size: model.fontSize) { model.onScreenshot?() }
                .disabled(!model.allows(.screenshot))
                .help(model.help(.screenshot, L("Снимок экрана с задачей → решение")))
            if model.pauseAvailable {
                ICOverlayButton(title: model.paused ? "Продолжить" : "Пауза", icon: model.paused ? "play.fill" : "pause.fill",
                                keys: nil, size: model.fontSize, amber: model.paused) { model.onTogglePause?() }
                    .help(L("%@ (%@)", model.paused ? L("Продолжить слушать") : L("Пауза: ничего не слушать и не отправлять"), model.hotkey(.togglePause)))
                    .accessibilityLabel(L("%@, %@", model.paused ? L("Продолжить") : L("Пауза"), model.hotkey(.togglePause)))
                    .accessibilityHint(model.paused ? L("Приложение снова начнёт слушать звонок") : L("Приложение перестанет слушать звонок и отправлять запросы модели"))
                    .accessibilityAddTraits(model.paused ? .isSelected : [])
            }
            if model.ownerMicAvailable {
                ICOverlayButton(title: model.ownerMicOff ? "Микрофон выкл." : "Микрофон", icon: model.ownerMicOff ? "mic.slash.fill" : "mic.fill",
                                keys: model.hotkey(.toggleMic), size: model.fontSize, alert: model.ownerMicOff) { model.onToggleOwnerMic?() }
                    .help(model.ownerMicOff ? "Микрофон выключен только для Copilot. Нажмите, чтобы включить снова"
                          : "Выключить микрофон для Copilot: он не будет слушать вас. Встреча вас по-прежнему слышит")
            }
            // D9: при выключенном микрофоне кнопки нет — уточнять нечем, а пять кнопок не помещаются в узкий оверлей.
            if model.ownerMicAvailable, !model.ownerMicOff {
                ICOverlayButton(title: model.voiceClarifyArmed ? "Говорите…" : "Уточнить", icon: model.voiceClarifyArmed ? "waveform" : "mic.badge.plus",
                                keys: model.hotkey(.voiceClarify), size: model.fontSize, armed: model.voiceClarifyArmed) { model.onVoiceClarify?() }
                    .disabled(!model.allows(.voiceClarify))
                    .help(!model.allows(.voiceClarify) ? L("На паузе") : model.voiceClarifyArmed ? "Следующая ваша фраза уточнит вопрос. Нажмите ещё раз, чтобы отменить"
                          : "Одна следующая ваша фраза уточнит текущий вопрос (подсказка «с вашего голоса»)")
            }
            ICOverlayButton(title: "Чат", icon: "bubble.left", keys: model.hotkey(.chat), size: model.fontSize) { model.onToggleChat?() }
                .help("Вопрос текстом или уточнение ответа")
            if model.selfTest {
                ICOverlayButton(title: model.ownerAnswering ? "Конец" : "Я отвечаю", icon: "person.wave.2",
                                keys: model.hotkey(.ownerAnswer), size: model.fontSize) { model.onOwnerAnswer?() }
                    .disabled(!model.allows(.ownerAnswer) && !model.ownerAnswering)
                    .help(model.help(.ownerAnswer, L("Я отвечаю")))
            }
        }

    }

    private var statusText: String {
        switch model.state {
        case .noSession: "Нет сессии"
        case .listening: L("Слушаю — %@", model.sourceName ?? "—")
        case .paused: "Пауза"
        case .idle: "Источник не выбран"
        case .noPermission: "Нет разрешения"
        case .downloading: "Загрузка моделей"
        case .error: "Ошибка"
        }
    }

    private var statusColor: Color {
        switch model.state {
        case .listening: IC.green
        case .noPermission, .error: IC.red
        case .paused, .downloading: IC.amber
        default: Color(hex: 0xA1A1AA)
        }
    }
}

private struct IconButton: View {
    let symbol: String
    let label: String
    /// Подсказка, пока кнопка выключена (COPILOT-21: «На паузе»).
    var blockedHelp: String? = nil
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).frame(width: 26, height: 26)
                .background(ICDark.raised, in: Circle())
                .opacity(isEnabled ? 1 : 0.4)
        }
        .buttonStyle(.plain)
        .help(isEnabled ? label : blockedHelp ?? label)
        .accessibilityLabel(label)
    }
}

/// P01: иконка и «волна» из 9 полос; горит столько, сколько громкость (−60…−20 дБ). Звонок не слышен — красным (P02 №5).
private struct LevelWave: View {
    let level: Float
    let icon: String
    let label: String
    let silent: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static let heights: [CGFloat] = [6, 12, 18, 14, 17, 11, 7]

    var body: some View {
        // NaN (сбойный уровень) не доходит до `Int(...)`: это был бы сбой приложения.
        let clamped = level.isNaN ? -60 : min(max(level, -60), -20)
        let lit = Int(((clamped + 60) / 40 * Float(Self.heights.count)).rounded())
        HStack(spacing: 5) {
            Image(systemName: silent ? "mic.slash.fill" : icon).font(.system(size: 13))
                .foregroundStyle(silent ? IC.red : lit > 0 ? IC.green : .white.opacity(0.55))
            HStack(spacing: 2) {
                ForEach(Array(Self.heights.enumerated()), id: \.offset) { i, h in
                    Capsule()
                        .fill(silent ? IC.red.opacity(0.5) : i < lit ? IC.green : Color.white.opacity(0.18))
                        .frame(width: 2.5, height: silent ? 2.5 : h)
                }
            }
            .frame(height: 20)
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: lit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("%@: %@", L(label), silent ? L("нет сигнала") : lit > 0 ? L("есть сигнал") : L("тишина")))
    }
}

private struct OverlayMenu: View {
    let model: PanelModel
    var body: some View {
        Menu {
            Toggle("Автоответ на вопросы", isOn: Binding(get: { model.autoGenerate }, set: { _ in model.onToggleAuto?() }))
            Picker("Источник звука", selection: Binding(get: { model.quickAudioMode }, set: { model.onSelectAudioMode?($0) })) {
                ForEach(QuickAudioMode.allCases) { Text($0.menuTitle).tag($0) }
            }
            Picker("Язык звонка", selection: Binding(get: { model.language }, set: { model.onSelectLanguage?($0) })) {
                ForEach(RecognitionLanguage.allCases, id: \.self) { Text($0.menuTitle).tag($0) }
            }
            Divider()
            Button(L("Скрыть панель (%@)", model.hotkey(.togglePanel))) { model.onHidePanel?() }
            Button("Крупнее") { model.onZoom?(1) }
            Button("Мельче") { model.onZoom?(-1) }
            Button("Обычный размер (\(Int((model.zoom * 100).rounded()))%)") { model.onZoom?(0) }
            Button("На другой экран") { model.onNextScreen?() }
            Divider()
            Toggle("Скрывать при демонстрации экрана", isOn: Binding(get: { model.hiddenFromCapture }, set: { _ in model.onTogglePrivate?() }))
            Button(model.checkingVisibility ? "Проверяю видимость…" : "Проверить видимость") { model.onCheckVisibility?() }
                .disabled(model.checkingVisibility)
            if let result = model.visibilityResult { Text(result) }
            if model.sessionActive {
                Divider()
                Button("Завершить сессию", role: .destructive) { model.onEndSession?() }
            }
        } label: {
            Image(systemName: "ellipsis").rotationEffect(.degrees(90)).font(.system(size: 12, weight: .bold)).frame(width: 26, height: 26)
                .background(ICDark.raised, in: Circle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Меню оверлея")
        .accessibilityLabel("Меню оверлея")
    }
}

// MARK: Без сессии

private struct NoSessionView: View {
    @Bindable var model: PanelModel
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let app = model.callDetected {
                // P10: как уведомление — значок, «Звонок в Zoom», вопрос и две кнопки.
                HStack(alignment: .top, spacing: 12) {
                    ICLogo(size: 38)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Звонок в \(app)").font(.system(size: model.fontSize, weight: .semibold))
                        Text("Начать сессию с последними настройками?").font(.system(size: model.fontSize - 2)).foregroundStyle(ICDark.secondary)
                        HStack(spacing: 6) {
                            Button { model.onStartDetectedCall?() } label: {
                                Text("Начать").font(.system(size: model.fontSize - 2, weight: .semibold)).frame(maxWidth: .infinity).padding(.vertical, 6)
                                    .background(IC.accent, in: RoundedRectangle(cornerRadius: 8))
                            }
                            .buttonStyle(.plain)
                            ICOverlayButton(title: "Настроить…", icon: "slider.horizontal.3", size: model.fontSize) { model.onCreateSession?() }
                        }
                        Button("Не сейчас") { model.onDismissDetectedCall?() }.buttonStyle(.plain)
                            .font(.system(size: model.fontSize - 3)).foregroundStyle(ICDark.secondary)
                    }
                }
                .padding(12)
                .background(ICDark.raised, in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(ICDark.stroke))
            }
            Message(icon: "pause.circle", text: "Сессии нет — приложение не слушает звонок и микрофон.")
            HStack(spacing: 8) {
                Menu {
                    ForEach([SessionType.exam, .interview, .regular], id: \.self) { t in
                        Button(t.title) { model.quickSessionType = t }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: model.quickSessionType == .exam ? "graduationcap" : model.quickSessionType == .regular ? "phone" : "person.fill")
                        Text(model.quickSessionType.title).lineLimit(1)
                        Image(systemName: "chevron.up.chevron.down").font(.system(size: 9))
                    }
                    .font(.system(size: max(11, model.fontSize - 2), weight: .medium))
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(ICDark.raised, in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(ICDark.stroke))
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
                if !model.quickProfiles.isEmpty {
                    let currentName = model.quickProfiles.first(where: { $0.id == model.quickProfileID })?.name ?? model.quickProfiles[0].name
                    Menu {
                        ForEach(model.quickProfiles) { p in
                            Button(p.name) { model.quickProfileID = p.id }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "doc.text")
                            Text(currentName).lineLimit(1)
                            Image(systemName: "chevron.up.chevron.down").font(.system(size: 9))
                        }
                        .font(.system(size: max(11, model.fontSize - 2), weight: .medium))
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(ICDark.raised, in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(ICDark.stroke))
                    }
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .menuIndicator(.hidden)
                    .fixedSize()
                }
            }
            HStack(spacing: 6) {
                QuickAudioModeMenu(model: model, compact: false)
                QuickLanguageMenu(model: model)
                Spacer(minLength: 0)
            }
            HStack(spacing: 7) {
                Image(systemName: "tag")
                    .font(.system(size: max(10, model.fontSize - 3)))
                    .foregroundStyle(ICDark.secondary)
                TextField("Предмет или тема (необязательно)", text: $model.quickSubject)
                    .textFieldStyle(.plain)
                    .font(.system(size: max(11, model.fontSize - 2)))
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(ICDark.surface, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(ICDark.stroke))
            HStack(spacing: 8) {
                Button { model.onQuickStart?(model.quickSessionType, model.quickProfileID.isEmpty ? nil : model.quickProfileID) } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "bolt.fill")
                        Text("Быстрый старт").font(.system(size: model.fontSize - 1, weight: .semibold))
                    }
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(IC.accent, in: RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
                .accessibilityHint("Сразу слушает любой звонок на Mac и микрофон — без выбора приложения.")
                Button { model.onCreateSession?() } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "slider.horizontal.3")
                        Text("Настроить…").font(.system(size: model.fontSize - 2, weight: .medium))
                        ICKeycap(text: model.hotkey(.newSession), dark: true)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(ICDark.raised, in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(ICDark.stroke))
                }
                .buttonStyle(.plain)
                .accessibilityHint("Открывает мастер: тип звонка, профиль, проверка перед стартом")
            }
        }
    }
}

// MARK: Быстрые переключатели источника и языка (COPILOT-27 R-02, R-06)

private struct QuickAudioModeMenu: View {
    let model: PanelModel
    let compact: Bool

    var body: some View {
        Menu {
            ForEach(QuickAudioMode.allCases) { mode in
                Button {
                    model.onSelectAudioMode?(mode)
                } label: {
                    Label(mode.menuTitle, systemImage: mode.iconName)
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: model.quickAudioMode.iconName)
                    .font(.system(size: max(10, model.fontSize - 3), weight: .semibold))
                if !compact {
                    Text(model.quickAudioMode.shortTitle).lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 8))
                }
            }
            .font(.system(size: max(10, model.fontSize - 3), weight: .medium))
            .padding(.horizontal, compact ? 7 : 9).padding(.vertical, 5)
            .background(ICDark.raised, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(ICDark.stroke))
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(L("Источник звука: %@", model.quickAudioMode.menuTitle))
        .accessibilityLabel(L("Источник звука: %@", model.quickAudioMode.shortTitle))
    }
}

private struct QuickLanguageMenu: View {
    let model: PanelModel

    var body: some View {
        Menu {
            ForEach([RecognitionLanguage.uk, .ru, .en, .auto], id: \.self) { lang in
                Button(lang.menuTitle) { model.onSelectLanguage?(lang) }
            }
        } label: {
            HStack(spacing: 4) {
                Text(verbatim: model.language.shortBadge)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 8))
            }
            .font(.system(size: max(10, model.fontSize - 3), weight: .semibold))
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(ICDark.raised, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(ICDark.stroke))
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(L("Язык распознавания и ответов: %@", model.language.menuTitle))
        .accessibilityLabel(L("Язык: %@", model.language.menuTitle))
    }
}

// MARK: Непрерывная живая строка транскрипции и строка статуса / автоответа (ParakeetAI, COPILOT-27 R-11)

private struct TranscriptStrip: View {
    let model: PanelModel

    private var emptyText: String {
        if model.state == .paused { return L("Пауза: ничего не слушаю и не отправляю.") }
        if model.manualAnswer, let key = model.answerKeyName { return L("Жду собеседника · ответ: %@ или «Ответить»", key) }
        return L("Слушаю собеседника…")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 8) {
                Circle()
                    .fill(model.state == .paused ? IC.amber : (model.partial != nil ? IC.green : Color.white.opacity(0.45)))
                    .frame(width: 7, height: 7)
                    .accessibilityHidden(true)

                if model.transcriptExpanded {
                    VStack(alignment: .leading, spacing: 3) {
                        let visibleLines = model.lines.filter { $0.filtered == nil }
                        if visibleLines.isEmpty, model.partial == nil {
                            Text(emptyText).foregroundStyle(.white.opacity(0.6))
                        } else {
                            ForEach(visibleLines, id: \.id) { line in
                                TranscriptLineView(model: model, line: line)
                            }
                            if let partial = model.partial {
                                (Text(partial) + Text(" ▍").foregroundColor(.white.opacity(0.6)))
                                    .foregroundStyle(.white)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    let stream = model.tickerText
                    if stream.isEmpty {
                        Text(emptyText)
                            .font(.system(size: model.fontSize - 1))
                            .foregroundStyle(.white.opacity(0.55))
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        ScrollViewReader { proxy in
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 4) {
                                    Text(stream)
                                        .font(.system(size: model.fontSize - 1, weight: .medium))
                                        .foregroundStyle(.white.opacity(0.92))
                                        .lineLimit(1)
                                        .fixedSize(horizontal: true, vertical: false)
                                    if model.partial != nil {
                                        Text("▍").foregroundStyle(IC.green)
                                    }
                                    Color.clear.frame(width: 1, height: 1).id("ticker-end")
                                }
                            }
                            .defaultScrollAnchor(.trailing)
                            .onChange(of: stream) { _, _ in
                                proxy.scrollTo("ticker-end", anchor: .trailing)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityLabel(L("Собеседник: %@", stream))
                    }
                }

                IconButton(symbol: model.transcriptExpanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                           label: model.transcriptExpanded ? "Свернуть расшифровку" : "Развернуть расшифровку") {
                    model.transcriptExpanded.toggle()
                }
            }
            if !model.transcriptExpanded, let last = model.lines.last, last.filtered != nil {
                TranscriptLineView(model: model, line: last)
            } else if model.transcriptExpanded {
                ForEach(model.lines.filter { $0.filtered != nil }, id: \.id) { line in
                    TranscriptLineView(model: model, line: line)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(ICDark.surface, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(ICDark.stroke))
    }
}

private struct TranscriptLineView: View {
    let model: PanelModel
    let line: PanelModel.Line
    var body: some View {
        if let reason = line.filtered {
            // COPILOT-05 R-06, S-08: отфильтрованное — серым; клик — ответить всё равно.
            Button { model.onAnswerFiltered?(line.text) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(line.text).italic().foregroundStyle(.white.opacity(0.5))
                    Text("игнорировано: \(reason) · нажмите или \(model.hotkey(.answerNow)), чтобы ответить")
                        .font(.system(size: model.fontSize - 4)).foregroundStyle(.white.opacity(0.5))
                }
            }
            .buttonStyle(.plain)
            .disabled(!model.allows(.phraseClick))
            .opacity(model.allows(.phraseClick) ? 1 : 0.6)
            .help(model.allows(.phraseClick) ? L("Ответить на эту фразу") : L("На паузе"))
            .accessibilityLabel("Игнорировано, \(reason): \(line.text). Ответить")
        } else {
            // Предварительный текст (COPILOT-15 R-04) — приглушённо; без анимации, Reduce Motion не затрагивается.
            // COPILOT-23 R-13: в развёрнутой ленте каждое предложение — кнопка «ответить на эту фразу».
            let rows = PhraseSplitter.sentences(line.text)
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    PhraseRow(model: model, text: row, provisional: line.provisional)
                }
            }
        }
    }
}

/// COPILOT-23 R-13: строка-предложение расшифровки; подсветка при наведении, подсказка и подпись для VoiceOver.
private struct PhraseRow: View {
    let model: PanelModel
    let text: String
    let provisional: Bool
    @State private var hover = false
    var body: some View {
        Button { model.onAnswerPhrase?(text) } label: {
            Text(text)
                .foregroundStyle(.white.opacity(provisional ? 0.5 : (hover ? 0.95 : 0.7)))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 4).padding(.vertical, 1)
                .background(hover ? ICDark.surface : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!model.phraseClickEnabled)
        .onHover { hover = $0 }
        .help(model.paused ? L("На паузе") : L("Ответить на эту фразу"))
        .accessibilityLabel(L("Ответить на фразу: %@", text))
    }
}

/// Строка статуса и управления автоответом в 1 клик под живой лентой (ParakeetAI: `• Auto Answer On` / `⟳ Generating…` / `• Question detected` + `Очистить ⌘R`).
private struct StatusAndAutoBar: View {
    let model: PanelModel

    private var waiting: Bool {
        if case .waiting? = model.history.current?.current?.status, model.history.isViewingLatest { return true }
        return false
    }

    var body: some View {
        HStack(spacing: 6) {
            Button {
                model.onToggleAuto?()
            } label: {
                statusPill
            }
            .buttonStyle(.plain)
            .help(model.autoGenerate ? L("Автоответ включён — нажмите, чтобы переключить в ручной режим") : L("Автоответ выключен — нажмите, чтобы включить автоответ"))
            .accessibilityLabel(model.autoGenerate ? L("Автоответ включён") : L("Автоответ выключен"))

            Spacer(minLength: 2)

            QuickAudioModeMenu(model: model, compact: true)
            QuickLanguageMenu(model: model)

            Button { model.onClearTranscript?() } label: {
                HStack(spacing: 5) {
                    Text("Очистить").font(.system(size: max(10, model.fontSize - 3)))
                    ICKeycap(text: model.hotkey(.clearTranscript), dark: true)
                }
                .padding(.horizontal, 8).padding(.vertical, 5)
                .background(ICDark.surface, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(ICDark.stroke))
                .fixedSize()
            }
            .buttonStyle(.plain)
            .help("Очистить расшифровку и «последние реплики» для следующего ответа; память интервью остаётся")
        }
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @ViewBuilder private var statusPill: some View {
        Group {
            if let notice = model.answerNotice {
                ICStatusPill(text: notice, color: IC.amber, size: size)
            } else if let check = model.questionCheck {
                questionCheckPill(check).transition(.opacity)
            } else {
                detectionPill
            }
        }
        // COPILOT-32 R-07: плашка проверки гаснет плавно; при Reduce Motion — сразу.
        .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: model.questionCheck)
    }

    /// COPILOT-32 R-07: проверка вопроса последнего автоматического хода.
    @ViewBuilder private func questionCheckPill(_ check: QuestionCheckStatus) -> some View {
        switch check {
        case .checking: ICStatusPill(text: L("Проверяю…"), color: IC.amber, size: size)
        case .question: ICStatusPill(text: L("Вопрос"), color: IC.green, size: size)
        case .incomplete: ICStatusPill(text: L("Жду продолжения"), color: IC.accent, size: size)
        case .notQuestion: ICStatusPill(text: L("Не вопрос"), color: IC.neutral, size: size)
        }
    }

    @ViewBuilder private var detectionPill: some View {
        switch model.detection.display(answerWaiting: waiting) {
        case .preparing:
            ICStatusPill(text: "Готовлю ответ…", color: IC.accent, spinner: true, size: size)
        case .checking:
            ICStatusPill(text: "Проверяю…", color: IC.amber, size: size)
        case .detected:
            ICStatusPill(text: "Вопрос найден", color: IC.green, size: size)
        case .notQuestion:
            ICStatusPill(text: L("Не вопрос · ответить вручную %@", model.manualAnswer ? (model.answerKeyName ?? model.hotkey(.answerNow)) : model.hotkey(.answerNow)),
                         color: Color(hex: 0xA1A1AA), size: size)
        case .hidden:
            if model.autoGenerate {
                ICStatusPill(text: L("Автоответ Вкл"), color: IC.green, size: size)
            } else {
                ICStatusPill(text: L("Автоответ Выкл · %@", model.answerKeyName ?? model.hotkey(.answerNow)),
                             color: Color(hex: 0xA1A1AA), size: size)
            }
        }
    }

    private var size: Double { max(10, model.fontSize - 2) }
}

// MARK: Вспомогательное

/// P02 №5–6: красная плашка с причиной.
struct AlertBox: View {
    let icon: String
    let text: String
    let size: Double
    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon).foregroundStyle(IC.red)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
        .font(.system(size: size - 2, weight: .medium))
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(IC.red.opacity(0.22), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(IC.red.opacity(0.45)))
        .accessibilityElement(children: .combine)
    }
}

private struct Banner: View {
    let icon: String
    let text: String
    let color: Color
    let size: Double
    var body: some View {
        Label(text, systemImage: icon)
            .font(.system(size: size - 2, weight: .medium))
            .foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct Message: View {
    let icon: String
    let text: String
    var body: some View {
        Label { Text(text).fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: icon) }
            .foregroundStyle(.white.opacity(0.85))
    }
}

private struct TrailingIconLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) { configuration.title; configuration.icon.font(.system(size: 8, weight: .bold)) }
    }
}

// MARK: Чат (R-10)

private struct ChatField: View {
    @Bindable var model: PanelModel
    @FocusState private var focused: Bool
    @FocusState private var recordingFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !model.voiceRecording {
                Picker("Режим", selection: $model.chatMode) {
                    ForEach(PanelModel.ChatMode.allCases, id: \.self) { mode in
                        Text(mode.rawValue).tag(mode)
                            .disabled(mode == .refine && model.history.current == nil)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            HStack(spacing: 8) {
                if model.voiceRecording {
                    VoiceRecordingBar(model: model)
                        .focusable()
                        .focused($recordingFocused)
                        .focusEffectDisabled()
                        // COPILOT-23 R-07: Return = ↑ (остановить и ответить); Esc — `onExitCommand` ниже (отмена).
                        .onKeyPress(.return) { model.onVoiceSend?(); return .handled }
                } else if model.voiceDecoding {
                    ProgressView().controlSize(.small).tint(.white)
                    Text("Распознаю…").foregroundStyle(ICDark.secondary)
                    Spacer(minLength: 0)
                } else {
                    Image(systemName: "text.bubble").foregroundStyle(ICDark.secondary)
                    TextField(placeholder, text: $model.chatText, axis: .vertical)
                        .textFieldStyle(.plain)
                        .lineLimit(1...4)
                        .focused($focused)
                        .onSubmit(submit)
                    if model.voiceAvailability != .hidden { micButton }
                    Button(action: submit) {
                        Image(systemName: "paperplane.fill").font(.system(size: 13)).frame(width: 34, height: 30)
                            .background(IC.accent, in: RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                    .disabled(model.chatText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !chatAllowed)
                    .opacity(chatAllowed ? 1 : 0.4)
                    .help(chatAllowed ? L("Отправить") : L("На паузе"))
                    .accessibilityLabel("Отправить")
                }
            }
            .padding(.leading, 10).padding(.trailing, 5).padding(.vertical, 5)
            .background(ICDark.surface, in: RoundedRectangle(cornerRadius: 11))
            .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(model.voiceRecording ? IC.red : IC.accent, lineWidth: 1.5))
            if let notice = model.voiceNotice, !model.voiceRecording {
                Label(notice, systemImage: "info.circle").font(.system(size: max(9, model.fontSize - 3)))
                    .foregroundStyle(.white.opacity(0.7))
            }
            Text(model.voiceRecording ? "↩ ответить · Esc отменить" : "↩ отправить · Esc закрыть")
                .font(.system(size: max(9, model.fontSize - 4))).foregroundStyle(.white.opacity(0.5))
        }
        .onAppear { focused = true }
        .onChange(of: model.voiceRecording) { _, recording in
            if recording { recordingFocused = true } else if !model.voiceDecoding { focused = true }
        }
        .onChange(of: model.voiceDecoding) { _, decoding in if !decoding, !model.voiceRecording { focused = true } }
        .onChange(of: model.chatText) { _, _ in model.voiceNotice = nil }
        .onExitCommand { model.onToggleChat?() }
    }

    /// COPILOT-23 R-05: микрофон перед отправкой; недоступен — серый, с подсказкой.
    private var micButton: some View {
        let enabled = model.voiceAvailability == .available
        return Button { model.onVoiceToggle?() } label: {
            Image(systemName: "mic.fill").font(.system(size: 13)).frame(width: 34, height: 30)
                .foregroundStyle(enabled ? Color.white : Color.white.opacity(0.35))
                .background(ICDark.raised, in: RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .help(model.paused ? L("На паузе") : enabled ? L("Голосовой ввод (%@)", model.hotkey(.voiceQuestion)) : L("Голосовой ввод недоступен: звонок сейчас не слушается"))
        .accessibilityLabel(L("Голосовой ввод вопроса"))
    }

    /// COPILOT-21 R-02: на паузе вопрос и уточнение заблокированы, заметка «На всю сессию» — нет.
    private var chatAllowed: Bool {
        switch model.chatMode {
        case .question: model.allows(.chatQuestion)
        case .refine: model.allows(.chatRefine)
        case .session: model.allows(.chatNote)
        }
    }

    private var placeholder: String {
        if !chatAllowed { return L("На паузе: вопрос и уточнение недоступны, указание «На всю сессию» можно") }
        switch model.chatMode {
        case .question: return "Вопрос текстом — ответ как на голосовой"
        case .refine: return "Как поправить ответ: «короче», «без Kafka», «пример кода»"
        case .session: return "Указание до конца сессии: «отвечай по-английски»"
        }
    }

    private func submit() {
        let text = model.chatText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, chatAllowed else { return }
        model.onChatSubmit?(text, model.chatMode)
        model.chatText = ""
    }
}

/// Состояние записи голосового вопроса (COPILOT-23 R-05): точка записи, уровень звонка, время, ■ и ↑.
private struct VoiceRecordingBar: View {
    @Bindable var model: PanelModel

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "circle.fill").font(.system(size: 8)).foregroundStyle(IC.red)
                .accessibilityHidden(true)
            LevelWave(level: model.callLevel, icon: "speaker.wave.2.fill", label: "Звук звонка", silent: false)
                .accessibilityHidden(true)
            Spacer(minLength: 0)
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let seconds = max(0, Int(context.date.timeIntervalSince(model.voiceStartedAt ?? context.date)))
                let text = String(format: "%d:%02d", seconds / 60, seconds % 60)
                Text(text).monospacedDigit().foregroundStyle(.white.opacity(0.85))
                    .accessibilityLabel(L("Идёт запись, %@", text))
            }
            Button { model.onVoiceStop?() } label: {
                Image(systemName: "stop.fill").font(.system(size: 12)).frame(width: 34, height: 30)
                    .background(ICDark.raised, in: RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
            .help("Остановить и поправить текст")
            .accessibilityLabel("Остановить запись")
            Button { model.onVoiceSend?() } label: {
                Image(systemName: "arrow.up").font(.system(size: 13, weight: .bold)).frame(width: 34, height: 30)
                    .background(IC.accent, in: RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
            .help("Остановить и ответить сразу")
            .accessibilityLabel("Ответить сейчас")
        }
    }
}
