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
        // ru
        "спасибо", "спасибо за просмотр", "спасибо за внимание", "продолжение следует", "подписывайтесь на канал",
        "субтитры сделал dimatorzok", "редактор субтитров а.семкин корректор а.егорова", "субтитры создавал dimatorzok",
        // en
        "thank you", "thanks for watching", "thank you for watching", "please subscribe", "you", "bye",
    ]

    /// Пометки звуков, которые Whisper пишет вместо текста (uk / ru / en).
    static let soundEvents: Set<String> = [
        // uk
        "сміх", "сміється", "сміються", "кашель", "кашляє", "чхання", "чхає", "сопіння", "шмигання", "зітхання",
        "зітхає", "дихання", "подих", "оплески", "аплодисменти", "музика", "шум", "тиша",
        // ru
        "смех", "смеется", "смеётся", "смеются", "кашляет", "чихание", "чихает", "сопение", "шмыганье", "шмыгание",
        "вздох", "вздыхает", "дыхание", "аплодисменты", "музыка", "тишина",
        // en
        "laughter", "laughs", "laughing", "laugh", "cough", "coughs", "coughing", "sneeze", "sneezes", "sneezing",
        "sniff", "sniffs", "sniffing", "sigh", "sighs", "breath", "breathing", "applause", "music", "noise", "silence",
    ]

    /// Междометия без слов: «шшш», «тсс», «кхм», «хм», «гм», «ммм», «ху», «пф», «апчхи», «кхе» (кириллица и латиница).
    static let interjection = try! NSRegularExpression(
        pattern: #"^(ш{2,}|тс+|кх+м+|кх+е+|х+м+|г+м+|м{2,}|х+у+|пф+|апчх+и+|sh{2,}|ts+|hm+|mm+|ahem|achoo)$"#)

    /// Начала титров субтитров; дальше — имя или сайт.
    static let creditPrefixes = [
        "субтитрувальниц", "субтитри створ", "субтитри зроб", "субтитри підготув", "субтитрував",
        "субтитры сделал", "субтитры подготов", "субтитры создавал", "субтитровщи", "редактор субтитров",
        "subtitles by",
    ]

    public static func isLikely(_ text: String, audioSeconds: Double) -> Bool {
        let normalized = normalize(text)
        guard !normalized.isEmpty else { return false }
        let words = normalized.split(separator: " ")
        if audioSeconds <= maxCreditSeconds, words.count <= 8, creditPrefixes.contains(where: normalized.hasPrefix) { return true }
        guard audioSeconds <= maxAudioSeconds else { return false }
        if phrases.contains(normalized) { return true }
        return words.allSatisfy { isSoundTag(String($0)) }
    }

    static func isSoundTag(_ word: String) -> Bool {
        let w = word.trimmingCharacters(in: CharacterSet(charactersIn: "."))
        guard !w.isEmpty else { return false }
        return soundEvents.contains(w)
            || interjection.firstMatch(in: w, range: NSRange(w.startIndex..., in: w)) != nil
    }

    static func normalize(_ text: String) -> String {
        text.lowercased()
            .components(separatedBy: CharacterSet.letters.union(.whitespaces).union(CharacterSet(charactersIn: ".")).inverted).joined()
            .trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: ".")))
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
