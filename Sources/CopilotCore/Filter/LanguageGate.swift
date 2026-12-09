import Foundation
import NaturalLanguage

/// Фильтр языка реплики — COPILOT-05 R-05, R-06. Чистая логика: итоговый текст → «оставить» или «серым с причиной».
///
/// - Разрешено: Українська / Русский → {uk, ru} (одна группа: Parakeet пишет украинскую речь то «по-русски», Q7);
///   English → {en}; Auto → {uk, ru, en} (Q12).
/// - Латинские слова внутри фразы на разрешённом языке не мешают: фраза оценивается по большинству слов (Q9).
/// - Целиком английская фраза при uk/ru отбрасывается в любом канале, включая звонок (COPILOT-16 R-01; Q8 из COPILOT-05
///   «в звонке английский проходит» отменено): проходит только короткая (≤ 4 значимых слов) фраза из терминов словаря (Q9).
///   Так же отбрасывается «псевдоанглийский» — немецкая речь, которую распознали как английские слова (R-02).
/// - Фраза короче 3 слов, язык которой не очевиден, не отбрасывается: лучше пропустить шум, чем потерять вопрос.
public struct LanguageGate: Sendable {
    public enum Channel: String, Sendable {
        /// Звук приложения созвона — интервьюеры.
        case call
        /// Микрофон Mac.
        case mic
        /// «Весь системный звук»: кроме звонка там видео и уведомления. Правила языка с COPILOT-16 одинаковы для всех каналов.
        case allSystem
    }

    public enum Verdict: Sendable, Equatable {
        case keep
        /// Код языка фразы («de», «en», «uk/ru») — для серой строки и журнала.
        case drop(language: String)
    }

    public var allowed: Set<String>
    public var terms: TermDictionary

    /// Не больше стольких слов в английской фразе-термине (Q9).
    public static let maxTermPhraseWords = 4
    /// Короче — язык не очевиден, фраза не отбрасывается.
    public static let minWordsToDrop = 3

    public init(setting: RecognitionLanguage, terms: TermDictionary = TermDictionary()) {
        switch setting {
        case .uk, .ru: allowed = ["slavic"]
        case .en: allowed = ["en"]
        case .auto: allowed = ["slavic", "en"]
        }
        self.terms = terms
    }

    public func check(_ text: String, channel: Channel) -> Verdict {
        let words = Self.words(text)
        // COPILOT-37 R-18: речь на чужом языке под подсказкой uk/ru Parakeet пишет как «числовой мусор» («80%, 60-1.»,
        // «Der 20-80-20.»): слов почти нет, а язык не определить, и такая фраза проходила как «не очевидная».
        if Self.isNumericNoise(text, words: words, terms: terms) { return .drop(language: "?") }
        guard !words.isEmpty else { return .keep }
        let cyrillic = words.filter(Self.isCyrillic).count
        let latin = words.filter(Self.isLatin).count
        let other = words.count - cyrillic - latin

        // Латинские термины словаря в русской/украинской фразе не перевешивают кириллицу («Что такое Spring Boot Data JPA»).
        let foreignLatin = words.filter { Self.isLatin($0) && !terms.words.contains($0) }.count
        if cyrillic > 0 && cyrillic >= foreignLatin && cyrillic >= other || cyrillic >= latin && cyrillic >= other {
            return allowed.contains("slavic") || words.count < Self.minWordsToDrop ? .keep : .drop(language: "uk/ru")
        }
        if other > latin {
            return words.count < Self.minWordsToDrop ? .keep : .drop(language: Self.dominantLanguage(text) ?? "?")
        }
        // Латиница: английский или другой язык (немецкий из ТВ и т. п.).
        let allTerms = terms.allTerms(words)
        // Лимит — по значимым словам: «pull request and code review» — четыре термина.
        let meaningful = words.filter { !BuiltinTerms.glue.contains($0) }.count
        if allTerms && meaningful <= Self.maxTermPhraseWords { return .keep }
        let language = Self.dominantLanguage(text)
        let isEnglish = language == nil || language == "en"
        if !isEnglish {
            // Короткое или похожее на набор терминов («Kubernetes Deployment») — не отбрасываем.
            if words.count < Self.minWordsToDrop || allTerms { return .keep }
            return .drop(language: language ?? "?")
        }
        // COPILOT-16 R-01: канал не важен — английский целиком проходит только если он разрешён (English/Auto).
        if allowed.contains("en") { return .keep }
        return words.count < Self.minWordsToDrop ? .keep : .drop(language: "en")
    }

    // MARK: Разбор

    static func words(_ text: String) -> [String] {
        text.lowercased()
            .split { !($0.isLetter || $0.isNumber || $0 == "'" || $0 == "’" || $0 == "-" || $0 == "+" || $0 == "#" || $0 == "/" || $0 == ".") }
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".-/'’")) }
            .filter { $0.contains { $0.isLetter } }
    }

    /// Числа вместо слов: не меньше `minNumberRuns` чисел, слов (букв) меньше, чем чисел, ни одного кириллического слова
    /// и слова — не только термины словаря («Python 3.11 and Java 17»). Вопрос так не звучит ни на одном языке:
    /// в нём есть слова. Фразы с кириллицей этим правилом не затрагиваются.
    static let minNumberRuns = 3

    static func isNumericNoise(_ text: String, words: [String], terms: TermDictionary) -> Bool {
        if words.contains(where: isCyrillic) { return false }
        var runs = 0
        var inRun = false
        for ch in text {
            let digit = ch.isNumber
            if digit && !inRun { runs += 1 }
            inRun = digit
        }
        guard runs >= minNumberRuns, words.count < runs else { return false }
        return !terms.allTerms(words)
    }

    static func isCyrillic(_ word: String) -> Bool {
        word.unicodeScalars.contains { (0x0400...0x04FF).contains($0.value) }
    }

    static func isLatin(_ word: String) -> Bool {
        !isCyrillic(word) && word.unicodeScalars.contains { $0.properties.isAlphabetic && $0.value < 0x0250 }
    }

    /// Язык латинского текста по Apple NaturalLanguage (на устройстве). nil — не определён.
    static func dominantLanguage(_ text: String) -> String? {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        guard let (language, probability) = recognizer.languageHypotheses(withMaximum: 1).first, probability >= 0.5 else { return nil }
        return language.rawValue
    }
}

/// Словарь английских терминов, которые сохраняются в речи на другом языке (COPILOT-05 R-05, Q9):
/// встроенный IT-список, слова латиницей из резюме, вакансии и базы вопросов.
public struct TermDictionary: Sendable, Equatable {
    public private(set) var words: Set<String>

    public init(extra: [String] = []) {
        words = BuiltinTerms.words
        add(texts: extra)
    }

    /// Слова латиницей из текстов профиля (резюме, вакансия, вопросы и ответы базы).
    public mutating func add(texts: [String]) {
        for text in texts {
            for word in LanguageGate.words(text) where LanguageGate.isLatin(word) && word.count >= 2 {
                words.insert(word)
            }
        }
    }

    /// Словарь сессии (COPILOT-32 R-18): встроенный список, слова латиницей из резюме, вакансии, фактов и базы,
    /// плюс термины владельца — профиля (`terms.md`) и сессии, вместе с вариантами написания.
    public static func forProfile(_ profile: Profile, cards: [BankCard], sessionTerms: [String] = []) -> TermDictionary {
        let cardTexts = cards.flatMap { $0.questions + [$0.answer] }
        let owner = (profile.terms + sessionTerms).flatMap { [TermBank.head(of: $0)] + TermBank.variants(of: $0) }
        return TermDictionary(extra: [profile.resume, profile.job, profile.stories] + cardTexts + owner)
    }

    /// Все слова фразы — термины или служебные слова между ними («CI and CD», «pull request»).
    public func allTerms(_ phraseWords: [String]) -> Bool {
        let meaningful = phraseWords.filter { !BuiltinTerms.glue.contains($0) }
        return !meaningful.isEmpty && meaningful.allSatisfy { words.contains($0) }
    }
}
