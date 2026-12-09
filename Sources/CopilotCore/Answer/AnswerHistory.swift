import Foundation

/// Одна версия ответа на вопрос: исходная подсказка, ответ сильной модели, уточнение из чата (COPILOT-09 R-09, R-10).
public struct AnswerVersion: Equatable, Sendable, Identifiable {
    public enum Kind: String, Equatable, Sendable {
        case hint, bank, strong, screenshot, refine
    }

    public enum Status: Equatable, Sendable {
        /// Запрос отправлен, текста ещё нет.
        case waiting
        case streaming
        case complete
        /// Ответа не будет: причина (модели недоступны, ошибка) — с «Повторить».
        case failed(String)
        /// Прервано новым вопросом; уже пришедший текст остаётся помеченным как неполный.
        case cancelled
        /// «Нет в базе» (режим «только база»): ближайшие карточки.
        case noMatch([String])
    }

    public var id: Int
    public var kind: Kind
    public var text = ""
    /// «Groq · 1,1 с», «Bank · about-me · 91%».
    public var source = ""
    public var latency: Double?
    public var tags: [String] = []
    public var status: Status = .waiting
    /// Уточнение из чата («короче», «без Kafka»).
    public var instruction: String?
    /// COPILOT-36 R-05: the answer is not supported by the materials / cards (⚠ «не из материалов»); strict levels only.
    public var notFromMaterials = false

    public init(id: Int, kind: Kind, instruction: String? = nil) {
        self.id = id
        self.kind = kind
        self.instruction = instruction
    }

    public var isFinished: Bool {
        switch status {
        case .waiting, .streaming: false
        default: true
        }
    }
}

/// Вопрос и его ответы.
public struct AnswerEntry: Equatable, Sendable, Identifiable {
    public var id: Int
    public var turnID: Int?
    public var question: String
    public var title: String
    /// Для уточняющих/доп. вопросов (E-05): ссылка на карточку основного вопроса (билета) для возврата в 1 клик.
    public var rootEntryID: Int?
    public var rootTitle: String?
    public var versions: [AnswerVersion] = []
    public var selectedVersion = 0
    public var createdAt: Date

    public var current: AnswerVersion? { versions.indices.contains(selectedVersion) ? versions[selectedVersion] : versions.last }
}

/// История ответов сессии — COPILOT-09 R-08, R-09. Каждый запрос пишет только в свою версию (по id): поздние токены
/// отменённого или чужого запроса не попадают в видимый ответ (исследование ParakeetAI 4.3, 16.4).
public struct AnswerHistory: Equatable, Sendable {
    public private(set) var entries: [AnswerEntry] = []
    /// Показанный вопрос (индекс); nil — истории нет.
    public private(set) var selected: Int?
    /// Пользователь листает старые ответы — новый не перебивает просмотр, а появляется значок «новый ответ».
    public private(set) var hasUnseenNew = false
    public static let limit = 50
    private var nextID = 1

    public init() {}

    public var current: AnswerEntry? { selected.flatMap { entries.indices.contains($0) ? entries[$0] : nil } }
    public var isViewingLatest: Bool { selected == nil || selected == entries.count - 1 }
    /// «3 / 7».
    public var position: String? { selected.map { "\($0 + 1) / \(entries.count)" } }
    /// Предыдущий вопрос перед текущим — показывается приглушённым, пока новый ответ ещё готовится (R-08).
    public var previous: AnswerEntry? {
        guard let s = selected, s > 0 else { return nil }
        return entries[s - 1]
    }

    /// Новый вопрос; возвращает (вопрос, версия). Если смотрели последний — переходим к новому, иначе — значок.
    @discardableResult
    public mutating func begin(question: String, turnID: Int?, kind: AnswerVersion.Kind,
                               rootEntryID: Int? = nil, rootTitle: String? = nil,
                               at date: Date = Date()) -> (entry: Int, version: Int) {
        let following = isViewingLatest
        let entryID = takeID(), versionID = takeID()
        var entry = AnswerEntry(id: entryID, turnID: turnID, question: question, title: Self.title(for: question),
                                rootEntryID: rootEntryID, rootTitle: rootTitle, createdAt: date)
        entry.versions = [AnswerVersion(id: versionID, kind: kind)]
        entries.append(entry)
        if entries.count > Self.limit {
            entries.removeFirst(entries.count - Self.limit)
            if let s = selected { selected = max(0, s - 1) }
        }
        if following { selected = entries.count - 1; hasUnseenNew = false } else { hasUnseenNew = true }
        return (entryID, versionID)
    }

    /// Перейти прямо к указанной карточке (например, к прерванному основному билету с доп. вопроса — E-05).
    public mutating func select(entry entryID: Int) {
        guard let i = index(of: entryID) else { return }
        selected = i
        if isViewingLatest { hasUnseenNew = false }
    }

    /// Повторное «Ответ» на тот же вопрос, пока ответ еще готовится (двойное нажатие, AC-03): второй ход не нужен —
    /// иначе первый ответ прервется, а вопрос задвоится в истории и памяти.
    public func isRepeat(of question: String, at date: Date = Date(), within seconds: TimeInterval = 2) -> Bool {
        guard let last = entries.last, let version = last.current, !version.isFinished else { return false }
        let norm = { (s: String) in s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        return norm(last.question) == norm(question) && date.timeIntervalSince(last.createdAt) < seconds
    }

    /// Новая версия того же вопроса (уточнение, сильная модель); показывается сразу.
    @discardableResult
    public mutating func beginVersion(of entryID: Int, kind: AnswerVersion.Kind, instruction: String? = nil) -> Int? {
        guard let i = index(of: entryID) else { return nil }
        let id = takeID()
        entries[i].versions.append(AnswerVersion(id: id, kind: kind, instruction: instruction))
        entries[i].selectedVersion = entries[i].versions.count - 1
        return id
    }

    /// Изменить версию по id — только её; несуществующая (вытесненная) — ничего не меняется.
    public mutating func update(entry entryID: Int, version versionID: Int, _ change: (inout AnswerVersion) -> Void) {
        guard let i = index(of: entryID), let j = entries[i].versions.firstIndex(where: { $0.id == versionID }) else { return }
        change(&entries[i].versions[j])
    }

    /// Новый заголовок вопроса (задача со скриншота: «Задача: <условие>» после решения).
    public mutating func retitle(entry entryID: Int, question: String) {
        guard let i = index(of: entryID) else { return }
        entries[i].question = question
        entries[i].title = Self.title(for: question)
    }

    /// Whisper уточнил текст корня билета (COPILOT-17 R-05): вопрос и заголовок корня, `rootTitle` его уточнений.
    public mutating func refineRoot(entry entryID: Int, question: String) {
        guard index(of: entryID) != nil else { return }
        retitle(entry: entryID, question: question)
        let title = Self.title(for: question)
        for i in entries.indices where entries[i].rootEntryID == entryID { entries[i].rootTitle = title }
    }

    // MARK: Склеенный ход (COPILOT-22 R-09)

    /// Что делать с подсказкой, когда пришло продолжение хода `turnID` (чистое решение, без изменений истории).
    public enum GlueDecision: Equatable, Sendable {
        /// Подсказка ещё готовится — та же версия сбрасывается и заполняется заново.
        case replace(entry: Int, version: Int)
        /// Подсказка закончена (ответ, карточка, ошибка, отмена, «нет в базе») — новая версия того же вопроса.
        case newVersion(entry: Int)
        /// Вопроса в истории нет (его убрало «—») — новая запись, как для нового хода.
        case newEntry
    }

    public func glueDecision(turnID: Int) -> GlueDecision {
        guard turnID >= 0, let e = entries.last(where: { $0.turnID == turnID }) else { return .newEntry }
        if let v = e.versions.last, !v.isFinished, v.kind == .hint { return .replace(entry: e.id, version: v.id) }
        return .newVersion(entry: e.id)
    }

    /// Результат `applyGlue`: куда писать пересобранную подсказку.
    public enum GlueRebuild: Equatable, Sendable {
        case replaced(entry: Int, version: Int)
        case version(entry: Int, version: Int)
        case new

        /// Код для строки лога `turn_glued` (только код, без текста).
        public var code: String {
            switch self {
            case .replaced: "replaced"
            case .version: "version"
            case .new: "new"
            }
        }
    }

    /// Применяет решение: вопрос получает полный текст, версия сбрасывается или создаётся (с подписью `label`), вопрос
    /// становится показанным. `.new` — история не менялась, ход открывается как обычный.
    @discardableResult
    public mutating func applyGlue(turnID: Int, question: String, label: String) -> GlueRebuild {
        switch glueDecision(turnID: turnID) {
        case .newEntry:
            return .new
        case .replace(let entryID, let versionID):
            update(entry: entryID, version: versionID) { v in
                v = AnswerVersion(id: v.id, kind: .hint)
            }
            retitleKeepingRoot(entry: entryID, question: question)
            select(entry: entryID)
            if let i = index(of: entryID), let j = entries[i].versions.firstIndex(where: { $0.id == versionID }) {
                entries[i].selectedVersion = j
            }
            return .replaced(entry: entryID, version: versionID)
        case .newVersion(let entryID):
            guard let versionID = beginVersion(of: entryID, kind: .hint, instruction: label) else { return .new }
            retitleKeepingRoot(entry: entryID, question: question)
            select(entry: entryID)
            return .version(entry: entryID, version: versionID)
        }
    }

    /// Новый текст вопроса; у корня билета обновляется и `rootTitle` его уточнений.
    private mutating func retitleKeepingRoot(entry entryID: Int, question: String) {
        if entry(entryID)?.rootEntryID == nil { refineRoot(entry: entryID, question: question) } else { retitle(entry: entryID, question: question) }
    }

    public enum RemoveVersionResult: Equatable, Sendable { case notFound, versionRemoved, entryRemoved }

    /// Убирает одну версию (пересборка вернула «—», R-09). Последняя версия уносит вопрос; иначе показывается предыдущая.
    @discardableResult
    public mutating func removeVersion(entry entryID: Int, version versionID: Int) -> RemoveVersionResult {
        guard let i = index(of: entryID), let j = entries[i].versions.firstIndex(where: { $0.id == versionID }) else { return .notFound }
        if entries[i].versions.count == 1 {
            remove(entry: entryID)
            return .entryRemoved
        }
        entries[i].versions.remove(at: j)
        let sel = entries[i].selectedVersion
        if sel > j { entries[i].selectedVersion = sel - 1 } else if sel == j { entries[i].selectedVersion = max(0, j - 1) }
        entries[i].selectedVersion = min(entries[i].selectedVersion, entries[i].versions.count - 1)
        return .versionRemoved
    }

    /// Не вопрос («—»): вопрос убирается, просмотр возвращается к предыдущему.
    public mutating func remove(entry entryID: Int) {
        guard let i = index(of: entryID) else { return }
        entries.remove(at: i)
        if entries.isEmpty {
            selected = nil
        } else if let s = selected, s >= i {
            // Удалён показанный или более ранний — показываем предыдущий (или первый).
            selected = max(0, s - 1)
        }
        if isViewingLatest { hasUnseenNew = false }
    }

    /// Незаконченные версии, кроме `except`, — прерваны (новый вопрос).
    public mutating func cancelUnfinished(except versionID: Int? = nil) {
        for i in entries.indices {
            for j in entries[i].versions.indices where !entries[i].versions[j].isFinished && entries[i].versions[j].id != versionID {
                entries[i].versions[j].status = .cancelled
            }
        }
    }

    public mutating func selectPrevious() { if let s = selected, s > 0 { selected = s - 1 } }
    public mutating func selectNext() {
        if let s = selected, s < entries.count - 1 { selected = s + 1 }
        if isViewingLatest { hasUnseenNew = false }
    }
    public mutating func selectLatest() {
        selected = entries.isEmpty ? nil : entries.count - 1
        hasUnseenNew = false
    }
    public mutating func selectVersion(_ index: Int) {
        guard let s = selected, entries[s].versions.indices.contains(index) else { return }
        entries[s].selectedVersion = index
    }

    public mutating func clear() {
        entries = []
        selected = nil
        hasUnseenNew = false
    }

    public func entry(_ id: Int) -> AnswerEntry? { index(of: id).map { entries[$0] } }

    private func index(of id: Int) -> Int? { entries.firstIndex { $0.id == id } }
    private mutating func takeID() -> Int { defer { nextID += 1 }; return nextID }

    /// Заголовок «Вопрос: …»: первое предложение-вопрос, без вводных слов, не длиннее 80 символов.
    public static func title(for question: String) -> String {
        var t = question.trimmingCharacters(in: .whitespacesAndNewlines)
        if let q = t.firstIndex(of: "?") { t = String(t[...q]) }
        for lead in ["Uh ", "Эээ, ", "Ээ, ", "Ну ", "А ", "И ", "Так, ", "Okay, ", "So, "] where t.hasPrefix(lead) {
            t = String(t.dropFirst(lead.count))
        }
        if let first = t.first { t = first.uppercased() + t.dropFirst() }
        return t.count > 80 ? String(t.prefix(79)) + "…" : t
    }
}
