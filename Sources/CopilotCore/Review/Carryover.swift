import Foundation

// COPILOT-20 P-02: перенос ответов ИИ-собеседования в профиль — модель данных, выбор кандидатов, решение «новая карточка или
// дополнение», автомат состояний. Всё чистая логика: ни UI, ни вызовов модели, ни записи на диск (запись — `CarryoverWriter`).

/// Вид предложения (R-03). Порядок в списке: банк, факты, стиль.
public enum CarryoverKind: String, Codable, CaseIterable, Sendable {
    case bank, fact, style

    var order: Int {
        switch self {
        case .bank: 0
        case .fact: 1
        case .style: 2
        }
    }
}

/// Состояние предложения (R-09).
public enum CarryoverState: String, Codable, Sendable {
    case pending, accepted, rejected
}

/// Что делает «Принять» (R-06, R-11). Выбор — всегда явное действие владельца: «заменить ответ» по умолчанию нет.
public enum CarryoverApplyAction: String, Codable, Sendable {
    /// Новая карточка банка.
    case newCard
    /// Дополнить найденную карточку формулировками; ответ не трогаем.
    case addPhrasings
    /// Заменить ответ найденной карточки.
    case replaceAnswer
    /// Строка факта или заметки о стиле в блок сессии.
    case append
}

/// Найденная похожая карточка (R-06): для показа «старый ответ рядом с новым».
public struct CarryoverMergeInfo: Codable, Equatable, Sendable {
    public var cardID: String
    public var score: Double
    public var oldAnswer: String
    public var oldStatus: AnswerStatus

    public init(cardID: String, score: Double, oldAnswer: String, oldStatus: AnswerStatus) {
        self.cardID = cardID
        self.score = score
        self.oldAnswer = oldAnswer
        self.oldStatus = oldStatus
    }
}

/// Правила проверки текста предложения. Общие для разбора ответа модели (P-03) и правки владельцем (автомат ниже).
public enum CarryoverRules {
    /// Ответ карточки: короче — слишком мало, длиннее — не для подсказки (R-05).
    public static let answerLength = 20...1_200
    public static let maxBank = 10
    public static let maxFacts = 8
    public static let maxStyle = 5
    public static let maxFactLength = 300
    public static let maxStyleLength = 160

    /// Заглушки разбора на обоих языках интерфейса: разбор мог быть сделан на другом языке, чем открыт интерфейс.
    public static let placeholders: [String] = [
        "[цифра]", "[результат]", "[пример]", "[ситуация]", "[что вы сделали]",
        "[number]", "[result]", "[example]", "[situation]", "[what you did]",
    ]

    public static func hasPlaceholder(_ text: String) -> Bool {
        let lower = text.lowercased()
        return placeholders.contains { lower.contains($0) }
    }

    /// Предложению нужна правка владельца: заглушка в любом поле или ответ карточки вне допустимой длины.
    public static func needsEdit(kind: CarryoverKind, fields: CarryoverProposal.Fields) -> Bool {
        switch kind {
        case .bank:
            let answer = fields.answer.trimmingCharacters(in: .whitespacesAndNewlines)
            return hasPlaceholder(fields.questions.joined(separator: " ")) || hasPlaceholder(answer)
                || !answerLength.contains(answer.count)
        case .fact, .style:
            return hasPlaceholder(fields.text)
        }
    }
}

/// Одно предложение для профиля (R-09, R-13).
public struct CarryoverProposal: Codable, Equatable, Sendable, Identifiable {
    /// Редактируемые поля. Банк: `questions` (первая — вопрос как задан, остальные — формулировки) и `answer`;
    /// факт и заметка о стиле: `text`.
    public struct Fields: Codable, Equatable, Sendable {
        public var questions: [String]
        public var answer: String
        public var text: String

        public init(questions: [String] = [], answer: String = "", text: String = "") {
            self.questions = questions
            self.answer = answer
            self.text = text
        }
    }

    public var id: String
    public var kind: CarryoverKind
    /// `SessionExchange.id` обмена, из которого взято предложение.
    public var exchangeID: Int
    public var fields: Fields
    /// Текст, как его предложила модель: по нему различаем «принято как есть» (`approved`) и «после правки» (`own`).
    public var original: Fields
    /// «Принять» недоступно, пока владелец не поправит текст (заглушки, длина) — R-05.
    public var needsEdit: Bool
    public var state: CarryoverState = .pending
    /// Похожая карточка целевого профиля; nil — новая карточка (только `bank`).
    public var merge: CarryoverMergeInfo?
    /// Куда записано (R-10): смена целевого профиля принятые не двигает.
    public var appliedProfileID: String?
    public var appliedAction: CarryoverApplyAction?
    /// Текст ошибки последней неудачной записи; предложение остаётся ожидающим (R-09).
    public var error: String?

    public init(id: String, kind: CarryoverKind, exchangeID: Int, fields: Fields, needsEdit: Bool? = nil,
                merge: CarryoverMergeInfo? = nil) {
        self.id = id
        self.kind = kind
        self.exchangeID = exchangeID
        self.fields = fields
        self.original = fields
        self.needsEdit = needsEdit ?? CarryoverRules.needsEdit(kind: kind, fields: fields)
        self.merge = merge
    }

    /// Владелец менял текст.
    public var isEdited: Bool { fields != original }

    /// Действия, которые можно выбрать для этого предложения.
    public var allowedActions: [CarryoverApplyAction] {
        switch kind {
        case .bank: merge == nil ? [.newCard] : [.addPhrasings, .replaceAnswer]
        case .fact, .style: [.append]
        }
    }

    /// Есть ли что записывать при этом действии.
    func hasContent(for action: CarryoverApplyAction) -> Bool {
        let questions = fields.questions.contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        let answer = !fields.answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let text = !fields.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        switch action {
        case .newCard: return questions && answer
        case .addPhrasings: return questions
        case .replaceAnswer: return answer
        case .append: return text
        }
    }
}

/// Перенос по одной сессии — хранится в `SessionRecord.carryover` (R-13).
public struct SessionCarryover: Codable, Equatable, Sendable {
    public enum Status: Codable, Equatable, Sendable {
        case idle
        /// Готово шагов `done` из `total`.
        case running(done: Int, total: Int)
        case done
        case failed(String)
    }

    public var status: Status = .idle
    /// Профиль, в который предлагается писать (R-10).
    public var targetProfileID: String?
    public var proposals: [CarryoverProposal] = []
    /// «Groq · gpt-oss-120b» — последняя ответившая модель.
    public var model: String?
    /// Без модели эмбеддингов повторы не искали: все предложения банка показаны как новые (R-06).
    public var dedupeUnavailable = false
    /// Ключи выполненных шагов генерации (`CarryoverPlanner.Step.key`): повтор после ошибки продолжает с остальных (R-12).
    public var completedSteps: [String] = []
    public var updatedAt = Date()

    public init() {}

    public func proposal(_ id: String) -> CarryoverProposal? { proposals.first { $0.id == id } }

    private func index(_ id: String) -> Int? { proposals.firstIndex { $0.id == id } }

    /// Предложения в порядке R-03: банк, факты, стиль; внутри вида — как сгенерированы.
    public var ordered: [CarryoverProposal] {
        proposals.enumerated().sorted { a, b in
            a.element.kind.order != b.element.kind.order ? a.element.kind.order < b.element.kind.order : a.offset < b.offset
        }.map(\.element)
    }

    /// Сохранённый `running` без работающей генерации — прерванный запуск (как у разбора).
    public func effectiveStatus(running: Bool) -> Status {
        if case .running = status, !running { return .failed(L10n.t("Генерация прервана")) }
        return status
    }

    // MARK: Автомат состояний (R-09, R-10)

    /// Можно ли принять предложение этим действием: ожидает, действие допустимо, есть что писать, нет заглушек.
    /// Для «добавить формулировки» ответ не пишется, поэтому его длина и заглушки в нём не мешают.
    public func canAccept(_ id: String, action: CarryoverApplyAction) -> Bool {
        guard let p = proposal(id) else { return false }
        return CarryoverValidator.blockReason(p, action: action) == nil
    }

    /// Правка полей ожидающего предложения; `needsEdit` пересчитывается, прошлая ошибка записи сбрасывается.
    @discardableResult
    public mutating func edit(_ id: String, fields: CarryoverProposal.Fields) -> Bool {
        guard let i = index(id), proposals[i].state == .pending else { return false }
        proposals[i].fields = fields
        proposals[i].needsEdit = CarryoverRules.needsEdit(kind: proposals[i].kind, fields: fields)
        proposals[i].error = nil
        return true
    }

    /// Запись удалась: предложение принято, запоминаем профиль и действие.
    @discardableResult
    public mutating func markAccepted(_ id: String, action: CarryoverApplyAction, profileID: String) -> Bool {
        guard canAccept(id, action: action), let i = index(id) else { return false }
        proposals[i].state = .accepted
        proposals[i].appliedProfileID = profileID
        proposals[i].appliedAction = action
        proposals[i].error = nil
        return true
    }

    /// Запись не удалась: предложение остаётся ожидающим с текстом ошибки.
    @discardableResult
    public mutating func markFailed(_ id: String, message: String) -> Bool {
        guard let i = index(id), proposals[i].state == .pending else { return false }
        proposals[i].error = message
        return true
    }

    @discardableResult
    public mutating func reject(_ id: String) -> Bool {
        guard let i = index(id), proposals[i].state == .pending else { return false }
        proposals[i].state = .rejected
        proposals[i].error = nil
        return true
    }

    /// Отклонённое можно вернуть; принятое — нет (его убирают вручную по метке источника).
    @discardableResult
    public mutating func restore(_ id: String) -> Bool {
        guard let i = index(id), proposals[i].state == .rejected else { return false }
        proposals[i].state = .pending
        return true
    }

    /// Смена профиля: у ожидающих предложений банка пересчитывается «дополнение или новая» по решениям для нового
    /// профиля; принятые остаются с профилем, куда записаны.
    public mutating func retarget(to profileID: String?, resolution: CarryoverMerge.Resolution) {
        targetProfileID = profileID
        dedupeUnavailable = resolution.unavailable
        // Отклонённые тоже: «Вернуть» после смены профиля не должен оживить решение для прежнего профиля.
        for i in proposals.indices where proposals[i].kind == .bank && proposals[i].state != .accepted {
            proposals[i].merge = resolution.merges[proposals[i].id]
            proposals[i].error = nil
        }
    }
}

/// Кого предлагать к переносу и в какой профиль (R-01, R-04, Q4).
public enum CarryoverSelection {
    /// Раздел есть у ИИ-собеседования с готовым разбором, где хотя бы к одному ответу есть комментарий (R-01).
    public static func isAvailable(_ record: SessionRecord) -> Bool {
        guard record.config?.type == .mock, record.review?.status == .done else { return false }
        return record.reviewableExchanges.contains { record.review?.comment(for: $0.id) != nil }
    }

    /// Обмены для карточек банка: есть ответ владельца и непустое «Лучше сказать»; порядок сессии; не больше 10 (Q4).
    /// У разбора нет оценки, поэтому порядок — порядок обменов.
    public static func candidates(_ record: SessionRecord) -> [SessionExchange] {
        guard let review = record.review else { return [] }
        let picked = record.reviewableExchanges.filter { exchange in
            !(review.comment(for: exchange.id)?.better.trimmingCharacters(in: .whitespacesAndNewlines) ?? "").isEmpty
        }
        return Array(picked.prefix(CarryoverRules.maxBank))
    }

    /// Запросы к модели — порциями по `ReviewPrompt.batchSize`, как разбор.
    public static func batches(_ exchanges: [SessionExchange]) -> [[SessionExchange]] {
        let size = ReviewPrompt.batchSize
        return stride(from: 0, to: exchanges.count, by: size).map { Array(exchanges[$0..<min($0 + size, exchanges.count)]) }
    }

    /// Целевой профиль по умолчанию: профиль сессии, если он ещё есть; иначе активный; иначе nil (R-10).
    public static func defaultTarget(sessionProfileID: String?, existing: [String], active: String?) -> String? {
        if let sessionProfileID, existing.contains(sessionProfileID) { return sessionProfileID }
        if let active, existing.contains(active) { return active }
        return nil
    }
}

/// Дубли: то же сходство и порог, что у поиска по базе (R-06, F-7).
public enum CarryoverMerge {
    public struct Resolution: Equatable, Sendable {
        /// id предложения → найденная карточка; нет записи — новая карточка.
        public var merges: [String: CarryoverMergeInfo]
        /// Предложения, повторяющие более раннее предложение той же сессии (в том числе переспрос после паузы).
        public var duplicates: [String]
        /// Нет эмбеддера или он не ответил: всё показывается как новое.
        public var unavailable: Bool

        public init(merges: [String: CarryoverMergeInfo] = [:], duplicates: [String] = [], unavailable: Bool = false) {
            self.merges = merges
            self.duplicates = duplicates
            self.unavailable = unavailable
        }
    }

    /// Карточка, на которую похож вопрос, если сходство не меньше порога.
    public static func info(for match: BankMatch) -> CarryoverMergeInfo? {
        guard let hit = match.matched else { return nil }
        return CarryoverMergeInfo(cardID: hit.card.id, score: hit.score, oldAnswer: hit.card.answer, oldStatus: hit.card.status)
    }

    /// Какие из векторов повторяют более ранний (по порядку) не повторяющийся вектор; векторы нормированы.
    public static func duplicateIndexes(_ vectors: [[Float]], threshold: Double) -> [Int] {
        var kept: [[Float]] = []
        var out: [Int] = []
        for (i, v) in vectors.enumerated() {
            if kept.contains(where: { Double($0.dot(v)) >= threshold }) { out.append(i) } else { kept.append(v) }
        }
        return out
    }

    /// Решения для ожидающих предложений банка по карточкам целевого профиля. Индекс строится только по карточкам с
    /// ответом, как у поиска на созвоне. Без `builder` (нет модели эмбеддингов) — всё новое и `unavailable`.
    public static func resolve(_ proposals: [CarryoverProposal], cards: [BankCard], builder: BankIndexBuilder?,
                               threshold: Double) -> Resolution {
        let bank = proposals.filter { $0.kind == .bank && $0.state != .accepted }
        guard let builder else { return Resolution(unavailable: true) }
        do {
            let index = try builder.build(cards.filter(\.hasAnswer))
            var vectors: [[Float]] = []
            for p in bank { vectors.append(try builder.embedQuery(p.fields.questions.first ?? "")) }
            let duplicateAt = Set(duplicateIndexes(vectors, threshold: threshold))
            var merges: [String: CarryoverMergeInfo] = [:]
            var duplicates: [String] = []
            for (i, p) in bank.enumerated() {
                if duplicateAt.contains(i) { duplicates.append(p.id); continue }
                if let info = info(for: index.match(vectors[i], threshold: threshold)) { merges[p.id] = info }
            }
            return Resolution(merges: merges, duplicates: duplicates, unavailable: false)
        } catch {
            return Resolution(unavailable: true)
        }
    }
}
