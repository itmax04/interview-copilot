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
    /// Термины сессии из мастера (COPILOT-32 R-17).
    private var terms: [String] = []
    public static let maxTopics = 14

    public init() {}

    public func reset(subject: String = "", terms: [String] = []) {
        let clean = Self.cleanPhrase(subject)
        lock.withLock {
            self.subject = clean
            self.terms = terms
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

    public func snapshot() -> (subject: String, recentTopics: [String], terms: [String]) {
        lock.withLock { (subject, topics, terms) }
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

    /// COPILOT-42 R-06: Cyrillic IT terms Whisper turns into English sound-alikes or non-words (live: «кешування» →
    /// «Cash One»). For the `it` policy of `copilot-eval stt-prompt`; the app sends them only if that measure allows.
    public static let cyrillicITTerms: [String: [String]] = [
        "uk": ["кешування", "інкапсуляція", "серіалізація", "багатопотоковість", "поліморфізм", "наслідування",
               "ідемпотентність", "транзакція", "реплікація", "шардування", "рефакторинг", "асинхронність"],
        "ru": ["кэширование", "инкапсуляция", "сериализация", "многопоточность", "полиморфизм", "наследование",
               "идемпотентность", "транзакция", "репликация", "шардирование", "рефакторинг", "асинхронность"],
    ]

    /// COPILOT-29 R-05: потолок prompt для Whisper в байтах UTF-8 (< 195 токенов, 0 ошибок HTTP 400 у Groq).
    public static let maxPromptUTF8Bytes = 420

    /// Подписи предложений prompt на языке сессии.
    struct Phrasebook {
        let previous: String
        let subject: String
        let terms: String
        let and: String

        static func of(_ language: String) -> Phrasebook {
            switch language {
            case "uk": Phrasebook(previous: "Попереднє питання: ", subject: "Предмет: ", terms: "Ключові терміни: ", and: " та ")
            case "ru": Phrasebook(previous: "Предыдущий вопрос: ", subject: "Предмет: ", terms: "Ключевые термины: ", and: " и ")
            default: Phrasebook(previous: "Previous question: ", subject: "Subject: ", terms: "Key terms: ", and: " and ")
            }
        }
    }

    /// Подсказка распознаванию. Whisper читает `prompt` как предыдущий текст расшифровки и копирует его стиль, поэтому
    /// (COPILOT-29 R-05) это 1–3 коротких связных предложения, а не рваный список слов: последний восстановленный вопрос
    /// сессии как предыдущая реплика (для коротких продолжений «А друга?»), предмет сессии и целые словосочетания карточек.
    /// Не длиннее `limit` символов и `maxUTF8Bytes` байт UTF-8.
    public static func prompt(cards: [BankCard],
                              materials: [String] = [],
                              extraTexts: [String] = [],
                              sessionSubject: String = "",
                              recentTopics: [String] = [],
                              ownerTerms: [String] = [],
                              itTerms: [String] = [],
                              language: String,
                              limit: Int = 360,
                              maxUTF8Bytes: Int = maxPromptUTF8Bytes) -> String {
        func fits(_ text: String) -> Bool { text.count <= limit && text.utf8.count <= maxUTF8Bytes }
        let book = Phrasebook.of(language)
        let cleanSubject = sessionSubject.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanTopics = recentTopics.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }

        var matchedQuestions: [String] = []
        for card in cards {
            if let q = card.questions.first(where: { phraseLanguage($0) == language }) ?? card.questions.first {
                if phraseLanguage(q) == language { matchedQuestions.append(q) }
            }
        }

        // Компактные банки (≤ 4 карточек без темы/сессии) или узкий лимит — полные формулировки вопросов как предложения,
        // затем одно предложение с ключевыми терминами.
        if cleanSubject.isEmpty && cleanTopics.isEmpty && (matchedQuestions.count <= 4 || limit <= 120) {
            var out = ""
            for q in matchedQuestions {
                let sentence = asSentence(q)
                let next = out.isEmpty ? sentence : out + " " + sentence
                if !fits(next) { return out }
                out = next
            }
            let terms = (ownerTerms + itTerms + keywords(cards: cards, materials: materials, extraTexts: extraTexts, language: language, maxCount: 60))
                .filter { !out.localizedCaseInsensitiveContains($0) }
            return appendTermsSentence(to: out, terms: terms, book: book, fits: fits)
        }

        var out = ""
        // 1) Последний вопрос/тема сессии — живая предыдущая реплика.
        if let last = cleanTopics.last {
            let sentence = book.previous + asSentence(clipWords(last, maxChars: 110))
            if fits(sentence) { out = sentence }
        }
        // 2) Предмет сессии.
        if !cleanSubject.isEmpty, !out.localizedCaseInsensitiveContains(cleanSubject) {
            let sentence = book.subject + asSentence(clipWords(cleanSubject, maxChars: 90))
            let next = out.isEmpty ? sentence : out + " " + sentence
            if fits(next) { out = next }
        }
        // 3) Целые словосочетания: прежние темы сессии, затем фразы карточек (самые редкие в банке — первыми, по одной
        //    с каждой карточки за проход, чтобы карточка №85 из 90 не терялась), затем латинские и составные термины.
        var terms: [String] = []
        for topic in cleanTopics.dropLast().reversed().prefix(4) { terms.append(clipWords(topic, maxChars: 60)) }
        // COPILOT-32 R-20: термины владельца (замер `stt-prompt` / `noise-bench`) — перед фразами карточек.
        terms.append(contentsOf: ownerTerms)
        // COPILOT-42 R-06: Cyrillic IT terms (off unless measured: `copilot-eval stt-prompt`, policy `it`).
        terms.append(contentsOf: itTerms)
        terms.append(contentsOf: cardPhrases(cards: cards, language: language))
        let extra = keywords(cards: cards, materials: materials, extraTexts: extraTexts, language: language, maxCount: 90)
        terms.append(contentsOf: extra.filter { term in
            term.contains(" ") || term.contains("-") || !term.unicodeScalars.contains { (0x0400...0x04FF).contains($0.value) }
                || !looksLikeAdjective(term.lowercased())
        })
        return appendTermsSentence(to: out, terms: terms, book: book, fits: fits)
    }

    /// Предложение «Ключові терміни: A, B та C.» из терминов, которые помещаются в бюджет (без обрезки слов).
    static func appendTermsSentence(to base: String, terms: [String], book: Phrasebook, fits: (String) -> Bool) -> String {
        var chosen: [String] = []
        var seen = Set<String>()
        func render(_ items: [String]) -> String {
            guard !items.isEmpty else { return base }
            let list: String
            if items.count == 1 {
                list = items[0]
            } else {
                list = items.dropLast().joined(separator: ", ") + book.and + items[items.count - 1]
            }
            let sentence = book.terms + list + "."
            return base.isEmpty ? sentence : base + " " + sentence
        }
        for raw in terms {
            let term = raw.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".,;:?!")))
            guard term.count >= 2 else { continue }
            let key = term.lowercased()
            guard seen.insert(key).inserted, !base.localizedCaseInsensitiveContains(term) else { continue }
            if chosen.contains(where: { $0.lowercased().contains(key) }) { continue }
            let candidate = chosen + [term]
            if fits(render(candidate)) { chosen = candidate }
        }
        return render(chosen)
    }

    /// Текст как законченное предложение: без звёздочек и с точкой/вопросом в конце.
    static func asSentence(_ text: String) -> String {
        let t = text.replacingOccurrences(of: "**", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard let last = t.last else { return t }
        return ".?!…".contains(last) ? t : t + "."
    }

    /// Обрезка по границе слова (никогда посреди слова).
    static func clipWords(_ text: String, maxChars: Int) -> String {
        let t = text.replacingOccurrences(of: "**", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.count > maxChars else { return t }
        var out = ""
        for word in t.split(whereSeparator: \.isWhitespace) {
            let next = out.isEmpty ? String(word) : out + " " + word
            if next.count > maxChars { break }
            out = next
        }
        return out.trimmingCharacters(in: CharacterSet(charactersIn: ",;:–—- "))
    }

    /// Служебные слова, на которых рвутся словосочетания (вдобавок к `conversationalStopwords`).
    private static let phraseBreakers: Set<String> = [
        "що", "як", "це", "та", "або", "чи", "при", "під", "над", "від", "до", "без", "щодо", "його", "її", "їх", "ваш", "ви",
        "что", "как", "это", "или", "ли", "при", "под", "над", "от", "до", "без", "его", "ее", "её", "их", "ваш", "вы",
        "the", "and", "for", "with", "from", "into", "you", "your", "are", "is", "can", "this", "that",
    ]

    /// Похоже на прилагательное (uk/ru): одиночное прилагательное без существительного в prompt не берётся.
    static func looksLikeAdjective(_ lower: String) -> Bool {
        let endings = ["ний", "ній", "ного", "ної", "ному", "ним", "ною", "них", "ними", "ська", "ський", "ське", "ські",
                       "ий", "ій", "ая", "яя", "ое", "ее", "ые", "ие", "ый", "ого", "ому", "ым", "ыми", "ими", "на", "не", "ні"]
        return lower.count >= 5 && endings.contains { lower.hasSuffix($0) }
    }

    private static func phraseLanguage(_ q: String) -> String {
        if q.range(of: "[іїєґІЇЄҐ]", options: .regularExpression) != nil { return "uk" }
        if q.range(of: "[а-яА-ЯёЁ]", options: .regularExpression) != nil { return "ru" }
        return "en"
    }

    /// The Live API accepts Unicode phrases. Owner terms take precedence over the subject and card phrases.
    public static func geminiLive(terms: [String], subject: String, cards: [BankCard], language: String) -> [String] {
        GeminiLiveProtocol.vocabulary(terms.map(TermBank.head) + [subject] + cardPhrases(cards: cards, language: language),
                                      limit: 100)
    }

    /// Словосочетания карточек: подряд идущие предметные слова (2–3 слова) и составные термины через дефис.
    /// Порядок: проход по карточкам (по одной фразе с карточки), внутри прохода — самые редкие в банке первыми.
    static func cardPhrases(cards: [BankCard], language: String) -> [String] {
        var perCard: [[String]] = []
        var docFreq: [String: Int] = [:]
        for card in cards {
            let matching = card.questions.filter { phraseLanguage($0) == language }
            let texts = matching.isEmpty ? Array(card.questions.prefix(1)) : matching
            var phrases: [String] = []
            var seen = Set<String>()
            for text in texts {
                for phrase in phraseChunks(text, language: language) where seen.insert(phrase.lowercased()).inserted {
                    phrases.append(phrase)
                    docFreq[phrase.lowercased(), default: 0] += 1
                }
            }
            if !phrases.isEmpty { perCard.append(phrases) }
        }
        let ranked = perCard.map { list in
            list.enumerated().sorted { a, b in
                let da = docFreq[a.element.lowercased(), default: 99], db = docFreq[b.element.lowercased(), default: 99]
                return da != db ? da < db : a.offset < b.offset
            }.map(\.element)
        }
        var ordered: [(pass: Int, df: Int, card: Int, phrase: String)] = []
        for (c, list) in ranked.enumerated() {
            for (pass, phrase) in list.prefix(4).enumerated() {
                ordered.append((pass, docFreq[phrase.lowercased(), default: 99], c, phrase))
            }
        }
        ordered.sort { a, b in
            if a.pass != b.pass { return a.pass < b.pass }
            if a.df != b.df { return a.df < b.df }
            return a.card < b.card
        }
        return ordered.map(\.phrase)
    }

    /// Фразы одного вопроса: прогоны предметных слов, разорванные служебными словами и пунктуацией.
    static func phraseChunks(_ text: String, language: String) -> [String] {
        var runs: [[(word: String, index: Int)]] = [[]]
        var index = 0
        var current = ""
        func isContent(_ w: String) -> Bool {
            let lower = w.lowercased()
            guard w.count >= 3, !conversationalStopwords.contains(lower), !phraseBreakers.contains(lower) else { return false }
            if language == "en" { return lower.unicodeScalars.allSatisfy { ($0.value >= 0x61 && $0.value <= 0x7A) || $0 == "-" } }
            return true
        }
        func flushWord() {
            defer { current = "" }
            let w = current.trimmingCharacters(in: CharacterSet(charactersIn: "-–—'’"))
            guard !w.isEmpty else { return }
            if isContent(w) { runs[runs.count - 1].append((w, index)) } else if !runs[runs.count - 1].isEmpty { runs.append([]) }
            index += 1
        }
        for ch in text {
            if ch.isLetter || ch == "-" || ch == "'" || ch == "’" {
                current.append(ch)
            } else {
                flushWord()
                if !ch.isWhitespace, !runs[runs.count - 1].isEmpty { runs.append([]) }
            }
        }
        flushWord()
        var phrases: [String] = []
        for run in runs where !run.isEmpty {
            var words = run
            // Первое слово вопроса пишется с маленькой буквы внутри перечня, кроме аббревиатур и имён с внутренней заглавной.
            if let first = words.first, first.index == 0 {
                let w = first.word
                let rest = w.dropFirst()
                if !rest.contains(where: \.isUppercase) { words[0].word = w.prefix(1).lowercased() + rest }
            }
            var i = 0
            while i < words.count {
                let piece = words[i..<min(words.count, i + 3)].map(\.word)
                if piece.count >= 2 || piece[0].contains("-") {
                    phrases.append(piece.joined(separator: " "))
                }
                i += 3
            }
        }
        return phrases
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

    /// Один список терминов (COPILOT-32 R-18): термины профиля, затем сессии (порядок владельца), затем автоматические
    /// ключевые слова; дубли по самому термину без учёта регистра убираются. Строки владельца остаются целиком
    /// (с вариантами написания) — их читает проверка вопроса (R-19).
    public static func mergedTerms(profileTerms: [String], sessionTerms: [String], autoKeywords: [String]) -> [String] {
        var out: [String] = []
        var seen = Set<String>()
        for entry in profileTerms + sessionTerms + autoKeywords {
            let clean = entry.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = TermBank.head(of: clean).lowercased()
            guard !key.isEmpty, seen.insert(key).inserted else { continue }
            out.append(clean)
        }
        return out
    }

    /// Список ключевых терминов профиля (для Deepgram `keyterm`, Speechmatics `additional_vocab` и Whisper `initial_prompt`).
    /// COPILOT-32 R-18: термины владельца (`ownerTerms`, без вариантов написания) — первыми. `prompt` их не получает (R-20).
    public static func keywords(cards: [BankCard], materials: [String] = [], extraTexts: [String] = [],
                                sessionSubject: String = "", recentTopics: [String] = [], ownerTerms: [String] = [],
                                language: String, maxCount: Int = 60) -> [String] {
        var combined: [String] = []
        var seen = Set<String>()
        func appendUnique(_ term: String) {
            let clean = term.trimmingCharacters(in: .whitespacesAndNewlines)
            guard clean.count >= 2, clean.count <= 45 else { return }
            let key = clean.lowercased()
            if seen.insert(key).inserted { combined.append(clean) }
        }
        for entry in ownerTerms { appendUnique(TermBank.head(of: entry)) }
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
