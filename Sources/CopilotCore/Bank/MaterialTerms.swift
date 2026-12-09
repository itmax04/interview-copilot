import Foundation

/// COPILOT-35 R-05: session terms taken from the profile's materials, the job description (interviews) and the subject —
/// document names, abbreviations, technology names, headings and repeated phrases. Pure code, no network; the result lives
/// in memory and in the session config only (never logged as text).
public enum MaterialTerms {
    public static let defaultMaxCount = 20
    private static let maxTermLength = 45

    /// Terms in priority order: subject, document names, abbreviations / technologies, headings, repeated phrases.
    /// `ownerTerms` (profile `terms.md`, with spelling variants) are never repeated: the owner's entry wins.
    /// `language` is reserved: matching is by script, so one pass serves uk / ru / en alike.
    public static func extract(materials: [String], subject: String = "", jobDescription: String = "",
                               language: RecognitionLanguage = .uk, maxCount: Int = defaultMaxCount,
                               ownerTerms: [String] = []) -> [String] {
        _ = language
        let sources = materials + [jobDescription]
        var out: [String] = []
        var seen = Set<String>()
        for entry in ownerTerms {
            seen.insert(TermBank.head(of: entry).lowercased())
            for v in TermBank.variants(of: entry) { seen.insert(v.lowercased()) }
        }
        func add(_ raw: String) {
            let term = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard term.count >= 2, term.count <= maxTermLength, isListSafe(term) else { return }
            if seen.insert(term.lowercased()).inserted { out.append(term) }
        }

        add(subject.trimmingCharacters(in: .whitespacesAndNewlines))

        let documents = ranked(sources.flatMap(documentNames))
        documents.forEach(add)
        // «ISO» next to «ISO 27001» is not a second term.
        let documentWords = Set(documents.flatMap { $0.lowercased().split(whereSeparator: { $0 == " " || $0 == "/" }).map(String.init) })

        let nameTerms = ranked(sources.flatMap { $0.split(whereSeparator: \.isNewline).flatMap { names(inLine: String($0)) } })
        nameTerms.filter { !documentWords.contains($0.lowercased()) }.forEach(add)

        ranked(sources.flatMap(headings)).forEach(add)
        phrases(in: sources).forEach(add)
        return Array(out.prefix(max(0, maxCount)))
    }

    // MARK: Documents

    private static let cyr = "[а-яіїєґёыэъ'’]"
    private static let documentPatterns: [NSRegularExpression] = [
        // «Цивільний кодекс», «Кодекс законів про працю»
        "(?:[А-ЯІЇЄҐЁ]\(cyr)+[ \\t]+)?[Кк]одекс(?:[ \\t]+законів[ \\t]+про[ \\t]+\(cyr)+)?",
        // «Закон про захист прав споживачів», «Закон України про …»
        "[Зз]акон(?:[ \\t]+України)?[ \\t]+про(?:[ \\t]+\(cyr)+){1,3}",
        "Конституці[яї](?:[ \\t]+України)?",
        // Standards and specifications with a number.
        "\\b(?:ISO(?:/IEC)?|RFC|PEP|IEEE|NIST SP)[ \\t]*[0-9][0-9.\\-]*[0-9]",
    ].compactMap { try? NSRegularExpression(pattern: $0) }

    static func documentNames(in text: String) -> [String] {
        let range = NSRange(text.startIndex..., in: text)
        var out: [String] = []
        for re in documentPatterns {
            for m in re.matches(in: text, range: range) {
                if let r = Range(m.range, in: text) { out.append(String(text[r]).replacingOccurrences(of: "\t", with: " ")) }
            }
        }
        return out
    }

    // MARK: Abbreviations and technologies

    /// Latin tech names by the `VocabularyPrompt` rules plus Cyrillic abbreviations as written («КЗпП», «ЦК»).
    static func names(inLine line: String) -> [String] {
        var result = VocabularyPrompt.terms(in: line)
        let letters = line.filter(\.isLetter)
        let shouting = !letters.isEmpty && letters.allSatisfy(\.isUppercase) && line.split(separator: " ").count > 1
        if !shouting {
            for word in line.split(whereSeparator: { !($0.isLetter) }) where isCyrillicAbbreviation(word) { result.append(String(word)) }
        }
        return result
    }

    private static func isCyrillicAbbreviation(_ word: Substring) -> Bool {
        guard (2...6).contains(word.count),
              word.unicodeScalars.allSatisfy({ (0x0400...0x04FF).contains($0.value) }) else { return false }
        return word.filter(\.isUppercase).count >= 2
    }

    // MARK: Headings and phrases

    static func headings(in text: String) -> [String] {
        text.split(whereSeparator: \.isNewline).compactMap { raw in
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("#") else { return nil }
            let title = line.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces)
            guard !title.isEmpty, title.split(separator: " ").count <= 5 else { return nil }
            return title
        }
    }

    private static let stopwords: Set<String> = [
        // uk
        "та", "що", "це", "для", "або", "але", "який", "яка", "яке", "які", "його", "вона", "вони", "так", "при", "про", "над", "під",
        "між", "від", "без", "через", "якщо", "чи", "ще", "цього", "тут", "там", "все", "всі", "має", "можна", "буде", "були", "було",
        // ru
        "что", "это", "для", "или", "как", "его", "она", "они", "при", "над", "под", "между", "без", "если", "еще", "все", "был", "была",
        "было", "были", "быть", "может", "также", "так",
        // en
        "the", "and", "for", "are", "was", "were", "with", "that", "this", "from", "have", "has", "not", "but", "can", "will", "our", "your",
    ]

    /// Repeated two- and three-word runs of content words (Cyrillic or Latin), shown as first written.
    static func phrases(in sources: [String]) -> [String] {
        var counts: [String: Int] = [:]
        var first: [String: Int] = [:]
        var shown: [String: String] = [:]
        func note(_ words: [String]) {
            for n in [3, 2] where words.count >= n {
                for i in 0...(words.count - n) {
                    let slice = Array(words[i..<(i + n)])
                    let key = slice.map { $0.lowercased() }.joined(separator: " ")
                    if first[key] == nil { first[key] = first.count; shown[key] = slice.joined(separator: " ") }
                    counts[key, default: 0] += 1
                }
            }
        }
        for text in sources {
            var run: [String] = []
            var word = ""
            func endWord() {
                defer { word = "" }
                guard !word.isEmpty else { return }
                if word.count >= 3, !stopwords.contains(word.lowercased()) { run.append(word) } else { endRun() }
            }
            func endRun() {
                note(run)
                run = []
            }
            for ch in text {
                if ch.isLetter || ch == "'" || ch == "’" || ch == "-" { word.append(ch) }
                else if ch == " " || ch == "\t" { endWord() }
                else { endWord(); endRun() }
            }
            endWord(); endRun()
        }
        let repeated = counts.filter { $0.value >= 2 }.keys
        let order: (String, String) -> Bool = { (counts[$0]!, first[$1]!) > (counts[$1]!, first[$0]!) }
        let trigrams = repeated.filter { $0.split(separator: " ").count == 3 }.sorted(by: order)
        let bigrams = repeated.filter { $0.split(separator: " ").count == 2 }.sorted(by: order).filter { b in
            // A bigram inside a trigram that repeats just as often adds nothing.
            !trigrams.contains { $0.contains(b) && counts[$0]! >= counts[b]! }
        }
        return (trigrams + bigrams).map { shown[$0]! }
    }

    // MARK: Helpers

    /// Most frequent first, ties by first appearance; case-insensitive, first spelling kept.
    private static func ranked(_ items: [String]) -> [String] {
        var counts: [String: Int] = [:]
        var first: [String: Int] = [:]
        var shown: [String: String] = [:]
        for item in items {
            let key = item.lowercased()
            if first[key] == nil { first[key] = first.count; shown[key] = item }
            counts[key, default: 0] += 1
        }
        return counts.keys.sorted { (counts[$0]!, first[$1]!) > (counts[$1]!, first[$0]!) }.map { shown[$0]! }
    }

    /// A term goes into a comma-separated field and through `TermBank.parse`: no separators, no variant dash.
    private static func isListSafe(_ term: String) -> Bool {
        !term.contains(",") && !term.contains(";") && !term.contains("\n")
            && !term.contains(" — ") && !term.contains(" – ") && !term.contains(" - ")
    }
}

/// COPILOT-35 R-05: how the wizard field and the running session use the extracted terms.
public enum SessionTerms {
    /// Wizard: an empty or still-automatic field gets the extracted list («из материалов»); a field the owner typed is kept.
    public static func prefill(text: String, isAuto: Bool, extracted: [String], enabled: Bool) -> (text: String, isAuto: Bool) {
        guard enabled else { return (text, isAuto) }
        let typed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !typed.isEmpty, !isAuto { return (text, false) }
        return extracted.isEmpty ? ("", false) : (extracted.joined(separator: ", "), true)
    }

    /// Runtime: owner text wins; an empty field falls back to the extracted list. `auto` counts terms the owner did not type.
    public static func runtime(text: String, isAuto: Bool, extracted: [String], enabled: Bool) -> (terms: [String], auto: Int) {
        if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let terms = TermBank.parse(text)
            return (terms, isAuto ? terms.count : 0)
        }
        return enabled ? (extracted, extracted.count) : ([], 0)
    }

    /// Count only — the terms themselves are never logged.
    public static func logLine(auto: Int) -> String { "session_terms auto=\(auto)" }
}
