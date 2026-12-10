import Foundation

/// Завершённый ход (R-05): вопрос собеседника, на который нужен ответ.
public struct Turn: Sendable, Equatable {
    public var id: Int
    public var text: String
    /// Конец речи собеседника (мс, монотонное время).
    public var speechEndedAt: Double
    /// Когда ход признан завершённым (мс) — `turn_end`, начало отсчёта метрик AC-02/AC-03 («после завершения хода»).
    public var firedAt: Double
    /// ⌃⌥↩ «Answer now» — ход по команде владельца.
    public var forced: Bool
    /// Номера фраз хода (`TranscriptEvent.utterance`): по ним строится звук для повторного распознавания (COPILOT-15).
    public var utterances: [Int]
    /// Склейка текстов фраз — предварительный текст (R-04): годится для эвристик конца хода и как запасной,
    /// если повторное распознавание не удалось. `text` после повторного распознавания — итоговый вопрос.
    public var provisionalText: String
    /// COPILOT-22 R-06: продолжение предыдущего хода — тот же `id`, `text` = `previousText` + пробел + новая часть.
    public var isContinuation: Bool
    /// Итоговый (доставленный) текст предыдущего хода; пусто, если ход не продолжение.
    public var previousText: String
    /// Фразы только новой части (для продолжения); у обычного хода совпадает с `text`. `utterances` тоже относятся только к ней.
    public var newPartText: String
    /// Для продолжения: от срабатывания прошлого хода до начала первой фразы новой части (мс) — метрика `turn_glued`.
    public var glueGapMs: Double
    /// COPILOT-26: ход ручного режима — по нажатию «Ответить» или по страховке «?» (без склейки, без черновиков).
    public var manual = false
    /// COPILOT-32 R-02: чистый текст вопроса после проверки; nil — проверки не было (ручной ход, fail-open).
    public var cleanQuestion: String?
    /// COPILOT-41 R-05: words of `question` no dictionary knows and the detector could not repair; the hint marks them « (?)».
    public var suspectWords: [String] = []
    /// COPILOT-41 F-1: the detector changed the delivered text, so a draft built on the heard text is stale.
    public var glueRepaired = false
    /// COPILOT-33 R-01: monotonic ms when the redecode finished (nil — no redecode) and when the question check delivered
    /// the turn (nil — no check: manual / forced); `checkOutcome` — `question`, `fail_open` or `auto_after_wait`.
    public var redecodedAt: Double?
    public var checkedAt: Double?
    public var checkOutcome: String?
    /// COPILOT-34 F-1: the question gate decided to answer without a `question` verdict (`auto_after_wait`, or a failed
    /// check that failed open) — the hint model gets no «—» option. Set only by `QuestionGate`.
    public var mustAnswer = false
    /// COPILOT-38 review F-1: no question check ran (no Groq key / no check model) — `checkOutcome` is `fail_open` for the
    /// timing log, but the turn was answered as it is, so it closes the glue like an unchecked turn. Set only by `QuestionGate`.
    public var noCheck = false
    /// COPILOT-34 F-1: the hint prompt has no «—» option — the owner asked (forced) or the gate decided to answer.
    public var answerRequired: Bool { forced || mustAnswer }
    /// Текст вопроса для ответа, заголовка, поиска по базе и памяти: чистый, если есть, иначе распознанный.
    public var question: String { cleanQuestion ?? text }

    public init(id: Int, text: String, speechEndedAt: Double, firedAt: Double, forced: Bool,
                utterances: [Int] = [], provisionalText: String? = nil,
                isContinuation: Bool = false, previousText: String = "", newPartText: String? = nil,
                glueGapMs: Double = 0) {
        self.glueGapMs = glueGapMs
        self.isContinuation = isContinuation
        self.previousText = previousText
        self.newPartText = newPartText ?? text
        self.id = id
        self.text = text
        self.utterances = utterances
        self.provisionalText = provisionalText ?? text
        self.speechEndedAt = speechEndedAt
        self.firedAt = firedAt
        self.forced = forced
    }
}

/// Определение хода — R-05, S-07. Чистая логика со временем «снаружи» (мс), чтобы её можно было прогнать на eval `turn`.
///
/// Ход завершён, когда одновременно: собеседник молчит ≥ T мс, в накопленной реплике ≥ 3 слов, владелец не говорит.
/// Реплика — все итоговые фразы с момента прошлого хода (вопрос может состоять из нескольких фраз).
/// Если фраза оборвана на запятой или служебном слове («который», «що», «and»…), ждём дольше (T + `continuationExtraMs`):
/// собеседник, скорее всего, продолжит («Расскажите о проекте, который… сделали в прошлом году»).
public struct TurnDetector: Sendable {
    public struct Config: Sendable {
        public var thresholdMs: Double = 1000
        public var minWords = 3
        public var continuationExtraMs: Double = 1300
        /// Без наушников микрофон слышит динамики: начало «речи владельца» во время речи собеседника и в течение
        /// этого времени после неё (рассинхрон захвата и микрофона) считается эхом и не учитывается
        /// (handoff, «Известная проблема» P-03). Эхо начинается вместе с речью собеседника, а не после неё.
        public var echoGraceMs: Double = 150
        /// Захват системного звука запаздывает относительно микрофона: «речь владельца», начавшаяся не раньше этого
        /// до начала речи собеседника, тоже считается эхом.
        public var echoLeadMs: Double = 500
        /// Сколько ждать итог закончившейся фразы, прежде чем считать его потерянным (R-38).
        public var staleFinalMs: Double = 8000
        /// «Собеседник говорит» дольше этого — событие конца речи потерялось (R-38).
        public var staleSpeechMs: Double = 30000
        /// Явный вопрос (COPILOT-04 R-02): пауза короче T. Не больше T. COPILOT-15 R-09: 600 мс (было 350) — звук вопроса
        /// должен быть полным, прежде чем он уйдёт на повторное распознавание.
        public var questionThresholdMs: Double = 600
        /// Считать явным вопросом и фразу, начатую вопросительным словом («как», «почему», «how»…), а не только «?».
        /// Выключено: на eval `turn` выигрыша не дало (те же 596 мс), а риск хода на оборванной фразе выше (handoff COPILOT-04).
        public var questionStarters = false
        /// Разрешить короткие доп. вопросы (1–2 слова: «А статья?», «Почему?», «Исключения?»), когда уже есть активная тема,
        /// и отбрасывать пустой бэкченнел («ага», «хорошо», «дякую»), чтобы не копился в `pending`.
        public var allowShortFollowUps = false
        /// COPILOT-22 R-05: окно склейки — собеседник начал новую фразу не позже этого времени после прошлого хода.
        public var glueWindowMs: Double = 4000
        /// COPILOT-22 R-05(e): склеенный текст не длиннее стольких слов.
        public var glueMaxWords = 150
        /// COPILOT-26 R-03: тишина после конца фразы, прежде чем ожидающее нажатие сработает.
        public var settleMs: Double = 250
        /// COPILOT-26 R-03: ожидание нажатия дольше этого срабатывает с тем, что есть.
        public var pressMaxWaitMs: Double = 15000
        /// COPILOT-26 R-06: тишина после «?» до страховочного хода ручного режима (не зависит от `questionThresholdMs`).
        public var manualQuestionSilenceMs: Double = 2000
        /// COPILOT-32 P-08: включена проверка вопроса (Groq) — реплика из 2 слов (не бэкченнел) тоже становится ходом
        /// после паузы, и вопрос/не вопрос решает проверка, а не `minWords`. Одно слово по-прежнему не ход.
        public var shortTurnsToCheck = false
        /// COPILOT-34 R-07: separate complete questions are not glued into one turn (off == the COPILOT-22 behaviour).
        public var separateQuestions = true
        /// COPILOT-34 R-01: a phrase with «?» and at least this many words is a complete question on its own.
        public var glueNewQuestionMinWords = 4
        /// COPILOT-34 R-02: after an answered turn only a tail of at most this many words glues.
        public var glueTailMaxWords = 3
        /// COPILOT-34 R-05: more consecutive fragments than this are not glued onto one turn.
        public var fragmentGlueMax = 3

        public init(thresholdMs: Double = 1000) {
            self.thresholdMs = thresholdMs
        }
    }

    public var config: Config
    /// COPILOT-26: ручной режим — ходы только по нажатию (`press`) или по страховке «?» (`tick`).
    public var manual: Bool
    /// COPILOT-26 R-03: нажатие, ждущее конца фразы собеседника (время нажатия, мс).
    private var pendingPressAt: Double?
    /// Нажатие ждёт конца фразы собеседника (COPILOT-26 R-03); для приложения — лог и состояние кнопки.
    public var isPressWaiting: Bool { pendingPressAt != nil }
    private var pending: [String] = []
    private var pendingUtterances: [Int] = []
    private var lastUtterances: [Int] = []
    private var lastSpeechEnd: Double?
    private var interviewerSpeaking = false
    private var interviewerStartedAt: Double?
    private var interviewerStoppedAt: Double?
    private var ownerSpeaking = false
    private var ownerStartedAt: Double?
    /// Владелец заговорил во время ожидания — автоответ на эту реплику не запускается (S-07).
    private var suppressed = false
    private var lastTurnText: String?
    /// ⌃⌥↩ нажали, пока итоговый текст фразы ещё распознаётся: ход — как только он придёт.
    private var forceRequested = false
    private var lastFinalText: String?
    private var nextID = 1
    // COPILOT-22 (склейка оборванных вопросов, R-05…R-08).
    private var glueTurnID: Int?
    private var glueText = ""
    private var glueFiredAt: Double = 0
    /// Прошлый ход возник из накопленной речи и склейка не завершена (`endGlue`, `reset`).
    private var glueOpen = false
    /// Итоговый текст прошлого хода уже доставлен (`setDeliveredText`) — только тогда черновик продолжения возможен.
    private var glueDelivered = false
    /// Владелец говорил (после фильтра эха) с момента прошлого хода.
    private var ownerSpokeSinceFire = false
    /// Накопленный `pending` — кандидат на продолжение (первая фраза началась в окне).
    private var continuing = false
    private var phraseStarts: [Double] = []
    /// COPILOT-34 R-02: the question gate answered the last fired turn with a `question` verdict (`markAnswered`).
    /// Without that signal (detector alone, evals, manual mode) the lead-in counts as not answered: old behaviour.
    private var glueAnswered = false
    /// COPILOT-34 R-06: why the current continuation candidate glues (`tail|unfinished|window`).
    public private(set) var glueReason = "window"
    /// COPILOT-34 R-06: last decision NOT to glue a phrase that arrived inside the window; numbers only, read once by the controller.
    public struct Unglue: Sendable, Equatable { public var reason: String; public var gapMs: Int; public var words: Int }
    private var unglue: Unglue?
    /// Начало первой фразы кандидата на продолжение — для `Turn.glueGapMs`.
    private var continuationStartedAt: Double = 0

    public init(config: Config = Config(), manual: Bool = false) {
        self.config = config
        self.manual = manual
    }

    /// Результат нажатия «Ответить» (COPILOT-26 R-02…R-04).
    public enum PressResult: Sendable, Equatable {
        case fired(Turn)
        case waiting
        case nothingNew
    }

    /// Строка «Слышу: …» (COPILOT-26 R-10): последние `maxWords` слов текста, который уйдёт по нажатию; «…» в начале, если обрезано.
    public static func heardSnapshot(_ text: String, maxWords: Int = 12) -> String {
        let words = text.split { $0.isWhitespace }
        guard words.count > maxWords else { return words.joined(separator: " ") }
        return "…" + words.suffix(maxWords).joined(separator: " ")
    }

    /// R5 (H-1, R-10: итог + промежуточный текст): строка «Слышу» = накопленный `pending` + текущий partial собеседника, последние `maxWords` слов.
    /// Только для показа: в ход по нажатию partial не попадает, пока не стал итогом (`pending`).
    public static func heardLine(pending: String, partial: String, maxWords: Int = 12) -> String {
        let p = partial.trimmingCharacters(in: .whitespacesAndNewlines)
        let joined = [pending.trimmingCharacters(in: .whitespacesAndNewlines), p].filter { !$0.isEmpty }.joined(separator: " ")
        return heardSnapshot(joined, maxWords: maxWords)
    }

    public var pendingText: String { pending.joined(separator: " ") }

    /// COPILOT-22 R-08: текст прошлого хода, к которому будет приклеен `pending` (если сейчас он продолжение). Иначе nil.
    public var gluePrefix: String? { activeGluePrefix() }

    /// Склейка закончена: следующая речь — новый ход (R-13). Накопленный `pending` остаётся, но продолжением не станет.
    public mutating func endGlue() {
        glueOpen = false
        continuing = false
    }

    /// COPILOT-34 R-06: reads and clears the last «not glued» decision (reason, gap, words).
    public mutating func takeUnglue() -> Unglue? {
        defer { unglue = nil }
        return unglue
    }

    /// COPILOT-34 R-02: the question gate answered (`true`) or held back (`false`) the last fired turn.
    /// With `turnID` the verdict applies only if that turn is still the open glue turn (a late verdict of an earlier turn is ignored).
    public mutating func markAnswered(_ answered: Bool, turnID: Int? = nil) {
        if let turnID, turnID != glueTurnID { return }
        glueAnswered = answered && glueTurnID != nil
    }

    /// Итоговый (повторно распознанный) текст хода `id` доставлен: к нему клеится продолжение, его повторяет ⌃⌥↩.
    public mutating func setDeliveredText(_ text: String, forTurn id: Int) {
        guard id == glueTurnID else { return }
        glueText = text
        glueDelivered = true
    }

    /// Номер хода, для которого сейчас строится черновик: у продолжения — номер прошлого хода (тот же `id`), иначе следующий.
    public var draftTurnID: Int {
        if activeGluePrefix() != nil, let id = glueTurnID { return id }
        return nextID
    }

    private func activeGluePrefix() -> String? {
        guard !manual, glueOpen, continuing, !ownerSpokeSinceFire, glueTurnID != nil, !pending.isEmpty else { return nil }
        guard Self.wordCount(glueText) + Self.wordCount(pendingText) <= config.glueMaxWords else { return nil }
        return glueText
    }

    /// Собеседник начал говорить: ожидание хода сбрасывается до конца новой фразы.
    public mutating func interviewerStartedSpeaking(at t: Double) {
        interviewerSpeaking = true
        interviewerStartedAt = t
        phraseStarts.append(t)
        if phraseStarts.count > 16 { phraseStarts.removeFirst(phraseStarts.count - 16) }
        suppressed = false
        // Микрофон услышал динамики раньше, чем захват системного звука, — это тоже эхо.
        if ownerSpeaking, let started = ownerStartedAt, t - started < config.echoLeadMs {
            ownerSpeaking = false
        }
    }

    /// COPILOT-33 R-10: ms of silence since the interviewer stopped speaking (nil while speaking or before any speech).
    public func silence(at t: Double) -> Double? {
        guard !interviewerSpeaking, let stopped = interviewerStoppedAt else { return nil }
        return t - stopped
    }

    /// Собеседник замолчал (конец фразы по VAD). Итоговый текст придёт позже — `phraseFinal`.
    public mutating func interviewerStoppedSpeaking(at t: Double) {
        interviewerSpeaking = false
        interviewerStoppedAt = t
    }

    /// Итоговый текст фразы. `speechEnd` — момент конца речи.
    public mutating func phraseFinal(_ text: String, speechEnd: Double, utterance: Int? = nil) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        interviewerSpeaking = false
        interviewerStoppedAt = max(interviewerStoppedAt ?? speechEnd, speechEnd)
        guard !trimmed.isEmpty else { return }
        // COPILOT-22 R-05: первая фраза после хода внутри окна склейки — бэкченнел отбрасываем, иначе это кандидат на продолжение.
        if pending.isEmpty {
            let start = phraseStarts.last { $0 <= speechEnd } ?? speechEnd
            let inWindow = !manual && glueOpen && !ownerSpokeSinceFire && start - glueFiredAt <= config.glueWindowMs
            if inWindow, Self.isBackchannel(trimmed) { return }
            continuing = inWindow
            if inWindow { continuationStartedAt = start }
            if inWindow, config.separateQuestions {
                let gap = Int(max(0, start - glueFiredAt))
                if let reason = unglueReason(for: trimmed) {
                    continuing = false
                    unglue = Unglue(reason: reason, gapMs: gap, words: Self.wordCount(trimmed))
                } else {
                    glueReason = Self.looksUnfinished(glueText) ? "unfinished" : (isTail(trimmed) ? "tail" : "window")
                }
            }
        }
        // В активном диалоге пустой бэкченнел («ага», «хорошо», «дякую») не копим в `pending`,
        // чтобы он не склеивался потом со следующим вопросом в обрывочную кашу.
        if config.allowShortFollowUps, pending.isEmpty, Self.isBackchannel(trimmed) {
            return
        }
        pending.append(trimmed)
        if let utterance { pendingUtterances.append(utterance) }
        // COPILOT-34 R-05: a pile of more than `fragmentGlueMax` short fragments is not glued onto the turn.
        if config.separateQuestions, continuing, trailingFragments() > config.fragmentGlueMax {
            continuing = false
            unglue = Unglue(reason: "fragments", gapMs: Int(max(0, continuationStartedAt - glueFiredAt)), words: Self.wordCount(pendingText))
        }
        if manual { capManualPending() }
        lastFinalText = trimmed
        lastSpeechEnd = speechEnd
    }

    /// Реплика без текста (шум): если это была последняя закончившаяся фраза, её итога больше не ждём (R-38).
    public mutating func phraseDiscarded(speechEnd: Double) {
        if let stopped = interviewerStoppedAt, speechEnd >= stopped { interviewerStoppedAt = lastSpeechEnd }
    }

    /// Состояние для диагностики «итоги идут, а ходов нет» (R-38), без текста реплик.
    public func debugState(at t: Double) -> String {
        let awaiting = interviewerStoppedAt.map { $0 > (lastSpeechEnd ?? -1) } ?? false
        return "pending_words=\(Self.wordCount(pendingText)) speaking=\(interviewerSpeaking) awaiting_final=\(awaiting) "
            + "suppressed=\(suppressed) owner=\(ownerSpeaking) since_end_ms=\(lastSpeechEnd.map { Int(t - $0) } ?? -1)"
    }

    /// Ход по запросу ⌃⌥↩, ожидавший итогового текста. Вызывать после `phraseFinal`.
    public mutating func takeRequestedForce(at t: Double) -> Turn? {
        guard forceRequested, !pending.isEmpty else { return nil }
        forceRequested = false
        return fire(text: pendingText, speechEnd: lastSpeechEnd ?? t, at: t, forced: true, fromPending: true)
    }

    public mutating func setOwnerSpeaking(_ speaking: Bool, at t: Double) {
        if speaking {
            let echo = interviewerSpeaking || (interviewerStoppedAt.map { t - $0 < config.echoGraceMs } ?? false)
            guard !echo else { return }
            ownerSpeaking = true
            ownerStartedAt = t
            ownerSpokeSinceFire = true
            if !pending.isEmpty { suppressed = true }
            // R9: итог вопроса может прийти уже после того, как владелец начал отвечать — тоже считаем ответом.
            if manual, let stopped = interviewerStoppedAt, stopped > (lastSpeechEnd ?? -1) { suppressed = true }
        } else {
            ownerSpeaking = false
        }
    }

    /// Проверка по времени. Возвращает ход, если условия R-05 выполнены.
    public mutating func tick(at t: Double) -> Turn? {
        // Страховка (R-38): VAD закрывает фразу не позже 25 с; если конца речи нет дольше — событие потерялось.
        if interviewerSpeaking, let started = interviewerStartedAt, t - started > config.staleSpeechMs { interviewerSpeaking = false }
        if manual { return tickManual(at: t) }
        guard !interviewerSpeaking, !suppressed, let end = lastSpeechEnd, !pending.isEmpty else { return nil }
        // Собеседник уже договорил новую фразу, но её текст ещё распознаётся — ждём, иначе вопрос будет обрезан.
        // Итог, не пришедший за `staleFinalMs`, больше не ждём (R-38).
        if let stopped = interviewerStoppedAt, stopped > end {
            guard t - stopped > config.staleFinalMs else { return nil }
            interviewerStoppedAt = end
        }
        if ownerSpeaking {
            // Если владелец начал отвечать после вопроса — подавляем автоход (S-07).
            // При активной теме и коротком перебивании (владелец говорил ДО экзаменатора и замолкает в пределах 600 мс)
            // даём владельцу договорить хвост, не глуша вопрос экзаменатора навсегда.
            let isBriefBargeInYield = config.allowShortFollowUps
                && (ownerStartedAt ?? .infinity) < (interviewerStartedAt ?? 0)
                && (t - end) < 600
            if !isBriefBargeInYield { suppressed = true }
            return nil
        }
        let text = pendingText
        let words = Self.wordCount(text)
        if words >= config.minWords {
            guard t - end >= waitMs(for: text) else { return nil }
            return fire(text: text, speechEnd: end, at: t, forced: false, fromPending: true)
        }
        // COPILOT-32 P-08: 2 слова при включённой проверке вопроса — решает проверка (живой звонок: вопрос из 2 слов
        // не дошёл до неё). Бэкченнел («добре, дякую») и одно слово — не ход.
        if config.shortTurnsToCheck, words == 2, !Self.isBackchannel(text) {
            guard t - end >= waitMs(for: text) else { return nil }
            return fire(text: text, speechEnd: end, at: t, forced: false, fromPending: true)
        }
        // COPILOT-22 R-05: продолжение из 1–2 слов («в продакшене?») — склеивается и срабатывает после обычной паузы.
        if words >= 1, activeGluePrefix() != nil {
            guard t - end >= waitMs(for: text) else { return nil }
            return fire(text: text, speechEnd: end, at: t, forced: false, fromPending: true)
        }
        // Короткий доп. вопрос (1–2 слова: «А статья?», «Почему?», «Исключения?») при активной теме — ждём полную паузу T.
        if config.allowShortFollowUps, words >= 1, Self.isShortFollowUp(text) {
            guard t - end >= config.thresholdMs else { return nil }
            return fire(text: text, speechEnd: end, at: t, forced: false, fromPending: true)
        }
        return nil
    }

    /// Сколько ждать после конца речи: фраза оборвана — дольше T, явный вопрос — короче (R-05, COPILOT-04 R-02).
    func waitMs(for text: String) -> Double {
        if Self.looksUnfinished(text) { return config.thresholdMs + config.continuationExtraMs }
        if looksLikeQuestion(text) { return min(config.questionThresholdMs, config.thresholdMs) }
        return config.thresholdMs
    }

    /// Текст для опережающего запроса (COPILOT-04 R-01): реплика выглядит законченной и, скорее всего, станет ходом,
    /// но пауза T ещё не истекла. Модель начинает отвечать заранее; ход с тем же текстом забирает готовый ответ.
    /// nil — собеседник говорит, итог фразы ещё распознаётся, владелец говорит, мало слов или фраза оборвана.
    public func draft(at t: Double) -> String? {
        guard !manual, !interviewerSpeaking, !suppressed, !ownerSpeaking, let end = lastSpeechEnd, !pending.isEmpty else { return nil }
        if let stopped = interviewerStoppedAt, stopped > end { return nil }
        let text = pendingText
        if let prefix = activeGluePrefix() {
            // Черновик продолжения — тот же склеенный текст, что получит ход; пока прошлый ход не доставлен, черновика нет (R-08).
            guard glueDelivered, !Self.looksUnfinished(text) else { return nil }
            return prefix + " " + text
        }
        guard Self.wordCount(text) >= config.minWords, !Self.looksUnfinished(text) else { return nil }
        return text
    }

    /// Черновик вместе с номерами фраз (COPILOT-15 R-08): по ним звук уходит на повторное распознавание.
    /// nil — как у `draft(at:)`, либо у накопленных фраз нет номеров (тогда звука для повторного распознавания нет).
    public func draftSnapshot(at t: Double) -> (text: String, utterances: [Int])? {
        guard let text = draft(at: t), !pendingUtterances.isEmpty else { return nil }
        // У продолжения `utterances` — только новая часть: звук прошлых частей уже освобождён.
        return (text, pendingUtterances)
    }

    /// ⌃⌥↩: немедленный ход по последней реплике, даже если условия не выполнены (R-05).
    /// Если собеседник говорит или его фраза ещё распознаётся — ход будет сразу по приходе итогового текста.
    public mutating func force(at t: Double) -> Turn? {
        let awaitingFinal = interviewerSpeaking || (interviewerStoppedAt.map { $0 > (lastSpeechEnd ?? -1) } ?? false)
        if pending.isEmpty, awaitingFinal {
            forceRequested = true
            return nil
        }
        // Нечего ждать: повторяем ВЕСЬ последний ход (его итоговый текст), а не последнюю фразу (COPILOT-22 R-04).
        let text = pending.isEmpty ? (glueTurnID != nil ? glueText : (lastFinalText ?? "")) : pendingText
        guard !text.isEmpty else { return nil }
        // Повтор берёт готовый полный текст хода: без номеров фраз он не уходит на повторное распознавание, иначе у склеенного
        // хода кэш вернул бы только последнюю часть и сузил бы вопрос (review P-06 №1).
        let repeatIDs: [Int] = glueTurnID != nil ? [] : lastUtterances
        return fire(text: text, speechEnd: lastSpeechEnd ?? t, at: t, forced: true,
                    utterances: pending.isEmpty ? repeatIDs : pendingUtterances, fromPending: !pending.isEmpty)
    }

    /// Ход по тексту, который отбросил фильтр (COPILOT-05 S-08): владелец решил ответить на него сам.
    public mutating func forceText(_ text: String, at t: Double) -> Turn {
        fire(text: text, speechEnd: t, at: t, forced: true, utterances: [], fromPending: false)
    }

    /// Сброс (пауза S-08).
    public mutating func reset() {
        forceRequested = false
        pending.removeAll()
        pendingUtterances.removeAll()
        lastSpeechEnd = nil
        interviewerSpeaking = false
        interviewerStoppedAt = nil
        ownerSpeaking = false
        ownerStartedAt = nil
        suppressed = false
        pendingPressAt = nil
        endGlue()
    }

    /// Нажатие в ручном режиме (COPILOT-26 R-02, R-03). Собеседник говорит или его итог ещё распознаётся — ждём конца фразы;
    /// второе нажатие в это время уходит сразу. Иначе — весь накопленный `pending` одним ходом; пусто — `.nothingNew`.
    public mutating func press(at t: Double) -> PressResult {
        let awaitingFinal = awaitingManualFinal(at: t)
        if pendingPressAt != nil {
            // Второе нажатие при пустом `pending` и идущей фразе не отменяет ожидание: ответить пока не на что (review P-09 R2).
            if pending.isEmpty, awaitingFinal { return .waiting }
            pendingPressAt = nil
            return firePending(at: t).map(PressResult.fired) ?? .nothingNew
        }
        if awaitingFinal {
            pendingPressAt = t
            return .waiting
        }
        return firePending(at: t).map(PressResult.fired) ?? .nothingNew
    }

    /// Собеседник говорит или его итог ещё распознаётся; итог, не пришедший за `staleFinalMs`, больше не ждём (R-38, review P-09 R4).
    private func awaitingManualFinal(at t: Double) -> Bool {
        if interviewerSpeaking { return true }
        guard let stopped = interviewerStoppedAt, stopped > (lastSpeechEnd ?? -1) else { return false }
        return t - stopped <= config.staleFinalMs
    }

    /// Отмена ожидающего нажатия (пауза, Clear, голосовой ввод, конец сессии — R-03, R-11).
    public mutating func cancelPendingPress() {
        pendingPressAt = nil
    }

    private mutating func firePending(at t: Double) -> Turn? {
        endGlue()
        guard !pending.isEmpty else { return nil }
        // COPILOT-27 R-08: явное нажатие клавиши/кнопки ответа всегда ставит `forced: true`, запрещая отказ «—» («Не вопрос»).
        return fire(text: pendingText, speechEnd: lastSpeechEnd ?? t, at: t, forced: true, fromPending: true, byManual: true)
    }

    /// Ручной режим: ожидающее нажатие (R-03) или страховка по «?» (R-06). Никаких других ходов.
    private mutating func tickManual(at t: Double) -> Turn? {
        let awaitingFinal = interviewerStoppedAt.map { $0 > (lastSpeechEnd ?? -1) && t - $0 <= config.staleFinalMs } ?? false
        if let since = pendingPressAt {
            if t - since >= config.pressMaxWaitMs {
                pendingPressAt = nil
                return firePending(at: t)
            }
            guard !interviewerSpeaking, !awaitingFinal, let end = lastSpeechEnd, t - end >= config.settleMs else { return nil }
            pendingPressAt = nil
            return firePending(at: t)
        }
        // R9 (H-1): владелец начал отвечать после вопроса — страховка «?» молчит до следующей фразы собеседника (`suppressed`).
        guard !interviewerSpeaking, !ownerSpeaking, !suppressed, !awaitingFinal, let end = lastSpeechEnd, !pending.isEmpty else { return nil }
        let text = pendingText
        guard Self.wordCount(text) >= config.minWords, text.hasSuffix("?") else { return nil }
        guard t - end >= config.manualQuestionSilenceMs else { return nil }
        return fire(text: text, speechEnd: end, at: t, forced: false, fromPending: true, byManual: true)
    }

    /// R-02: в ручном режиме `pending` не длиннее `glueMaxWords` слов; самые старые фразы уходят первыми.
    private mutating func capManualPending() {
        while pending.count > 1, Self.wordCount(pendingText) > config.glueMaxWords {
            pending.removeFirst()
            if !pendingUtterances.isEmpty { pendingUtterances.removeFirst() }
        }
    }

    private mutating func fire(text: String, speechEnd: Double, at t: Double, forced: Bool, utterances: [Int]? = nil,
                               fromPending: Bool, byManual: Bool = false) -> Turn {
        let used = utterances ?? pendingUtterances
        var turn: Turn
        if fromPending, let prefix = activeGluePrefix(), let id = glueTurnID {
            // Продолжение (R-06): тот же id, текст — доставленный текст прошлого хода + новая часть.
            turn = Turn(id: id, text: prefix + " " + text, speechEndedAt: speechEnd, firedAt: t, forced: forced, utterances: used,
                        isContinuation: true, previousText: prefix, newPartText: text,
                        glueGapMs: max(0, continuationStartedAt - glueFiredAt))
        } else {
            turn = Turn(id: nextID, text: text, speechEndedAt: speechEnd, firedAt: t, forced: forced, utterances: used)
            nextID += 1
        }
        turn.manual = byManual
        lastTurnText = turn.text
        glueTurnID = turn.id
        glueText = turn.text
        glueFiredAt = t
        glueOpen = fromPending && !byManual
        glueDelivered = false
        glueAnswered = false
        ownerSpokeSinceFire = false
        continuing = false
        if !used.isEmpty { lastUtterances = used }
        pending.removeAll()
        pendingUtterances.removeAll()
        suppressed = false
        return turn
    }

    static func wordCount(_ text: String) -> Int {
        text.split { $0.isWhitespace }.filter { $0.contains { $0.isLetter || $0.isNumber } }.count
    }

    /// COPILOT-34 R-05: number of trailing phrases in `pending` shorter than 3 words.
    private func trailingFragments() -> Int {
        var n = 0
        for p in pending.reversed() { if Self.wordCount(p) < 3 { n += 1 } else { break } }
        return n
    }

    /// Lowercase first word that is a conjunction/preposition/hesitation: mid-sentence continuation, not a new question.
    static func startsWithContinuationOpener(_ text: String) -> Bool {
        guard let first = text.split(whereSeparator: \.isWhitespace).first,
              let ch = first.first, ch.isLowercase else { return false }
        return continuationWords.contains(first.lowercased().trimmingCharacters(in: .punctuationCharacters))
    }

    /// COPILOT-34 R-01: ends with «?», has enough words and does not open like a continuation.
    func isNewCompleteQuestion(_ text: String) -> Bool {
        text.hasSuffix("?") && Self.wordCount(text) >= config.glueNewQuestionMinWords && !Self.startsWithContinuationOpener(text)
    }

    /// COPILOT-34 R-02: short phrase or a continuation opener.
    func isTail(_ text: String) -> Bool {
        Self.wordCount(text) <= config.glueTailMaxWords || Self.startsWithContinuationOpener(text)
    }

    /// Reason NOT to glue the first phrase inside the window, or nil (glue). Unfinished previous text always glues.
    private func unglueReason(for text: String) -> String? {
        if Self.looksUnfinished(glueText) { return nil }
        if isNewCompleteQuestion(text) { return "new_question" }
        if glueAnswered, !isTail(text) { return "answered" }
        return nil
    }

    /// Служебные слова и хезитации, после которых фраза обычно продолжается (uk / ru / en).
    static let continuationWords: Set<String> = [
        // ru
        "и", "а", "но", "или", "что", "чтобы", "который", "которая", "которое", "которые", "когда", "если", "потому",
        "как", "где", "в", "на", "с", "со", "по", "о", "об", "про", "для", "к", "у", "из", "от", "это", "так",
        "э", "ээ", "эээ", "мм", "например",
        // uk
        "і", "й", "та", "але", "або", "що", "щоб", "який", "яка", "яке", "які", "коли", "якщо", "тому", "де", "до",
        "з", "зі", "із", "від", "для", "про", "це", "чи", "тобто", "наприклад", "зокрема", "е", "ее", "еее", "ем",
        // en
        "and", "or", "but", "so", "that", "which", "who", "when", "if", "because", "the", "a", "an", "to", "of",
        "in", "on", "at", "for", "with", "about", "your", "my", "is", "are", "was", "were", "how", "what",
    ]

    /// Вопросительные слова в начале фразы (uk / ru / en) — только при `questionStarters`.
    static let questionStarters: Set<String> = [
        "как", "почему", "зачем", "что", "какой", "какая", "какое", "какие", "когда", "где", "сколько", "кто", "чем",
        "як", "чому", "навіщо", "що", "який", "яка", "яке", "які", "коли", "де", "скільки", "хто", "чим", "чи",
        "how", "why", "what", "which", "when", "where", "who", "can", "could", "would", "do", "does", "did", "have", "is", "are",
    ]

    /// Явный вопрос: последняя фраза заканчивается «?» (Parakeet ставит его по интонации) или, при `questionStarters`,
    /// начинается вопросительным словом.
    func looksLikeQuestion(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasSuffix("?") { return true }
        guard config.questionStarters, let last = pending.last else { return false }
        let first = last.split { $0.isWhitespace }.first.map { $0.lowercased().trimmingCharacters(in: .punctuationCharacters) } ?? ""
        return Self.questionStarters.contains(first)
    }

    static func looksUnfinished(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let last = trimmed.last else { return false }
        if "?!.…".contains(last) { return false }
        if ",;:-—".contains(last) { return true }
        let lastWord = trimmed.split { $0.isWhitespace }.last.map {
            $0.lowercased().trimmingCharacters(in: .punctuationCharacters)
        } ?? ""
        return continuationWords.contains(lastWord)
    }

    /// Пустые подтверждения/реакции собеседника (бэкченнел), не требующие ответа.
    /// Проверяется пословно: составные фразы вроде «Добре, дякую.», «Хорошо, спасибо.» тоже отбрасываются целиком.
    private static let backchannelWords: Set<String> = [
        "ага", "угу", "да", "так", "добре", "хорошо", "понял", "поняла", "понятно",
        "зрозуміло", "ясно", "окей", "ок", "ok", "okay", "спасибо", "дякую", "thanks", "thank", "you",
        "продолжайте", "продовжуйте", "дальше", "далі", "слушаю", "слухаю", "мгм", "угум", "супер", "отлично", "чудово",
    ]

    /// Короткие ключевые слова уточнений (1–2 слова) на экзамене и интервью (RU / UK / EN).
    private static let shortFollowUpKeywords: Set<String> = [
        // ru
        "почему", "зачем", "откуда", "статья", "статью", "статьи", "исключения", "исключение", "сроки", "срок",
        "пример", "примеры", "подробнее", "конкретнее", "уточните", "обоснуйте", "последствия", "основания",
        "разница", "отличие", "условия", "признаки", "ответственность", "сложность", "память", "альтернативы",
        // uk
        "чому", "навіщо", "звідки", "стаття", "статтю", "статті", "винятки", "виняток", "строки", "строк",
        "термін", "терміни", "приклад", "приклади", "детальніше", "конкретніше", "уточніть", "обґрунтуйте",
        "наслідки", "підстави", "різниця", "відмінність", "умови", "ознаки", "відповідальність", "складність", "пам'ять",
        // en
        "why", "example", "examples", "exceptions", "complexity", "memory", "explain", "elaborate", "alternatives",
    ]

    static func normalizedShort(_ text: String) -> String {
        text.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    public static func isBackchannel(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasSuffix("?") { return false }
        let words = normalizedShort(trimmed).split(separator: " ").map(String.init)
        return !words.isEmpty && words.count <= 4 && words.allSatisfy { backchannelWords.contains($0) }
    }

    public static func isShortFollowUp(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let norm = normalizedShort(trimmed)
        guard !norm.isEmpty, !isBackchannel(trimmed) else { return false }
        if trimmed.hasSuffix("?") { return true }
        // COPILOT-29 R-07: слипшийся союз на быстрой речи («Адруга» = «А друга?», «Адруха», «Ачому») и порядковые переходы
        // («друга стаття», «третій пункт») — доп. вопрос, даже без знака вопроса и меньше `minWords` слов.
        let split = FollowUpDetector.splitGluedConjunction(norm)
        if FollowUpDetector.isOrdinalFollowUp(split) { return true }
        let words = split.split(separator: " ").map(String.init)
        if split != norm, words.count >= 2 { return true }
        return words.contains { shortFollowUpKeywords.contains($0) }
    }
}
