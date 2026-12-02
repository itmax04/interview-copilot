import CopilotCore
import SwiftUI

/// Данные раздела без контроллера: для снимков интерфейса (UISnapshots), где нет живого приложения.
struct CarryoverPreview {
    var profiles: [ProfileInfo] = []
    var blocked: CarryoverController.Blocked?
    var running = false
}

/// Действия одной карточки предложения; без контроллера (снимки) ничего не делают.
struct CarryoverCardActions {
    var edit: (CarryoverProposal.Fields) -> Void = { _ in }
    /// Возвращает текст ошибки записи; nil — записано.
    var accept: (CarryoverApplyAction) -> String? = { _ in nil }
    var reject: () -> Void = {}
    var restore: () -> Void = {}
}

/// «Перенос в профиль» (COPILOT-20 P-05, R-01, R-09, R-10, R-15): раздел вкладки «Сводка» у ИИ-собеседования с готовым
/// разбором. Кнопка запускает генерацию предложений; в профиль пишет только «Принять» у одного предложения.
struct CarryoverSection: View {
    let session: SessionRecord
    var controller: CarryoverController?
    var preview = CarryoverPreview()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var running: Bool { controller?.running.contains(session.id) ?? preview.running }
    private var blocked: CarryoverController.Blocked? { controller.map { $0.blocked(session.id) } ?? preview.blocked }
    private var profiles: [ProfileInfo] { controller?.profiles ?? preview.profiles }
    private var carryover: SessionCarryover { session.carryover ?? SessionCarryover() }
    private var status: SessionCarryover.Status { carryover.effectiveStatus(running: running) }
    private var proposals: [CarryoverProposal] { carryover.ordered }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            control
            if !proposals.isEmpty { list }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(IC.card, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(IC.line))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Перенос в профиль")
    }

    // MARK: Шапка и кнопка

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Перенос в профиль", systemImage: "square.and.arrow.down.on.square").font(.system(size: 15, weight: .semibold))
                .foregroundStyle(IC.accent)
            Text("Из этого ИИ-собеседования можно предложить вопросы с ответами для банка, факты о вас и заметки о стиле. В профиль ничего не попадёт, пока вы сами не нажмёте «Принять» у конкретного предложения.")
                .font(.system(size: 12)).foregroundStyle(IC.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var control: some View {
        if running {
            runningRow
        } else {
            switch status {
            case .idle:
                startRow(title: "Предложить для профиля", primary: true)
            case .running:
                runningRow
            case .failed(let reason):
                VStack(alignment: .leading, spacing: 8) {
                    Label(L("Перенос не закончен"), systemImage: "exclamationmark.triangle.fill").foregroundStyle(IC.amber)
                        .font(.system(size: 12, weight: .medium))
                    Text(L(reason)).font(.system(size: 12)).foregroundStyle(IC.secondary).fixedSize(horizontal: false, vertical: true)
                    startRow(title: "Повторить", primary: true)
                }
            case .done:
                if proposals.isEmpty {
                    Label("Модель не нашла, что стоит перенести в профиль", systemImage: "tray")
                        .font(.system(size: 12)).foregroundStyle(IC.secondary)
                }
            }
        }
    }

    private func startRow(title: String, primary: Bool) -> some View {
        HStack(spacing: 12) {
            Button { controller?.start(session.id) } label: { Label(L(title), systemImage: "sparkles") }
                .buttonStyle(ICButtonStyle(primary: primary))
                .disabled(blocked != nil)
                .help(blockedHelp)
                .accessibilityLabel(L(title))
                .accessibilityHint(blockedHelp)
            if blocked == nil {
                Text("2–3 запроса к модели из вашей цепочки")
                    .font(.system(size: 11)).foregroundStyle(IC.secondary)
            } else if blocked == .live {
                Label("Идёт сессия", systemImage: "waveform").font(.system(size: 11)).foregroundStyle(IC.secondary)
            }
        }
    }

    private var blockedHelp: String {
        switch blocked {
        case .live: L("Идёт сессия: перенос доступен после её окончания — бесплатной квоты хватает на одну подсказку в минуту")
        case .running: L("Предложения уже готовятся")
        case .nosession, .unavailable: L("Перенос недоступен для этой сессии")
        case nil: L("Модель из вашей цепочки предложит карточки, факты и заметки; запись в профиль — только вашим нажатием")
        }
    }

    private var runningRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                if case .running(let done, let total) = status, total > 0 {
                    Text(L("Готовим предложения: шаг %lld из %lld", min(done + 1, total), total)).font(.system(size: 12, weight: .medium))
                } else {
                    Text("Сверяем предложения с профилем…").font(.system(size: 12, weight: .medium))
                }
            }
            if case .running(let done, let total) = status, total > 0 {
                ProgressView(value: Double(done), total: Double(total)).tint(IC.accent).frame(maxWidth: 320)
            }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Список предложений

    private var list: some View {
        VStack(alignment: .leading, spacing: 14) {
            Divider()
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                targetPicker
                Spacer()
                Text(counts).font(.system(size: 11)).foregroundStyle(IC.secondary)
            }
            if carryover.dedupeUnavailable {
                Label("Проверка дублей недоступна: нет модели эмбеддингов, все вопросы показаны как новые", systemImage: "exclamationmark.triangle")
                    .font(.system(size: 12)).foregroundStyle(IC.amber).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(CarryoverKind.allCases, id: \.self) { kind in
                let items = proposals.filter { $0.kind == kind }
                if !items.isEmpty { group(kind, items) }
            }
        }
    }

    private var counts: String {
        let accepted = proposals.filter { $0.state == .accepted }.count
        let rejected = proposals.filter { $0.state == .rejected }.count
        return L("Принято %lld · отклонено %lld · ждут решения %lld", accepted, rejected, proposals.count - accepted - rejected)
    }

    private var targetPicker: some View {
        HStack(spacing: 8) {
            Text("Профиль:").font(.system(size: 12, weight: .semibold)).foregroundStyle(IC.secondary)
            Picker("Профиль, в который переносим", selection: Binding(get: { carryover.targetProfileID ?? "" },
                                                                    set: { controller?.setTarget(session.id, profileID: $0) })) {
                if carryover.targetProfileID.map({ id in !profiles.contains { $0.id == id } }) ?? true {
                    Text("Не выбран").tag(carryover.targetProfileID ?? "")
                }
                ForEach(profiles) { Text(verbatim: $0.name).tag($0.id) }
            }
            .labelsHidden().fixedSize()
            .disabled(running || profiles.count < 2)
            .help("В какой профиль записывать принятые предложения. Уже принятые остаются там, куда записаны")
            .accessibilityLabel("Профиль, в который переносим")
        }
    }

    private func group(_ kind: CarryoverKind, _ items: [CarryoverProposal]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: "\(L(Self.title(kind))) (\(items.count))").font(.system(size: 13, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            if kind == .style {
                Label("Заметки о стиле влияют на каждую подсказку этого профиля: инструкции важнее правил стиля. Принимайте только то, что хотите видеть всегда", systemImage: "exclamationmark.triangle")
                    .font(.system(size: 12)).foregroundStyle(IC.amber).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(items) { p in
                CarryoverCard(proposal: p, exchange: session.exchanges.firstIndex { $0.id == p.exchangeID }.map { (number: $0 + 1, question: session.exchanges[$0].question) },
                              locked: running, profileName: p.appliedProfileID.flatMap { id in profiles.first { $0.id == id }?.name },
                              actions: actions(for: p))
            }
        }
    }

    private func actions(for p: CarryoverProposal) -> CarryoverCardActions {
        guard let controller else { return CarryoverCardActions() }
        let id = session.id
        return CarryoverCardActions(
            edit: { controller.edit(id, proposal: p.id, fields: $0) },
            accept: { controller.accept(id, proposal: p.id, action: $0) },
            reject: { controller.reject(id, proposal: p.id) },
            restore: { controller.restore(id, proposal: p.id) })
    }

    static func title(_ kind: CarryoverKind) -> String {
        switch kind {
        case .bank: "Вопросы для банка"
        case .fact: "Факты о вас"
        case .style: "Заметки о стиле"
        }
    }
}

/// Одна карточка предложения: вид, откуда взято, текст (правится на месте), предупреждения и действия (R-09).
private struct CarryoverCard: View {
    let proposal: CarryoverProposal
    /// Номер обмена в сессии и его вопрос; nil — у заметок о стиле источника нет.
    let exchange: (number: Int, question: String)?
    let locked: Bool
    let profileName: String?
    let actions: CarryoverCardActions
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var editing = false
    @State private var draft = CarryoverProposal.Fields()
    @State private var acceptError: String?

    private var pending: Bool { proposal.state == .pending }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            topRow
            if editing { editor } else { content }
            warnings
            footer
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(IC.background, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(proposal.state == .accepted ? IC.green.opacity(0.5) : IC.line))
        .opacity(proposal.state == .rejected ? 0.6 : 1)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: proposal.state)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(accessibilityTitle)
    }

    // MARK: Части

    private var topRow: some View {
        HStack(spacing: 8) {
            ICBadge(text: L(Self.kindTitle(proposal.kind)), color: Self.kindColor(proposal.kind))
            if let exchange { Text(L("Вопрос %lld", exchange.number)).font(.system(size: 11)).foregroundStyle(IC.secondary) }
            if let merge = proposal.merge {
                ICBadge(text: L("Похожая карточка · %lld%%", Int((merge.score * 100).rounded())), color: IC.amber)
            }
            Spacer()
            switch proposal.state {
            case .pending: if proposal.isEdited { ICBadge(text: L("Изменено"), color: IC.secondary) }
            case .accepted: ICBadge(text: L("Принято"), color: IC.green, dot: true)
            case .rejected: ICBadge(text: L("Отклонено"), color: IC.secondary)
            }
        }
    }

    @ViewBuilder private var content: some View {
        switch proposal.kind {
        case .bank: bankContent
        case .fact, .style:
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: proposal.fields.text).font(.system(size: 13)).foregroundStyle(IC.body).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                if let exchange, proposal.kind == .fact { source(exchange.question) }
            }
        }
    }

    private var bankContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: proposal.fields.questions.first ?? "").font(.system(size: 14, weight: .semibold)).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            if proposal.fields.questions.count > 1 {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Другие формулировки").font(.system(size: 11, weight: .semibold)).foregroundStyle(IC.secondary)
                    ForEach(Array(proposal.fields.questions.dropFirst().enumerated()), id: \.offset) { _, q in
                        Text(verbatim: "• " + q).font(.system(size: 12)).foregroundStyle(IC.body).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            if let merge = proposal.merge {
                HStack(alignment: .top, spacing: 10) {
                    answerBox(title: merge.oldAnswer.isEmpty ? L("Сейчас в профиле: ответа нет") : L("Сейчас в профиле (%@)", merge.oldStatus.title),
                              text: merge.oldAnswer, tint: IC.secondary)
                    answerBox(title: L("Новый ответ"), text: proposal.fields.answer, tint: IC.accent)
                }
            } else {
                answerBox(title: L("Ответ"), text: proposal.fields.answer, tint: IC.accent)
            }
        }
    }

    private func answerBox(title: String, text: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(tint)
            Text(verbatim: text).font(.system(size: 12)).foregroundStyle(IC.body).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(10).frame(maxWidth: .infinity, alignment: .topLeading)
        .background(tint.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .combine)
    }

    private func source(_ question: String) -> some View {
        Text(verbatim: "↳ " + question).font(.system(size: 11)).foregroundStyle(IC.secondary).lineLimit(2)
    }

    // MARK: Правка на месте

    @ViewBuilder private var editor: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch proposal.kind {
            case .bank:
                Text("Вопрос и формулировки").font(.system(size: 11, weight: .semibold)).foregroundStyle(IC.secondary)
                ForEach(draft.questions.indices, id: \.self) { i in
                    TextField("Вопрос", text: $draft.questions[i], axis: .vertical).lineLimit(1...3).textFieldStyle(.roundedBorder)
                        .accessibilityLabel(i == 0 ? L("Вопрос") : L("Формулировка %lld", i))
                }
                Text("Ответ").font(.system(size: 11, weight: .semibold)).foregroundStyle(IC.secondary)
                TextEditor(text: $draft.answer).font(.system(size: 12)).frame(minHeight: 96)
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(IC.line))
                    .accessibilityLabel("Ответ")
            case .fact, .style:
                TextField("Текст", text: $draft.text, axis: .vertical).lineLimit(1...5).textFieldStyle(.roundedBorder)
                    .accessibilityLabel("Текст")
            }
        }
    }

    // MARK: Предупреждения

    @ViewBuilder private var warnings: some View {
        if pending {
            if proposal.needsEdit, !editing {
                Label(needsEditMessage, systemImage: "pencil.and.exclamationmark").font(.system(size: 12)).foregroundStyle(IC.amber)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let error = proposal.error ?? acceptError {
                Label(error, systemImage: "xmark.octagon.fill").font(.system(size: 12)).foregroundStyle(IC.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var needsEditMessage: String {
        let f = proposal.fields
        let placeholder = CarryoverRules.hasPlaceholder([f.questions.joined(separator: " "), f.answer, f.text].joined(separator: " "))
        return placeholder ? L("В тексте заглушка вроде «[цифра]»: впишите свои данные — пока она есть, «Принять» недоступно")
            : L("Ответ слишком короткий или слишком длинный (20–1 200 знаков): поправьте его")
    }

    // MARK: Действия

    @ViewBuilder private var footer: some View {
        switch proposal.state {
        case .pending: pendingButtons
        case .accepted:
            Label(acceptedText, systemImage: "checkmark.circle.fill").font(.system(size: 12)).foregroundStyle(IC.green)
        case .rejected:
            Button("Вернуть") { actions.restore() }.buttonStyle(ICButtonStyle()).disabled(locked)
                .accessibilityLabel(L("Вернуть предложение: %@", summary))
        }
    }

    private var pendingButtons: some View {
        HStack(spacing: 8) {
            if editing {
                Button("Сохранить") { actions.edit(draft); editing = false }.buttonStyle(ICButtonStyle(primary: true))
                    .accessibilityLabel(L("Сохранить правку: %@", summary))
                Button("Отмена") { editing = false }.buttonStyle(ICButtonStyle())
            } else {
                ForEach(proposal.allowedActions, id: \.self) { action in
                    let reason = CarryoverValidator.blockReason(proposal, action: action)
                    Button(Self.actionTitle(action)) { acceptError = actions.accept(action) }
                        .buttonStyle(ICButtonStyle(primary: action == proposal.allowedActions.first))
                        .disabled(reason != nil || locked)
                        .help(reason.map(Self.blockHelp) ?? Self.actionHelp(action))
                        .accessibilityLabel(L("%@: %@", Self.actionTitle(action), summary))
                        .accessibilityHint(reason.map(Self.blockHelp) ?? Self.actionHelp(action))
                }
                Button("Изменить") { draft = proposal.fields; editing = true }.buttonStyle(ICButtonStyle()).disabled(locked)
                    .accessibilityLabel(L("Изменить предложение: %@", summary))
                Button("Отклонить") { actions.reject() }.buttonStyle(ICButtonStyle()).disabled(locked)
                    .accessibilityLabel(L("Отклонить предложение: %@", summary))
            }
            Spacer()
        }
    }

    private var acceptedText: String {
        let name = profileName ?? L("профиль")
        switch proposal.appliedAction {
        case .newCard: return L("Новая карточка записана в профиль «%@»", name)
        case .addPhrasings: return L("Формулировки добавлены в карточку профиля «%@»", name)
        case .replaceAnswer: return L("Ответ карточки заменён в профиле «%@»", name)
        case .append, nil: return L("Добавлено в профиль «%@»", name)
        }
    }

    // MARK: VoiceOver

    /// Короткое описание для подписей кнопок: что за предложение.
    private var summary: String {
        let text = proposal.kind == .bank ? (proposal.fields.questions.first ?? "") : proposal.fields.text
        return String(text.prefix(60))
    }

    private var accessibilityTitle: String {
        let state: String
        switch proposal.state {
        case .pending: state = L("ждёт решения")
        case .accepted: state = L("принято")
        case .rejected: state = L("отклонено")
        }
        return L("%@, %@: %@", L(Self.kindTitle(proposal.kind)), state, summary)
    }

    // MARK: Подписи

    static func kindTitle(_ kind: CarryoverKind) -> String {
        switch kind {
        case .bank: "Карточка банка"
        case .fact: "Факт"
        case .style: "Заметка о стиле"
        }
    }

    static func kindColor(_ kind: CarryoverKind) -> Color {
        switch kind {
        case .bank: IC.accent
        case .fact: IC.green
        case .style: IC.amber
        }
    }

    static func actionTitle(_ action: CarryoverApplyAction) -> String {
        switch action {
        case .newCard, .append: L("Принять")
        case .addPhrasings: L("Добавить формулировки")
        case .replaceAnswer: L("Заменить ответ")
        }
    }

    static func actionHelp(_ action: CarryoverApplyAction) -> String {
        switch action {
        case .newCard: L("Записать новую карточку в профиль (метка ИИ-собеседования, «Подготовить» добавит формулировки на трёх языках)")
        case .addPhrasings: L("Добавить формулировки к найденной карточке; её ответ не меняется")
        case .replaceAnswer: L("Заменить ответ найденной карточки новым; прежний ответ пропадёт")
        case .append: L("Записать строку в профиль отдельным блоком с датой — его можно удалить вручную")
        }
    }

    static func blockHelp(_ reason: CarryoverValidator.BlockReason) -> String {
        switch reason {
        case .placeholder: L("Сначала замените заглушку вроде «[цифра]» своим текстом («Изменить»)")
        case .answerLength: L("Ответ должен быть от 20 до 1 200 знаков («Изменить»)")
        case .nothingToWrite: L("Нечего записывать: заполните текст («Изменить»)")
        case .notPending, .actionNotAllowed: L("Это предложение уже обработано")
        }
    }
}
