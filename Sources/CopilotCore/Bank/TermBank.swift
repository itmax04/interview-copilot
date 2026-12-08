import Foundation

/// Банк терминов владельца — COPILOT-32 R-17: `terms.md` в папке профиля и поле терминов сессии.
/// Одна строка — один термин (термин, аббревиатура, имя); форма `термин — варианты написания, …` перечисляет, как термин
/// слышит распознавание. Без длинного тире в строке её можно перечислить через запятую или «;» (поле мастера).
public enum TermBank {
    public static let fileName = "terms.md"

    /// Термины из текста: пустые строки и заголовки `#` пропускаются, маркеры списка `-`, `*`, `•` снимаются.
    public static func parse(_ text: String) -> [String] {
        var out: [String] = []
        for raw in text.components(separatedBy: .newlines) {
            var line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("#") else { continue }
            for marker in ["- ", "* ", "• "] where line.hasPrefix(marker) {
                line = String(line.dropFirst(marker.count)).trimmingCharacters(in: .whitespaces)
            }
            guard !line.isEmpty else { continue }
            if separatorRange(in: line) != nil {
                out.append(line)
            } else {
                out.append(contentsOf: line.split(whereSeparator: { $0 == "," || $0 == ";" })
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty })
            }
        }
        return out
    }

    /// Сам термин без вариантов написания.
    public static func head(of entry: String) -> String {
        guard let r = separatorRange(in: entry) else { return entry.trimmingCharacters(in: .whitespaces) }
        return entry[..<r.lowerBound].trimmingCharacters(in: .whitespaces)
    }

    /// Варианты написания после тире.
    public static func variants(of entry: String) -> [String] {
        guard let r = separatorRange(in: entry) else { return [] }
        return entry[r.upperBound...].split(whereSeparator: { $0 == "," || $0 == ";" })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    private static func separatorRange(in line: String) -> Range<String.Index>? {
        [" — ", " – ", " - "].lazy.compactMap { line.range(of: $0) }.first
    }
}
