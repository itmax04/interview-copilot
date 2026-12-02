import Foundation

/// Запись принятого предложения в профиль — COPILOT-20 R-10, R-11. Читает ТЕКУЩИЙ файл (владелец мог править его после
/// генерации), меняет одну вещь и пишет обратно; файл, который не разбирается, не трогает.
public enum CarryoverWriter {
    /// Откуда предложение: метка источника в карточке и в заголовке блока (R-11).
    public struct Source: Equatable, Sendable {
        public var sessionID: String
        public var date: Date

        public init(sessionID: String, date: Date) {
            self.sessionID = sessionID
            self.date = date
        }

        /// `yyyy-MM-dd` по местному времени, как имя файла сессии.
        public var dateString: String { Self.formatter.string(from: date) }
        /// Единственное поле, которое переживает перезапись `questions.yaml` (F-6).
        public var tag: String { "mock:" + dateString }

        static let formatter: DateFormatter = {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "yyyy-MM-dd"
            return f
        }()
    }

    public enum Outcome: Equatable, Sendable {
        case cardAdded(String)
        case phrasingsAdded(String)
        case answerReplaced(String)
        case lineAdded
        /// Всё уже было в файле: повторное нажатие после сбоя ничего не дублирует.
        case unchanged
    }

    public enum Failure: Error, Equatable, CustomStringConvertible {
        /// Файл не разбирается — ничего не записано; внутри сообщение разбора.
        case unparsable(String)
        case unreadable(String)
        case cardMissing(String)
        /// Ответ карточки изменился после проверки дублей (или это карточка другого профиля с тем же id) — ничего не записано.
        case cardChanged(String)
        case nothingToWrite
        case notAllowed
        case writeFailed(String)

        public var description: String {
            switch self {
            case .unparsable(let m): L10n.f("Файл вопросов не разбирается, ничего не записано. %@", m)
            case .unreadable(let m): L10n.f("Не удалось прочитать файл: %@", m)
            case .cardMissing: L10n.t("Карточка, к которой относится предложение, уже удалена")
            case .cardChanged: L10n.t("Карточка в профиле изменилась после проверки дублей — смените профиль и верните обратно, чтобы пересчитать")
            case .nothingToWrite: L10n.t("Нечего записывать: заполните текст")
            case .notAllowed: L10n.t("Это действие недоступно для предложения")
            case .writeFailed(let m): L10n.f("Не удалось записать файл: %@", m)
            }
        }
    }

    /// Заголовок блока фактов и заметок. Часть данных профиля, не интерфейса: по нему владелец находит и удаляет блок.
    static let blockHeading = "## Из ИИ-собеседования"

    // MARK: Файл профиля

    /// Записывает одно принятое предложение выбранным действием. Побочный эффект — только файл профиля `profileID`.
    @discardableResult
    public static func apply(_ proposal: CarryoverProposal, action: CarryoverApplyAction, to profileID: String,
                             source: Source, library: ProfileLibrary) throws -> Outcome {
        guard proposal.allowedActions.contains(action) else { throw Failure.notAllowed }
        guard proposal.hasContent(for: action) else { throw Failure.nothingToWrite }
        switch proposal.kind {
        case .bank:
            let text = try readQuestions(library.questionsURL(profileID))
            let result = try applyBank(proposal, action: action, to: text, source: source)
            if let cards = result.cards {
                do { try library.writeQuestions(cards, of: profileID) } catch { throw Failure.writeFailed(error.localizedDescription) }
            }
            return result.outcome
        case .fact, .style:
            let doc: ProfileDocument = proposal.kind == .fact ? .facts : .instructions
            let current = try readDocument(library.directory(profileID).appendingPathComponent(doc.fileName))
            let result = appendLine(proposal.fields.text, to: current, source: source)
            if let text = result.text {
                do { try library.write(text, doc, of: profileID) } catch { throw Failure.writeFailed(error.localizedDescription) }
            }
            return result.outcome
        }
    }

    /// Текущее содержимое `questions.yaml`; нет файла — пустая база, прочее (права, кодировка) — ошибка.
    static func readQuestions(_ url: URL) throws -> String {
        guard FileManager.default.fileExists(atPath: url.path) else { return "" }
        do { return try String(contentsOf: url, encoding: .utf8) } catch { throw Failure.unreadable(error.localizedDescription) }
    }


    /// Текущее содержимое `stories.md` / `instructions.md`: нет файла — пусто; нечитаемый (кодировка, права) — ошибка, а не
    /// пустой текст, иначе запись блока заменила бы весь файл владельца.
    static func readDocument(_ url: URL) throws -> String { try readQuestions(url) }

    // MARK: Чистые функции

    /// Карточки после применения предложения к тексту `questions.yaml`; `cards == nil` — менять нечего.
    public static func applyBank(_ proposal: CarryoverProposal, action: CarryoverApplyAction, to yaml: String,
                                 source: Source) throws -> (cards: [BankCard]?, outcome: Outcome) {
        var cards: [BankCard]
        do { cards = try QuestionBankParser.parse(yaml) } catch {
            throw Failure.unparsable("\((error as? QuestionBankError)?.description ?? error.localizedDescription)")
        }
        let questions = cleanQuestions(proposal.fields.questions)
        let answer = proposal.fields.answer.trimmingCharacters(in: .whitespacesAndNewlines)
        let status: AnswerStatus = proposal.isEdited ? .own : .approved
        switch action {
        case .newCard:
            guard let first = questions.first else { throw Failure.nothingToWrite }
            if cards.contains(where: { $0.tags.contains(source.tag) && $0.questions.first == first && $0.answer == answer }) {
                return (nil, .unchanged)
            }
            let id = QuestionBankWriter.nextID(cards)
            cards.append(BankCard(id: id, questions: questions, answer: answer, tags: [source.tag], status: status, prepared: false))
            return (cards, .cardAdded(id))
        case .addPhrasings:
            guard let i = cards.firstIndex(where: { $0.id == proposal.merge?.cardID }) else {
                throw Failure.cardMissing(proposal.merge?.cardID ?? "")
            }
            guard cards[i].answer == proposal.merge?.oldAnswer else { throw Failure.cardChanged(cards[i].id) }
            var known = Set(cards[i].questions.map(normalized))
            let added = questions.filter { known.insert(normalized($0)).inserted }
            let tagged = !cards[i].tags.contains(source.tag)
            guard !added.isEmpty || tagged else { return (nil, .unchanged) }
            cards[i].questions += added
            if tagged { cards[i].tags.append(source.tag) }
            return (cards, added.isEmpty ? .unchanged : .phrasingsAdded(cards[i].id))
        case .replaceAnswer:
            guard let i = cards.firstIndex(where: { $0.id == proposal.merge?.cardID }) else {
                throw Failure.cardMissing(proposal.merge?.cardID ?? "")
            }
            guard cards[i].answer == proposal.merge?.oldAnswer else { throw Failure.cardChanged(cards[i].id) }
            if cards[i].answer == answer { return (nil, .unchanged) }
            cards[i].answer = answer
            cards[i].status = status
            if !cards[i].tags.contains(source.tag) { cards[i].tags.append(source.tag) }
            return (cards, .answerReplaced(cards[i].id))
        case .append:
            throw Failure.notAllowed
        }
    }

    /// Текст файла после добавления строки в блок этой сессии; `text == nil` — строка уже есть. Блок —
    /// `## Из ИИ-собеседования <дата> [mock:<id сессии>]` и строки `- …` до следующего заголовка; второй принятый пункт
    /// той же сессии продолжает тот же блок. Остальной текст файла не меняется.
    public static func appendLine(_ line: String, to document: String, source: Source) -> (text: String?, outcome: Outcome) {
        let item = stripBullet(singleLine(line))
        guard !item.isEmpty else { return (nil, .unchanged) }
        let marker = "[mock:\(source.sessionID)]"
        let bullet = "- " + item
        var lines = document.components(separatedBy: "\n")
        if let start = lines.firstIndex(where: { $0.hasPrefix(blockHeading) && $0.contains(marker) }) {
            var end = start + 1
            while end < lines.count, !lines[end].hasPrefix("#") { end += 1 }
            if lines[(start + 1)..<end].contains(where: { normalized(stripBullet($0)) == normalized(item) }) { return (nil, .unchanged) }
            var insertAt = end
            while insertAt > start + 1, lines[insertAt - 1].trimmingCharacters(in: .whitespaces).isEmpty { insertAt -= 1 }
            lines.insert(bullet, at: insertAt)
            return (lines.joined(separator: "\n"), .lineAdded)
        }
        var text = document
        if !text.isEmpty {
            if !text.hasSuffix("\n") { text += "\n" }
            if !text.hasSuffix("\n\n") { text += "\n" }
        }
        text += "\(blockHeading) \(source.dateString) \(marker)\n\(bullet)\n"
        return (text, .lineAdded)
    }

    // MARK: Мелочи

    static func cleanQuestions(_ questions: [String]) -> [String] {
        var seen = Set<String>()
        return questions.map { singleLine($0) }.filter { !$0.isEmpty && seen.insert(normalized($0)).inserted }
    }

    /// Одна строка: пробельные символы и переводы строк схлопнуты.
    static func singleLine(_ s: String) -> String {
        PlainText.printable(s).split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    static func stripBullet(_ s: String) -> String {
        let t = s.trimmingCharacters(in: .whitespaces)
        return t.hasPrefix("- ") ? String(t.dropFirst(2)) : t
    }

    /// Для сравнения: без регистра и лишних пробелов.
    static func normalized(_ s: String) -> String { singleLine(s).lowercased() }
}
