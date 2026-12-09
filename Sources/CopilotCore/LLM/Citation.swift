import Foundation

/// COPILOT-35 R-02: номера документов и их положений в тексте ответа — статьи и пункты законов, стандарты
/// (ISO, ДСТУ, ГОСТ, IEEE), RFC, PEP, CVE. Чистый код, без сети; ничего не переписывает, только находит и сравнивает.
/// Версии продуктов («Swift 6»), коды HTTP, годы, суммы, проценты, номера списков и время не совпадают.
public enum Citation {
    public struct Reference: Hashable, Sendable {
        /// Нормализованный ключ: `article:257`, `rfc:6749`, `iso:27001`, `cve:2021-44228`,
        /// `section:4.2@rfc:9110` (раздел конкретного документа).
        public let key: String
        /// Как написано в тексте (для логов не используется: в лог идут только числа).
        public let text: String

        public static func == (a: Reference, b: Reference) -> Bool { a.key == b.key }
        public func hash(into h: inout Hasher) { h.combine(key) }
    }

    /// Все номера в тексте, в порядке появления, без повторов (по ключу).
    public static func references(in text: String) -> [Reference] {
        var found: [(at: Int, order: Int, ref: Reference)] = []
        let ns = text as NSString
        for (order, rule) in rules.enumerated() {
            for m in rule.regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                let at = m.range.location
                var key = rule.make(m, ns)
                if rule.kind == "section" {
                    // «section 4.2 of RFC 9110»: раздел привязан к документу, иначе это просто номер раздела.
                    let tail = ns.substring(from: m.range.upperBound)
                    guard let doc = documentRules(tail).first else { continue }
                    key += "@" + doc
                }
                found.append((at, order, Reference(key: key, text: ns.substring(with: m.range))))
            }
        }
        found.sort { ($0.at, $0.order) < ($1.at, $1.order) }
        var seen = Set<String>(), out: [Reference] = []
        for f in found where seen.insert(f.ref.key).inserted { out.append(f.ref) }
        return out
    }

    /// Номера из ответа, которых нет ни в одном источнике (материалы, карточки, тема, профиль, вопрос, инструкции).
    /// Сравнение по нормализованному ключу: «ст.257» == «статті 257», «RFC6749» == «RFC 6749».
    public static func unsupported(answer: String, sources: [String]) -> [Reference] {
        let cited = references(in: answer)
        if cited.isEmpty { return [] }
        var supported = Set<String>()
        for s in sources { for r in references(in: s) { supported.insert(r.key) } }
        return cited.filter { !supported.contains($0.key) }
    }

    /// COPILOT-35 R-03: log line after a finished hint — numbers only, never the text of the answer or of a citation.
    public static func logLine(turn: Int, answer: String, sources: [String]) -> String {
        "hint_citation turn=\(turn) cited=\(references(in: answer).count) unsupported=\(unsupported(answer: answer, sources: sources).count)"
    }

    // MARK: Rules

    private struct Rule: @unchecked Sendable {  // NSRegularExpression неизменяема
        let kind: String
        let regex: NSRegularExpression
        let make: @Sendable (NSTextCheckingResult, NSString) -> String
    }

    private static let L = "(?<![\\p{L}\\p{N}])"        // слово не начинается внутри другого
    private static let num = "(\\d+(?:[-–]\\d+)*(?:\\.\\d+)*)"

    private static func norm(_ s: String) -> String {
        s.lowercased().replacingOccurrences(of: "–", with: "-").replacingOccurrences(of: " ", with: "")
    }

    private static func rule(_ kind: String, _ pattern: String, prefix: String? = nil,
                             group: Int = 1, make: (@Sendable (NSTextCheckingResult, NSString) -> String)? = nil) -> Rule {
        let re = try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
        return Rule(kind: kind, regex: re, make: make ?? { m, ns in
            (prefix ?? kind) + ":" + norm(ns.substring(with: m.range(at: group)))
        })
    }

    private static let rules: [Rule] = [
        // Юридические. Короткие сокращения — только с точкой («ч 30 мин» — время, не часть).
        rule("article", L + "(?:(?:ст|art)\\.|стат(?:тя|ті|тю|тею|тям|тях|ья|ьи|ье|ью|ьей|ьёй)|articles?)\\s*" + num + "(?![\\p{L}\\d])"),
        rule("part", L + "(?:ч\\.|част(?:ина|ини|ині|ину|иною|ь|и|ью)|частин[аиуі])\\s*" + num + "(?![\\p{L}\\d])"),
        rule("point", L + "(?:(?:пп|п)\\.|(?:під)?пункт(?:а|у|е|ом|і|ы|ами)?|clause)\\s*" + num + "(?![\\p{L}\\d])"),
        rule("paragraph", "§\\s*" + num),
        rule("law", L + "(?:закон\\p{L}*|law|act)[^\\n.;]{0,30}?(?:№|\\bno\\.?)\\s*(\\d+(?:-[\\p{L}\\d]+)?)"),
        // Стандарты и спецификации.
        rule("iso", L + "ISO(?:\\s*/\\s*(?:IEC|IEEE|ISO))*\\s*(\\d{3,6})"),
        rule("iec", L + "(?<!/)(?<!/ )IEC\\s*(\\d{3,6})"),
        rule("dstu", L + "ДСТУ[\\s-]*(?:Н[\\s-]*)?(\\d{2,6})"),
        rule("gost", L + "ГОСТ(?:\\s*[РPR])?\\s*(\\d+(?:\\.\\d+)?)"),
        rule("rfc", L + "RFC[\\s-]*(\\d{1,5})(?!\\d)"),
        rule("pep", L + "PEP[\\s-]*(\\d{1,4})(?!\\d)"),
        rule("cve", L + "CVE[\\s\\-‐–]*(\\d{4})[\\s\\-‐–]*(\\d{4,7})(?!\\d)", make: { m, ns in
            "cve:" + ns.substring(with: m.range(at: 1)) + "-" + ns.substring(with: m.range(at: 2))
        }),
        rule("ieee", L + "IEEE\\s*(\\d{3,4}(?:\\.\\d+[a-z]*)*)"),
        rule("section", L + "(?:section|sec\\.|раздел|розділ)\\s*(\\d+(?:\\.\\d+)*)\\s+(?:of|из|з|зі|в|у)\\s+(?=\\S)", prefix: "section"),
    ]

    /// Ключи документов в начале хвоста («RFC 9110 …»), без правила `section`.
    private static func documentRules(_ tail: String) -> [String] {
        let head = String(tail.prefix(40))
        let ns = head as NSString
        var best: (Int, String)?
        for r in rules where r.kind != "section" && !["article", "part", "point", "paragraph", "law"].contains(r.kind) {
            if let m = r.regex.firstMatch(in: head, range: NSRange(location: 0, length: ns.length)),
               m.range.location <= 2, best == nil || m.range.location < best!.0 {
                best = (m.range.location, r.make(m, ns))
            }
        }
        return best.map { [$0.1] } ?? []
    }
}
