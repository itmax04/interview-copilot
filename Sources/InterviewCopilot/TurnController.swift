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
    var autoEnabled = true
    private(set) var lastTurn: Turn?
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
    }

    static func now() -> Double { Double(DispatchTime.now().uptimeNanoseconds) / 1e6 }

    func setThreshold(_ ms: Int, questionMs: Int) {
        detector.config.thresholdMs = Double(ms)
        detector.config.questionThresholdMs = Double(questionMs)
    }

    /// Разрешить короткие доп. вопросы (1–2 слова) и отбрасывать пустой бэкченнел при активной теме.
    func setAllowShortFollowUps(_ allow: Bool) {
        detector.config.allowShortFollowUps = allow
    }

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
        lastDraft = nil
        gluedUtterances = nil
        gate?.cancel()
        generation += 1
    }

    func handle(_ event: TranscriptEvent) {
        guard timer != nil else { return } // пауза: события не копятся (S-08)
        switch event {
        case .speechStarted:
            gate?.cancel()
            detector.interviewerStartedSpeaking(at: Self.now())
        case .speechEnded(_, let at):
            detector.interviewerStoppedSpeaking(at: Double(at) / 1e6)
        case .discarded(_, let phraseEnd), .foreignVoice(_, _, _, let phraseEnd):
            detector.phraseDiscarded(speechEnd: Double(phraseEnd) / 1e6)
        case .partial, .speaker:
            // Ход — по итогам фраз; весь вопрос перераспознаётся при завершении хода (COPILOT-15).
            break
        case .final(let utterance, let text, _, let phraseEnd, _):
            finalsSinceTurn += 1
            lastFinalAt = Self.now()
            detector.phraseFinal(text, speechEnd: Double(phraseEnd) / 1e6, utterance: utterance > 0 ? utterance : nil)
            if let turn = detector.takeRequestedForce(at: Self.now()) { emit(turn) }
        }
    }

    func ownerSpeaking(_ speaking: Bool, at t: Double) {
        guard timer != nil else { return }
        detector.setOwnerSpeaking(speaking, at: t)
    }

    /// ⌃⌥↩ — «Answer now». Если последней была отфильтрованная реплика (не старше 15 с) — ответ на неё (COPILOT-05 S-08).
    func forceTurn() {
        let now = Self.now()
        if let f = lastFiltered, now - f.at <= Self.filteredAnswerWindowMs, f.at > lastFinalAt {
            lastFiltered = nil
            detector.endGlue()
            emit(detector.forceText(f.text, at: now))
            return
        }
        if let turn = detector.force(at: now) { emit(turn) }
    }

    /// COPILOT-22 R-13: пересборка подсказки склеенного хода больше не нужна — следующая речь будет новым ходом.
    func endGlue() {
        detector.endGlue()
    }

    /// Clear (COPILOT-09 Q13): накопленные реплики не войдут в следующий ход.
    func clearPending() {
        generation += 1
        detector.reset()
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
        guard timer != nil else { return }
        lastFiltered = nil
        detector.endGlue()
        emit(detector.forceText(text, at: Self.now()))
    }

    private var finalsSinceTurn = 0
    private var lastStallLog: Double = 0

    private func tick() {
        guard autoEnabled else { return }
        let now = Self.now()
        if let turn = detector.tick(at: now) {
            emit(turn)
            return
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

enum TurnDetectorWords {
    static func count(_ text: String) -> Int { text.split { $0.isWhitespace }.count }
}
