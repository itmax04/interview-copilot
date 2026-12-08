import Foundation
import Yams

/// Откуда ответ карточки (COPILOT-08 R-07, R-08).
public enum AnswerStatus: String, Codable, Sendable, CaseIterable {
    /// Ответа ещё нет: вопрос ждёт черновика.
    case none
    /// Ответ владельца — подготовка его никогда не перезаписывает.
    case own
    /// Черновик модели, ещё не просмотрен владельцем.
    case draft
    /// Черновик, подтверждённый владельцем.
    case approved

    public var title: String {
        switch self {
        case .none: L10n.t("нет ответа")
        case .own: L10n.t("ваш")
        case .draft: L10n.t("черновик")
        case .approved: L10n.t("подтверждён")
        }
    }
}

/// Карточка базы — R-06; статус ответа и подготовленные формулировки — COPILOT-08.
/// `questions[0]` — формулировка владельца, остальные — его или подготовленные моделью (uk/ru/en).
public struct BankCard: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var questions: [String]
    public var answer: String
    public var tags: [String]
    public var status: AnswerStatus
    /// Формулировки на трёх языках уже подготовлены (R-08): «Подготовить» их не повторяет.
    public var prepared: Bool

    public init(id: String, questions: [String], answer: String, tags: [String] = [], status: AnswerStatus? = nil,
                prepared: Bool = false) {
        self.id = id
        self.questions = questions
        self.answer = answer
        self.tags = tags
        self.status = status ?? (answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? .none : .own)
        self.prepared = prepared
    }

    /// Есть ответ, на который можно опереться (свой, черновик или подтверждённый).
    public var hasAnswer: Bool { !answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// Чипы S/T/A/R (R-16).
    public var isSTAR: Bool { tags.contains { $0.uppercased() == "STAR" } }
}

/// Ошибка разбора `questions.yaml` с номером строки — для сообщения «База вопросов: ошибка в строке N» (S-10).
public struct QuestionBankError: Error, Equatable, CustomStringConvertible {
    public var line: Int?
    public var message: String

    public var description: String {
        if let line { return L10n.f("База вопросов: ошибка в строке %lld: %@", line, message) }
        return L10n.f("База вопросов: %@", message)
    }
}

/// Разбор и валидация `questions.yaml`: уникальный id `[a-z0-9-]`, ≥ 1 вопрос, непустой ответ (R-06).
public enum QuestionBankParser {
    public static func parse(_ yaml: String) throws -> [BankCard] {
        let node: Node?
        do {
            node = try Yams.compose(yaml: yaml)
        } catch let error as YamlError {
            throw QuestionBankError(line: Self.line(of: error), message: Self.short(error))
        }
        guard let node else { return [] }
        guard let items = node.sequence else {
            throw QuestionBankError(line: node.mark?.line ?? 1, message: L10n.t("ожидается список карточек (- id: …)"))
        }
        var cards: [BankCard] = []
        var seen: [String: Int] = [:]
        for item in items {
            let line = item.mark?.line ?? 0 // Yams: строки с 1
            guard let map = item.mapping else {
                throw QuestionBankError(line: line, message: L10n.t("карточка должна быть словарём с полями id, questions, answer"))
            }
            guard let id = map["id"]?.string?.trimmingCharacters(in: .whitespaces), !id.isEmpty else {
                throw QuestionBankError(line: line, message: L10n.t("нет поля id"))
            }
            guard id.range(of: "^[a-z0-9-]+$", options: .regularExpression) != nil else {
                throw QuestionBankError(line: line, message: L10n.f("id «%@» — только строчные латинские буквы, цифры и дефис", "\(id)"))
            }
            if let first = seen[id] {
                throw QuestionBankError(line: line, message: L10n.f("повтор id «%@» (первое в строке %@)", "\(id)", "\(first)"))
            }
            seen[id] = line
            let questions: [String]
            if let seq = map["questions"]?.sequence {
                questions = seq.compactMap { $0.string?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            } else if let single = map["questions"]?.string {
                questions = [single.trimmingCharacters(in: .whitespacesAndNewlines)].filter { !$0.isEmpty }
            } else {
                questions = []
            }
            guard !questions.isEmpty else {
                throw QuestionBankError(line: line, message: L10n.f("в карточке «%@» нет ни одного вопроса", "\(id)"))
            }
            // COPILOT-08 R-07: вопрос без ответа — правильная карточка (ждёт черновика), в поиск она не идёт.
            let answer = (map["answer"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let tags = map["tags"]?.sequence?.compactMap(\.string) ?? []
            let status = map["status"]?.string.flatMap(AnswerStatus.init(rawValue:))
            let prepared = map["prepared"]?.bool ?? false
            var card = BankCard(id: id, questions: questions, answer: answer, tags: tags, status: status, prepared: prepared)
            if !card.hasAnswer { card.status = .none } else if card.status == .none { card.status = .own }
            cards.append(card)
        }
        return cards
    }

    public static func load(_ url: URL) throws -> [BankCard] {
        let text: String
        do { text = try String(contentsOf: url, encoding: .utf8) } catch {
            throw QuestionBankError(line: nil, message: L10n.f("не удалось прочитать %@: %@", "\(url.lastPathComponent)", "\(error.localizedDescription)"))
        }
        return try parse(text)
    }

    static func line(of error: YamlError) -> Int? {
        switch error {
        case .scanner(_, _, let mark, _), .parser(_, _, let mark, _), .composer(_, _, let mark, _):
            return mark.line
        default:
            return nil
        }
    }

    static func short(_ error: YamlError) -> String {
        switch error {
        case .scanner(_, let problem, _, _), .parser(_, let problem, _, _), .composer(_, let problem, _, _):
            return problem
        default:
            return "\(error)"
        }
    }
}

/// Запись `questions.yaml` (COPILOT-08 R-07): формат тот же, что читает `QuestionBankParser`; ответы — блоком `|`.
public enum QuestionBankWriter {
    public static let header = "# Вопросы профиля (COPILOT-08). Правится в окне «Профиль» → «Вопросы» или здесь.\n"
        + "# status: own — ваш ответ, draft — черновик модели, approved — подтверждённый черновик, none — без ответа.\n"

    public static func yaml(_ cards: [BankCard]) -> String {
        guard !cards.isEmpty else { return header + "[]\n" }
        var out = header
        for c in cards {
            // Вопрос, пустой после очистки, записался бы как "" — разбор его отбрасывает, а карточка без вопросов делает
            // весь файл нечитаемым; такие вопросы (и карточку без вопросов) не пишем (COPILOT-13).
            let questions = c.questions.filter { !PlainText.printable($0).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            guard !questions.isEmpty else { continue }
            out += "- id: \(c.id)\n"
            out += "  status: \(c.status.rawValue)\n"
            if c.prepared { out += "  prepared: true\n" }
            if !c.tags.isEmpty { out += "  tags: [\(c.tags.map(quote).joined(separator: ", "))]\n" }
            out += "  questions:\n"
            for q in questions { out += "    - \(quote(q))\n" }
            // Ответ — блоком «|»: разрыв строки Unicode (вставка из Pages, Word) или управляющий символ внутри него
            // делал весь файл нечитаемым — «ошибка в строке N» вместо базы (COPILOT-13).
            let answer = PlainText.printable(c.answer).trimmingCharacters(in: .whitespacesAndNewlines)
            if answer.isEmpty {
                out += "  answer: \"\"\n"
            } else {
                out += "  answer: |\n"
                for line in answer.components(separatedBy: "\n") { out += line.isEmpty ? "\n" : "    \(line)\n" }
            }
            out += "\n"
        }
        return out
    }

    /// Строка YAML в двойных кавычках (экранирование совместимо с JSON).
    static func quote(_ s: String) -> String {
        let one = PlainText.printable(s).replacingOccurrences(of: "\n", with: " ")
        let data = (try? JSONSerialization.data(withJSONObject: [one], options: [.withoutEscapingSlashes])) ?? Data()
        let json = String(decoding: data, as: UTF8.self)
        return String(json.dropFirst().dropLast())
    }

    /// Свободный id карточки: q-1, q-2…
    public static func nextID(_ cards: [BankCard]) -> String {
        let used = Set(cards.map(\.id))
        var n = cards.count + 1
        while used.contains("q-\(n)") { n += 1 }
        return "q-\(n)"
    }
}

/// Живой словарь текущей сессии (COPILOT-28 R-04): хранит предмет/дисциплину звонка и последние чисто восстановленные темы вопросов,
/// чтобы облачный и локальный STT на лету подхватывал новые разделы (например, переход от материального права к процессуальному).
public final class LiveSessionVocabulary: @unchecked Sendable {
    private let lock = NSLock()
    private var subject: String = ""
    private var topics: [String] = []
    public static let maxTopics = 14

    public init() {}

    public func reset(subject: String = "") {
        let clean = Self.cleanPhrase(subject)
        lock.withLock {
            self.subject = clean
            self.topics.removeAll()
        }
    }

    public func setSubject(_ subject: String) {
        let clean = Self.cleanPhrase(subject)
        lock.withLock { self.subject = clean }
    }

    public func recordTopic(_ rawTopic: String) {
        let clean = Self.cleanPhrase(rawTopic)
        guard clean.count >= 3 else { return }
        let clipped = clean.count > 90 ? String(clean.prefix(90)).trimmingCharacters(in: .whitespacesAndNewlines) : clean
        let lower = clipped.lowercased()
        lock.withLock {
            topics.removeAll { $0.lowercased() == lower }
            topics.append(clipped)
            if topics.count > Self.maxTopics {
                topics.removeFirst(topics.count - Self.maxTopics)
            }
        }
    }

    public func snapshot() -> (subject: String, recentTopics: [String]) {
        lock.withLock { (subject, topics) }
    }

    private static func cleanPhrase(_ s: String) -> String {
        s.replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Подсказка для распознавания речи из базы, материалов, предмета сессии и живых тем разговора: предметные термины
/// на нужном языке (кириллица) и технические IT-термины (латиница), не длиннее `limit` символов (COPILOT-28 R-04).
public enum RecognitionVocabulary {
    private static let conversationalStopwords: Set<String> = [
        "розкажіть", "будь", "ласка", "знаєте", "таке", "такі", "бувають", "охарактеризуйте", "поясніть", "назвіть",
        "який", "яких", "якою", "якої", "яким", "які", "чого", "чому", "коли", "можна", "треба", "між", "про", "для",
        "расскажите", "пожалуйста", "знаете", "такое", "бывают", "объясните", "назовите", "какой", "какие", "каких",
        "между", "этого", "этом", "також", "также", "можуть", "могут", "може", "может", "бути", "быть", "інших", "інші",
        "tell", "about", "yourself", "what", "which", "explain", "describe", "how", "does", "work", "works", "difference",
    ]

    public static func prompt(cards: [BankCard],
                              materials: [String] = [],
                              extraTexts: [String] = [],
                              sessionSubject: String = "",
                              recentTopics: [String] = [],
                              language: String,
                              limit: Int = 360) -> String {
        func lang(_ q: String) -> String {
            if q.range(of: "[іїєґІЇЄҐ]", options: .regularExpression) != nil { return "uk" }
            if q.range(of: "[а-яА-ЯёЁ]", options: .regularExpression) != nil { return "ru" }
            return "en"
        }
        let cleanSubject = sessionSubject.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanTopics = recentTopics.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }

        var matchedQuestions: [String] = []
        for card in cards {
            if let q = card.questions.first(where: { lang($0) == language }) ?? card.questions.first {
                if lang(q) == language { matchedQuestions.append(q) }
            }
        }

        // Компактные банки (≤ 4 карточек без темы/сессии) или узкий лимит — сохраняем полные формулировки вопросов.
        if cleanSubject.isEmpty && cleanTopics.isEmpty && (matchedQuestions.count <= 4 || limit <= 120) {
            var out = ""
            for q in matchedQuestions {
                let next = out.isEmpty ? q : out + " " + q
                if next.count > limit { return out }
                out = next
            }
            let terms = keywords(cards: cards, materials: materials, extraTexts: extraTexts, language: language, maxCount: 60)
            for term in terms {
                if out.localizedCaseInsensitiveContains(term) { continue }
                let next = out.isEmpty ? term : out + ", " + term
                if next.count > limit { break }
                out = next
            }
            return out
        }

        // Полноразмерный банк (до 90+ карточек) и/или активный предмет сессии:
        // 1) предмет сессии и последние восстановленные темы (в начале промпта),
        // 2) уникальные редкие предметные термины со ВСЕХ карточек банка (без обрезки на 4-й карточке),
        // 3) ключевые термины из конспектов/материалов и латинские технические термины.
        var out = ""
        var seen = Set<String>()
        func appendItem(_ raw: String) -> Bool {
            let item = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !item.isEmpty else { return true }
            let lower = item.lowercased()
            if seen.contains(lower) || out.localizedCaseInsensitiveContains(item) { return true }
            let next = out.isEmpty ? item : out + ", " + item
            if next.count > limit { return false }
            out = next
            seen.insert(lower)
            for tok in tokenizeDomainWords(item, language: language) { seen.insert(tok.lowercased()) }
            return true
        }

        if !cleanSubject.isEmpty {
            let clipped = cleanSubject.count > min(140, limit) ? String(cleanSubject.prefix(min(140, limit))) : cleanSubject
            _ = appendItem(clipped)
        }
        for topic in cleanTopics.reversed().prefix(8) {
            let clipped = topic.count > 80 ? String(topic.prefix(80)) : topic
            if !appendItem(clipped) { break }
        }

        // Собираем предметные слова по каждой карточке и их документную частоту (df), чтобы сначала гарантированно
        // взять редкие сигнатурные термины из КАЖДОЙ карточки от #1 до #N (например, карточка №85 из 90).
        var perCardWords: [[String]] = []
        var docFreq: [String: Int] = [:]
        for card in cards {
            let sourceQuestions = card.questions.filter { lang($0) == language }
            let texts = sourceQuestions.isEmpty ? card.questions : sourceQuestions
            let answerLead = String(card.answer.prefix(160))
            var cardUnique: [String] = []
            var cardSeen = Set<String>()
            for t in texts + [answerLead] {
                for w in tokenizeDomainWords(t, language: language) {
                    let k = w.lowercased()
                    if cardSeen.insert(k).inserted {
                        cardUnique.append(w)
                        docFreq[k, default: 0] += 1
                    }
                }
            }
            if !cardUnique.isEmpty { perCardWords.append(cardUnique) }
        }
        // Сортируем слова внутри каждой карточки: самые редкие в банке и самые длинные (термины) — первыми.
        let rankedPerCard: [[String]] = perCardWords.map { words in
            words.sorted { a, b in
                let dfa = docFreq[a.lowercased(), default: 99]
                let dfb = docFreq[b.lowercased(), default: 99]
                if dfa != dfb { return dfa < dfb }
                return a.count > b.count
            }
        }
        // Раунд-робин по всем карточкам (проход 1 — по 1 сигнатурному термину с каждой карточки, проход 2 — по второму и т.д.).
        var stopped = false
        for pass in 0..<4 where !stopped {
            var addedInPass = false
            for words in rankedPerCard {
                guard pass < words.count else { continue }
                // Ищем следующее ещё не добавленное слово этой карточки.
                if let candidate = words.dropFirst(pass).first(where: { !seen.contains($0.lowercased()) }) {
                    addedInPass = true
                    if !appendItem(candidate) { stopped = true; break }
                }
            }
            if !addedInPass { break }
        }

        if !stopped {
            let terms = keywords(cards: cards, materials: materials, extraTexts: extraTexts,
                                 sessionSubject: cleanSubject, recentTopics: cleanTopics,
                                 language: language, maxCount: 90)
            for term in terms {
                if !appendItem(term) { break }
            }
        }
        return out
    }

    private static func tokenizeDomainWords(_ text: String, language: String) -> [String] {
        var result: [String] = []
        var current = ""
        func flush() {
            defer { current = "" }
            let trimmed = current.trimmingCharacters(in: CharacterSet(charactersIn: "-–—"))
            guard trimmed.count >= 4, trimmed.count <= 34 else { return }
            let lower = trimmed.lowercased()
            guard !conversationalStopwords.contains(lower) else { return }
            if language == "en" {
                guard lower.unicodeScalars.allSatisfy({ ($0.value >= 0x61 && $0.value <= 0x7A) || $0 == "-" }) else { return }
            } else {
                let hasCyr = lower.unicodeScalars.contains(where: { $0.value >= 0x0400 && $0.value <= 0x04FF })
                let hasLat = lower.unicodeScalars.allSatisfy({ ($0.value >= 0x61 && $0.value <= 0x7A) || $0 == "-" })
                guard hasCyr || hasLat else { return }
            }
            result.append(trimmed)
        }
        for ch in text {
            if ch.isLetter || ch == "-" {
                current.append(ch)
            } else if !current.isEmpty {
                flush()
            }
        }
        if !current.isEmpty { flush() }
        return result
    }

    /// Список ключевых терминов профиля (для Deepgram `keyterm`, Speechmatics `additional_vocab` и Whisper `initial_prompt`).
    public static func keywords(cards: [BankCard], materials: [String] = [], extraTexts: [String] = [],
                                sessionSubject: String = "", recentTopics: [String] = [],
                                language: String, maxCount: Int = 60) -> [String] {
        var combined: [String] = []
        var seen = Set<String>()
        func appendUnique(_ term: String) {
            let clean = term.trimmingCharacters(in: .whitespacesAndNewlines)
            guard clean.count >= 2, clean.count <= 45 else { return }
            let key = clean.lowercased()
            if seen.insert(key).inserted { combined.append(clean) }
        }
        if !sessionSubject.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            appendUnique(sessionSubject)
            for w in tokenizeDomainWords(sessionSubject, language: language) { appendUnique(w) }
        }
        for topic in recentTopics.reversed().prefix(8) {
            appendUnique(topic)
            for w in tokenizeDomainWords(topic, language: language) { appendUnique(w) }
        }
        var allSources: [String] = [sessionSubject]
        allSources.append(contentsOf: recentTopics)
        allSources.append(contentsOf: extraTexts)
        allSources.append(contentsOf: materials)
        for card in cards {
            allSources.append(contentsOf: card.questions)
            allSources.append(card.answer)
        }
        let asciiPrompt = VocabularyPrompt.build(texts: allSources)
        if !asciiPrompt.isEmpty {
            for item in asciiPrompt.components(separatedBy: ", ") { appendUnique(item) }
        }
        var matSources: [String] = []
        matSources.append(contentsOf: materials)
        matSources.append(contentsOf: extraTexts)
        for term in topMaterialTerms(materials: matSources, language: language, maxTerms: maxCount) {
            appendUnique(term)
            if combined.count >= maxCount { break }
        }
        return Array(combined.prefix(maxCount))
    }

    /// Частые предметные слова (≥ 4 букв) из загруженных материалов профиля для подсказки STT.
    static func topMaterialTerms(materials: [String], language: String, maxTerms: Int = 45) -> [String] {
        let stop: Set<String> = [
            "також", "можуть", "може", "бути", "який", "яких", "якою", "якої", "яким", "якщо", "вони", "його",
            "вона", "воно", "інших", "інші", "цього", "цьому", "цих", "через", "після", "перед", "понад",
            "также", "могут", "может", "быть", "который", "которых", "которой", "которую", "если", "этого",
            "этом", "этих", "через", "после", "перед", "между", "более", "менее", "только", "чтобы",
            "which", "their", "there", "these", "those", "about", "where", "would", "could", "should",
        ]
        var counts: [String: Int] = [:]
        var display: [String: String] = [:]
        for text in materials {
            // Собираем слова (включая дефисные термины вроде «фінансово-правові»).
            var current = ""
            func flush() {
                defer { current = "" }
                let trimmed = current.trimmingCharacters(in: CharacterSet(charactersIn: "-–—"))
                guard trimmed.count >= 4, trimmed.count <= 32 else { return }
                let lower = trimmed.lowercased()
                guard !stop.contains(lower) else { return }
                if language == "en" {
                    guard lower.unicodeScalars.allSatisfy({ ($0.value >= 0x61 && $0.value <= 0x7A) || $0 == "-" }) else { return }
                } else {
                    guard lower.unicodeScalars.contains(where: { $0.value >= 0x0400 && $0.value <= 0x04FF }) else { return }
                }
                counts[lower, default: 0] += 1
                if display[lower] == nil { display[lower] = lower }
            }
            for ch in text {
                if ch.isLetter || ch == "-" {
                    current.append(ch)
                } else if !current.isEmpty {
                    flush()
                }
            }
            if !current.isEmpty { flush() }
        }
        return counts
            .filter { $0.value >= 2 }
            .sorted { a, b in
                if a.value != b.value { return a.value > b.value }
                return a.key.count > b.key.count
            }
            .prefix(maxTerms)
            .compactMap { display[$0.key] }
    }
}
