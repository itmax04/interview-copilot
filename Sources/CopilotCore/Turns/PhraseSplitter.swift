import Foundation

/// Деление строки расшифровки на предложения для клика «ответить на эту фразу» (COPILOT-23 R-13).
/// Текст не меняется: строки результата, склеенные пробелом, дают исходную (после обрезки краёв).
public enum PhraseSplitter {
    static let minWords = 2
    /// Сокращения, после которых точка с пробелом не граница предложения.
    static let abbreviations: Set<String> = ["т.е.", "т.д.", "т.п.", "т.к.", "т.н.", "др.", "пр.", "напр.", "т.ч.", "e.g.", "i.e.", "etc.", "vs.", "mr.", "mrs.", "dr."]

    public static func sentences(_ text: String) -> [String] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        // Граница — «. ? ! …» (и закрывающая кавычка/скобка), за которой пробел. «3.5» и «т.е.» без пробела не делятся.
        var parts: [String] = []
        var current = ""
        let chars = Array(trimmed)
        var i = 0
        while i < chars.count {
            current.append(chars[i])
            if ".?!…".contains(chars[i]) {
                var j = i + 1
                while j < chars.count, "\"»”)’".contains(chars[j]) { current.append(chars[j]); j += 1 }
                if j < chars.count, chars[j].isWhitespace, !endsWithAbbreviation(current) {
                    parts.append(current)
                    current = ""
                    while j < chars.count, chars[j].isWhitespace { j += 1 }
                }
                i = j
                continue
            }
            i += 1
        }
        if !current.isEmpty { parts.append(current) }
        // Обрывок короче двух слов присоединяется к соседу: к следующему, у последнего — к предыдущему.
        var merged: [String] = []
        var carry = ""
        for part in parts {
            let candidate = carry.isEmpty ? part : carry + " " + part
            if wordCount(candidate) < minWords { carry = candidate } else { merged.append(candidate); carry = "" }
        }
        if !carry.isEmpty {
            if merged.isEmpty { merged = [carry] } else { merged[merged.count - 1] += " " + carry }
        }
        return merged
    }

    private static func endsWithAbbreviation(_ s: String) -> Bool {
        guard let last = s.split(whereSeparator: { $0.isWhitespace }).last else { return false }
        return abbreviations.contains(last.lowercased())
    }

    static func wordCount(_ s: String) -> Int {
        s.split { $0.isWhitespace }.filter { $0.contains { $0.isLetter || $0.isNumber } }.count
    }
}
