import CopilotCore
import Foundation

/// Определение хода в приложении: события распознавания и микрофона → `TurnDetector` (R-05, S-07, S-08).
@MainActor
final class TurnController {
    private var detector: TurnDetector
    private var timer: Timer?
    /// Вызывается при завершённом ходе (дальше — поиск по базе и генерация, P-06…P-08).
    var onTurn: ((Turn) -> Void)?
    /// Повторное распознавание вопроса целиком (COPILOT-15 R-01): фразы хода, номер хода, предварительный текст →
    /// итоговый текст; nil — не вышло, остаётся текст фраз (R-05). Не задан — ход сразу по тексту фраз.
    var redecode: (([Int], Int, String) async -> String?)?
    /// Черновик строится только из повторного распознавания звука фраз на текущий момент (COPILOT-15 R-08).
    private var gate: DraftGate?
    /// Итоговый текст хода пришёл: заменить строки фраз в расшифровке (R-04).
    var onQuestionText: (([Int], String) -> Void)?
    /// Опережающий запрос (COPILOT-04 R-01): текст законченной реплики до истечения паузы T.
    /// То же для опережающего запроса: звук фраз не освобождается, текст кэшируется для хода (COPILOT-15 R-08).
    var draftRedecode: (([Int], Int) async -> String?)? { didSet { rebuildGate() } }
    /// Текст черновика и номер хода, для которого он (у продолжения — номер склеиваемого хода, COPILOT-22 R-08).
    var onDraft: ((String, Int) -> Void)? { didSet { rebuildGate() } }
    /// Собеседник продолжил или ход сорван — начатый опережающий ответ отменяется (COPILOT-15 R-08).
    var onDraftCancel: (() -> Void)? { didSet { rebuildGate() } }
    /// Выключено в настройках — `onDraft` не вызывается.
    var draftsEnabled = true
    /// Auto Generate (COPILOT-09 Q4): выключено — ход только вручную (⌃⌥↩ / Answer), реплики копятся до нажатия.
    /// COPILOT-26 R-01: выключено = ручной режим детектора (`manual`): ходы только по нажатию или страховке «?».
    var autoEnabled = true {
        didSet {
            detector.manual = !autoEnabled
            cancelPress()   // COPILOT-26: ожидание не переживает переключение режима (review F7)
            publishHeard()
        }
    }
    /// COPILOT-26 R-10: текст, который уйдёт при нажатии («Слышу: …»); пустая строка — ничего не ждёт. Только при изменении.
    var onHeardText: ((String) -> Void)?
    private var lastHeard = ""
    /// R5: текущий промежуточный текст фразы собеседника (только для строки «Слышу»; в ход не попадает).
    private var heardPartial = ""
    private var heardPartialUtterance = 0
    /// COPILOT-33 R-10: streaming partial of a closing phrase → question check before the cloud final (flag off by default).
    var precheckEnabled = false
    var onPrecheck: ((String) -> Void)?
    var onPrecheckCancel: (() -> Void)?
    private var precheckTrigger = PrecheckTrigger()
    /// COPILOT-26 R-09: нажатие ждёт конца фразы (кнопка «Жду конца фразы…»). Только при изменении.
    /// COPILOT-26 R-04 (F2): ожидание закончилось пустым ходом — App показывает notice вместо хода.
    var onNotice: ((String) -> Void)?
    var onPressWaiting: ((Bool) -> Void)?
    private var lastWaiting = false
    /// COPILOT-26 R-03: с какого момента нажатие ждёт конца фразы (для лога `fired_after_wait`).
    private var pressWaitStartedAt: Double?
    /// Результат нажатия (COPILOT-26 R-02…R-05); `nothingNew` — приложение решает, показать notice или повторить ход (⌃⌥↩).
    enum PressOutcome: Equatable { case fired, waiting, nothingNew, ignored }
    private(set) var lastTurn: Turn?
    // COPILOT-23: голосовой ввод вопроса (логика сбора — `VoiceQuestionCollector` в CopilotCore).
    fileprivate var voice = VoiceQuestionCollector()
    fileprivate var voiceSend = false
    fileprivate var voiceGeneration = 0
    fileprivate var soundingUtterance: Int?
    /// COPILOT-23 (ревью F2): номера фраз, виденные записью; их поздние события не доходят до детектора после конца записи.
    fileprivate var voiceSeen: Set<Int> = []
    fileprivate var voiceLateCutoff = 0
    fileprivate var voiceTask: Task<Void, Never>?
    /// Освободить звук фраз (отмена записи, F4).
    var voiceRelease: (([Int]) -> Void)?
    private(set) var voiceDecoding = false
    /// Результат записи: текст в поле или сразу ответ.
    var onVoiceOutcome: ((VoiceOutcome) -> Void)?
    /// Состояние записи изменилось — панель обновляется.
    var onVoiceChange: (() -> Void)?
    /// Распознавание собранных фраз целиком (бюджет больше, чем у хода, R-08).
    var voiceRedecode: (([Int]) async -> QuestionRedecode?)?
    private func rebuildGate() {
        guard let draftRedecode else { gate = nil; return }
        gate = DraftGate(
            redecode: { [weak self] utterances in
                // COPILOT-22 R-08: черновик продолжения — доставленный текст прошлого хода + повторно распознанная новая
                // часть (тот же текст получит склеенный ход). Приставка и номер берутся до ожидания: состояние детектора
                // могло смениться (`endGlue`), тогда это обычный черновик без приставки.
                guard let self else { return nil }
                let prefix = self.detector.gluePrefix
                let id = self.detector.draftTurnID
                self.draftTurnID = id
                guard let text = await draftRedecode(utterances, id) else { return nil }
                return prefix.map { $0 + " " + text } ?? text
            },
            onDraft: { [weak self] text in self?.startDraft(text, turnID: self?.draftTurnID ?? 0) },
            onCancel: { [weak self] in
                self?.lastDraft = nil
                self?.onDraftCancel?()
            })
    }

    /// Номер хода последнего запроса черновика (запросы идут по одному: поздний результат старого отбрасывает `DraftGate`).
    private var draftTurnID = 0

    private func startDraft(_ text: String, turnID: Int) {
        lastDraft = text
        Log.metrics.notice("draft_start words=\(TurnDetectorWords.count(text)) at_ms=\(Int(Self.now()))")
        onDraft?(text, turnID)
    }

    private var lastDraft: String?
    /// Последняя отфильтрованная реплика (COPILOT-05 S-08): ⌃⌥↩ в течение 15 с отвечает на неё.
    private var lastFiltered: (text: String, at: Double)?
    private var lastFinalAt: Double = 0
    static let filteredAnswerWindowMs: Double = 15_000

    init(thresholdMs: Int) {
        detector = TurnDetector(config: TurnDetector.Config(thresholdMs: Double(thresholdMs)))
        heardPartial = ""
    }

    static func now() -> Double { Double(DispatchTime.now().uptimeNanoseconds) / 1e6 }

    /// COPILOT-37 R-23: ms of interviewer silence now (nil while the interviewer speaks) — the question gate's auto-answer
    /// counts its wait from the end of speech.
    func interviewerSilenceMs() -> Double? { detector.silence(at: Self.now()) }

    func setThreshold(_ ms: Int, questionMs: Int) {
        detector.config.thresholdMs = Double(ms)
        detector.config.questionThresholdMs = Double(questionMs)
    }

    /// Разрешить короткие доп. вопросы (1–2 слова) и отбрасывать пустой бэкченнел при активной теме.
    func setAllowShortFollowUps(_ allow: Bool) {
        detector.config.allowShortFollowUps = allow
    }

    /// COPILOT-32 P-08: проверка вопроса включена — реплики из 2 слов доходят до неё.
    func setShortTurnsToCheck(_ on: Bool) {
        detector.config.shortTurnsToCheck = on
    }

    /// COPILOT-34 R-07: separate complete questions are not glued (flag `separateQuestions`).
    func setSeparateQuestions(_ on: Bool) {
        detector.config.separateQuestions = on
    }

    /// COPILOT-34 R-02: the gate answered (`true`) or held back (`false`) the last turn.
    func markAnswered(_ answered: Bool, turnID: Int? = nil) {
        detector.markAnswered(answered, turnID: turnID)
    }

    /// COPILOT-34 R-06: why the continuation glued (`tail|unfinished|window`) — for the `turn_glued` log line.
    var glueReason: String { detector.glueReason }

    func start() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        t.tolerance = 0.01   // система объединяет пробуждения; на паузу T (≥ 350 мс) 10 мс не влияют
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        detector.reset()
        heardPartial = ""
        lastDraft = nil
        gluedUtterances = nil
        gate?.cancel()
        generation += 1
        soundingUtterance = nil
        cancelVoiceQuestion(reason: "stop")
        voiceLateCutoff = 0
        cancelPress()
    }

    /// COPILOT-26 R-03: нажатие сейчас ждёт конца фразы.
    var isPressWaiting: Bool { detector.isPressWaiting }

    /// COPILOT-26 R-03, R-11: ожидающее нажатие отменяется без хода (пауза, Clear, голос, конец сессии); строка «Слышу» пустеет.
    private func cancelPress() {
        detector.cancelPendingPress()
        pressWaitStartedAt = nil
        publishHeard()
    }

    private func clearPartial(_ utterance: Int) {
        guard utterance == heardPartialUtterance || utterance <= 0 else { return }
        heardPartial = ""
        heardPartialUtterance = 0
    }

    private func publishHeard() {
        let waiting = detector.isPressWaiting
        if waiting != lastWaiting { lastWaiting = waiting; onPressWaiting?(waiting) }
        let text = autoEnabled ? "" : TurnDetector.heardLine(pending: detector.pendingText, partial: heardPartial)
        guard text != lastHeard else { return }
        lastHeard = text
        onHeardText?(text)
    }

    func handle(_ event: TranscriptEvent) {
        guard timer != nil else { return } // пауза: события не копятся (S-08)
        // COPILOT-23: какая фраза звучит сейчас — с неё начинается запись голосового вопроса (D3). Номер 0 — маршрут микрофона.
        switch event {
        case .speechStarted(let u): if u > 0 { soundingUtterance = u }
        case .speechEnded(let u, _): if soundingUtterance == u { soundingUtterance = nil }
        default: break
        }
        // F2: фраза, начатая или законченная вокруг записи, не должна стать автоматическим ходом после неё.
        if !voice.isRecording, voiceLateCutoff > 0, let u = Self.callUtterance(of: event), u > 0, u <= voiceLateCutoff { return }
        // COPILOT-23 R-04: пока идёт запись, автоматический ход не строится — детектор не получает ничего.
        if voice.isRecording {
            routeVoice(event)
            return
        }
        switch event {
        case .speechStarted:
            gate?.cancel()
            detector.interviewerStartedSpeaking(at: Self.now())
            precheckTrigger.reset()
            onPrecheckCancel?()
        case .speechEnded(_, let at):
            detector.interviewerStoppedSpeaking(at: Double(at) / 1e6)
        case .discarded(let u, let phraseEnd):
            clearPartial(u)
            detector.phraseDiscarded(speechEnd: Double(phraseEnd) / 1e6)
        case .foreignVoice(let u, _, _, let phraseEnd):
            clearPartial(u)
            detector.phraseDiscarded(speechEnd: Double(phraseEnd) / 1e6)
        case .partial(let utterance, let text):
            // Ход — по итогам фраз; partial идёт только в строку «Слышу» (R5), весь вопрос перераспознаётся при завершении хода (COPILOT-15).
            if utterance > 0 { heardPartial = text; heardPartialUtterance = utterance; publishHeard() }
        case .speaker:
            break
        case .final(let utterance, let text, _, let phraseEnd, _):
            clearPartial(utterance)
            finalsSinceTurn += 1
            lastFinalAt = Self.now()
            detector.phraseFinal(text, speechEnd: Double(phraseEnd) / 1e6, utterance: utterance > 0 ? utterance : nil)
            if let u = detector.takeUnglue() {
                Log.metrics.notice("turn_unglued reason=\(u.reason, privacy: .public) gap_ms=\(u.gapMs) words=\(u.words)")
            }
            if let turn = detector.takeRequestedForce(at: Self.now()) { emit(turn) }
        }
    }

    func ownerSpeaking(_ speaking: Bool, at t: Double) {
        guard timer != nil else { return }
        detector.setOwnerSpeaking(speaking, at: t)
    }

    /// ⌃⌥↩ — «Answer now». Если последней была отфильтрованная реплика (не старше 15 с) — ответ на неё (COPILOT-05 S-08).
    func forceTurn() {
        guard !voice.isRecording else {
            Log.app.info("answer now ignored: voice question is recording")   // COPILOT-23 R-11d
            return
        }
        let now = Self.now()
        if let f = lastFiltered, now - f.at <= Self.filteredAnswerWindowMs, f.at > lastFinalAt {
            lastFiltered = nil
            detector.endGlue()
            emit(detector.forceText(f.text, at: now))
            return
        }
        if let turn = detector.force(at: now) { emit(turn) }
    }

    /// COPILOT-26 R-02…R-05: нажатие ручного режима (клавиша, кнопка, ⌃⌥↩). `source` — только для лога (key|button|chord).
    @discardableResult
    func press(source: String) -> PressOutcome {
        guard timer != nil, !autoEnabled else {
            Log.app.notice("answer_press source=\(source, privacy: .public) action=ignored reason=not_manual")
            return .ignored
        }
        guard !voice.isRecording else {
            Log.app.notice("answer_press source=\(source, privacy: .public) action=ignored reason=voice")   // R-11c
            return .ignored
        }
        let now = Self.now()
        switch detector.press(at: now) {
        case .fired(let turn):
            // Нажатие, ждавшее конца фразы, или второе нажатие во время ожидания (R-03).
            let action = pressWaitStartedAt != nil ? "fired_after_wait" : "fired"
            if let since = pressWaitStartedAt { Log.app.notice("answer_press source=\(source, privacy: .public) action=\(action, privacy: .public) wait_ms=\(Int(now - since)) words=\(TurnDetectorWords.count(turn.text))") }
            else { Log.app.notice("answer_press source=\(source, privacy: .public) action=\(action, privacy: .public) words=\(TurnDetectorWords.count(turn.text))") }
            pressWaitStartedAt = nil
            publishHeard()
            emit(turn)
            return .fired
        case .waiting:
            pressWaitStartedAt = now
            Log.app.notice("answer_press source=\(source, privacy: .public) action=waiting")
            return .waiting
        case .nothingNew:
            pressWaitStartedAt = nil
            Log.app.notice("answer_press source=\(source, privacy: .public) action=ignored reason=nothing_new")
            return .nothingNew
        }
    }

    /// COPILOT-22 R-13: пересборка подсказки склеенного хода больше не нужна — следующая речь будет новым ходом.
    func endGlue() {
        detector.endGlue()
    }

    /// Clear (COPILOT-09 Q13): накопленные реплики не войдут в следующий ход.
    func clearPending() {
        cancelVoiceQuestion(reason: "clear")   // COPILOT-23 R-11a
        generation += 1
        detector.reset()
        heardPartial = ""
        cancelPress()   // COPILOT-26 R-11e
        lastDraft = nil
        gluedUtterances = nil
        gate?.cancel()
        lastFiltered = nil
    }

    /// Фильтр отбросил реплику (COPILOT-05 R-06): запоминаем для ⌃⌥↩.
    func filtered(_ text: String) {
        lastFiltered = (text, Self.now())
    }

    /// Клик по серой строке панели — ответ на неё (COPILOT-05 S-08).
    func answerFiltered(_ text: String) {
        guard timer != nil, !voice.isRecording else { return }
        lastFiltered = nil
        detector.endGlue()
        emit(detector.forceText(text, at: Self.now()))
    }

    private var finalsSinceTurn = 0
    private var lastStallLog: Double = 0

    private func tick() {
        if voice.isRecording { voiceTick(); return }   // COPILOT-23: ни ходов, ни черновиков, пока идёт запись
        if !autoEnabled { manualTick(); return }
        let now = Self.now()
        if let turn = detector.tick(at: now) {
            emit(turn)
            return
        }
        if precheckEnabled,
           let text = precheckTrigger.next(pending: detector.pendingText, partial: heardPartial, silenceMs: detector.silence(at: now)) {
            let silenceMs = Int(detector.silence(at: now) ?? 0)
            Log.metrics.notice("precheck_start words=\(TurnDetectorWords.count(text)) silence_ms=\(silenceMs)")
            onPrecheck?(text)
        }
        // Опережающий запрос — только если ход ещё не наступил: итог, пришедший после паузы, сразу даёт ход.
        if draftsEnabled {
            if let snap = detector.draftSnapshot(at: now) {
                if let gate { gate.offer(utterances: snap.utterances) }
                else if snap.text != lastDraft { startDraft(snap.text, turnID: detector.draftTurnID) }   // без повторного распознавания — текст фраз
            }
        }
        // Диагностика (R-38): итоги идут, а ходов нет — раз в минуту пишем, на каком условии стоит.
        if finalsSinceTurn >= 5, now - lastStallLog > 60_000 {
            lastStallLog = now
            Log.metrics.notice("turn_stall finals_since_turn=\(self.finalsSinceTurn) \(self.detector.debugState(at: now), privacy: .public)")
        }
    }

    /// COPILOT-26 R-03, R-06: ручной режим — только ожидающее нажатие или страховка «?» (детектор). Без черновиков и склейки.
    private func manualTick() {
        let now = Self.now()
        let waitedSince = pressWaitStartedAt
        let turn = detector.tick(at: now)
        if let since = waitedSince, !detector.isPressWaiting {
            // Ожидание закончилось: ход по тишине (R-03) или пустой ход — ничего нового не сказали.
            pressWaitStartedAt = nil
            if let turn {
                Log.app.notice("answer_press action=fired_after_wait wait_ms=\(Int(now - since)) words=\(TurnDetectorWords.count(turn.text))")
                emit(turn)
            } else {
                Log.app.notice("answer_press action=ignored reason=nothing_new_after_wait")
                onNotice?(L("Нет нового текста от собеседника"))
            }
        } else if let turn {
            if turn.manual, waitedSince == nil {
                Log.app.notice("answer_press source=auto_question action=fired words=\(TurnDetectorWords.count(turn.text))")
            }
            emit(turn)
        }
        publishHeard()
    }

    /// Растёт при паузе и Clear: ход, ждавший повторного распознавания, после них не выдаётся.
    private var generation = 0
    /// Ходы выдаются по очереди: следующий ждёт повторного распознавания предыдущего.
    private var emitChain: Task<Void, Never>?
    /// Номер последнего выданного хода (в порядке срабатывания): детектору сообщается только итог самого свежего.
    private var emitSeq = 0
    /// Все фразы текущего (возможно склеенного) хода: строки расшифровки заменяются одной строкой с полным вопросом (R-11).
    private var gluedUtterances: (id: Int, ids: [Int])?

    private func emit(_ turn: Turn) {
        gate?.turnFired()
        lastDraft = nil
        precheckTrigger.reset()
        finalsSinceTurn = 0
        Log.metrics.notice("turn_end turn=\(turn.id) speech_end_ms=\(Int(turn.speechEndedAt)) fired_ms=\(Int(turn.firedAt)) forced=\(turn.forced) words=\(TurnDetectorWords.count(turn.text)) glued=\(turn.isContinuation ? 1 : 0)")
        emitSeq += 1
        let seq = emitSeq
        var lineIDs = turn.utterances
        if turn.isContinuation, let g = gluedUtterances, g.id == turn.id { lineIDs = g.ids + turn.utterances }
        gluedUtterances = (turn.id, lineIDs)
        guard turn.isContinuation || (redecode != nil && !turn.utterances.isEmpty) else {
            deliver(turn, seq: seq)
            return
        }
        let previous = emitChain
        let gen = generation
        emitChain = Task { @MainActor [weak self] in
            await previous?.value
            guard let self, gen == self.generation else { return }
            var final = turn
            // Продолжение: только новая часть уходит на повторное распознавание; её фразы-тексты — запасной вариант (R-06).
            let provisional = turn.isContinuation ? turn.newPartText : turn.provisionalText
            var part = provisional
            if let redecode, !turn.utterances.isEmpty {
                let text = await redecode(turn.utterances, turn.id, provisional)
                guard gen == self.generation else { return }
                // Не вышло (R-05) — остаётся текст фраз; строки расшифровки всё равно сливаются в одну и перестают быть черновыми.
                part = text ?? provisional
                final.redecodedAt = Self.now()   // COPILOT-33 R-01
            }
            if turn.isContinuation {
                // Предыдущий ход той же цепочки уже доставлен (очередь): склейка с его итоговым текстом, а не с черновым (R-06).
                let prefix = self.lastTurn?.id == turn.id ? (self.lastTurn?.text ?? turn.previousText) : turn.previousText
                final.previousText = prefix
                final.newPartText = part
                final.text = prefix + " " + part
                final.provisionalText = final.text
            } else {
                final.text = part
            }
            if redecode != nil, !turn.utterances.isEmpty { self.onQuestionText?(lineIDs, final.text) }
            self.deliver(final, seq: seq)
        }
    }

    private func deliver(_ turn: Turn, seq: Int) {
        lastTurn = turn
        // Склейка следующего хода идёт к итоговому тексту самого свежего хода; поздний итог старого его не затирает.
        if seq == emitSeq { detector.setDeliveredText(turn.text, forTurn: turn.id) }
        onTurn?(turn)
    }
}

// MARK: Голосовой ввод вопроса (COPILOT-23 D1–D5, R-03, R-04, R-06…R-08)

extension TurnController {
    enum VoiceOutcome: Equatable {
        /// Распознанный текст: `send` — ответить сразу (↑), иначе в поле чата на правку (■).
        case text(String, send: Bool)
        /// Ничего не услышали или не распознали.
        case empty
    }

    var voicePhase: VoiceQuestionCollector.Phase { voice.phase }

    /// Начать запись. false — не получилось (пауза, уже идёт).
    @discardableResult
    func startVoiceQuestion() -> Bool {
        guard timer != nil, !voice.isRecording, !voiceDecoding else { return false }   // F4: пока идёт распознавание, новая запись не начинается
        // Накопленное детектором и начатый черновик не станут ходом (R-03); идущая подсказка прошлого хода не трогается.
        detector.reset()
        heardPartial = ""
        gate?.cancel()
        lastDraft = nil
        lastFiltered = nil
        voiceGeneration += 1
        generation += 1   // review P-09 F8: ход нажатия, ещё идущий через `emitChain`, не выйдет поверх записи голоса
        voiceDecoding = false
        voiceSeen = soundingUtterance.map { [$0] } ?? []
        voiceLateCutoff = 0
        cancelPress()   // COPILOT-26 R-11c: ожидающее нажатие не выпускает ход во время записи
        voice.start(at: Self.now(), soundingUtterance: soundingUtterance)
        Log.app.notice("voice_question start mid_phrase=\(self.soundingUtterance != nil ? 1 : 0)")
        onVoiceChange?()
        return true
    }

    /// ■ (`send: false`) или ↑ (`send: true`); `auto` — прошло 60 с.
    func stopVoiceQuestion(send: Bool, auto: Bool = false) {
        guard voice.phase == .recording else { return }
        voiceSend = send
        voice.requestStop(at: Self.now())
        Log.app.notice("voice_question \(auto ? "auto_stop" : "stop", privacy: .public) send=\(send ? 1 : 0)")
        pollVoice()
        onVoiceChange?()
    }

    /// Esc, пауза, Clear, конец сессии, закрытие чата: запись и ещё идущее распознавание отбрасываются, ничего не отправляется.
    func cancelVoiceQuestion(reason: String) {
        let active = voice.isRecording || voiceDecoding
        voiceTask?.cancel()
        voiceTask = nil
        if active {
            // F2/F4: звук собранных фраз освобождается, их поздние события не станут ходом.
            if !voiceSeen.isEmpty { voiceRelease?(Array(voiceSeen).sorted()) }
            voiceLateCutoff = max(voiceLateCutoff, voiceSeen.max() ?? 0)
        }
        voice.cancel()
        voiceGeneration += 1   // поздний результат распознавания ничего не запишет
        voiceDecoding = false
        guard active else { return }
        detector.reset()
        heardPartial = ""
        Log.app.notice("voice_question cancel reason=\(reason, privacy: .public)")
        onVoiceChange?()
    }

    /// Номер фразы звонка в событии (nil — у события его нет).
    static func callUtterance(of event: TranscriptEvent) -> Int? {
        switch event {
        case .speechStarted(let u), .speechEnded(let u, _), .final(let u, _, _, _, _), .discarded(let u, _), .foreignVoice(let u, _, _, _): u
        case .partial, .speaker: nil
        }
    }

    /// F3: распознаватель пересоздан (модель, настройки, источник) — номера фраз начались заново, запись отменяется.
    func transcriberReplaced() {
        cancelVoiceQuestion(reason: "restart")
        soundingUtterance = nil
        voiceSeen = []
        voiceLateCutoff = 0
    }

    fileprivate func routeVoice(_ event: TranscriptEvent) {
        if let u = Self.callUtterance(of: event), u > 0 { voiceSeen.insert(u) }
        switch event {
        case .speechStarted(let u): voice.speechStarted(utterance: u)
        case .speechEnded(let u, _): voice.speechEnded(utterance: u)
        case .final(let u, let text, _, _, _): voice.final(utterance: u, text: text)
        case .discarded(let u, _), .foreignVoice(let u, _, _, _): voice.discarded(utterance: u)
        case .partial, .speaker: break
        }
        if voice.phase == .stopping { pollVoice(); onVoiceChange?() }
    }

    fileprivate func voiceTick() {
        let now = Self.now()
        if voice.timedOut(at: now) { stopVoiceQuestion(send: false, auto: true); return }
        if voice.phase == .stopping { pollVoice() }
    }

    /// Запись окончена, когда не осталось фраз, ждущих итога (или вышло 1500 мс): детектор сброшен, дальше обычная работа.
    fileprivate func pollVoice() {
        guard let result = voice.finish(at: Self.now()) else { return }
        detector.reset()
        heardPartial = ""
        soundingUtterance = nil
        voiceLateCutoff = max(voiceSeen.max() ?? 0, result.utterances.max() ?? 0)
        let send = voiceSend
        guard !result.isEmpty else {
            Log.app.notice("voice_question result phrases=0")
            onVoiceOutcome?(.empty)
            onVoiceChange?()
            return
        }
        voiceDecoding = true
        let gen = voiceGeneration
        voiceTask = Task { @MainActor [weak self] in
            var text = result.fallbackText
            var source = "phrases", decodeMs = 0
            if let decode = self?.voiceRedecode, let r = await decode(result.utterances) {
                text = r.text; source = "redecode"; decodeMs = r.decodeMs
            }
            guard let self, gen == self.voiceGeneration else { return }   // отменено или началась новая запись
            self.voiceDecoding = false
            self.voiceTask = nil
            // Строки фраз заменяются одной строкой с вопросом (R-08); как у хода, номера нужны только строкам расшифровки.
            self.onQuestionText?(result.utterances, text)
            Log.metrics.notice("voice_question result phrases=\(result.utterances.count) decode_ms=\(decodeMs) source=\(source, privacy: .public) words=\(TurnDetectorWords.count(text))")
            self.onVoiceOutcome?(.text(text, send: send))
            self.onVoiceChange?()
        }
        onVoiceChange?()
    }
}

enum TurnDetectorWords {
    static func count(_ text: String) -> Int { text.split { $0.isWhitespace }.count }
}
