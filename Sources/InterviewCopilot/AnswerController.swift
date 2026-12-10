import AppKit
import CopilotCore
import Foundation

/// Ответ на ход: база → режим → генерация со стримингом; сильная модель вручную (R-08…R-13, S-01…S-05, S-11).
@MainActor
final class AnswerController {
    private let model: AppModel
    private let bank: BankController
    private let panel: PanelModel
    private let providers: [ProviderID: LLMProvider]
    private var generation: Task<Void, Never>?
    /// Монотонный идентификатор текущей генерации: старые потоки и отмененные коллбеки никогда не смешиваются с новым ответом.
    private var activeGenerationID: UInt64 = 0
    /// Для «Сильной модели» и «Уточнить» это обычный ход: признак продолжения нужен только пересборке в `handle`.
    private(set) var lastQuestion: Turn? {
        didSet { if lastQuestion?.isContinuation == true { lastQuestion?.isContinuation = false } }
    }
    private var lastMatch: BankMatch?
    /// Фрагменты материалов последнего вопроса (COPILOT-08 R-06) — и для сильной модели.
    private var lastMaterials: [MaterialHit] = []
    /// Последние реплики собеседника для промпта (R-11: до 6).
    var transcript: () -> [String] = { [] }
    /// Память интервью (COPILOT-06): последние обмены и найденные по смыслу старые.
    var memory: InterviewMemory?
    /// Эмбеддинг текста (bge-m3 базы) для поиска по истории; nil — модель не загружена.
    var embed: () -> (@Sendable (String) -> [Float]?)? = { nil }

    /// Контекст истории для вопроса — в фоне (эмбеддинги), без главного потока. `turnID` — обмен текущего хода,
    /// он в историю не входит (у опережающего запроса хода ещё нет — и обмена в памяти тоже).
    private func memoryContext(for question: String, turnID: Int? = nil, needsEarlier: Bool = true) async -> MemoryContext {
        guard let memory else { return MemoryContext() }
        // На обычном новом вопросе без отсылки к прошлому (`compactBudget` не включает `<earlier_in_interview>`) пропускаем лишний прогон bge-m3 (~150 мс).
        let embed = (needsEarlier || ReferenceDetector.isBackReference(question)) ? self.embed() : nil
        return await Task.detached(priority: .userInitiated) { memory.context(for: question, turnID: turnID, embed: embed) }.value
    }
    /// Учёт токенов и запросов (P-10).
    var onUsage: ((ProviderID, String, TokenUsage) -> Void)?
    /// Провайдер ответил ошибкой (для строки статуса «Gemini: limit»).
    var onProviderError: ((ProviderID, LLMError) -> Void)?
    /// Готовый ответ для истории сессии (P-10).
    var onAnswer: ((AnswerRecord) -> Void)?
    /// Модель ответила «—» — реплика не вопрос (обмен без ответа убирается из памяти, COPILOT-07).
    var onNotAQuestion: ((Turn) -> Void)?
    /// COPILOT-22 R-09: пересборка склеенного хода вернула «—», но у вопроса есть другая версия — её подсказка остаётся
    /// в памяти (ход, текст прежней подсказки без строки «понял вопрос»).
    var onGlueRestored: ((Turn, String) -> Void)?
    /// COPILOT-22 R-13: действие владельца (уточнение, «Повторить», сильная модель, скриншот, голос) заканчивает склейку.
    var onEndGlue: (() -> Void)?
    /// COPILOT-34 R-06: why the last continuation glued (`tail|unfinished|window`), for the log.
    var glueReason: (() -> String)?
    /// COPILOT-28 R-07: чисто восстановленный заголовок темы из первой жирной строки ответа: (сырой вопрос STT, чистый заголовок).
    var onTopicReconstructed: ((String, String) -> Void)?
    /// Настройки текущей сессии из мастера (COPILOT-09): тип звонка, вакансия, указания, первая модель.
    var session: () -> SessionConfig? = { nil }

    /// Настройки с цепочкой сессии: выбранная в мастере модель — первой (COPILOT-09 R-01).
    /// Язык активной сессии также жёстко фиксируется, чтобы не слетать в `.auto` посреди экзамена.
    private var effectiveSettings: AppSettings {
        var s = model.settings
        if let c = session() {
            s.chain = c.chain(from: s.chain)
            if c.language != .auto { s.language = c.language }
        }
        return s
    }

    private var isRegularCall: Bool { session()?.type == .regular }
    private var isExamCall: Bool { session()?.type == .exam }
    /// Активная тема/билет текущего диалога (E-02): сохраняется через всю цепочку доп. вопросов и перебиваний.
    private var activeTopic: ActiveTopic?
    /// COPILOT-29 R-08: тема до последнего нового вопроса — короткий вопрос («Адруга?»), который детектор не признал
    /// уточнением, всё равно получает её как <active_topic>.
    private var previousTopic: ActiveTopic?
    /// Время последнего вопроса и счётчик синтетических turnID для повтора голосом владельца.
    private var lastQuestionAt: Date?
    private var nextOwnerTurnID = -1000

    var lastQuestionAge: TimeInterval? { lastQuestionAt.map { Date().timeIntervalSince($0) } }
    var hasActiveQuestion: Bool { panel.history.entries.last != nil }

    /// Тип, указания и стиль ответа сессии; без сессии (ИИ-собеседование, смоки) — стиль по умолчанию из настроек.
    private var sessionPrompt: SessionPrompt? {
        let d = model.settings.answerStyle
        guard let c = session() else { return d == .standard ? nil : SessionPrompt(style: d) }
        return SessionPrompt(type: c.type, instructions: c.instructions, subject: c.subject, style: c.effectiveStyle(default: d))
    }

    /// Профиль в промпте: обычный звонок и экзамен — только инструкции профиля (без резюме/легенд работодателей,
    /// но экзамен использует материалы и карточки); собеседование — с вакансией и компанией из мастера.
    private func promptProfile(_ settings: AppSettings) -> Profile? {
        let s = session()
        if s?.type == .regular || s?.type == .exam { return Profile(name: bank.profile.name, instructions: bank.profile.instructions) }
        guard settings.useProfile else { return nil }
        return s?.applyingJob(to: bank.profile) ?? bank.profile
    }

    struct AnswerRecord {
        var turn: Turn
        var source: String          // bank / провайдер
        var model: String?
        var cardID: String?
        var text: String
        var firstTokenMs: Double?
        var cardShownMs: Double?
        var usage: TokenUsage?
        var refine: RefineKind? = nil   // COPILOT-24 R-07
    }

    init(model: AppModel, bank: BankController, panel: PanelModel,
         providers: [ProviderID: LLMProvider] = ChainFactory.providers()) {
        self.model = model
        self.bank = bank
        self.panel = panel
        self.providers = providers
        panel.onCopy = { [weak self] in self?.copyAnswer() }
        panel.onStrongModel = { [weak self] in self?.askStrongModel() }
        refreshStrongModelAvailability()
    }

    static func now() -> Double { TurnController.now() }

    func refreshStrongModelAvailability() {
        let s = model.settings
        // Только наличие ключа, без чтения значения: чтение Связки ключей может ждать подтверждения и не должно идти на главном потоке.
        let available = model.hasKey[s.strongProvider] == true
            && !(s.paidProvidersSuspended && ChainFactory.isPaid(s.strongProvider, settings: s))
        panel.strongModelAvailable = available
        panel.strongModelName = s.strongProvider.displayName
        panel.strongModelHint = available ? L("Отправить вопрос в %@ (%@)", s.strongProvider.displayName, s.hotkey(.strongModel).displayString)
            : L("Нет ключа %@", s.strongProvider == .anthropic ? "Anthropic" : s.strongProvider.displayName)
    }

    /// Куда пишет запрос: свой вопрос и своя версия в истории панели (COPILOT-09 R-08) — чужие и отменённые запросы
    /// видимый ответ не трогают.
    struct Slot: Equatable {
        let entry: Int
        let version: Int
    }

    /// Начинает новую генерацию и жёстко изолирует её от любых событий предыдущей.
    @discardableResult
    private func bumpGeneration() -> UInt64 {
        activeGenerationID &+= 1
        generation?.cancel()
        generation = nil
        return activeGenerationID
    }

    /// Обновляет `ownerLastSpoken` в `activeTopic` из памяти интервью (включая только что сброшенный прерванный ответ).
    private func syncActiveTopicSpeech() {
        guard var topic = activeTopic, let memory else { return }
        let exchanges = memory.all
        let relevant = exchanges.suffix(3).compactMap { ex -> String? in
            let a = ex.answerText.trimmingCharacters(in: .whitespacesAndNewlines)
            return a.isEmpty ? nil : a
        }
        if !relevant.isEmpty {
            topic.ownerLastSpoken = String(relevant.joined(separator: " ").suffix(1000))
            activeTopic = topic
        }
    }

    /// COPILOT-17 R-05: Whisper по звуку уточнил текст — если это корень активного билета, обновляем его заголовки.
    func refineTicketRoot(turn: Int, old: String, new: String, audioSeconds: Double) {
        guard let out = TicketRootUpdate.apply(turn: turn, oldText: old, newText: new, audioSeconds: audioSeconds,
                                               topic: &activeTopic, history: &panel.history) else { return }
        Log.metrics.notice("ticket_root_updated turn=\(turn) chars_old=\(out.charsOld) chars_new=\(out.charsNew)")
    }

    /// Новый ход: отменяет незавершённую генерацию прошлого (R-10), открывает новый вопрос в истории.
    /// Продолжение хода (COPILOT-22 R-09) пересобирает подсказку того же вопроса: та же версия, новая версия или новая запись.
    func handle(_ checkedTurn: Turn) {
        // COPILOT-32 R-02: ответ, поиск по базе, доп. вопрос и заголовок — по чистому тексту вопроса; черновик (R-06)
        // забирается, если он построен по сырому или чистому тексту этого хода.
        let draftMatches = draft.map { QuestionCheck.draftAdoptable(draftText: $0.text, turn: checkedTurn) } ?? false
        var turn = checkedTurn
        turn.text = checkedTurn.question
        // Поток, начатый для прошлого хода, и его поздние события отрезаются сразу: новый `genID` — единственный, кто пишет дальше.
        let genID = bumpGeneration()
        lastQuestion = turn
        lastQuestionAt = Date()

        // R-09: решение принимается ДО `cancelUnfinished` — иначе недоделанная подсказка уже помечена отменённой.
        var rebuild = AnswerHistory.GlueRebuild.new
        var inheritedFollowUp = false
        if turn.isContinuation {
            let decision = panel.history.glueDecision(turnID: turn.id)
            let entryID: Int? = switch decision {
            case .replace(let e, _): e
            case .newVersion(let e): e
            case .newEntry: nil
            }
            let entry = entryID.flatMap { panel.history.entry($0) }
            inheritedFollowUp = entry?.rootEntryID != nil
            rebuild = panel.history.applyGlue(turnID: turn.id, question: turn.text, label: L("Вопрос продолжен"))
            // Корень билета получает полный текст; номер доп. вопроса не растёт (R-09).
            if let entryID, !inheritedFollowUp, activeTopic?.rootEntryID == entryID {
                activeTopic?.rootQuestion = turn.text
                activeTopic?.rootTitle = AnswerHistory.title(for: turn.text)
            }
            Log.metrics.notice("turn_glued turn=\(turn.id) reason=\(self.glueReason?() ?? "window", privacy: .public) gap_ms=\(Int(turn.glueGapMs)) words_prev=\(TurnDetectorWords.count(turn.previousText)) words_added=\(TurnDetectorWords.count(turn.newPartText)) rebuild=\(rebuild.code, privacy: .public)")
        }

        let slot: Slot
        let isFollowUp: Bool
        switch rebuild {
        case .replaced(let entry, let version), .version(let entry, let version):
            panel.history.cancelUnfinished(except: version)
            slot = Slot(entry: entry, version: version)
            isFollowUp = inheritedFollowUp
        case .new:
            panel.history.cancelUnfinished()
            // E-02/E-04: определяем доп. вопрос или неразборчивый обрывок на экзамене при активной теме.
            let unclear = TranscriptSanityCheck.looksUnclear(turn.text)
            let detectedFollowUp = isExamCall ? FollowUpDetector.isExamFollowUp(turn.text) : FollowUpDetector.isFollowUp(turn.text)
            isFollowUp = activeTopic != nil && (detectedFollowUp || (isExamCall && unclear))
            if isFollowUp { syncActiveTopicSpeech() }

            let ids = panel.history.begin(question: turn.text, turnID: turn.id, kind: .hint,
                                          rootEntryID: isFollowUp ? activeTopic?.rootEntryID : nil,
                                          rootTitle: isFollowUp ? activeTopic?.rootTitle : nil)
            slot = Slot(entry: ids.entry, version: ids.version)
            if isFollowUp {
                activeTopic?.followUpDepth += 1
            } else {
                if let old = activeTopic { previousTopic = old }
                activeTopic = ActiveTopic(rootExchangeID: memory?.currentExchangeID, rootEntryID: ids.entry,
                                          rootQuestion: turn.text)
            }
        }

        // COPILOT-04 R-01: опережающий запрос забираем только на обычном (не follow-up) вопросе.
        // COPILOT-22 R-04: черновик начат без ручной просьбы и может ответить «—» — ручной ход его не забирает.
        // R-08: черновик продолжения построен по тому же склеенному тексту, поэтому текст совпадает и ход его забирает.
        // H-02 audit 2 F-1: a turn the question gate decided to answer (`mustAnswer`) does not take an unforced draft either.
        if !isFollowUp, !turn.answerRequired, let d = draft, draftMatches, !d.declined {
            adopt(d, turn: turn, slot: slot, genID: genID)
            return
        }
        cancelDraft()
        answerNormally(turn, slot: slot, genID: genID, isFollowUp: isFollowUp)
    }

    /// Повтор или уточнение вопроса голосом самого владельца (без нажатия кнопок):
    /// при повторе в пределах 25–30 с обновляет текущую карточку новой версией, иначе создаёт новую карточку.
    func handleOwnerQuestion(_ decision: OwnerQuestionDetector.Decision) {
        guard decision != .none else { return }
        onEndGlue?()
        let genID = bumpGeneration()
        cancelDraft()
        panel.history.cancelUnfinished()
        let now = Self.now()

        switch decision {
        case .none:
            return
        case .replaceLastQuestion(let repeated):
            if let lastEntry = panel.history.entries.last,
               let versionID = panel.history.beginVersion(of: lastEntry.id, kind: .hint, instruction: L("Повтор голосом")) {
                panel.history.retitle(entry: lastEntry.id, question: repeated)
                panel.history.select(entry: lastEntry.id)
                let wasFollowUp = lastEntry.rootEntryID != nil
                nextOwnerTurnID -= 1
                let turn = Turn(id: lastEntry.turnID ?? nextOwnerTurnID, text: repeated, speechEndedAt: now, firedAt: now, forced: true)
                lastQuestion = turn
                lastQuestionAt = Date()
                if !wasFollowUp {
                    activeTopic = ActiveTopic(rootExchangeID: memory?.currentExchangeID, rootEntryID: lastEntry.id, rootQuestion: repeated)
                }
                answerNormally(turn, slot: Slot(entry: lastEntry.id, version: versionID), genID: genID,
                               isFollowUp: wasFollowUp, label: "ownerVoice")
                return
            }
            // Фолбэк, если истории ещё нет: открываем как новый вопрос.
            handleOwnerQuestion(.newQuestion(repeated))

        case .clarifyLastQuestion(let correction):
            if let lastEntry = panel.history.entries.last,
               let versionID = panel.history.beginVersion(of: lastEntry.id, kind: .hint, instruction: L("Уточнение голосом: %@", correction)) {
                let previousQ = lastEntry.question
                let combinedPromptQ = "\(previousQ) (\(L("уточнение голосом")): \(correction))"
                let searchQuery = "\(correction) \(previousQ)"
                panel.history.retitle(entry: lastEntry.id, question: "\(previousQ) · \(correction)")
                panel.history.select(entry: lastEntry.id)
                let wasFollowUp = lastEntry.rootEntryID != nil
                nextOwnerTurnID -= 1
                let turn = Turn(id: lastEntry.turnID ?? nextOwnerTurnID, text: combinedPromptQ, speechEndedAt: now, firedAt: now, forced: true)
                lastQuestion = turn
                lastQuestionAt = Date()
                if !wasFollowUp {
                    activeTopic = ActiveTopic(rootExchangeID: memory?.currentExchangeID, rootEntryID: lastEntry.id, rootQuestion: combinedPromptQ)
                }
                answerNormally(turn, slot: Slot(entry: lastEntry.id, version: versionID), genID: genID,
                               isFollowUp: wasFollowUp, label: "ownerVoice", searchOverride: searchQuery)
                return
            }
            handleOwnerQuestion(.newQuestion(correction))

        case .newQuestion(let question):
            nextOwnerTurnID -= 1
            let turn = Turn(id: nextOwnerTurnID, text: question, speechEndedAt: now, firedAt: now, forced: true)
            lastQuestion = turn
            lastQuestionAt = Date()
            let detectedFollowUp = isExamCall ? FollowUpDetector.isExamFollowUp(question) : FollowUpDetector.isFollowUp(question)
            let isFollowUp = activeTopic != nil && detectedFollowUp
            if isFollowUp { syncActiveTopicSpeech() }
            let ids = panel.history.begin(question: question, turnID: turn.id, kind: .hint,
                                          rootEntryID: isFollowUp ? activeTopic?.rootEntryID : nil,
                                          rootTitle: isFollowUp ? activeTopic?.rootTitle : nil)
            if isFollowUp {
                activeTopic?.followUpDepth += 1
            } else {
                if let old = activeTopic { previousTopic = old }
                activeTopic = ActiveTopic(rootExchangeID: memory?.currentExchangeID, rootEntryID: ids.entry, rootQuestion: question)
            }
            answerNormally(turn, slot: Slot(entry: ids.entry, version: ids.version), genID: genID,
                           isFollowUp: isFollowUp, label: "ownerVoice")
        }
    }

    /// COPILOT-23 R-14: клик по фразе расшифровки — новая версия показанного вопроса, ответ только на эту фразу.
    /// Возвращает `false`, если показанной записи нет или фраза пустая: тогда ничего не тронуто, и вызывающий задаёт обычный новый вопрос (R-10).
    /// Правила отмены те же, что у `handle` и голосового уточнения (COPILOT-22): цель выбирается ДО `cancelUnfinished`,
    /// склейка заканчивается, поток прошлой подсказки отрезается новым `genID` — его поздние события ничего не пишут.
    @discardableResult
    func answerPhrase(_ phrase: String) -> Bool {
        let text = phrase.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, let target = panel.history.current else { return false }
        let wasFollowUp = target.rootEntryID != nil
        let turnID = target.turnID

        onEndGlue?()
        let genID = bumpGeneration()
        cancelDraft()
        panel.history.cancelUnfinished()
        let label = L("Фраза: %@", text.count > 40 ? String(text.prefix(40)) + "…" : text)
        guard let versionID = panel.history.beginVersion(of: target.id, kind: .hint, instruction: label) else { return false }
        panel.history.select(entry: target.id)
        let now = Self.now()
        let id: Int
        if let turnID { id = turnID } else { nextOwnerTurnID -= 1; id = nextOwnerTurnID }
        let turn = Turn(id: id, text: text, speechEndedAt: now, firedAt: now, forced: true)
        lastQuestion = turn
        lastQuestionAt = Date()
        Log.metrics.notice("phrase_answer entry=\(target.id) version=\(versionID) words=\(TurnDetectorWords.count(text))")
        answerNormally(turn, slot: Slot(entry: target.id, version: versionID), genID: genID,
                       isFollowUp: wasFollowUp, label: "generated", searchOverride: text)
        return true
    }

    private func answerNormally(_ turn: Turn, slot: Slot, genID: UInt64, isFollowUp: Bool = false,
                                label: String = "generated", searchOverride: String? = nil) {
        let settings = effectiveSettings
        let searchQuery = searchOverride ?? (isFollowUp ? activeTopic?.contextualSearchQuery(for: turn.text) : nil) ?? turn.text
        let topicSnapshot = isFollowUp ? activeTopic : nil
        generation = Task { [weak self] in
            guard let self, self.activeGenerationID == genID else { return }
            // «Без профиля» (R-40): база не ищется, модель отвечает сама. Обычный звонок и экзамен — с материалами профиля.
            let needsMaterials = settings.useProfile || self.isRegularCall || self.isExamCall
            guard settings.useProfile else {
                self.lastMatch = nil
                if needsMaterials {
                    let raw = await self.bank.lookup(searchQuery, threshold: 1).materials
                    self.lastMaterials = topicSnapshot?.mergeMaterials(followUpHits: raw) ?? raw
                } else {
                    self.lastMaterials = []
                }
                guard !Task.isCancelled, self.activeGenerationID == genID else { return }
                if !isFollowUp { self.activeTopic?.rootMaterials = Array(self.lastMaterials.prefix(3)) }
                self.route(turn, match: BankMatch(matched: nil, top: []), settings: settings, materials: self.lastMaterials,
                           slot: slot, genID: genID, isFollowUp: isFollowUp, label: label)
                return
            }
            // На follow-up порог 1.0 блокирует случайную подмену чужой карточкой банка, оставляя контекстные материалы.
            let cardThreshold = isFollowUp ? 1.0 : settings.bankThreshold
            let found = await self.bank.lookup(searchQuery, threshold: cardThreshold)
            guard !Task.isCancelled, self.activeGenerationID == genID else { return }
            let materials = topicSnapshot?.mergeMaterials(followUpHits: found.materials) ?? found.materials
            self.lastMaterials = materials
            if !isFollowUp { self.activeTopic?.rootMaterials = Array(materials.prefix(3)) }
            if !materials.isEmpty {
                Log.metrics.notice("materials_found turn=\(turn.id) count=\(materials.count) best=\(materials[0].score, format: .fixed(precision: 3)) followup=\(isFollowUp ? 1 : 0)")
            }
            guard let match = found.match else {
                // Базы нет (нет модели эмбеддингов) — генерация без карточек, если можно.
                self.route(turn, match: BankMatch(matched: nil, top: []), settings: settings, materials: materials,
                           slot: slot, genID: genID, isFollowUp: isFollowUp, label: label)
                return
            }
            self.lastMatch = match
            Log.metrics.notice("bank_match turn=\(turn.id) matched=\(match.matched != nil) score=\(match.top.first?.score ?? 0, format: .fixed(precision: 3)) ms_from_speech_end=\(Int(Self.now() - turn.speechEndedAt))")
            self.route(turn, match: match, settings: settings, materials: materials, slot: slot, genID: genID, isFollowUp: isFollowUp, label: label)
        }
    }

    /// Решение — по наличию ключей (без чтения значений): карточка базы не должна ждать Связку ключей (AC-02).
    private func modelsAvailable(_ settings: AppSettings) -> Bool {
        settings.chain.contains { p in
            model.hasKey[p] == true && !(settings.paidProvidersSuspended && ChainFactory.isPaid(p, settings: settings))
        }
    }

    /// COPILOT-36 R-01: the level this hint is built and judged with (session override, else Settings).
    private func adherenceLevel(_ settings: AppSettings) -> AdherenceLevel {
        AdherenceLevel.effective(session: session()?.adherence, settings: settings.adherenceLevel)
    }

    /// COPILOT-36 R-05: what the ⚠ verdict needs. `passed` — a material, card or topic reached the prompt for this question.
    /// Sources exist = the profile in use has materials or (outside regular calls, which carry no cards) bank cards.
    private func noMaterialsContext(_ settings: AppSettings, passed: Bool) -> NoMaterialsContext {
        let usesProfile = settings.useProfile || isRegularCall || isExamCall
        let exist = usesProfile && (!bank.materialIndex.entries.isEmpty || (!isRegularCall && !bank.cards.isEmpty))
        return NoMaterialsContext(level: adherenceLevel(settings), sourcesExist: exist, anyPassedGate: passed)
    }

    /// A material above the prompt gate (0.52), a base card, a card above the card gate (0.62) or a topic reached the hint prompt.
    /// COPILOT-37 R-14: тема засчитывается, только если она попадает в запрос этого вопроса (`promptTopic`).
    private func gatesPassed(question: String, isFollowUp: Bool? = nil, base: BankCard?, top: [CardScore], materials: [MaterialHit],
                             compactBudget: Bool = true) -> Bool {
        PromptBuilder.anySourceReachedPrompt(materialScores: materials.map(\.score), hasBaseCard: base != nil,
                                             cardScores: top.map(\.score),
                                             hasTopic: promptTopic(for: question, explicitFollowUp: isFollowUp) != nil,
                                             compactBudget: compactBudget)
    }

    private func promptTopic(for question: String, explicitFollowUp: Bool? = nil) -> ActiveTopic? {
        FollowUpContext.promptTopic(question: question, isFollowUp: explicitFollowUp ?? FollowUpDetector.isFollowUp(question),
                                    active: activeTopic, previous: previousTopic)
    }

    private func hintRequest(question: String, base: BankCard?, top: [CardScore], settings: AppSettings,
                             memory: MemoryContext = MemoryContext(), materials: [MaterialHit] = [],
                             isFollowUp: Bool? = nil, forced: Bool = false) -> LLMRequest {
        PromptBuilder.hintRequest(question: question, transcript: transcript(), cards: top, baseCard: base,
                                  profile: promptProfile(settings), redactPII: settings.piiFilterEnabled,
                                  answerLanguage: PromptBuilder.answerLanguage(setting: settings.language.whisperCode, question: question),
                                  memory: memory, generalInstructions: bank.generalInstructions,
                                  materials: (settings.useProfile || isRegularCall || isExamCall) ? materials : [],
                                  session: sessionPrompt,
                                  followUp: followUpContext(for: question, explicitFollowUp: isFollowUp), forced: forced,
                                  adherence: adherenceLevel(settings))
    }

    private func route(_ turn: Turn, match: BankMatch, settings: AppSettings, materials: [MaterialHit] = [],
                       slot: Slot, genID: UInt64, isFollowUp: Bool = false, label: String = "generated") {
        let modelsAvailable = modelsAvailable(settings)
        switch AnswerRouter.decide(mode: settings.mode, match: match, modelsAvailable: modelsAvailable, useProfile: settings.useProfile) {
        case .bankCard(let card):
            showCard(card, turn: turn, slot: slot)
            activeTopic?.lastShownHint = card.card.answer
        case .noMatch(let top):
            showNoMatch(top, turn: turn, reason: modelsAvailable || (settings.mode == .bankOnly && settings.useProfile) ? nil : "Модели недоступны: нет ключей",
                        slot: slot)
        case .generate(let base, let top):
            let secrets = model.secrets
            let providers = self.providers
            let expectedLang = PromptBuilder.answerLanguage(setting: settings.language.whisperCode, question: turn.text)
            generation = Task { [weak self] in
                guard let self, self.activeGenerationID == genID else { return }
                // История интервью и сборка цепочки ключей из Keychain выполняются параллельно (экономит ~60–180 мс до старта запроса).
                async let memoryTask = self.memoryContext(for: turn.text, turnID: turn.id, needsEarlier: isFollowUp)
                async let chainTask = Task.detached(priority: .userInitiated) {
                    ChainFactory.chain(settings: settings, secrets: secrets, providers: providers)
                }.value
                let (memory, chain) = await (memoryTask, chainTask)
                let request = self.hintRequest(question: GluedWords.mark(turn.text, suspects: turn.suspectWords), base: base,   // COPILOT-41 R-05
                                                top: top, settings: settings, memory: memory,
                                               materials: materials, isFollowUp: isFollowUp, forced: turn.answerRequired)
                guard !Task.isCancelled, self.activeGenerationID == genID, self.lastQuestion?.id == turn.id else { return }
                self.generate(turn: turn, chain: chain, request: request, fallbackTop: top, slot: slot,
                              label: label, genID: genID, expectedLanguage: expectedLang,
                              noMaterials: self.noMaterialsContext(settings, passed: self.gatesPassed(question: turn.text, isFollowUp: isFollowUp,
                                                                                                    base: base, top: top, materials: materials))) { [weak self] answer in
                    self?.activeTopic?.lastShownHint = answer
                }
            }
        }
    }

    // MARK: Карточка из базы (S-01)

    private func showCard(_ card: CardScore, turn: Turn, slot: Slot) {
        let shownMs = Self.now() - turn.speechEndedAt
        panel.history.update(entry: slot.entry, version: slot.version) { v in
            v.kind = .bank
            v.text = card.card.answer
            v.tags = card.card.isSTAR ? ["S", "T", "A", "R"] : []
            v.source = L("База · %@ · %lld%%", card.card.id, Int((card.score * 100).rounded()))
            v.latency = shownMs / 1000
            v.status = .complete
        }
        // AC-02: turn_end → card_shown.
        Log.metrics.notice("card_shown turn=\(turn.id) card=\(card.card.id, privacy: .public) at_ms=\(Int(Self.now())) ms_from_speech_end=\(Int(shownMs)) ms_from_turn_end=\(Int(Self.now() - turn.firedAt))")
        onAnswer?(AnswerRecord(turn: turn, source: "bank", model: nil, cardID: card.card.id, text: card.card.answer,
                               firstTokenMs: nil, cardShownMs: shownMs, usage: nil))
    }

    // MARK: Нет в базе (S-02)

    private func showNoMatch(_ top: [CardScore], turn: Turn, reason: String?, slot: Slot) {
        panel.history.update(entry: slot.entry, version: slot.version) { v in
            v.latency = (Self.now() - turn.speechEndedAt) / 1000
            if let reason { v.status = .failed(reason) } else {
                v.source = "Нет в базе"
                v.status = .noMatch(top.map(\.card.id))
            }
        }
        Log.metrics.notice("no_match turn=\(turn.id) ms_from_speech_end=\(Int(Self.now() - turn.speechEndedAt))")
        onAnswer?(AnswerRecord(turn: turn, source: "bank", model: nil, cardID: nil, text: "", firstTokenMs: nil, cardShownMs: nil, usage: nil))
    }

    // MARK: Генерация (S-03, S-04, R-10)

    /// Строит запасную цепочку для ретрая после срабатывания `OutputSanityGuard`:
    /// исключает сбойного провайдера, если в цепочке есть другие с ключом (например, Groq → Gemini).
    private func retryChain(from chain: ProviderChain, excluding failed: ProviderID?) -> ProviderChain? {
        guard let failed else { return nil }
        let alternates = chain.steps.filter { $0.provider.id != failed && $0.key?.isEmpty == false }
        guard !alternates.isEmpty else { return nil }
        var next = chain
        next.steps = alternates
        return next
    }

    private func generate(turn: Turn, chain: ProviderChain, request: LLMRequest, fallbackTop: [CardScore], slot: Slot,
                          label: String = "generated", genID: UInt64? = nil, expectedLanguage: String? = nil,
                          retryDepth: Int = 0, refine: RefineKind? = nil, noMaterials: NoMaterialsContext? = nil,
                          onComplete: ((String) -> Void)? = nil) {
        let effectiveGenID = genID ?? activeGenerationID
        // COPILOT-24 R-06: для уточнения строка «❓» не требуется; остальные проверки те же.
        let guardCfg: OutputSanityGuard.Config? = (request.purpose == .hint && retryDepth == 0)
            ? OutputSanityGuard.config(for: refine == nil ? .hint : .refine, expectedLanguage: expectedLanguage)
            : nil
        let onReject: (@MainActor (OutputSanityGuard.Issue, ProviderID?) -> Void)?
        if guardCfg != nil {
            onReject = { [weak self] issue, failedProvider in
                guard let self, self.activeGenerationID == effectiveGenID else { return }
                Log.metrics.notice("output_guard_rejected turn=\(turn.id) reason=\(issue.rawValue, privacy: .public) provider=\(failedProvider?.rawValue ?? "?", privacy: .public) retry=\(retryDepth)")
                self.generation?.cancel()
                let nextChain = self.retryChain(from: chain, excluding: failedProvider) ?? chain
                self.panel.history.update(entry: slot.entry, version: slot.version) { v in
                    v.text = ""
                    v.source = L("Уточняю ответ…")
                    v.status = .waiting
                }
                var retryRequest = request
                if issue == .languageMix, let lang = expectedLanguage, !retryRequest.messages.isEmpty {
                    let langName = InterviewerPrompt.languageName(lang)
                    let lastIdx = retryRequest.messages.count - 1
                    retryRequest.messages[lastIdx].text += "\n\nCRITICAL CORRECTION: Your previous output used the wrong language. Answer STRICTLY in \(langName) only — do NOT use any other language."
                }
                self.generate(turn: turn, chain: nextChain, request: retryRequest, fallbackTop: fallbackTop, slot: slot,
                              label: label, genID: effectiveGenID, expectedLanguage: expectedLanguage,
                              retryDepth: retryDepth + 1, refine: refine, noMaterials: noMaterials, onComplete: onComplete)
            }
        } else {
            onReject = nil
        }
        let consume = makeConsumer(turn: turn, purpose: request.purpose, fallbackTop: fallbackTop, slot: slot, label: label,
                                   requestedAt: Self.now(), citationSources: Self.citationSources(of: request),
                                   genID: effectiveGenID, sanityGuard: guardCfg.map { OutputSanityGuard(config: $0) },
                                   onReject: onReject, refine: refine, noMaterials: noMaterials, onComplete: onComplete)
        generation = Task { [weak self] in
            for await event in chain.run(request) {
                if Task.isCancelled { return }
                guard let self, self.activeGenerationID == effectiveGenID else { return }
                self.account(event)
                consume(event)
            }
        }
    }

    /// Расход и ошибки ключей учитываются там, где идёт запрос: и для ответа, и для опережающего запроса,
    /// который так и не понадобился (R-20, COPILOT-04 R-01).
    private func account(_ event: ChainEvent) {
        switch event {
        case .providerFailed(let p, let error):
            onProviderError?(p, error)
        case .keyFailed(let p, let slot, let error):
            // «Ключ недействителен» — у этого ключа: остальные ключи провайдера продолжают работать.
            if error.isInvalidKey { model.markInvalidKey(p, slot: slot, error) }
        case .usage(let p, let m, let u):
            onUsage?(p, m, u)
        default:
            break
        }
    }

    /// COPILOT-28 R-07: обновляет заголовок карточки в истории, корень `activeTopic` и живой словарь сессии чистым восстановленным термином.
    private func applyReconstructedHeading(_ heading: String, entryID: Int, rawQuestion: String) {
        if let entry = panel.history.entry(entryID) {
            let lastInstruction = entry.versions.last?.instruction ?? ""
            let isPhraseClick = lastInstruction.hasPrefix("Фраза:") || lastInstruction.hasPrefix("Phrase:")
            if !isPhraseClick {
                if entry.rootEntryID == nil {
                    panel.history.refineRoot(entry: entryID, question: heading)
                    if activeTopic?.rootEntryID == entryID {
                        activeTopic?.rootQuestion = heading
                        activeTopic?.rootTitle = AnswerHistory.title(for: heading)
                    }
                } else {
                    panel.history.retitle(entry: entryID, question: heading)
                }
            }
        }
        onTopicReconstructed?(rawQuestion, heading)
    }

    /// COPILOT-35 R-03: everything the model saw — system part (profile, instructions) and the user part (materials, cards,
    /// topic, transcript, question). A citation number found in none of them is «unsupported».
    nonisolated static func citationSources(of request: LLMRequest) -> [String] {
        // The previous answer of a refine is the thing being audited, not a source.
        let strip = try? NSRegularExpression(pattern: "<previous_answer>.*?</previous_answer>", options: [.dotMatchesLineSeparators])
        return [request.system] + request.messages.map { m in
            strip?.stringByReplacingMatches(in: m.text, range: NSRange(m.text.startIndex..., in: m.text), withTemplate: "") ?? m.text
        }
    }

    /// Вывод ответа в его версию истории (S-03, S-04, R-10; COPILOT-09 R-08). `speculative` — ответ начат опережающим
    /// запросом (метрика COPILOT-04). `genID` изолирует поток от старых генераций; `sanityGuard` отсекает мусор и смесь языков.
    private func makeConsumer(turn: Turn, purpose: LLMPurpose, fallbackTop: [CardScore], slot: Slot, label: String,
                              requestedAt: Double, citationSources: [String] = [], speculative: Bool = false, genID: UInt64? = nil, sanityGuard: OutputSanityGuard? = nil,
                              onReject: (@MainActor (OutputSanityGuard.Issue, ProviderID?) -> Void)? = nil,
                              refine: RefineKind? = nil, noMaterials: NoMaterialsContext? = nil,
                              lateNoMaterials: (@MainActor () -> NoMaterialsContext?)? = nil,
                              onComplete: ((String) -> Void)? = nil) -> @MainActor (ChainEvent) -> Void {
        // A speculative draft may be adopted before its request (and so its ⚠ context) is built: read it at use time.
        func noMaterialsNow() -> NoMaterialsContext? { noMaterials ?? lateNoMaterials?() }
        var text = ""
        var provider: ProviderID?
        var actualModel: String?
        var firstMs: Double?
        var usage: TokenUsage?
        var revealed = (sanityGuard == nil || (sanityGuard?.config.earlyBufferChars ?? 0) <= 0)
        var lastCheckedCount = 0
        var rejected = false
        var headingApplied = false
        // COPILOT-36 R-05: on strict levels the marker line is stripped from what is shown / stored; the verdict (model marker or
        // deterministic code case) is recomputed from the text so far.
        func view(_ raw: String) -> (rest: String, verdict: NoMaterialsVerdict) {
            guard let nm = noMaterialsNow() else { return (raw, .none) }
            let strict = nm.level == .strict || nm.level == .materialsOnly
            let sp = strict ? PromptBuilder.splitNoMaterials(raw) : (marked: false, rest: raw)
            return (sp.rest, nm.verdict(modelMarked: sp.marked))
        }
        return { [weak self] event in
            guard let self else { return }
            if let genID, self.activeGenerationID != genID { return }
            if rejected { return }
            switch event {
            case .attempt(let p, let m):
                provider = p
                actualModel = m
            case .model(let p, let m):
                provider = p
                actualModel = m
            case .firstToken:
                // Для опережающего запроса — момент показа: токены могли прийти раньше хода.
                let ms = Self.now() - turn.speechEndedAt
                firstMs = ms
                // AC-03: turn_end → first_token.
                Log.metrics.notice("first_token turn=\(turn.id) kind=\(purpose.rawValue, privacy: .public) provider=\(provider?.rawValue ?? "?", privacy: .public) at_ms=\(Int(Self.now())) ms_from_speech_end=\(Int(ms)) ms_from_turn_end=\(Int(Self.now() - turn.firedAt)) speculative=\(speculative ? 1 : 0)")
                // COPILOT-33 R-01: stage split of the same interval, numbers only.
                if HintTiming.logs(purpose: purpose) {
                    let timing = HintTiming(turn: turn, requestSentAt: requestedAt, firstTokenAt: Self.now(),
                                            provider: provider?.rawValue ?? "?", model: actualModel ?? "?", speculative: speculative)
                    Log.metrics.notice("\(timing.logLine, privacy: .public)")
                }
            case .text(let t):
                text += t
                let seen = view(text)
                let clean = seen.rest
                // «—» — не вопрос: ничего не показываем, пока не станет ясно (R-11).
                if PromptBuilder.isNoAnswer(clean) || (clean.count <= 2 && "—–-".contains(clean.trimmingCharacters(in: .whitespaces))) { return }
                if let sanityGuard {
                    if !revealed {
                        guard clean.count >= sanityGuard.config.earlyBufferChars else { return }
                        if let issue = sanityGuard.check(clean, isFinal: false), let onReject {
                            rejected = true
                            onReject(issue, provider)
                            return
                        }
                        revealed = true
                        lastCheckedCount = clean.count
                    } else if clean.count - lastCheckedCount >= 120 {
                        lastCheckedCount = clean.count
                        if let issue = sanityGuard.check(clean, isFinal: false), let onReject {
                            rejected = true
                            onReject(issue, provider)
                            return
                        }
                    }
                }
                let shown = clean, source = "\(Self.label(provider, actualModel)) · \(Self.kindTitle(label))", latency = firstMs.map { $0 / 1000 }
                self.panel.history.update(entry: slot.entry, version: slot.version) { v in
                    v.text = shown
                    v.source = source
                    if let latency { v.latency = latency }
                    v.notFromMaterials = seen.verdict.flagged
                    v.status = .streaming
                }
                if !headingApplied, purpose == .hint, refine == nil,
                   let heading = ReconstructedHeading.extract(from: shown, requireNewline: true) {
                    headingApplied = true
                    self.applyReconstructedHeading(heading, entryID: slot.entry, rawQuestion: turn.text)
                }
            case .restart:
                text = ""
                headingApplied = false
                revealed = (sanityGuard == nil || (sanityGuard?.config.earlyBufferChars ?? 0) <= 0)
                lastCheckedCount = 0
                self.panel.history.update(entry: slot.entry, version: slot.version) { $0.text = "" }
            case .providerFailed, .keyFailed:
                break // учтено в `account`
            case .usage(_, _, let u):
                usage = u // учтено в `account`
            case .finished:
                let seen = view(text)
                let clean = seen.rest
                if PromptBuilder.isNoAnswer(clean) {
                    // Не вопрос: вопрос из истории убирается, просмотр — к предыдущему (R-11, COPILOT-09 R-08).
                    let versionCount = self.panel.history.entry(slot.entry)?.versions.count ?? 0
                    if versionCount > 1, turn.isContinuation {
                        // COPILOT-22 R-09 (F-2): пересобранная версия — «—», но у вопроса есть другая: она показывается снова,
                        // её подсказка остаётся в памяти, плашка «Не вопрос» не появляется.
                        self.panel.history.removeVersion(entry: slot.entry, version: slot.version)
                        Log.metrics.notice("glue_not_a_question turn=\(turn.id)")
                        if let previous = self.panel.history.entry(slot.entry)?.current?.text {
                            let restored = UnderstoodLine.answer(previous)
                            if !restored.isEmpty { self.onGlueRestored?(turn, restored) }
                        }
                        return
                    }
                    if turn.mustAnswer {
                        // H-02 audit 2 F-1: the gate decided to answer; a «—» despite the forced prompt never removes the
                        // question silently — it stays with «Повторить».
                        Log.metrics.notice("no_answer_kept turn=\(turn.id)")
                        self.panel.history.update(entry: slot.entry, version: slot.version) { $0.status = .failed(L("Модель не дала ответа")) }
                        return
                    }
                    if versionCount == 1 { self.panel.history.remove(entry: slot.entry) }
                    Log.metrics.notice("not_a_question turn=\(turn.id)")
                    self.onNotAQuestion?(turn)
                } else {
                    if let sanityGuard, let issue = sanityGuard.check(clean, isFinal: true), let onReject {
                        rejected = true
                        onReject(issue, provider)
                        return
                    }
                    let shown = clean, source = "\(Self.label(provider, actualModel)) · \(Self.kindTitle(label))", latency = firstMs.map { $0 / 1000 }
                    self.panel.history.update(entry: slot.entry, version: slot.version) { v in
                        if !revealed {
                            v.text = shown
                            v.source = source
                            if let latency { v.latency = latency }
                        }
                        v.notFromMaterials = seen.verdict.flagged
                        v.status = .complete
                    }
                    if !headingApplied, purpose == .hint, refine == nil,
                       let heading = ReconstructedHeading.extract(from: shown, requireNewline: false) {
                        headingApplied = true
                        self.applyReconstructedHeading(heading, entryID: slot.entry, rawQuestion: turn.text)
                    }
                    // Строка «понял вопрос» (COPILOT-15 R-10) — только для владельца на панели: в память и историю идёт ответ.
                    let answer = UnderstoodLine.answer(clean)
                    Log.metrics.notice("understood_line turn=\(turn.id) state=\(UnderstoodLine.state(clean), privacy: .public)")
                    // COPILOT-36 R-09: level and ⚠ numbers only, never text.
                    if purpose == .hint, let noMaterials = noMaterialsNow() {
                        Log.metrics.notice("\(PromptBuilder.hintLevelLogLine(level: noMaterials.level, verdict: seen.verdict), privacy: .public)")
                    }
                    // COPILOT-35 R-03: numbers only (cited / not found in the prompt); the answer text is never logged.
                    if purpose == .hint {
                        Log.metrics.notice("\(Citation.logLine(turn: turn.id, answer: answer, sources: citationSources), privacy: .public)")
                    }
                    onComplete?(answer)
                    self.onAnswer?(AnswerRecord(turn: turn, source: provider?.rawValue ?? "?", model: actualModel, cardID: nil,
                                                text: answer, firstTokenMs: firstMs, cardShownMs: nil, usage: usage, refine: refine))
                }
            case .exhausted(let reason):
                // S-04: понятная ошибка и «Повторить»; ближайшие карточки — в «нет в базе».
                if fallbackTop.isEmpty {
                    self.panel.history.update(entry: slot.entry, version: slot.version) { $0.status = .failed(L("Модели недоступны: %@", reason)) }
                } else {
                    self.showNoMatch(fallbackTop, turn: turn, reason: L("Модели недоступны: %@", reason), slot: slot)
                }
            }
        }
    }

    // MARK: Опережающий запрос (COPILOT-04 R-01)

    /// Ответ модели, начатый до хода. События копятся, пока ход с тем же текстом не заберёт их (`attach`).
    @MainActor
    private final class Draft {
        let text: String
        let startedAt: Double
        var match = BankMatch(matched: nil, top: [])
        var materials: [MaterialHit] = []
        var fallbackTop: [CardScore] = []
        /// Решено генерировать и запрос к модели запущен (карточка базы опережающего запроса не требует).
        var generating = false
        /// Генерация не нужна (карточка базы или нет моделей) — ход отвечает обычным путём.
        var declined = false
        /// Ход, забравший запрос до решения: если запрос откажется, ход уйдёт обычным путём.
        var adoptedTurn: Turn?
        var adoptedSlot: Slot?
        var adoptedGenID: UInt64?
        var task: Task<Void, Never>?
        var request: LLMRequest?
        var chain: ProviderChain?
        var expectedLanguage: String?
        var noMaterials: NoMaterialsContext?
        private var buffered: [ChainEvent] = []
        private var consumer: (@MainActor (ChainEvent) -> Void)?

        init(text: String, startedAt: Double) {
            self.text = text
            self.startedAt = startedAt
        }

        var adopted: Bool { consumer != nil }

        func deliver(_ event: ChainEvent) {
            if let consumer { consumer(event) } else { buffered.append(event) }
        }

        func attach(_ consumer: @escaping @MainActor (ChainEvent) -> Void) {
            self.consumer = consumer
            let pending = buffered
            buffered = []
            pending.forEach(consumer)
        }
    }

    private var draft: Draft?

    /// Начать отвечать на законченную реплику до истечения паузы T. Повтор с тем же текстом ничего не делает,
    /// новый текст (собеседник продолжил) отменяет прежний запрос. Короткие follow-up пропускают черновик,
    /// чтобы дождаться сброса прерванной речи владельца и контекстного RAG (E-02/E-03).
    /// `turnID` — ход, для которого черновик (у продолжения — номер склеиваемого хода): память не подсовывает его обмен
    /// как историю (COPILOT-22 R-08, F-3).
    func prefetch(_ text: String, turnID: Int? = nil) {
        let settings = effectiveSettings
        guard settings.speculativeAnswers, draft?.text != text else { return }
        let detectedFollowUp = isExamCall ? FollowUpDetector.isExamFollowUp(text) : FollowUpDetector.isFollowUp(text)
        if activeTopic != nil, detectedFollowUp || (isExamCall && TranscriptSanityCheck.looksUnclear(text)) {
            return
        }
        cancelDraft()
        let d = Draft(text: text, startedAt: Self.now())
        draft = d
        let secrets = model.secrets
        let providers = self.providers
        d.task = Task { [weak self] in
            guard let self else { return }
            if settings.useProfile || self.isRegularCall || self.isExamCall {
                let found = await self.bank.lookup(text, threshold: settings.bankThreshold)
                if let match = found.match, settings.useProfile { d.match = match }
                d.materials = found.materials
            }
            guard !Task.isCancelled, self.draft === d || d.adopted else { return }
            if d.adoptedTurn != nil, settings.useProfile { self.lastMatch = d.match; self.lastMaterials = d.materials }
            guard case .generate(let base, let top) = AnswerRouter.decide(mode: settings.mode, match: d.match,
                                                                           modelsAvailable: self.modelsAvailable(settings),
                                                                           useProfile: settings.useProfile) else {
                d.declined = true
                if let turn = d.adoptedTurn, let slot = d.adoptedSlot, let genID = d.adoptedGenID,
                   self.activeGenerationID == genID, self.lastQuestion?.id == turn.id {
                    self.answerNormally(turn, slot: slot, genID: genID)
                }
                return
            }
            let memory = await self.memoryContext(for: text, turnID: turnID)
            let expectedLang = PromptBuilder.answerLanguage(setting: settings.language.whisperCode, question: text)
            let request = self.hintRequest(question: text, base: base, top: top, settings: settings, memory: memory,
                                           materials: d.materials)
            d.fallbackTop = top
            d.noMaterials = self.noMaterialsContext(settings, passed: self.gatesPassed(question: text, base: base, top: top, materials: d.materials))
            d.request = request
            d.expectedLanguage = expectedLang
            let chain = await Task.detached { ChainFactory.chain(settings: settings, secrets: secrets, providers: providers) }.value
            d.chain = chain
            guard !Task.isCancelled, self.draft === d || d.adopted else { return }
            d.generating = true
            for await event in chain.run(request) {
                if Task.isCancelled { return }
                self.account(event)
                d.deliver(event)
            }
        }
    }

    /// Отменить опережающий запрос, который ход не забрал (пауза, новый текст, другой ход).
    func cancelDraft() {
        guard let d = draft else { return }
        draft = nil
        guard !d.adopted else { return }
        d.task?.cancel()
        Log.metrics.notice("draft_cancelled lead_ms=\(Int(Self.now() - d.startedAt)) generating=\(d.generating)")
    }

    private func adopt(_ d: Draft, turn: Turn, slot: Slot, genID: UInt64) {
        draft = nil
        d.adoptedTurn = turn
        d.adoptedSlot = slot
        d.adoptedGenID = genID
        if model.settings.useProfile || isExamCall {
            lastMatch = model.settings.useProfile ? d.match : nil
            lastMaterials = d.materials
            activeTopic?.rootMaterials = Array(d.materials.prefix(3))
        } else {
            lastMatch = nil
            lastMaterials = []
        }
        Log.metrics.notice("draft_used turn=\(turn.id) started_ms_from_speech_end=\(Int(d.startedAt - turn.speechEndedAt)) lead_ms=\(Int(turn.firedAt - d.startedAt)) generating=\(d.generating)")
        generation = d.task
        let expectedLang = d.expectedLanguage ?? PromptBuilder.answerLanguage(setting: effectiveSettings.language.whisperCode, question: turn.text)
        let sanityGuard = OutputSanityGuard(config: OutputSanityGuard.config(for: .draft, expectedLanguage: expectedLang))
        let onReject: @MainActor (OutputSanityGuard.Issue, ProviderID?) -> Void = { [weak self] issue, failedProvider in
            guard let self, self.activeGenerationID == genID else { return }
            Log.metrics.notice("output_guard_rejected turn=\(turn.id) reason=\(issue.rawValue, privacy: .public) provider=\(failedProvider?.rawValue ?? "?", privacy: .public) retry=0")
            self.generation?.cancel()
            self.panel.history.update(entry: slot.entry, version: slot.version) { v in
                v.text = ""
                v.source = L("Уточняю ответ…")
                v.status = .waiting
            }
            if let req = d.request, let chain = d.chain {
                let nextChain = self.retryChain(from: chain, excluding: failedProvider) ?? chain
                self.generate(turn: turn, chain: nextChain, request: req, fallbackTop: d.fallbackTop, slot: slot,
                              genID: genID, expectedLanguage: expectedLang, retryDepth: 1, noMaterials: d.noMaterials)
            } else {
                self.answerNormally(turn, slot: slot, genID: genID)
            }
        }
        d.attach(makeConsumer(turn: turn, purpose: .hint, fallbackTop: d.fallbackTop, slot: slot, label: "generated",
                              requestedAt: d.startedAt, citationSources: d.request.map(Self.citationSources(of:)) ?? [], speculative: true, genID: genID, sanityGuard: sanityGuard, onReject: onReject,
                              lateNoMaterials: { [weak d] in d?.noMaterials }))
    }

    /// Подпись вида ответа рядом с моделью — на языке интерфейса (COPILOT-12: раньше «generated» было по-английски
    /// и в русском интерфейсе). Остальные метки (быстрые уточнения, текст из чата) приходят уже готовыми.
    static func kindTitle(_ label: String) -> String {
        switch label {
        case "generated": L("ответ модели")
        case "strong": L("сильная модель")
        case "screenshot": L("по скриншоту")
        case "ownerVoice": L("с вашего голоса")
        case "уточнение": L("уточнение")
        default: label
        }
    }

    static func label(_ p: ProviderID?, _ model: String?) -> String {
        guard let p else { return "Model" }
        // Метка показывает фактическую модель (S-04): «Gemini», а для запасной модели — с её именем.
        if let model, p == .gemini, model != AppSettings().modelIDs.gemini { return "Gemini (\(model))" }
        if let model, p == .anthropic, model.contains("sonnet-5-5") == false { return "Claude (\(model))" }
        return p.displayName
    }

    // MARK: Сильная модель вручную (S-05, R-13)

    func askStrongModel() {
        let settings = effectiveSettings
        guard let turn = lastQuestion else { return }
        onEndGlue?()
        let secrets = model.secrets
        let providers = self.providers
        let requestID = activeGenerationID   // COPILOT-21: пауза/отмена (`bumpGeneration`) отменяет и этот ещё не начатый запрос
        Task { [weak self] in
            let chain = await Task.detached {
                ChainFactory.strong(settings: settings, secrets: secrets, providers: providers, fallbackToGemini: false)
            }.value
            guard self?.activeGenerationID == requestID else { return }
            let memory = await self?.memoryContext(for: turn.text, turnID: turn.id) ?? MemoryContext()
            guard self?.activeGenerationID == requestID else { return }
            self?.askStrongModel(turn: turn, settings: settings, chain: chain, memory: memory)
        }
    }

    /// Вопрос в истории для хода: тот же, если есть, иначе — новый.
    private func entry(for turn: Turn, kind: AnswerVersion.Kind, instruction: String? = nil) -> Slot? {
        if let e = panel.history.entries.last(where: { $0.turnID == turn.id && turn.id >= 0 }),
           let v = panel.history.beginVersion(of: e.id, kind: kind, instruction: instruction) {
            return Slot(entry: e.id, version: v)
        }
        let ids = panel.history.begin(question: turn.text, turnID: turn.id >= 0 ? turn.id : nil, kind: kind)
        return Slot(entry: ids.entry, version: ids.version)
    }

    private func askStrongModel(turn: Turn, settings: AppSettings, chain: ProviderChain?, memory: MemoryContext) {
        guard let chain else { return }   // кнопка неактивна, подсказка уже объясняет причину
        generation?.cancel()
        let request = PromptBuilder.strongRequest(question: turn.text, transcript: transcript(), cards: settings.useProfile ? lastMatch?.top ?? [] : [],
                                                  baseCard: settings.useProfile ? lastMatch?.matched?.card : nil,
                                                  profile: promptProfile(settings),
                                                  redactPII: settings.piiFilterEnabled,
                                                  answerLanguage: PromptBuilder.answerLanguage(setting: settings.language.whisperCode, question: turn.text),
                                                  memory: memory, generalInstructions: bank.generalInstructions,
                                                  materials: settings.useProfile || isRegularCall ? lastMaterials : [],
                                                  session: sessionPrompt, followUp: followUpContext(for: turn.text),
                                                  adherence: adherenceLevel(settings))
        // Задержка для сильной модели считаем от нажатия.
        let manual = Turn(id: turn.id, text: turn.text, speechEndedAt: Self.now(), firedAt: Self.now(), forced: true)
        guard let slot = entry(for: turn, kind: .strong) else { return }
        generate(turn: manual, chain: chain, request: request, fallbackTop: lastMatch?.top ?? [], slot: slot, label: "strong",
                 noMaterials: noMaterialsContext(settings, passed: gatesPassed(question: turn.text, base: settings.useProfile ? lastMatch?.matched?.card : nil,
                                                                              top: settings.useProfile ? lastMatch?.top ?? [] : [],
                                                                              materials: settings.useProfile || isRegularCall ? lastMaterials : [],
                                                                              compactBudget: false)))
    }

    /// Ответ по скриншоту (P-09): новый вопрос «Скриншот задачи».
    // MARK: Задача со скриншота (COPILOT-09 R-15)

    /// Активная задача; уточнения голосом идут к ней блоком `<active_task>`.
    private(set) var tasks = ScreenshotTaskTracker()
    /// Задача изменилась (снимок, решение, Clear) — миниатюры в оверлее.
    var onTaskChange: ((ScreenshotTask?) -> Void)?

    /// Снимок: в течение 30 с после прошлого — та же задача (до 3 снимков, новая версия решения по всем), иначе новая.
    func screenshot(_ jpeg: Data, chain: ProviderChain, language: String?) {
        onEndGlue?()
        let genID = bumpGeneration()
        let isNew = tasks.add(jpeg)
        guard let task = tasks.task else { return }
        let slot: Slot
        if !isNew, let entryID = task.entryID, let version = panel.history.beginVersion(of: entryID, kind: .screenshot,
                                                                                         instruction: L("%lld снимка", task.images.count)) {
            panel.history.cancelUnfinished(except: version)
            slot = Slot(entry: entryID, version: version)
        } else {
            panel.history.cancelUnfinished()
            let ids = panel.history.begin(question: "Скриншот задачи", turnID: nil, kind: .screenshot)
            tasks.setEntry(ids.entry, taskID: task.id)
            slot = Slot(entry: ids.entry, version: ids.version)
        }
        onTaskChange?(tasks.task)
        Log.metrics.notice("screenshot_task id=\(task.id) shots=\(task.images.count) new=\(isNew)")
        let turn = Turn(id: -1, text: "Скриншот задачи", speechEndedAt: Self.now(), firedAt: Self.now(), forced: true)
        let taskID = task.id
        generate(turn: turn, chain: chain, request: PromptBuilder.screenshotRequest(images: task.images, language: language),
                 fallbackTop: [], slot: slot, label: "screenshot", genID: genID) { [weak self] text in
            guard let self else { return }
            self.tasks.setSolution(text, taskID: taskID)
            if let statement = self.tasks.task?.statement { self.panel.history.retitle(entry: slot.entry, question: "Задача: " + statement) }
            self.onTaskChange?(self.tasks.task)
        }
    }

    /// Clear (Q13) и конец сессии: задача и активная тема больше не идут в запросы.
    func clearTask() {
        tasks.clear()
        activeTopic = nil
        previousTopic = nil
        lastQuestionAt = nil
        onTaskChange?(nil)
    }

    /// Контекст уточнения для запроса: активная задача, активная тема/билет и флаг неясного STT (R-15, R-16, E-02, E-04).
    private func followUpContext(for question: String, explicitFollowUp: Bool? = nil) -> FollowUpContext {
        let isFollowUp = explicitFollowUp ?? FollowUpDetector.isFollowUp(question)
        let active = tasks.active()
        if active != nil, isFollowUp { tasks.touch() }
        let contextTopic = promptTopic(for: question, explicitFollowUp: isFollowUp)
        return FollowUpContext(activeTask: active?.promptSummary, isFollowUp: isFollowUp,
                               activeTopic: contextTopic,
                               transcriptUnclear: TranscriptSanityCheck.looksUnclear(question))
    }

    // MARK: Уточнение и повтор (COPILOT-09 R-08, R-10)

    /// Быстрые уточнения под ответом: подпись → указание модели.
    static var quickRefinements: [String: String] { PromptBuilder.quickRefinements }

    /// Указание для чипа с учётом типа сессии (COPILOT-24 R-05): в экзамене свои варианты; неизвестная подпись — nil.
    func quickRefinement(_ chip: String) -> String? { PromptBuilder.quickRefinement(chip, exam: isExamCall) }

    /// Новая версия показанного ответа по указанию владельца («короче», «без Kafka»). Прежняя версия остаётся.
    func refine(_ instruction: String, label: String? = nil, kind: RefineKind = .custom) {
        guard let entry = panel.history.current, let previous = entry.current?.text, !previous.isEmpty else { return }
        // The refine prompt carries no cards: a previous answer that was not ⚠ keeps its basis (no code ⚠ on refine).
        let previousGrounded = entry.current?.notFromMaterials == false
        onEndGlue?()
        let settings = effectiveSettings
        let secrets = model.secrets
        let providers = self.providers
        let genID = bumpGeneration()
        guard let version = panel.history.beginVersion(of: entry.id, kind: .refine, instruction: label ?? instruction) else { return }
        let slot = Slot(entry: entry.id, version: version)
        let turn = Turn(id: entry.turnID ?? -1, text: entry.question, speechEndedAt: Self.now(), firedAt: Self.now(), forced: true)
        Log.metrics.notice("refine turn=\(turn.id) quick=\(label != nil) kind=\(kind.rawValue, privacy: .public)")
        generation = Task { [weak self] in
            guard let self, self.activeGenerationID == genID else { return }
            let memory = await self.memoryContext(for: entry.question, turnID: entry.turnID)
            let request = PromptBuilder.refine(self.hintRequest(question: entry.question, base: nil, top: [], settings: settings,
                                                                memory: memory, materials: self.lastMaterials, forced: turn.forced),
                                               previousAnswer: previous, instruction: instruction,
                                               adherence: self.adherenceLevel(settings))
            let chain = await Task.detached { ChainFactory.chain(settings: settings, secrets: secrets, providers: providers) }.value
            guard !Task.isCancelled, self.activeGenerationID == genID else { return }
            self.generate(turn: turn, chain: chain, request: request, fallbackTop: [], slot: slot, label: "уточнение", genID: genID, refine: kind,
                          noMaterials: self.noMaterialsContext(settings, passed: previousGrounded
                                                                   || self.gatesPassed(question: entry.question, base: nil, top: [], materials: self.lastMaterials)))
        }
    }

    /// «Повторить» после ошибки: новая версия того же вопроса обычным путём.
    func retry(entry entryID: Int) {
        guard let entry = panel.history.entry(entryID),
              let version = panel.history.beginVersion(of: entryID, kind: .hint) else { return }
        onEndGlue?()
        let genID = bumpGeneration()
        let turn = Turn(id: entry.turnID ?? -1, text: entry.question, speechEndedAt: Self.now(), firedAt: Self.now(), forced: true)
        lastQuestion = turn
        answerNormally(turn, slot: Slot(entry: entryID, version: version), genID: genID)
    }

    func cancel() {
        bumpGeneration()
        cancelDraft()
        panel.history.cancelUnfinished()
    }

    private func copyAnswer() {
        guard let raw = panel.history.current?.current?.text, !raw.isEmpty else { return }
        // Копируется ответ без строки «понял вопрос» (COPILOT-15 R-10); выделив мышью, владелец возьмёт и её.
        let text = UnderstoodLine.answer(raw)
        guard !text.isEmpty else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
    }
}
