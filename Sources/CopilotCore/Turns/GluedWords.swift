import AppKit
import Foundation

/// COPILOT-41: a dictionary of known words. `word` is lowercased Cyrillic.
public protocol WordLexicon: Sendable {
    func knows(_ word: String) -> Bool
}

public struct GluedWordsRepair: Sendable, Equatable {
    public var heard: String
    public var meant: String
    public init(heard: String, meant: String) { self.heard = heard; self.meant = meant }
}

public struct GluedWordsResult: Sendable, Equatable {
    public var text: String
    public var repairs: [GluedWordsRepair]
    /// Words no dictionary knows and no rule could repair (surface form, each once) — the hint marks them « (?)».
    public var suspects: [String]
    /// COPILOT-42 R-03: sound-alike lead-ins restored to «Що таке» / «Что такое» (also counted in `repairs`).
    public var leadIns: Int
    public init(text: String, repairs: [GluedWordsRepair] = [], suspects: [String] = [], leadIns: Int = 0) {
        self.text = text
        self.repairs = repairs
        self.suspects = suspects
        self.leadIns = leadIns
    }
}

/// COPILOT-41 R-03/R-04: a deterministic pass over recognized text that undoes ASR word gluing — no LLM, no network.
/// 1. preposition + word whose join is a known term (or whose second part is unknown) → joined («за мыкание»);
/// 2. an unknown word = preposition / particle + known word → split («відсервера»);
/// 3. an unknown word = known word + conjunction / particle → split («масивомі»);
/// 4. a boundary moved by 1–2 letters between two words → moved back when both become known («черг аповідомлень»);
/// 5. every other unknown Cyrillic word of 5+ letters (not a name mid-sentence) is a suspect.
/// Known = the dictionary, the session / profile terms (any form), the built-in IT stems, or another form of the word
/// the dictionary knows (same-length ending: «транзакция» ← «транзакции»).
public struct GluedWords: Sendable {
    public static let marker = " (?)"

    let lexicon: WordLexicon
    let termWords: Set<String>
    let termStems: [String]
    let useITStems: Bool
    let splitOtherForms: Bool
    let sessionLanguage: String

    public init(lexicon: WordLexicon, terms: [String] = [], useITStems: Bool = true, splitOtherForms: Bool = true,
                sessionLanguage: String = "uk") {
        self.lexicon = lexicon
        self.sessionLanguage = sessionLanguage
        self.useITStems = useITStems
        self.splitOtherForms = splitOtherForms
        var words = Set<String>()
        for term in terms {
            let parts = Self.letterRuns(term.lowercased())
            words.formUnion(parts)
            if parts.count > 1 { words.insert(parts.joined()) }
        }
        termWords = words.filter { $0.count >= 3 }
        termStems = termWords.map { Self.stem(of: $0) }
    }

    // MARK: Word lists

    enum Language { case uk, ru, both }

    /// Prefix split: prepositions, particles and question words that ASR glues to the next word. Single letters only
    /// for prepositions («в», «з», «с»…); the conjunctions «а», «і», «и», «й» glue to the previous word (tails).
    static let ukPrefixes: [String] = ["в", "у", "з", "із", "зі", "зо", "від", "од", "до", "на", "по", "про", "для", "без",
        "під", "над", "при", "за", "через", "перед", "між", "крізь", "як", "що", "чи", "не", "ні", "але", "або", "бо", "це",
        "ще", "вже", "так", "ну", "коли", "де", "чому", "якщо", "навіщо", "чим", "який", "яка", "яке", "які"]
    static let ruPrefixes: [String] = ["в", "во", "с", "со", "от", "до", "на", "по", "про", "для", "без", "под", "над",
        "при", "за", "через", "перед", "между", "из", "к", "ко", "о", "об", "обо", "у", "как", "что", "чем", "не", "ни",
        "но", "или", "это", "еще", "ещё", "уже", "так", "ну", "когда", "где", "почему", "если", "зачем", "какой", "какая",
        "какое", "какие", "можно"]
    /// «Ачому так?» — a conjunction glued to the next word only at the start of a sentence (mid-sentence it is a shift).
    static let startConjunctions: [String] = ["а", "і", "и"]
    static let ukTails: [String] = ["та", "же", "би", "то", "і", "й", "ж", "б"]
    static let ruTails: [String] = ["ли", "же", "бы", "то", "и", "ж", "б"]
    /// One-letter words that stand alone.
    /// COPILOT-42 R-05: + the particles «б», «ж» (probe: «могли б» was shifted to «мог либ»).
    static let singleLetters: Set<String> = ["в", "у", "з", "с", "к", "о", "і", "и", "й", "а", "я", "б", "ж"]
    /// A preposition before a pronoun is never joined («до мене» ≠ «домене»).
    static let pronouns: Set<String> = ["мене", "мені", "мною", "тебе", "тобі", "тобою", "себе", "собі", "собою", "нас",
        "нам", "нами", "вас", "вам", "вами", "них", "ним", "ними", "нею", "неї", "нього", "ньому", "нім", "меня", "мне",
        "мной", "тебя", "себя", "ней", "него", "нему", "нём", "нем", "неё", "нее"]

    static func prefixes(_ l: Language) -> [String] {
        let list: [String] = switch l { case .uk: ukPrefixes; case .ru: ruPrefixes; case .both: ukPrefixes + ruPrefixes }
        return Array(Set(list)).sorted { $0.count != $1.count ? $0.count > $1.count : $0 < $1 }
    }

    static func tails(_ l: Language) -> [String] {
        let list: [String] = switch l { case .uk: ukTails; case .ru: ruTails; case .both: ukTails + ruTails }
        return Array(Set(list)).sorted { $0.count != $1.count ? $0.count > $1.count : $0 < $1 }
    }

    /// Letters only one of the two languages has decide the prefix / tail lists; neither or both → both lists.
    static func language(of text: String) -> Language {
        let lower = text.lowercased()
        let uk = lower.contains { "іїєґ".contains($0) }
        let ru = lower.contains { "ыэёъ".contains($0) }
        return uk == ru ? .both : (uk ? .uk : .ru)
    }

    /// Endings for «another form of the same word» (same length as the ending it replaces).
    static let endings1: [String] = ["а", "я", "и", "і", "ї", "ы", "у", "ю", "е", "є", "о", "й", "ь"]
    static let endings2: [String] = ["ом", "ем", "ою", "ею", "ой", "ей", "ам", "ям", "ах", "ях", "ий", "ій", "ия", "ія",
        "ии", "ії", "ию", "ію", "ие", "ов", "ев", "их", "им", "ым", "ую", "юю", "ая", "яя", "ое", "ее", "ые", "ки", "ці"]

    /// COPILOT-41 R-04: IT words the macOS uk / ru dictionaries miss in every form (probe in the COPILOT-41 handoff), as
    /// stems of 5+ letters: a word that starts with a stem and has at most 4 more letters is known.
    public static let itStems: [String] = [
        // ru
        "наследов", "транзакц", "инкапсул", "многопоточн", "микросервис", "микрофронтенд", "подзапрос", "подкласс",
        "подсет", "предобработ", "переобуч", "безсервер", "надмножеств", "отказоустойчив", "подмодул", "сериализ",
        "десериализ", "дообуч", "неблокирующ", "кэширов", "кеширов", "логиров", "деплой", "рефактор", "контейнер",
        "оркестр", "балансировщ", "идемпотент", "декоратор", "синглтон", "мьютекс", "семафор", "дедлок", "хеширов",
        "хэширов", "шардиров", "реплик", "партицион", "индексир", "валидац", "валидир", "аутентифик", "авторизац",
        "токен", "эндпоинт", "бэкенд", "бекенд", "фронтенд", "геттер", "сеттер", "компилятор", "интерпретатор",
        "итератор", "генератор", "замыкан", "промис", "коллбэк", "колбэк", "асинхрон", "фреймворк", "кубернетес",
        "докер", "приложени", "развертыв", "развёртыв", "отладк", "перегруз", "приведени", "зависимост", "переменн",
        "доступ", "запрос", "поток", "настройк", "привязк", "интерфейс", "полиморфизм", "абстракц", "рекурси",
        "алгоритм", "миграц", "инстанс", "конфигурац", "библиотек", "тестиров", "фикстур", "пайплайн", "коммит",
        "репозитор", "кластер", "сервис", "виртуализ", "гипервизор", "маршрутиз", "роутинг", "хендлер", "обработчик",
        "сокет", "протокол", "шифров", "сертификат", "нормализ", "денормализ", "агрегац", "профилиров", "оптимизац",
        "масштабир", "инвалидац", "иммутабельн", "мутабельн", "персистентн", "линтер", "транспил", "бандлер",
        "рендеринг", "гидратац", "редьюсер", "селектор", "компонент", "лямбд", "корутин", "горутин", "транзакционн",
        "консистентн", "дженерик", "энкапсул", "кэширов", "логгер", "логгир", "дебаг", "мокир",
        // uk
        "наслідув", "транзакці", "інкапсул", "багатопотоков", "мікросервіс", "мікрофронтенд", "підзапит", "підклас",
        "підмереж", "передоброб", "безсервер", "надмножин", "відмовостійк", "серіаліз", "десеріаліз", "неблокуюч",
        "кешуван", "логуван", "рефактор", "контейнер", "оркестр", "балансувальн", "ідемпотент", "сінглтон", "м'ютекс",
        "хешуван", "шардуван", "реплік", "партиціон", "індексуван", "валідац", "валідуван", "автентифік", "авторизац",
        "ендпоінт", "бекенд", "фронтенд", "компілятор", "інтерпретатор", "ітератор", "генератор", "замикан", "проміс",
        "колбек", "асинхрон", "фреймворк", "кубернетес", "застосун", "розгортан", "налагоджен", "перевантаж",
        "приведен", "відлагодж", "залежніст", "змінн", "доступ", "запит", "поток", "потік", "налаштуван", "прив'язк", "інтерфейс",
        "поліморфізм", "абстракц", "рекурсі", "алгоритм", "міграці", "інстанс", "конфігурац", "бібліотек", "тестуван",
        "фікстур", "пайплайн", "коміт", "репозитор", "кластер", "сервіс", "віртуаліз", "гіпервізор", "маршрутиз",
        "роутинг", "хендлер", "обробник", "сокет", "протокол", "шифруван", "сертифікат", "нормаліз", "денормаліз",
        "агрегац", "профілюван", "оптимізац", "масштабуван", "інвалідац", "іммутабельн", "мутабельн", "персистентн",
        "лінтер", "транспіл", "бандлер", "рендерин", "гідратац", "редьюсер", "селектор", "компонент", "лямбд",
        "корутин", "горутин", "транзакційн", "консистентн", "дженерик", "логер", "дебаг", "мокуван",
    ]

    // MARK: Known words

    static func stem(of word: String) -> String {
        let n = word.count
        return n >= 6 ? String(word.dropLast(2)) : n >= 4 ? String(word.dropLast(1)) : word
    }

    static func matchesStem(_ word: String, _ stem: String, extra: Int) -> Bool {
        word.hasPrefix(stem) && word.count <= stem.count + extra
    }

    /// Session / profile terms and the built-in IT stems.
    func isTerm(_ w: String) -> Bool {
        if termWords.contains(w) { return true }
        if termStems.contains(where: { $0.count >= 3 && Self.matchesStem(w, $0, extra: 4) }) { return true }
        return useITStems && Self.itStems.contains { Self.matchesStem(w, $0, extra: Self.itStemExtra) }
    }

    /// Letters a word may have past an IT stem («партиціон» → «партиціонування»).
    static let itStemExtra = 8

    /// The dictionary, a term or an IT stem — the only evidence a repair may rest on.
    func isStrictlyKnown(_ word: String) -> Bool {
        let w = word.lowercased()
        if w.count <= 1 { return Self.singleLetters.contains(w) }
        return lexicon.knows(w) || Self.commonWords.contains(w) || isTerm(w)
    }

    /// Strictly known, or another form of the word is (a dictionary gap, not a recognition error).
    func isKnown(_ word: String) -> Bool {
        isStrictlyKnown(word) || hasKnownOtherForm(word.lowercased())
    }

    /// «транзакция» is known when the dictionary knows «транзакции»: an ending of the last 1–2 letters replaced by another
    /// ending of the same length (the replaced letters must be an ending too: «журналп» is not a form of «журнала»).
    func hasKnownOtherForm(_ w: String) -> Bool {
        guard w.count >= 6 else { return false }
        for (k, endings) in [(1, Self.endings1), (2, Self.endings2)] {
            let base = String(w.dropLast(k)), own = String(w.suffix(k))
            guard endings.contains(own) else { continue }
            for e in endings where e != own && lexicon.knows(base + e) { return true }
        }
        return false
    }

    // MARK: Tokens

    struct Piece {
        var text: String
        var isWord: Bool
        var cyrillic: Bool { isWord && text.contains { $0.isLetter } && text.allSatisfy { GluedWords.isCyrillicOrApostrophe($0) } }
    }

    static func isApostrophe(_ c: Character) -> Bool { c == "'" || c == "’" || c == "ʼ" }
    static func isCyrillicOrApostrophe(_ c: Character) -> Bool {
        isApostrophe(c) || c.unicodeScalars.allSatisfy { (0x0400...0x04FF).contains($0.value) }
    }

    static func letterRuns(_ text: String) -> [String] {
        text.split { !$0.isLetter && !isApostrophe($0) }.map(String.init)
    }

    static func pieces(_ text: String) -> [Piece] {
        var out: [Piece] = []
        let chars = Array(text)
        var i = 0
        while i < chars.count {
            let isWordChar: (Int) -> Bool = { j in
                let c = chars[j]
                if c.isLetter || c.isNumber { return true }
                // An apostrophe inside a word («пам'ять»).
                return isApostrophe(c) && j > 0 && j + 1 < chars.count && chars[j - 1].isLetter && chars[j + 1].isLetter
            }
            let word = isWordChar(i)
            var j = i
            while j < chars.count, isWordChar(j) == word { j += 1 }
            out.append(Piece(text: String(chars[i..<j]), isWord: word))
            i = j
        }
        return out
    }

    /// A capitalized word that does not start a sentence is a name: never repaired, never a suspect.
    static func isNameMidSentence(_ pieces: [Piece], _ i: Int) -> Bool {
        guard let first = pieces[i].text.first, first.isUppercase else { return false }
        return !startsSentence(pieces, i)
    }

    /// Nothing before the word, or sentence-final punctuation.
    static func startsSentence(_ pieces: [Piece], _ i: Int) -> Bool {
        var j = i - 1
        while j >= 0 {
            if pieces[j].isWord { return false }
            if let end = pieces[j].text.last(where: { !$0.isWhitespace && !"«»\"“”„'(".contains($0) }) {
                return ".!?…".contains(end)
            }
            j -= 1
        }
        return true
    }

    static func separatedBySpace(_ pieces: [Piece], _ i: Int) -> Bool {
        i + 2 < pieces.count && pieces[i + 1].text == " " && pieces[i].cyrillic && pieces[i + 2].cyrillic
    }

    // MARK: Repair

    public func repair(_ text: String) -> GluedWordsResult {
        // 0. COPILOT-42 R-03: a sound-alike lead-in of «Що таке» / «Что такое».
        let (text, leadInRepairs) = restoreLeadIns(text)
        let lang = Self.language(of: text)
        let prefixes = Self.prefixes(lang), tails = Self.tails(lang)
        let prefixSet = Set(prefixes)
        var p = Self.pieces(text)
        var repairs: [GluedWordsRepair] = leadInRepairs

        // 1. Join: preposition + word whose join is a term, or whose second part is unknown.
        var i = 0
        while i < p.count {
            if p[i].cyrillic, Self.separatedBySpace(p, i), !Self.isNameMidSentence(p, i + 2) {
                let a = p[i].text, b = p[i + 2].text, lb = b.lowercased()
                if prefixSet.contains(a.lowercased()), lb.count >= 3, !Self.pronouns.contains(lb) {
                    let joined = a + b
                    let lj = joined.lowercased()
                    if isStrictlyKnown(lj), !isKnown(lb) || isTerm(lj) {
                        repairs.append(GluedWordsRepair(heard: a + " " + b, meant: joined))
                        p.replaceSubrange(i...(i + 2), with: [Piece(text: joined, isWord: true)])
                    }
                }
            }
            i += 1
        }

        // 2–4. Words no dictionary knows: shifted boundary next to another unknown word, prefix split, shifted boundary next
        // to a known word, tail split («схемаб ази» is a shift, not «схема б»). `splitOtherForms` off: a word whose other form is known is never split (measured:
        // no gain in false changes, fewer repairs — so on by default).
        i = 0
        while i < p.count {
            guard p[i].cyrillic, !Self.isNameMidSentence(p, i), !isStrictlyKnown(p[i].text) else { i += 1; continue }
            let w = p[i].text, lw = w.lowercased()
            let hasPrev = i >= 2 && Self.separatedBySpace(p, i - 2) && !Self.isNameMidSentence(p, i - 2)
            let hasNext = Self.separatedBySpace(p, i) && !Self.isNameMidSentence(p, i + 2)
            let prevUnknown = hasPrev && !isStrictlyKnown(p[i - 2].text)
            let nextUnknown = hasNext && !isStrictlyKnown(p[i + 2].text)
            if nextUnknown, let (x, y) = shift(w, p[i + 2].text) {
                repairs.append(GluedWordsRepair(heard: w + " " + p[i + 2].text, meant: x + " " + y))
                p[i].text = x; p[i + 2].text = y
                i += 3; continue
            }
            if prevUnknown, let (x, y) = shift(p[i - 2].text, w) {
                repairs.append(GluedWordsRepair(heard: p[i - 2].text + " " + w, meant: x + " " + y))
                p[i - 2].text = x; p[i].text = y
                i += 1; continue
            }
            guard splitOtherForms || !hasKnownOtherForm(lw) else { i += 1; continue }
            let atStart = Self.startsSentence(p, i)
            if lw.count >= 4, let (head, rest) = splitPrefix(w, atStart ? prefixes + Self.startConjunctions : prefixes) {
                repairs.append(GluedWordsRepair(heard: w, meant: head + " " + rest))
                p.replaceSubrange(i...i, with: [Piece(text: head, isWord: true), Piece(text: " ", isWord: false),
                                                Piece(text: rest, isWord: true)])
                i += 3; continue
            }
            if hasNext, let (x, y) = shift(w, p[i + 2].text) {
                repairs.append(GluedWordsRepair(heard: w + " " + p[i + 2].text, meant: x + " " + y))
                p[i].text = x; p[i + 2].text = y
                i += 3; continue
            }
            if hasPrev, let (x, y) = shift(p[i - 2].text, w) {
                repairs.append(GluedWordsRepair(heard: p[i - 2].text + " " + w, meant: x + " " + y))
                p[i - 2].text = x; p[i].text = y
                i += 1; continue
            }
            if lw.count >= 4, let (base, tail) = splitTail(w, tails) {
                repairs.append(GluedWordsRepair(heard: w, meant: base + " " + tail))
                p.replaceSubrange(i...i, with: [Piece(text: base, isWord: true), Piece(text: " ", isWord: false),
                                                Piece(text: tail, isWord: true)])
                i += 3; continue
            }
            i += 1
        }

        // 5. Suspects.
        var suspects: [String] = []
        for j in p.indices where p[j].cyrillic && p[j].text.filter(\.isLetter).count >= 5 {
            let w = p[j].text
            if !Self.isNameMidSentence(p, j), !isKnown(w), !suspects.contains(w) { suspects.append(w) }
        }
        return GluedWordsResult(text: p.map(\.text).joined(), repairs: repairs, suspects: suspects,
                                leadIns: leadInRepairs.count)
    }

    /// The longest prefix whose rest is a known word (3+ letters; 4+ after a one-letter preposition) in a form the
    /// preposition can govern (`governs`).
    func splitPrefix(_ w: String, _ prefixes: [String]) -> (String, String)? {
        let lw = w.lowercased()
        for pre in prefixes where lw.hasPrefix(pre) {
            let rest = String(w.dropFirst(pre.count))
            guard rest.count >= (pre.count == 1 ? 4 : 3), rest.first?.isLetter == true,
                  Self.governs(pre, rest.lowercased()), isStrictlyKnown(rest) else { continue }
            return (String(w.prefix(pre.count)), rest)
        }
        return nil
    }

    // MARK: Case government (COPILOT-41: prefix compounds «підграф», «надклас», «недетермінований» are not split)

    /// Prepositions that never take the accusative: a rest that is a bare consonant stem (a nominative noun) is a compound.
    static let noAccusative: Set<String> = ["від", "од", "от", "до", "без", "для", "з", "із", "зі", "зо", "с", "со", "из",
        "при", "к", "ко", "о", "об", "обо"]
    /// Prepositions of place that take the instrumental here («перед запитом», «над таблицею», «під навантаженням»).
    static let instrumental: Set<String> = ["перед", "пред", "над", "під", "под", "між", "между"]
    static let obliqueConsonantEndings = ["ів", "їв", "ов", "ев", "ёв", "ей", "ом", "ем", "ём", "ам", "ям", "ах", "ях",
        "им", "ым", "их", "ых", "ій"]
    static let instrumentalEndings = ["ом", "ем", "ём", "єм", "ям", "ою", "ею", "єю", "ой", "ей", "ами", "ями", "ими", "ыми",
        "ім", "им", "ым", "ми"]
    static let adjectiveEndings = ["ий", "ій", "ый", "ой", "ая", "яя", "ое", "ее", "ые", "ие", "ого", "его", "ому", "ему",
        "ими", "ыми", "их", "ых", "а", "е", "і"]
    /// «Ачому так?» — a sentence-initial conjunction is split only before a question or function word.
    static let afterStartConjunction: Set<String> = ["чому", "що", "як", "де", "коли", "чим", "хто", "навіщо", "якщо",
        "потім", "також", "тоді", "тепер", "ось", "почему", "что", "как", "где", "когда", "чем", "кто", "зачем", "если",
        "потом", "также", "тогда", "теперь", "вот", "так", "це", "это", "ще", "ещё", "еще"]

    static func governs(_ pre: String, _ rest: String) -> Bool {
        if startConjunctions.contains(pre) { return afterStartConjunction.contains(rest) }
        if pre == "не" || pre == "ні" { return !adjectiveEndings.contains { rest.hasSuffix($0) && rest.count > $0.count + 2 } }
        if instrumental.contains(pre) { return instrumentalEndings.contains { rest.hasSuffix($0) } }
        if noAccusative.contains(pre), let last = rest.last, !"аеєиіїоуюяыэьй".contains(last) {
            return obliqueConsonantEndings.contains { rest.hasSuffix($0) }
        }
        return true
    }

    func splitTail(_ w: String, _ tails: [String]) -> (String, String)? {
        let lw = w.lowercased()
        for tail in tails where lw.hasSuffix(tail) {
            let base = String(w.dropLast(tail.count))
            guard base.count >= 3, base.last?.isLetter == true, isStrictlyKnown(base) else { continue }
            return (base, String(w.suffix(tail.count)))
        }
        return nil
    }

    /// Move 1–2 letters across the boundary of `a b`; both results must be known.
    func shift(_ a: String, _ b: String) -> (String, String)? {
        for k in 1...2 {
            if b.count > k {
                let x = a + b.prefix(k), y = String(b.dropFirst(k))
                if isStrictlyKnown(x), isStrictlyKnown(y) { return (x, y) }
            }
            if a.count > k {
                let x = String(a.dropLast(k)), y = String(a.suffix(k)) + b
                if isStrictlyKnown(x), isStrictlyKnown(y) { return (x, y) }
            }
        }
        return nil
    }

    // MARK: Hint and log

    /// COPILOT-41 R-05: « (?)» after the first whole-word occurrence of each suspect.
    public static func mark(_ text: String, suspects: [String]) -> String {
        var out = text
        for s in suspects where !s.isEmpty {
            var from = out.startIndex
            while let r = out.range(of: s, range: from..<out.endIndex) {
                let before = r.lowerBound == out.startIndex ? nil : out[out.index(before: r.lowerBound)]
                let after = r.upperBound == out.endIndex ? nil : out[r.upperBound]
                let isWord: (Character?) -> Bool = { c in c.map { $0.isLetter || isApostrophe($0) } ?? false }
                if !isWord(before), !isWord(after) {
                    out.insert(contentsOf: marker, at: r.upperBound)
                    break
                }
                from = r.upperBound
            }
        }
        return out
    }

    public enum LogStage: String, Sendable { case check, deliver }

    /// Counts only — never the words. COPILOT-42 R-04: `check` = the check input, `deliver` = the answered question.
    public static func logLine(turn: Int, stage: LogStage, result: GluedWordsResult, ms: Int) -> String {
        "glued_words turn=\(turn) stage=\(stage.rawValue) repaired=\(result.repairs.count) leadin=\(result.leadIns) "
            + "suspects=\(result.suspects.count) ms=\(ms)"
    }

    /// COPILOT-42 R-05: general words (and call jargon) the macOS uk / ru dictionaries miss, found by a probe over the
    /// repository's synthetic texts and the live «різняється» suspect. Exact forms, not stems: they are strictly known
    /// (never split, never suspects), so a loose stem must not make other words known.
    public static let commonWords: Set<String> = [
        // uk
        "різняється", "різняться", "різниться", "різнитися", "різнився", "різнилася", "різнилося", "різнилися",
        "різнитиметься", "різнитимуться", "зіставляємо", "зіставляєте", "зіставляють", "зіставляє", "зіставляти",
        "зіставити", "зіставив", "зіставлення", "шифрується", "шифруються", "мінімальність", "мінімальності", "проді",
        "трекері",
        // ru
        "распознавание", "распознавания", "распознаванию", "распознаванием", "распознавании", "подстройка",
        "подстройки", "подстройку", "подстройкой", "экспоненциальный", "экспоненциальная", "экспоненциальной",
        "экспоненциального", "экспоненциально", "логистический", "логистическая", "логистическую", "логистической",
        "претензионный", "претензионная", "претензионного", "двухфакторный", "двухфакторная", "двухфакторную",
        "двухфакторной", "созвон", "созвона", "созвоне", "созвоном", "созвоны", "проде", "трекере",
    ]

    // MARK: Lead-in (COPILOT-42 R-03)

    /// Real words Whisper hears for a sentence-initial «Що таке» / «Что такое» (live test 2026-12-10).
    static let leadInHeard: [String] = ["все-таки", "все таки", "все таке", "все-таке", "всё-таки", "всё таки", "ще таке",
                                        "ще таки", "що таки"].sorted { $0.count > $1.count }
    /// Words after the lead-in that make it a real remark («все-таки я думаю», «все-таки цікаво»), not a question.
    static let leadInStop: Set<String> = [
        "я", "ти", "ви", "ми", "він", "вона", "воно", "вони", "це", "то", "так", "ні", "не", "ну", "мені", "нам", "вам",
        "тобі", "йому", "їй", "їм", "мене", "тебе", "нас", "вас", "його", "її", "їх", "було", "буде", "є", "був", "була",
        "були", "треба", "можна", "цікаво", "добре", "краще", "гірше", "важливо", "правда", "вірно", "зрозуміло", "ясно",
        "згоден", "згодна", "гаразд", "дякую", "мабуть", "можливо", "точно", "питання", "запитання", "слово", "думаю",
        "здається", "варто",
        "ты", "вы", "мы", "он", "она", "оно", "они", "это", "нет", "мне", "тебе", "ему", "ей", "им", "меня", "тебя",
        "ее", "её", "их", "будет", "есть", "был", "была", "были", "надо", "нужно", "интересно", "хорошо", "лучше",
        "хуже", "важно", "верно", "понятно", "согласен", "согласна", "ладно", "спасибо", "наверное", "возможно",
        "вопрос", "кажется", "стоит",
        // A preposition, conjunction or possessive is a remark («все-таки на мою думку») or a choice («Kafka чи RabbitMQ»).
        "з", "із", "зі", "на", "в", "у", "по", "до", "від", "для", "про", "при", "за", "над", "під", "без", "через", "перед",
        "після", "а", "але", "чи", "або", "якщо", "що", "як", "коли", "бо", "тому", "мій", "моя", "моє", "мої", "мою", "наш",
        "наша", "ваш", "ваша", "свій", "цей", "ця", "це", "цьому", "цим", "цього", "ці", "цю", "такий",
        "с", "со", "во", "о", "об", "к", "ко", "от", "из", "под", "после", "но", "или", "если", "что", "как", "когда",
        "потому", "мой", "моё", "мои", "свой", "этот", "эта", "эти", "этом", "этого", "эту", "такой",
    ]

    /// Past tense, 1st person singular and «-но» adverbs: «все-таки вийшло», «все-таки пропоную», «все-таки складно».
    static let leadInRemarkEndings = ["ала", "ила", "яла", "ела", "али", "или", "яли", "ало", "ило", "яло", "шло", "шла",
                                      "шли", "ав", "ив", "яв", "ув", "ую", "юю", "аю", "яю"]

    /// Verb endings (reflexive, present / future plural): «все-таки спробуємо», «все-таки договорились» are remarks.
    static let leadInVerbEndings = ["ся", "сь", "ємо", "емо", "имо", "імо", "ете", "єте", "ите", "іте", "ють", "ют",
                                    "уть", "ешь", "ишь", "ем", "ём", "ає", "яє", "ує", "ает", "яет", "ует", "еет"]

    /// A sentence = a sound-alike lead-in + 1–3 words (no stop word, no verb ending, one of 4+ letters) → «Що таке …?» /
    /// «Что такое …?».
    func restoreLeadIns(_ text: String) -> (text: String, repairs: [GluedWordsRepair]) {
        let lang = Self.language(of: text)
        let russian = lang == .ru || (lang == .both && sessionLanguage == "ru")
        let lead = russian ? "Что такое" : "Що таке"
        var out = "", repairs: [GluedWordsRepair] = []
        let chars = Array(text)
        var i = 0
        while i < chars.count {
            // One sentence: up to and including a run of sentence-final punctuation.
            var j = i, end = i
            while j < chars.count {
                end = j
                while end < chars.count, ".!?…".contains(chars[end]) { end += 1 }
                // A dot inside a token («Node.js») does not end the sentence.
                if end > j, end == chars.count || chars[end].isWhitespace { break }
                j = max(end, j + 1)
                end = j
            }
            let body = String(chars[i..<j]), punct = String(chars[j..<end])
            if let (heard, rest) = leadIn(body) {
                let leading = String(body.prefix { $0.isWhitespace })
                out += leading + lead + " " + rest + "?"
                repairs.append(GluedWordsRepair(heard: heard, meant: lead))
            } else {
                out += body + punct
            }
            i = end
        }
        return (out, repairs)
    }

    private func leadIn(_ body: String) -> (heard: String, rest: String)? {
        let trimmed = body.drop { $0.isWhitespace }
        let lower = trimmed.lowercased()
        for variant in Self.leadInHeard where lower.hasPrefix(variant) {
            let after = trimmed.dropFirst(variant.count)
            guard let next = after.first, next.isWhitespace || next == "," else { continue }
            let rest = after.drop { $0.isWhitespace || $0 == "," }.trimmingCharacters(in: .whitespaces)
            let words = Self.letterRuns(rest.lowercased())
            guard (1...3).contains(words.count), !words.contains(where: Self.leadInStop.contains),
                  !words.contains(where: { w in w.count >= 4 && Self.leadInVerbEndings.contains { w.hasSuffix($0) } }),
                  !words.contains(where: { w in w.count >= 5 && Self.leadInRemarkEndings.contains { w.hasSuffix($0) } }),
                  !words.contains(where: { $0.count >= 6 && $0.hasSuffix("но") }),
                  words.contains(where: { $0.count >= 4 }) else { return nil }
            return (String(trimmed.prefix(variant.count)), rest)
        }
        return nil
    }
}

/// One line of `evals/gluing/catalog.jsonl` (COPILOT-41 R-02).
public struct GluedWordsCatalogCase: Sendable, Decodable {
    public var id: String
    public var lang: String
    public var kind: String
    public var text: String
    public var expected: String
    public var suspect: String?
    public var meant: String?
    public static func decode(_ line: String) throws -> GluedWordsCatalogCase {
        try JSONDecoder().decode(GluedWordsCatalogCase.self, from: Data(line.utf8))
    }
}

/// COPILOT-41 R-01: the macOS system spell checker (AppKit, no new dependency). A word is known when any of the given
/// languages knows it. Calls are serialized behind a lock and cached.
public final class SystemSpellLexicon: WordLexicon, @unchecked Sendable {
    public static let shared = SystemSpellLexicon(languages: ["uk", "ru"])

    public let languages: [String]
    /// Static: every instance talks to the one `NSSpellChecker.shared` (init, `hasLanguages` and checks).
    private static let lock = NSLock()
    private var cache: [String: Bool] = [:]

    public static func hasLanguages(_ languages: [String]) -> Bool {
        let available = availableLanguages()
        return languages.allSatisfy { available.contains($0) }
    }

    public init(languages: [String]) {
        let available = Self.availableLanguages()
        self.languages = languages.filter { available.contains($0) }
    }

    private static func availableLanguages() -> Set<String> {
        lock.lock()
        defer { lock.unlock() }
        return Set(NSSpellChecker.shared.availableLanguages)
    }

    public var isAvailable: Bool { !languages.isEmpty }

    /// Loads the dictionaries (the first check is slow) — call off the main thread at session start.
    public func warmUp() { _ = knows("потоку") }

    public func knows(_ word: String) -> Bool {
        Self.lock.lock()
        defer { Self.lock.unlock() }
        if let hit = cache[word] { return hit }
        let checker = NSSpellChecker.shared
        var forms = [word]
        if word.contains(where: GluedWords.isApostrophe) {
            for a in ["'", "’", "ʼ"] { forms.append(String(word.map { GluedWords.isApostrophe($0) ? Character(a) : $0 })) }
        }
        let known = languages.contains { lang in
            forms.contains { form in
                checker.checkSpelling(of: form, startingAt: 0, language: lang, wrap: false, inSpellDocumentWithTag: 0,
                                      wordCount: nil).location == NSNotFound
            }
        }
        if cache.count > 20_000 { cache.removeAll() }
        cache[word] = known
        return known
    }
}

/// COPILOT-41 R-06: the catalog measure (`copilot-eval gluing`).
public enum GluedWordsEval {
    public struct Row: Sendable {
        public let item: GluedWordsCatalogCase
        public let result: GluedWordsResult
        public init(item: GluedWordsCatalogCase, result: GluedWordsResult) { self.item = item; self.result = result }
        public var exact: Bool { result.text == item.expected }
        public var changed: Bool { result.text != item.text }
        public var marked: Bool { !result.suspects.isEmpty }
    }

    public struct Line: Sendable, Equatable {
        public let lang: String, kind: String
        public let total: Int, exact: Int, changed: Int, marked: Int, suspectHit: Int, suspectCases: Int
    }

    /// Thresholds (spec R-06): `glued` restored ≥ 90 % and `clean` changed ≤ 2 %, per language.
    public static let gluedMin = 0.90
    public static let cleanChangedMax = 0.02

    public static func lines(_ rows: [Row]) -> [Line] {
        var keys: [(String, String)] = []
        for r in rows where !keys.contains(where: { $0 == (r.item.lang, r.item.kind) }) { keys.append((r.item.lang, r.item.kind)) }
        return keys.map { lang, kind in
            let g = rows.filter { $0.item.lang == lang && $0.item.kind == kind }
            let withSuspect = g.filter { $0.item.suspect != nil }
            return Line(lang: lang, kind: kind, total: g.count, exact: g.filter(\.exact).count, changed: g.filter(\.changed).count,
                        marked: g.filter(\.marked).count,
                        suspectHit: withSuspect.filter { $0.result.suspects.contains($0.item.suspect ?? "") }.count,
                        suspectCases: withSuspect.count)
        }
    }

    public static func passed(_ lines: [Line]) -> Bool {
        lines.allSatisfy { l in
            switch l.kind {
            case "glued", "leadin": Double(l.exact) >= gluedMin * Double(l.total)   // COPILOT-42 R-03: leadin ≥ 90 %
            case "clean": Double(l.changed) <= cleanChangedMax * Double(l.total)
            case "leadin-clean": l.changed == 0
            default: true
            }
        }
    }
}
