import Foundation

/// Задача со скриншота — COPILOT-09 R-15: снимки в течение 30 с — к той же задаче (до 3), позже — новая.
/// Пока задача активна, она идет в запрос блоком `<active_task>`: голосовые уточнения «а сложность?», «а если…»
/// относятся к ней.
public struct ScreenshotTask: Equatable, Sendable, Identifiable {
    public var id: Int
    /// JPEG снимков по порядку.
    public var images: [Data]
    public var startedAt: Date
    public var lastShotAt: Date
    /// Решение модели целиком (Markdown: Task, Approach, Code, Complexity, Checks).
    public var solution = ""
    /// История ответов: вопрос, к которому пишутся версии решения.
    public var entryID: Int?

    public init(id: Int, image: Data, at date: Date) {
        self.id = id
        self.images = [image]
        self.startedAt = date
        self.lastShotAt = date
    }

    /// Условие из раздела «Task» решения — заголовок вопроса и строка в `<active_task>`.
    public var statement: String? { Self.section("Task", in: solution).map(Self.firstSentences) }

    /// Блок для промпта: условие, подход, сложность и код — коротко, код усечен.
    public var promptSummary: String? {
        guard !solution.isEmpty else { return nil }
        var parts: [String] = []
        if let s = Self.section("Task", in: solution) { parts.append("Task: \(s)") }
        if let s = Self.section("Approach", in: solution) { parts.append("Approach:\n\(s)") }
        if let s = Self.section("Complexity", in: solution) { parts.append("Complexity: \(s)") }
        if let code = Self.codeBlock(in: solution) {
            parts.append("Code:\n```\n\(code.count > 1_800 ? String(code.prefix(1_800)) + "\n…" : code)\n```")
        }
        // Модель ответила не по разделам — решение как есть, усеченное.
        if parts.isEmpty { parts.append(String(solution.prefix(2_000))) }
        return parts.joined(separator: "\n")
    }

    /// Текст раздела «**Name** — …» до следующего пронумерованного раздела.
    static func section(_ name: String, in text: String) -> String? {
        let lines = text.components(separatedBy: "\n")
        guard let start = lines.firstIndex(where: { line in
            let t = line.trimmingCharacters(in: .whitespaces)
            return t.range(of: "**\(name)**", options: .caseInsensitive) != nil || t.range(of: "### \(name)", options: .caseInsensitive) != nil
        }) else { return nil }
        var out: [String] = []
        let head = lines[start].components(separatedBy: "**").last ?? ""
        let rest = head.trimmingCharacters(in: CharacterSet(charactersIn: " —–-:").union(.whitespaces))
        if !rest.isEmpty { out.append(rest) }
        for line in lines[(start + 1)...] {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("```") { break }
            if let first = t.first, first.isNumber, t.contains("**") { break }
            if t.hasPrefix("**") || t.hasPrefix("#") { break }
            if !t.isEmpty { out.append(t) }
        }
        let s = out.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return s.isEmpty ? nil : s
    }

    static func codeBlock(in text: String) -> String? {
        guard let open = text.range(of: "```") else { return nil }
        let afterOpen = text[open.upperBound...]
        guard let newline = afterOpen.firstIndex(of: "\n"), let close = afterOpen[newline...].range(of: "```") else { return nil }
        let code = afterOpen[afterOpen.index(after: newline)..<close.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
        return code.isEmpty ? nil : code
    }

    /// Первые 1–2 предложения, не длиннее 160 символов, без разметки.
    static func firstSentences(_ s: String) -> String {
        let plain = s.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "")
            .replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
        let capitalized = plain.prefix(1).uppercased() + plain.dropFirst()
        return capitalized.count > 160 ? String(capitalized.prefix(159)) + "…" : capitalized
    }
}

/// Какая задача активна и куда идет новый снимок.
public struct ScreenshotTaskTracker: Sendable {
    /// Снимок в течение этого времени после предыдущего — та же задача.
    public static let sameTaskWindow: TimeInterval = 30
    public static let maxImages = 3
    /// Задача перестает быть активной через столько после последнего снимка или ответа о ней.
    public static let activeFor: TimeInterval = 15 * 60

    public private(set) var task: ScreenshotTask?
    private var nextID = 1
    private var lastUsedAt: Date?

    public init() {}

    /// Добавить снимок; `true` — новая задача.
    @discardableResult
    public mutating func add(_ image: Data, at date: Date = Date()) -> Bool {
        if var t = task, date.timeIntervalSince(t.lastShotAt) <= Self.sameTaskWindow, t.images.count < Self.maxImages {
            t.images.append(image)
            t.lastShotAt = date
            task = t
            lastUsedAt = date
            return false
        }
        task = ScreenshotTask(id: nextID, image: image, at: date)
        nextID += 1
        lastUsedAt = date
        return true
    }

    public mutating func setSolution(_ text: String, taskID: Int) {
        guard task?.id == taskID else { return }
        task?.solution = text
    }

    public mutating func setEntry(_ entryID: Int, taskID: Int) {
        guard task?.id == taskID else { return }
        task?.entryID = entryID
    }

    /// Вопрос о задаче — продлевает ее активность.
    public mutating func touch(at date: Date = Date()) { if task != nil { lastUsedAt = date } }

    /// Задача, которая идет в промпт: есть решение и прошло меньше 15 минут с последнего снимка или вопроса о ней.
    public func active(at date: Date = Date()) -> ScreenshotTask? {
        guard let task, !task.solution.isEmpty, let used = lastUsedAt, date.timeIntervalSince(used) <= Self.activeFor else { return nil }
        return task
    }

    /// Clear и конец сессии.
    public mutating func clear() {
        task = nil
        lastUsedAt = nil
    }
}

/// Короткий уточняющий вопрос без явного предмета («почему так?», «а сложность?», «а статья?», «а винятки?») —
/// COPILOT-09 R-16 + E-02 (экзамен и перебивания): относится к активной теме, последнему ответу или задаче.
public enum FollowUpDetector {
    static let starts = [
        // ru — общие и кодинг
        "почему", "а почему", "а если", "что если", "а что если", "а как", "а сложность", "сложность", "а память", "а по памяти",
        "а можно", "можно быстрее", "можно ли быстрее", "а быстрее", "а зачем", "зачем так", "а другой", "а еще", "а ещё",
        "а в худшем", "а для", "а при", "объясните", "поясните", "а пример",
        // COPILOT-29 R-07: «а в уголовном праве?», «а у цьому разі?» — продолжение той же темы в другой отрасли/случае
        "а в", "а во", "а у",
        // ru — экзамен и перебивания (E-02)
        "статья", "какая статья", "а статья", "по какой статье", "исключения", "а исключения", "есть исключения", "какие исключения",
        "сроки", "срок", "какие сроки", "а сроки", "какой срок", "а срок", "последствия", "какие последствия", "а последствия",
        "основания", "какие основания", "а основания", "условия", "какие условия", "а условия", "признаки", "а признаки",
        "ответственность", "какая ответственность", "а ответственность", "порядок", "какой порядок", "субъекты",
        "структура", "какая структура", "а какая структура", "а структура", "методы", "какие методы", "а какие методы",
        "виды", "какие виды", "а какие виды", "полномочия", "какие полномочия", "а полномочия", "санкции", "какие санкции", "а какие санкции",
        "в зависимости от", "а в зависимости от", "зависит от", "а зависит от", "в чем особенность", "в чём особенность", "особенность", "особенности",
        "классифицируйте их", "назовите их",
        "обоснуйте", "уточните", "конкретнее", "а конкретнее", "подробнее", "а подробнее", "пример", "приведите пример",
        "чем отличается", "в чем разница", "в чём разница", "а разница", "а в этом случае", "а в каком случае", "а если наоборот",
        "стоп", "подождите", "а на основании", "откуда это",
        // uk — общие и кодинг
        "чому", "а чому", "а якщо", "що якщо", "а що якщо", "а як", "а складність", "складність", "а пам'ять", "а пам’ять",
        "а можна", "можна швидше", "а навіщо", "навіщо так", "а інший", "а ще", "поясніть", "а приклад",
        // uk — экзамен и перебивания (E-02)
        "стаття", "яка стаття", "а стаття", "за якою статтею", "винятки", "а винятки", "які винятки", "є винятки",
        "строки", "строк", "які строки", "а строки", "який строк", "а строк", "термін", "терміни", "який термін", "які терміни",
        "наслідки", "які наслідки", "а наслідки", "підстави", "які підстави", "а підстави", "умови", "які умови", "а умови",
        "ознаки", "а ознаки", "відповідальність", "яка відповідальність", "а відповідальність", "суб'єкти", "суб’єкти",
        "структура", "яка структура", "а яка структура", "а структура", "методи", "які методи", "а які методи",
        "види", "які види", "а які види", "повноваження", "які повноваження", "а повноваження", "санкції", "які санкції", "а які санкції",
        "залежно від", "а залежно від", "залежить від", "а залежить від", "у чому особливість", "в чому особливість", "особливість", "особливості",
        "класифікуйте їх", "назвіть їх",
        "обґрунтуйте", "уточніть", "конкретніше", "а конкретніше", "детальніше", "а детальніше", "приклад", "наведіть приклад",
        "чим відрізняється", "у чому різниця", "в чому різниця", "а різниця", "а у цьому випадку", "а в цьому випадку",
        "а в якому випадку", "а якщо навпаки", "почекайте", "зачекайте", "а на підставі", "звідки це",
        // en
        "why", "what if", "and if", "how about", "what about", "complexity", "time complexity", "and the complexity",
        "can you do better", "can it be faster", "could you optimize", "any other way", "explain", "and memory",
        "exceptions", "any exceptions", "what exceptions", "example", "give an example", "elaborate", "clarify",
        "depends on", "which article",
    ]

    /// Одиночные существительные-аспекты: без «а » / «які / какие» они являются уточнением ТОЛЬКО как короткое 1-словное перебивание
    /// («Стаття?», «Винятки?», «Повноваження?», «Строки?») или с анафорой («Підстави цього?»), но НЕ как заголовок самостоятельного билета
    /// («Повноваження суду апеляційної інстанції», «Порядок ухвалення судових рішень», «Види цивільних договорів», COPILOT-28 R-05).
    static let bareAspectNouns: Set<String> = [
        "статья", "исключения", "сроки", "срок", "последствия", "основания", "условия", "признаки", "ответственность",
        "порядок", "субъекты", "структура", "методы", "виды", "полномочия", "санкции", "особенность", "особенности",
        "сложность", "пример",
        "стаття", "винятки", "термін", "терміни", "наслідки", "підстави", "умови", "ознаки", "відповідальність",
        "суб'єкти", "суб’єкти", "методи", "види", "повноваження", "санкції", "особливість", "особливості",
        "складність", "приклад",
        "exceptions", "example", "complexity",
    ]

    /// Короткие вопросительные слова для эллиптических доп. вопросов экзаменатора (≤ 3 слов: «Яка форма?», «Коли подається?», «Чи оскаржується?»).
    static let examShortInterrogatives: Set<String> = [
        "який", "яка", "яке", "які", "чия", "чий", "чиє", "чиї", "хто", "ким", "кому", "коли", "де", "куди", "звідки", "скільки", "чи",
        "какой", "какая", "какое", "какие", "кто", "кем", "когда", "где", "куда", "откуда", "сколько",
        "which", "who", "whom", "when", "where", "how",
    ]

    /// Явный новый предмет — не уточнение, даже если начинается похоже («а как вы работаете в команде?»).
    static let newTopicMarkers = ["вы ", "ви ", "you ", "ваш", "your", "расскажите", "розкажіть", "tell me"]

    /// Явный переход к новому вопросу/билету — всегда сбрасывает уточнение.
    static let topicShiftMarkers = [
        "следующий вопрос", "наступне питання", "другой вопрос", "інше питання",
        "перейдем к", "перейдём к", "перейдемо до", "новый билет", "новий білет", "теперь про", "тепер про",
    ]

    /// Короткие анафорические указатели на только что сказанное (для уточнений).
    static let anaphoricMarkers = [
        "это", "этом", "этого", "этой", "эта", "эту", "эти", "их", "тут", "здесь", "него", "нее", "неё", "них", "таком случае", "этом случае",
        "це", "цьому", "цього", "цієї", "ця", "цю", "ці", "їх", "тут", "нього", "неї", "них", "такому випадку", "цьому випадку",
        "this", "that", "here", "in that case", "them", "it", "its",
    ]

    /// Убирает внутренние возвратные обороты заглавий билетов («Судові рішення та їх перегляд», «Договоры и их виды»),
    /// где «їх» / «их» относится к существительному внутри самой фразы, а не к прошлому вопросу.
    private static func withoutInternalReflexive(_ padded: String) -> String {
        var cleaned = padded
        for pattern in [" та їх ", " і їх ", " и их ", " and their "] {
            if let r = cleaned.range(of: pattern), cleaned[..<r.lowerBound].contains(where: \.isLetter) {
                cleaned.replaceSubrange(r, with: " ")
            }
        }
        return cleaned
    }

    /// Начало фразы-вопроса, открывающей новый билет («назвіть…», «що таке…», «what is…»; COPILOT-17 R-03).
    /// Только в начале фразы и только с предметом после него: «а що таке це в цьому випадку?» и «назвіть їх» остаются уточнениями.
    static let newTicketOpeners = [
        "назвіть", "перелічіть", "охарактеризуйте", "розкрийте", "що таке", "що такі", "ще таки", "що називається", "дайте характеристику",
        "які бувають", "які існують", "розкажіть про", "розкажіть будь ласка",
        "назовите", "перечислите", "раскройте", "что такое", "что называется", "какие бывают", "какие существуют",
        "расскажите о", "расскажите про", "расскажите пожалуйста",
        "what is", "what are", "name the", "define", "describe", "explain", "tell me about",
    ]

    /// Явный старт нового экзаменационного билета (не уточнение, даже если короткий).
    static let newTicketMarkers = [
        "сформулюйте поняття", "сформулируйте понятие", "дайте визначення", "дайте определение",
    ]

    // MARK: COPILOT-29 R-07 — слипшиеся зачины и порядковые переходы

    /// Слова, к которым STT приклеивает союз «а» на быстрой речи («Адруга?» = «А друга?»).
    static let gluedHeads: Set<String> = [
        // uk — порядковые
        "перша", "перший", "перше", "першу", "друга", "другий", "друге", "другу", "третя", "третій", "третє", "третю",
        "четверта", "четвертий", "четверте", "п'ята", "п’ята", "п'ятий", "п’ятий",
        // ru — порядковые
        "первая", "первый", "первое", "вторая", "второй", "второе", "вторую", "третья", "третий", "третье", "третью",
        "четвертая", "четвёртая", "четвертый", "четвёртый", "пятая", "пятый",
        // uk / ru — вопросительные и союзы
        "якщо", "чому", "які", "яка", "який", "яке", "як", "що", "ще", "навіщо", "коли", "де",
        "если", "почему", "какие", "какая", "какой", "какое", "как", "что", "ещё", "еще", "зачем", "когда", "где",
        // аспекты экзаменатора
        "стаття", "статья", "винятки", "исключения", "строки", "сроки", "наслідки", "последствия", "підстави", "основания",
        "умови", "условия", "приклад", "пример",
    ]

    /// Фонетические варианты порядковых слов из STT («Адруха» — оглушённое «г»).
    static let headVariants: [String: String] = [
        "друха": "друга", "друхий": "другий", "друхе": "друге", "друху": "другу", "дружа": "друга",
    ]

    /// Слова после слипшегося «ав» / «ау» / «аво» («Авцьому випадку?» = «А в цьому випадку?»).
    static let gluedPrepositionHeads: Set<String> = [
        "цьому", "цій", "якому", "якій", "такому", "такій", "іншому", "кримінальному", "цивільному", "адміністративному",
        "конституційному", "трудовому", "сімейному", "господарському", "процесуальному",
        "этом", "этой", "каком", "какой", "таком", "такой", "другом", "уголовном", "гражданском", "административном",
        "конституционном", "трудовом", "семейном", "процессуальном",
    ]

    /// Разделяет слипшийся начальный союз «а» («адруга стаття» → «а друга стаття», «авцьому» → «а в цьому»).
    /// Текст — в нижнем регистре; остальное не меняется.
    public static func splitGluedConjunction(_ lowered: String) -> String {
        let t = lowered.trimmingCharacters(in: .whitespacesAndNewlines)
        let firstEnd = t.firstIndex(where: { !($0.isLetter || $0 == "'" || $0 == "’") }) ?? t.endIndex
        let first = String(t[..<firstEnd])
        let tail = String(t[firstEnd...])
        guard first.hasPrefix("а"), first.count >= 3 else { return t }
        var rest = String(first.dropFirst())
        if let fixed = headVariants[rest] { rest = fixed }
        if gluedHeads.contains(rest) { return "а " + rest + tail }
        for prep in ["во", "в", "у"] where rest.hasPrefix(prep) {
            let word = String(rest.dropFirst(prep.count))
            if gluedPrepositionHeads.contains(word) { return "а " + prep + " " + word + tail }
        }
        return t
    }

    /// Порядковые слова для переходов «а друга?», «друга стаття», «третій пункт» («наступн…»/«следующ…» — смена темы, не здесь).
    static let ordinals: Set<String> = [
        "перша", "перший", "перше", "першу", "друга", "другий", "друге", "другу", "третя", "третій", "третє", "третю",
        "четверта", "четвертий", "четверте", "п'ята", "п’ята", "п'ятий", "п’ятий",
        "первая", "первый", "первое", "вторая", "второй", "второе", "вторую", "третья", "третий", "третье", "третью",
        "четвертая", "четвёртая", "четвертый", "четвёртый", "пятая", "пятый",
        "first", "second", "third", "fourth", "fifth",
    ]

    /// Единицы перечня после порядкового слова.
    static let ordinalUnits: Set<String> = [
        "стаття", "статтю", "статті", "пункт", "частина", "частину", "глава", "розділ", "питання", "етап", "ознака", "принцип",
        "умова", "підстава", "норма", "форма", "стадія", "інстанція",
        "статья", "статью", "статьи", "пункт", "часть", "глава", "раздел", "вопрос", "этап", "признак", "принцип", "условие",
        "основание", "норма", "форма", "стадия", "инстанция",
        "article", "point", "part", "item", "step", "clause", "section", "question", "principle", "stage",
    ]

    /// «А друга?», «Друга стаття?», «А третій пункт?», «Second article?» — переход к следующему элементу той же темы.
    /// Порядковое слово (после необязательного союза) и не больше одной единицы перечня: «Перша стаття Конституції України»
    /// и «Треті особи в цивільному процесі» — самостоятельные вопросы.
    public static func isOrdinalFollowUp(_ question: String) -> Bool {
        let t = splitGluedConjunction(question.lowercased())
        var tokens = t.components(separatedBy: CharacterSet.letters.union(CharacterSet(charactersIn: "'’")).inverted).filter { !$0.isEmpty }
        if let f = tokens.first, ["а", "і", "и", "й", "and"].contains(f) { tokens.removeFirst() }
        guard let first = tokens.first, ordinals.contains(first) else { return false }
        let rest = tokens.dropFirst()
        if rest.isEmpty { return true }
        return rest.count == 1 && ordinalUnits.contains(rest[rest.startIndex])
    }

    /// Короткий вопрос (≤ 4 слов после разделения слипшегося союза): ему всегда нужен контекст активной темы (COPILOT-29 R-08).
    public static func isShortQuestion(_ question: String) -> Bool {
        let t = splitGluedConjunction(question.lowercased())
        let words = t.split(whereSeparator: { $0.isWhitespace || $0.isPunctuation }).count
        return words > 0 && words <= 4
    }

    public static func isFollowUp(_ question: String) -> Bool {
        let t = splitGluedConjunction(question.lowercased()).trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        let words = t.split(whereSeparator: { $0.isWhitespace }).count
        guard words > 0, words <= 12 else { return false }
        let padded = " " + t + " "
        if topicShiftMarkers.contains(where: { padded.contains(" " + $0) }) { return false }
        if isOrdinalFollowUp(t) { return true }
        // Самое длинное подходящее начало; новый предмет ищется только после него («can you do better» — уточнение).
        if let start = starts.filter({ t == $0 || t.hasPrefix($0 + " ") || t.hasPrefix($0 + ",") }).max(by: { $0.count < $1.count }) {
            let restRaw = String(t.dropFirst(start.count)).trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            let rest = " " + restRaw + " "
            if newTopicMarkers.contains(where: { rest.contains(" " + $0) }) { return false }
            // «А у вас был опыт с Kafka?» — вопрос о кандидате, а не продолжение темы.
            // «А в чем разница между TCP и UDP?» — новый вопрос: «а в …» — продолжение только коротким хвостом (≤ 3 слов).
            if ["а в", "а во", "а у"].contains(start),
               [" вас ", " вам ", " вами ", " тебе ", " тебя ", " тобі "].contains(where: { rest.contains($0) })
                || restRaw.split(whereSeparator: { $0.isWhitespace }).count > 3 { return false }
            if bareAspectNouns.contains(start), !restRaw.isEmpty {
                let anaphoricScan = withoutInternalReflexive(rest)
                return anaphoricMarkers.contains { anaphoricScan.contains(" " + $0 + " ") }
            }
            return true
        }
        // Короткая реплика со ссылкой на текущую тему («а в этом случае?», «що про це каже закон?», «класифікуйте їх…»).
        if words <= 11, !newTopicMarkers.contains(where: { padded.contains(" " + $0) }) {
            let anaphoricScan = withoutInternalReflexive(padded)
            if anaphoricMarkers.contains(where: { anaphoricScan.contains(" " + $0 + " ") }) { return true }
        }
        return false
    }

    /// Уточняющий детектор для режима «Экзамен» (при наличии активного билета, COPILOT-28 R-05):
    /// самостоятельные назывные билеты («Заочне рішення та його перегляд», «Повноваження суду апеляційної інстанції», «Ухвали суду»)
    /// открывают НОВЫЙ билет; уточнением считаются только явные доп. вопросы, анафоры и короткие эллиптические перебивания.
    public static func isExamFollowUp(_ question: String) -> Bool {
        let t = splitGluedConjunction(question.lowercased()).trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        let tokens = t.split(whereSeparator: { $0.isWhitespace })
        let words = tokens.count
        guard words > 0 else { return false }
        let padded = " " + t + " "
        if topicShiftMarkers.contains(where: { padded.contains(" " + $0) }) { return false }
        if newTicketMarkers.contains(where: { padded.contains(" " + $0) }) { return false }
        if startsNewTicket(t) { return false }
        if isFollowUp(question) { return true }
        if words <= 5, (t.hasPrefix("а ") || t.hasPrefix("і ") || t.hasPrefix("и ") || t.hasPrefix("and ")),
           !newTopicMarkers.contains(where: { padded.contains(" " + $0) }) {
            return true
        }
        if words <= 3, let first = tokens.first, examShortInterrogatives.contains(String(first)),
           !newTopicMarkers.contains(where: { padded.contains(" " + $0) }) {
            return true
        }
        return false
    }

    /// COPILOT-17 R-03: фраза начинается с вопросного зачина и после него есть предмет (≥ 1–2 слов, без указательных слов).
    static func startsNewTicket(_ normalized: String) -> Bool {
        guard let opener = newTicketOpeners.first(where: { normalized.hasPrefix($0 + " ") }) else { return false }
        let rest = " " + normalized.dropFirst(opener.count) + " "
        let restWords = rest.split(whereSeparator: { $0.isWhitespace }).count
        guard restWords >= 2 else { return false }
        let anaphoricScan = withoutInternalReflexive(rest)
        return !anaphoricMarkers.contains { anaphoricScan.contains(" " + $0 + " ") }
    }
}
