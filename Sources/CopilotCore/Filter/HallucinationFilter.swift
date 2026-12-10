import Foundation

/// Известные «выдумки» Whisper на тишине и шуме (живой лог COPILOT-05, 2026-10-23: «Дякую!» без речи).
/// Модель училась на субтитрах видео, поэтому на пустом звуке пишет концовки роликов. Отбрасываются только
/// короткие реплики (≤ 2,5 с), целиком совпадающие с такой фразой: настоящее «Спасибо» в длинной фразе остаётся.
///
/// COPILOT-30: на шмыганье, кашель и вдох Whisper пишет пометку звука («Сміх», «Кашель») или междометие
/// («Шшш», «Кхм») — такая реплика целиком из пометок тоже выдумка. Титр «Субтитрувальниця …» — до 6 с.
public enum HallucinationFilter {
    public static let maxAudioSeconds = 2.5
    /// Титр субтитров длиннее концовок: в живом логе COPILOT-29 он шёл 2,8 с.
    public static let maxCreditSeconds = 6.0

    static let phrases: Set<String> = [
        // uk
        "дякую", "дякую за перегляд", "дякую за увагу", "дякую за підписку", "підписуйтесь на канал",
        "субтитри створено спільнотою amara.org", "продовження буде",
        "увага на екран", // COPILOT-31 retest 4: заполнитель трёх ретестов (1,1–2,2 с), никогда не вопрос
        // ru
        "спасибо", "спасибо за просмотр", "спасибо за внимание", "продолжение следует", "подписывайтесь на канал",
        "внимание на экран",
        // COPILOT-45: фоновая чужая речь при заданном языке сессии давала «конец брифинга» в обоих каналах.
        "кінець брифінгу", "кінець брифінґу", "конец брифинга", "end of briefing", "end of the briefing",
        "субтитры сделал dimatorzok", "редактор субтитров а.семкин корректор а.егорова", "субтитры создавал dimatorzok",
        // en
        "thank you", "thanks for watching", "thank you for watching", "please subscribe", "you", "bye",
    ]

    /// COPILOT-31 retest: концовки роликов из нескольких слов Groq возвращал и на шуме 6,0–7,8 с, а целиком такую
    /// фразу никто не говорит вместо вопроса. Они отбрасываются при любой длине; «дякую» / «thank you» одним
    /// словом остаются под порогом 2,5 с — их могут сказать по-настоящему.
    static let outroPhrases: Set<String> = phrases.filter { $0.split(separator: " ").count >= 2 && $0 != "thank you" }

    /// Пометки звуков, которые Whisper пишет вместо текста (uk / ru / en). Обычные слова, которые бывают ответом
    /// («Музика», «Тиша», «Music»), сюда не входят.
    static let soundEvents: Set<String> = [
        // uk
        "сміх", "сміється", "сміються", "кашель", "кашляє", "чхання", "чхає", "сопіння", "шмигання", "зітхання",
        "зітхає", "оплески", "аплодисменти",
        // ru
        "смех", "смеется", "смеётся", "смеются", "кашляет", "чихание", "чихает", "сопение", "шмыганье", "шмыгание",
        "вздох", "вздыхает",
        // en
        "laughter", "laughs", "laughing", "coughs", "coughing", "sneezes", "sneezing",
        "sniffs", "sniffing", "sighs", "applause",
    ]

    /// Междометия без слов: «шшш», «тсс», «кхм», «хм», «гм», «ммм», «ху», «пф», «апчхи», «кхе», «ахем» (кириллица и латиница).
    static let interjection = try! NSRegularExpression(
        pattern: #"^(ш{2,}|тс+|кх+м+|кх+е+|х+м+|г+м+|м{2,}|х+у+|пф+|апчх+и+|а+хем|sh{2,}|hm+|m{3,}|ahem|achoo)$"#)

    /// Начала титров субтитров; дальше — имя или сайт.
    static let creditPrefixes = [
        "субтитрувальниц", "субтитри створ", "субтитри зроб", "субтитри підготув",
        "субтитры сделал", "субтитры подготов", "субтитры создавал", "субтитровщи", "редактор субтитров",
        "subtitles by",
    ]

    /// `lowConfidence` — облачный STT сам пометил расшифровку неуверенной (COPILOT-31 retest 2): одиночная благодарность
    /// или пометка звука тогда выдумка при любой длине отрезка (в живом логе — 3,0–5,3 с шума).
    public static func isLikely(_ text: String, audioSeconds: Double, lowConfidence: Bool = false, isPartial: Bool = false) -> Bool {
        // COPILOT-31 retest 4: итог из одной пунктуации («.» на первом клипе 852 мс) — не речь при любой длине.
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty, trimmed.unicodeScalars.allSatisfy({ !CharacterSet.alphanumerics.contains($0) }) { return true }
        let normalized = normalize(text)
        guard !normalized.isEmpty else { return false }
        let words = normalized.split(separator: " ")
        if audioSeconds <= maxCreditSeconds, words.count <= 8, creditPrefixes.contains(where: normalized.hasPrefix) { return true }
        // COPILOT-45: реплика целиком из таких фраз (в том числе повтор дважды) — тоже выдумка.
        let sentences = normalized.split(separator: ".").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if !sentences.isEmpty, sentences.allSatisfy(outroPhrases.contains) { return true }
        if isPartial, words.allSatisfy({ isSoundTag(String($0)) }) { return true }
        if isInterjectionOnly(words) { return true }
        guard audioSeconds <= maxAudioSeconds || lowConfidence else { return false }
        if phrases.contains(normalized) { return true }
        return words.allSatisfy { isSoundTag(String($0)) }
    }

    /// COPILOT-31 retest 3: реплика только из междометий («кхм-кхм-кхм» на кашле, 3,35 с, уверенная расшифровка) —
    /// не вопрос при любой длине. Пометки звуков («Сміх») остаются под порогом: длинный клип с ними бывает речью.
    static func isInterjectionOnly(_ words: [Substring]) -> Bool {
        !words.isEmpty && words.allSatisfy { isInterjection(String($0)) }
    }

    static func isSoundTag(_ word: String) -> Bool {
        let w = word.trimmingCharacters(in: CharacterSet(charactersIn: "."))
        guard !w.isEmpty else { return false }
        return soundEvents.contains(w) || isInterjection(w)
    }

    static func isInterjection(_ word: String) -> Bool {
        let w = word.trimmingCharacters(in: CharacterSet(charactersIn: "."))
        guard !w.isEmpty else { return false }
        return interjection.firstMatch(in: w, range: NSRange(w.startIndex..., in: w)) != nil
    }

    /// Дефисы и тире — разделители слов (COPILOT-31 retest 3): «кхм-кхм» → «кхм кхм», а не одно слово «кхмкхм».
    static let wordDashes = CharacterSet(charactersIn: "-‐‑‒–—")

    static func normalize(_ text: String) -> String {
        text.lowercased()
            .components(separatedBy: wordDashes).joined(separator: " ")
            .components(separatedBy: CharacterSet.letters.union(.whitespaces).union(CharacterSet(charactersIn: ".")).inverted).joined()
            .trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: ".")))
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
