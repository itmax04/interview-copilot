import Foundation

/// COPILOT-19 R-04: подсказка словаря для Whisper `initial_prompt` — технические термины из банка вопросов и вакансии профиля.
/// Строится в памяти при запуске, на диск и в лог не пишется. Пустой профиль → пустая строка → `initial_prompt` не передаётся.
public enum VocabularyPrompt {
    /// Whisper читает до 224 токенов подсказки; 200 символов — с запасом.
    public static let maxCharacters = 200

    /// Известные названия продуктов и технологий (однословные; регистр берётся из текста профиля).
    static let knownProducts: Set<String> = [
        "swift", "swiftui", "uikit", "combine", "xcode", "kubernetes", "docker", "postgresql", "mysql", "mongodb", "redis", "kafka",
        "rabbitmq", "graphql", "rest", "grpc", "kotlin", "java", "python", "go", "rust", "react", "node", "typescript", "javascript",
        "aws", "azure", "gcp", "terraform", "jenkins", "github", "gitlab", "firebase", "xctest", "ci", "cd", "spm",
    ]

    /// Английские служебные слова из формулировок вопросов — не термины.
    private static let stopwords: Set<String> = [
        "a", "an", "and", "are", "as", "at", "be", "by", "can", "did", "do", "does", "for", "from", "have", "how", "i", "in", "is", "it",
        "me", "my", "of", "on", "or", "our", "so", "tell", "that", "the", "this", "to", "was", "we", "were", "what", "when", "where",
        "which", "who", "why", "will", "with", "would", "you", "your", "about", "walk", "through", "describe", "explain", "us",
    ]

    /// Подсказка по профилю и карточкам его банка вопросов (вопросы и ответы) плюс текст вакансии.
    public static func build(profile: Profile, cards: [BankCard] = []) -> String {
        var texts = [profile.job]
        for c in cards { texts.append(contentsOf: c.questions); texts.append(c.answer) }
        return build(texts: texts)
    }

    /// Папка профиля на диске: `job.md` и `questions.yaml` (нет файла или он не разбирается — просто нет этой части).
    public static func build(directory: URL) -> String {
        let job = (try? String(contentsOf: directory.appendingPathComponent("job.md"), encoding: .utf8)) ?? ""
        let cards = (try? QuestionBankParser.load(directory.appendingPathComponent("questions.yaml"))) ?? []
        return build(profile: Profile(name: "", job: job), cards: cards)
    }

    static func build(texts: [String]) -> String {
        var counts: [String: Int] = [:]
        var first: [String: Int] = [:]
        var shown: [String: String] = [:]
        for text in texts {
            for line in text.split(whereSeparator: \.isNewline) {
                for term in terms(in: String(line)) {
                    let key = term.lowercased()
                    if first[key] == nil { first[key] = first.count; shown[key] = term }
                    counts[key, default: 0] += 1
                }
            }
        }
        let ranked = counts.keys.sorted { (counts[$0]!, first[$1]!) > (counts[$1]!, first[$0]!) }
        var out = ""
        for key in ranked {
            let next = out.isEmpty ? shown[key]! : out + ", " + shown[key]!
            if next.count > maxCharacters { continue }
            out = next
        }
        return out
    }

    /// Термины одной строки: известные названия, слова с внутренней заглавной / цифрой / всеми заглавными, а в строке с кириллицей — любое слово
    /// латиницей с заглавной буквы.
    static func terms(in line: String) -> [String] {
        let cyrillic = line.unicodeScalars.contains { (0x0400...0x04FF).contains($0.value) }
        var result: [String] = []
        var token = ""
        func flush() {
            defer { token = "" }
            let t = token
            guard t.count >= 2, t.unicodeScalars.allSatisfy({ $0.isASCII }), t.contains(where: \.isLetter) else { return }
            let lower = t.lowercased()
            if stopwords.contains(lower) { return }
            let letters = t.filter(\.isLetter)
            let internalCap = letters.dropFirst().contains(where: \.isUppercase)
            if knownProducts.contains(lower) || internalCap || t.contains(where: \.isNumber)
                || (cyrillic && letters.first?.isUppercase == true) {
                result.append(t)
            }
        }
        for ch in line {
            if ch.isASCII && (ch.isLetter || ch.isNumber) { token.append(ch) } else { flush() }
        }
        flush()
        return result
    }
}
