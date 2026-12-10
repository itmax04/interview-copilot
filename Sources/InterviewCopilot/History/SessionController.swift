import CopilotCore
import Foundation
import Observation

/// Текущая сессия и история (R-19). Сессия начинается при старте слушания и закрывается при выходе.
@MainActor
@Observable
final class SessionController {
    let store: SessionStore
    /// Папки, которые «Удалить всё» очищает вместе с историей (COPILOT-17 R-10, COPILOT-19 R-02).
    /// Тесты передают временные — иначе стирались настоящие записи владельца (COPILOT-32).
    let questionAudio: QuestionAudioStore
    let sttBakeoff: URL

    init(store: SessionStore = SessionStore(directory: AppPaths.sessions),
         questionAudio: QuestionAudioStore = QuestionAudioStore(),
         sttBakeoff: URL = AppPaths.sttBakeoff) {
        self.store = store
        self.questionAudio = questionAudio
        self.sttBakeoff = sttBakeoff
    }

    /// COPILOT-37 N2: вызывается до удаления текущей сессии или всей истории — слушание перестаёт писать аудио.
    var onStopAudioSaving: () -> Void = {}

    /// COPILOT-37 R-10, F1: сначала аудио вопросов и отброшенный шум, потом запись. Время начала берётся из записи,
    /// а если она не читается (повреждённый JSON) — из имени файла: аудио не остаётся без записи, и ошибка удаления
    /// аудио не даёт ложного успеха.
    func delete(_ id: String) throws {
        let isCurrent = current?.id == id
        if isCurrent { onStopAudioSaving() }
        let startedAt = store.load(id)?.startedAt ?? (isCurrent ? current?.startedAt : nil) ?? SessionStore.startDate(fromFileName: id)
        if let startedAt {
            let removed = try questionAudio.delete(sessionStart: startedAt)
            if removed > 0 { Log.app.info("session audio deleted files=\(removed)") }
        }
        try store.delete(id)
        if isCurrent { persist = false }
    }

    /// COPILOT-37 R-09: удаляется всё, что получится; если что-то осталось на диске — ошибка с перечнем остатков,
    /// а не тихий успех.
    func deleteAll() throws {
        persist = false
        onStopAudioSaving()   // и сразу после End: запись, поставленная в очередь до End, не появится после удаления
        var left: [String] = []
        do { try questionAudio.deleteAll() } catch { left.append(L("аудио вопросов")) }      // COPILOT-17 R-10
        do { try StoreDirectory.deleteAll(sttBakeoff) } catch { left.append(L("записи сравнения распознавания")) }   // COPILOT-19 R-02
        do { try store.deleteAll() } catch { left.append(L("файлы сессий")) }
        if !left.isEmpty {
            Log.app.error("history delete partial left=\(left.count)")
            throw PartialDeletion(left: left)
        }
    }

    struct PartialDeletion: LocalizedError {
        var left: [String]
        var errorDescription: String? { L("Не всё удалено. На диске остались: %@.", left.joined(separator: ", ")) }
    }

    /// Есть ли что удалять кнопкой «Удалить всё», даже если читаемых сессий нет (повреждённые JSON, аудио, сравнение STT).
    var hasStoredData: Bool {
        store.hasFiles || questionAudio.hasContents || StoreDirectory.hasContents(sttBakeoff)
    }

    /// Срок хранения истории (дни) — из настроек; применяется и без нового звонка (COPILOT-37 R-11).
    var retentionDays = AppSettings().historyRetentionDays

    /// Список истории после очистки по сроку: просроченные записи не показываются и не остаются на диске,
    /// даже если владелец давно не начинал звонок.
    func listApplyingRetention() -> [SessionRecord] {
        applyRetention()
        return store.list()
    }

    func applyRetention() {
        let keep = current?.id
        let removed = store.purge(olderThan: retentionDays, keeping: keep)
        if removed > 0 { Log.app.info("sessions purged: \(removed)") }
    }

    private(set) var current: SessionRecord?
    private var saveTask: Task<Void, Never>?
    private var questionLines = QuestionLines()
    /// Текущий источник звука (имя приложения) — для сессии, начатой при запуске, когда источник ещё не выбран.
    var currentSource: () -> String? = { nil }

    /// «Сохранять расшифровку» выключено (COPILOT-09 R-01) — сессия живёт только в памяти, на диск не пишется.
    private var persist = true

    func start(source: String?, retentionDays: Int, config: SessionConfig? = nil) {
        store.restrictPermissions()
        self.retentionDays = retentionDays
        current = nil
        questionLines = QuestionLines()
        applyRetention()
        current = store.newSession(source: source)
        current?.config = config
        persist = config?.saveTranscript ?? true
    }

    /// С COPILOT-09 сессия начинается кнопкой Start, а не с запуска приложения: время начала — момент Start.
    /// Источник, ещё не найденный при старте, записывается с первой репликой.
    private func touch() {
        guard current?.source == nil else { return }
        current?.source = currentSource()
    }

    func addUtterance(id: Int, text: String, language: String) {
        guard current != nil else { return }
        touch()
        current?.utterances.append(.init(id: id, text: text, language: language, at: Date()))
        scheduleSave()
    }

    /// Вопрос хода целиком (фоновый проход Whisper, COPILOT-15 R-07): первая фраза получает весь текст, остальные убираются.
    func reviseQuestion(utterances ids: [Int], text: String, language: String) {
        guard let first = ids.first, let i = current?.utterances.lastIndex(where: { $0.id == first }) else { return }
        current?.utterances[i].text = text   // in place: `restored` (COPILOT-43) stays
        current?.utterances[i].language = language
        let rest = Set(ids.dropFirst())
        current?.utterances.removeAll { rest.contains($0.id) }
        scheduleSave()
    }

    /// COPILOT-43: the question of turn `turnID` as the hint gets it, for the review (`QuestionLines`).
    func restoreQuestion(_ question: String, turnID: Int, utterances ids: [Int], continuation: Bool) {
        guard current != nil, !ids.isEmpty else { return }
        questionLines.apply(&current!, question: question, turnID: turnID, utterances: ids, continuation: continuation)
        scheduleSave()
    }

    /// Ваша фраза с временем — для расшифровки по говорящим (COPILOT-09 R-14).
    func addOwnerUtterance(_ text: String) {
        guard current != nil else { return }
        let id = (current?.ownerUtterances.last?.id ?? 0) + 1
        current?.ownerUtterances.append(.init(id: id, text: text, language: "", at: Date()))
        scheduleSave()
    }

    /// «Микрофон выкл.» нажат или отпущен (COPILOT-18 D7): отрезок отмечается в сессии — разбор не примет молчание за отсутствие ответа.
    /// COPILOT-37 R-13: «Без профиля» хоть раз за сессию — запоминается в записи; возврат профиля это не отменяет.
    func profileUseChanged(_ use: Bool) {
        guard current != nil else { return }
        if !use {
            guard current?.profileDisabled != true else { return }
            current?.profileDisabled = true
        } else {
            guard current?.profileDisabled == nil else { return }
            current?.profileDisabled = false
        }
        scheduleSave()
    }

    func micMuteChanged(off: Bool, at now: Date = Date()) {
        guard current != nil else { return }
        MicMutedInterval.apply(muted: off, at: now, to: &current!.micMutedIntervals)
        scheduleSave()
    }

    /// Пауза включена или снята (COPILOT-21 D5): отрезок отмечается в сессии — разбор не примет молчание за отсутствие ответа.
    func pauseChanged(paused: Bool, at now: Date = Date()) {
        guard current != nil else { return }
        PausedInterval.apply(paused: paused, at: now, to: &current!.pausedIntervals)
        scheduleSave()
    }

    /// Обмены интервью с ответами владельца (COPILOT-06) — снимок памяти текущего интервью.
    func updateExchanges(_ exchanges: [SessionExchange]) {
        guard current != nil else { return }
        if !exchanges.isEmpty { touch() }
        current?.exchanges = exchanges
        scheduleSave()
    }

    /// COPILOT-22 R-11: ход продолжился — его прежние записи получают полный вопрос (до прихода пересобранной подсказки).
    func retitleTurn(id: Int, question: String) {
        guard current != nil, id >= 0 else { return }
        var changed = false
        for i in current!.turns.indices where current!.turns[i].id == id && current!.turns[i].question != question {
            current!.turns[i].question = question
            changed = true
        }
        if changed { scheduleSave() }
    }

    func addAnswer(_ r: AnswerController.AnswerRecord) {
        guard current != nil, r.turn.id >= 0 || r.turn.text == "Скриншот задачи" else { return }
        touch()
        if r.turn.isContinuation, r.turn.id >= 0 {
            // Запись пересобранной подсказки заменяет прежние записи хода — под коротким вопросом их не остаётся.
            // Пустая запись («нет в базе») прежнюю подсказку не стирает.
            guard !r.text.isEmpty else { return }
            current?.turns.removeAll { $0.id == r.turn.id }
        }
        current?.turns.append(.init(id: r.turn.id, question: r.turn.text, answer: r.text, source: r.source, model: r.model,
                                    cardID: r.cardID, forced: r.turn.forced, cardShownMs: r.cardShownMs, firstTokenMs: r.firstTokenMs,
                                    inputTokens: r.usage?.input, outputTokens: r.usage?.output, at: Date(), refine: r.refine?.rawValue))
        scheduleSave()
    }

    /// Сохранение не чаще раза в 2 с; пустые сессии не сохраняются. Назначенная запись не откладывается новыми
    /// изменениями: раньше каждое изменение переносило её ещё на 2 с, и в плотном разговоре (реплики обеих сторон,
    /// обмены, ответы) файл мог не обновляться минутами — при сбое терялось всё с последней паузы.
    private func scheduleSave() {
        guard persist, saveTask == nil else { return }
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, let self else { return }
            self.saveTask = nil
            self.saveNow()
        }
    }

    func saveNow() {
        guard persist, let s = current, s.canBeReviewed else { return }
        do { try store.save(s) } catch { Log.app.error("session save failed: \(error.localizedDescription, privacy: .public)") }
    }

    /// Конец сессии: запись сохраняется (если разрешено) и возвращается для разбора (этап 4); текущей больше нет.
    @discardableResult
    func finish() -> SessionRecord? {
        saveTask?.cancel()
        saveTask = nil
        let now = Date()
        current?.endedAt = now
        if current != nil {
            MicMutedInterval.close(&current!.micMutedIntervals, at: now)
            PausedInterval.close(&current!.pausedIntervals, at: now)
        }
        saveNow()
        let finished = current
        current = nil
        return finished
    }
}
