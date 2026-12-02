import Foundation

// COPILOT-20 P-03: проверка черновиков модели (R-05, R-07, R-08), защита «Принять» и шаги генерации (R-12, AC-09).

/// Проверка того, что модель вернула, до показа владельцу. Чистая функция: ни модели, ни диска.
public enum CarryoverValidator {
    /// Чем проверяем: обмены сессии, профиль и общие инструкции владельца.
    public struct Context: Sendable {
        public var exchanges: [SessionExchange]
        public var profile: Profile?
        public var general: String

        public init(exchanges: [SessionExchange], profile: Profile?, general: String = "") {
            self.exchanges = exchanges
            self.profile = profile
            self.general = general
        }

        func exchange(_ id: Int) -> SessionExchange? { exchanges.first { $0.id == id } }
    }

    public struct Outcome: Equatable, Sendable {
        public var proposals: [CarryoverProposal]
        /// Сколько черновиков отброшено (в журнал — числом, без текста, R-16).
        public var dropped: Int
    }

    // MARK: Текст

    /// Последовательности цифр в тексте.
    public static func digitRuns(_ text: String) -> Set<String> {
        var runs = Set<String>()
        var current = ""
        for ch in text {
            if ch.isASCII, ch.isNumber { current.append(ch) } else if !current.isEmpty { runs.insert(current); current = "" }
        }
        if !current.isEmpty { runs.insert(current) }
        return runs
    }

    /// Каждая последовательность цифр текста есть в одном из источников (R-05a).
    public static func isGrounded(_ text: String, in sources: [String]) -> Bool {
        let allowed = sources.reduce(into: Set<String>()) { $0.formUnion(digitRuns($1)) }
        return digitRuns(text).isSubset(of: allowed)
    }

    /// Сравнение «по смыслу букв»: без регистра, знаков и повторных пробелов.
    public static func normalize(_ text: String) -> String {
        let letters = text.lowercased().unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : " " }
        return String(letters).split(separator: " ").joined(separator: " ")
    }

    /// Текст уже есть в источнике (нормализованное вхождение).
    static func occurs(_ text: String, in sources: [String]) -> Bool {
        let n = normalize(text)
        guard !n.isEmpty else { return false }
        return sources.contains { normalize($0).contains(n) }
    }

    // MARK: Карточки банка

    /// Карточки банка из черновиков: чужой обмен, пустой или выдуманный (цифры) ответ отбрасываются; первая формулировка —
    /// вопрос как задан (R-04); заглушки и длина ответа → `needsEdit` (R-05b). Идентификатор — `b<id обмена>`.
    public static func bank(_ drafts: [CarryoverPrompt.BankDraft], context: Context) -> Outcome {
        var out: [CarryoverProposal] = []
        var seen = Set<String>()
        var dropped = 0
        let profileTexts = [context.profile?.resume, context.profile?.stories, context.profile?.job].compactMap { $0 }
        for draft in drafts {
            guard out.count < CarryoverRules.maxBank, let exchange = context.exchange(draft.exchangeID) else { dropped += 1; continue }
            let question = exchange.question.trimmingCharacters(in: .whitespacesAndNewlines)
            let answer = draft.answer.trimmingCharacters(in: .whitespacesAndNewlines)
            let sources = [exchange.answerText, exchange.question] + profileTexts
            guard !question.isEmpty, !answer.isEmpty, isGrounded(answer, in: sources), seen.insert(normalize(answer)).inserted else {
                dropped += 1
                continue
            }
            // Формулировки: до 2, без повторов вопроса; с выдуманной цифрой — выбрасывается сама формулировка.
            var questions = [question]
            for phrasing in draft.phrasings where questions.count <= CarryoverPrompt.maxPhrasings {
                let p = phrasing.trimmingCharacters(in: .whitespacesAndNewlines)
                if !p.isEmpty, isGrounded(p, in: [exchange.question]), !questions.contains(where: { normalize($0) == normalize(p) }) {
                    questions.append(p)
                }
            }
            out.append(CarryoverProposal(id: "b\(exchange.id)", kind: .bank, exchangeID: exchange.id,
                                         fields: .init(questions: questions, answer: answer)))
        }
        return Outcome(proposals: out, dropped: dropped)
    }

    // MARK: Факты и заметки о стиле

    /// Факты и заметки: лимиты 8 × 300 и 5 × 160; факт — только из ответа указанного обмена, без выдуманных цифр, не
    /// повторяющий `stories`/`resume`; заметка — не повторяющая инструкции; точные дубли отбрасываются. Идентификаторы
    /// `f<n>` и `s<n>`; у заметки обмена нет (`exchangeID` 0).
    public static func factsStyle(_ draft: CarryoverPrompt.FactsStyleDraft, context: Context) -> Outcome {
        var out: [CarryoverProposal] = []
        var dropped = 0
        let known = [context.profile?.stories, context.profile?.resume].compactMap { $0 }
        var seenFacts = Set<String>()
        for fact in draft.facts {
            let text = fact.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard out.count < CarryoverRules.maxFacts, let id = fact.exchangeID, let exchange = context.exchange(id),
                  !text.isEmpty, text.count <= CarryoverRules.maxFactLength,
                  isGrounded(text, in: [exchange.answerText, exchange.question] + known),
                  !occurs(text, in: known), seenFacts.insert(normalize(text)).inserted else { dropped += 1; continue }
            out.append(CarryoverProposal(id: "f\(out.count + 1)", kind: .fact, exchangeID: id, fields: .init(text: text)))
        }
        let instructions = [context.profile?.instructions, context.general].compactMap { $0 }
        var seenStyle = Set<String>()
        var styleCount = 0
        for note in draft.style {
            let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
            guard styleCount < CarryoverRules.maxStyle, !text.isEmpty, text.count <= CarryoverRules.maxStyleLength,
                  isGrounded(text, in: instructions + context.exchanges.flatMap { [$0.answerText, $0.question] }),
                  !occurs(text, in: instructions), seenStyle.insert(normalize(text)).inserted else { dropped += 1; continue }
            styleCount += 1
            out.append(CarryoverProposal(id: "s\(styleCount)", kind: .style, exchangeID: 0, fields: .init(text: text)))
        }
        return Outcome(proposals: out, dropped: dropped)
    }

    // MARK: Защита «Принять»

    /// Почему предложение нельзя принять этим действием; nil — можно (R-05, R-09). Единый источник для UI и контроллера.
    public enum BlockReason: Equatable, Sendable {
        case notPending
        case actionNotAllowed
        case nothingToWrite
        case placeholder
        case answerLength
    }

    public static func blockReason(_ p: CarryoverProposal, action: CarryoverApplyAction) -> BlockReason? {
        guard p.state == .pending else { return .notPending }
        guard p.allowedActions.contains(action) else { return .actionNotAllowed }
        guard p.hasContent(for: action) else { return .nothingToWrite }
        switch action {
        case .addPhrasings:
            // Ответ не пишется: его длина и заглушки в нём не мешают, формулировки — мешают.
            return CarryoverRules.hasPlaceholder(p.fields.questions.joined(separator: " ")) ? .placeholder : nil
        case .newCard, .replaceAnswer:
            if CarryoverRules.hasPlaceholder(p.fields.questions.joined(separator: " ")) || CarryoverRules.hasPlaceholder(p.fields.answer) {
                return .placeholder
            }
            return p.needsEdit ? .answerLength : nil
        case .append:
            return p.needsEdit ? .placeholder : nil
        }
    }
}

/// Шаги генерации (R-12, AC-09): порции банка по `ReviewPrompt.batchSize`, затем один запрос фактов и стиля. Повтор после
/// ошибки продолжает с невыполненных шагов.
public enum CarryoverPlanner {
    public struct Step: Equatable, Sendable {
        public enum Kind: Equatable, Sendable {
            case bank([Int])
            case factsStyle
        }

        public var kind: Kind

        /// Ключ шага в `SessionCarryover.completedSteps`: порция — по номерам обменов, поэтому не зависит от порядка.
        public var key: String {
            switch kind {
            case .bank(let ids): "bank:" + ids.map(String.init).joined(separator: ",")
            case .factsStyle: "facts"
            }
        }
    }

    /// Все шаги по записи: порции карточек (если есть кандидаты) и факты со стилем (если есть ответы владельца).
    public static func steps(_ record: SessionRecord) -> [Step] {
        var out = CarryoverSelection.batches(CarryoverSelection.candidates(record)).map { Step(kind: .bank($0.map(\.id))) }
        if !record.reviewableExchanges.isEmpty { out.append(Step(kind: .factsStyle)) }
        return out
    }

    /// Невыполненные шаги в порядке выполнения.
    public static func pending(_ record: SessionRecord) -> [Step] {
        let done = Set(record.carryover?.completedSteps ?? [])
        return steps(record).filter { !done.contains($0.key) }
    }
}

extension SessionCarryover {
    /// Шаг выполнен: предложения добавлены (без повторов по id), ключ шага запомнен. Готовые шаги не теряются при ошибке.
    public mutating func complete(_ step: CarryoverPlanner.Step, adding proposals: [CarryoverProposal], model: String?) {
        for p in proposals where !self.proposals.contains(where: { $0.id == p.id }) { self.proposals.append(p) }
        if !completedSteps.contains(step.key) { completedSteps.append(step.key) }
        if let model { self.model = model }
        updatedAt = Date()
    }
}
