import Foundation

/// COPILOT-31 R-01: отпечаток prompt Whisper для лога — только числа (байты UTF-8, число терминов и предложений,
/// короткий хеш), никогда не текст. Хеш FNV-1a 32 стабилен между запусками: по нему видно, что два декодирования
/// получили один и тот же prompt.
public struct PromptFingerprint: Sendable, Equatable {
    public let bytes: Int
    public let terms: Int
    public let sentences: Int
    /// 8 шестнадцатеричных знаков; `none` — prompt не отправлялся.
    public let hash: String

    public init(_ prompt: String?) {
        let p = prompt?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        bytes = p.utf8.count
        guard !p.isEmpty else {
            terms = 0
            sentences = 0
            hash = "none"
            return
        }
        var h: UInt32 = 2_166_136_261
        for b in p.utf8 {
            h ^= UInt32(b)
            h = h &* 16_777_619
        }
        hash = String(format: "%08x", h)
        let parts = PromptBiasGuard.sentences(of: p)
        sentences = parts.count
        terms = parts.first(where: { PromptBiasGuard.termsLabel(of: $0) != nil }).map { sentence -> Int in
            let label = PromptBiasGuard.termsLabel(of: sentence)!
            let list = String(sentence.dropFirst(label.count))
            let commas = list.components(separatedBy: ", ").count
            let joined = [" та ", " и ", " and "].contains { list.contains($0) } ? 1 : 0
            return commas + joined
        } ?? 0
    }

    /// `bytes=… terms=… sentences=… hash=…` для `Log.metrics`.
    public var logFields: String { "bytes=\(bytes) terms=\(terms) sentences=\(sentences) hash=\(hash)" }
}

/// COPILOT-31 R-03: защита от смещения распознавания prompt'ом. Whisper читает prompt как предыдущий текст и на
/// созвучных словах «дописывает» в расшифровку редкие фразы карточек (живой тест COPILOT-30, utt 21). Слова банка —
/// это всё, что в prompt не из предложений-контекста (предыдущий вопрос, предмет).
public enum PromptBiasGuard {
    static let contextLabels = ["Попереднє питання: ", "Предыдущий вопрос: ", "Previous question: ", "Предмет: ", "Subject: "]
    static let termsLabels = ["Ключові терміни: ", "Ключевые термины: ", "Key terms: "]

    static func termsLabel(of sentence: String) -> String? { termsLabels.first { sentence.hasPrefix($0) } }

    /// Предложения prompt: конец — «.?!…» перед пробелом или в конце строки («Node.js», «3.5» не режутся).
    static func sentences(of prompt: String) -> [String] {
        var out: [String] = []
        var current = ""
        let chars = Array(prompt)
        for (i, ch) in chars.enumerated() {
            current.append(ch)
            if ".?!…".contains(ch), i + 1 == chars.count || chars[i + 1].isWhitespace {
                let s = current.trimmingCharacters(in: .whitespaces)
                if !s.isEmpty { out.append(s) }
                current = ""
            }
        }
        let tail = current.trimmingCharacters(in: .whitespaces)
        if !tail.isEmpty { out.append(tail) }
        return out
    }

    /// Основа слова для сравнения словоформ: строчные буквы, первые 5 знаков; слова короче 5 букв не считаются.
    public static func stem(_ word: String) -> String? {
        let letters = String(word.lowercased().unicodeScalars.filter { CharacterSet.letters.contains($0) || $0 == "'" || $0 == "’" })
        guard letters.count >= 5 else { return nil }
        return String(letters.prefix(5))
    }

    public static func words(_ text: String) -> [String] {
        text.split { !$0.isLetter && $0 != "'" && $0 != "’" && $0 != "-" }.map(String.init)
    }

    /// Основы слов банка в prompt: слова предложений без метки контекста, которых нет в предложениях контекста.
    public static func bankOnlyStems(prompt: String) -> Set<String> {
        var context = Set<String>()
        var bank = Set<String>()
        for sentence in sentences(of: prompt) {
            if let label = contextLabels.first(where: { sentence.hasPrefix($0) }) {
                words(String(sentence.dropFirst(label.count))).compactMap(stem).forEach { context.insert($0) }
            } else {
                let body = termsLabel(of: sentence).map { String(sentence.dropFirst($0.count)) } ?? sentence
                words(body).compactMap(stem).forEach { bank.insert($0) }
            }
        }
        return bank.subtracting(context)
    }

    /// Слова расшифровки, основа которых есть только в банковой части prompt.
    public static func suspects(decoded: String, prompt: String?) -> [String] {
        guard let prompt, !prompt.isEmpty else { return [] }
        let bank = bankOnlyStems(prompt: prompt)
        guard !bank.isEmpty else { return [] }
        return words(decoded).filter { stem($0).map(bank.contains) ?? false }
    }

    /// Только предложения контекста (предыдущий вопрос, предмет) — без банковой части; nil, если их нет.
    public static func contextOnly(_ prompt: String?) -> String? {
        guard let prompt else { return nil }
        let kept = sentences(of: prompt).filter { s in contextLabels.contains { s.hasPrefix($0) } }
        return kept.isEmpty ? nil : kept.joined(separator: " ")
    }

    /// Расшифровка без prompt тоже содержит каждое подозрительное слово (та же основа) — слова действительно звучали.
    public static func confirmed(_ suspects: [String], by alternative: String) -> Bool {
        let alt = Set(words(alternative).compactMap(stem))
        return suspects.allSatisfy { stem($0).map(alt.contains) ?? true }
    }
}
