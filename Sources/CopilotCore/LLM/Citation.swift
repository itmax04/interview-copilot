import Foundation

/// COPILOT-35 R-02: номера документов и их положений в тексте ответа (статьи, стандарты, RFC, CVE…).
/// Чистый код, без сети. STUB (красные тесты): реализация — следующий коммит.
public enum Citation {
    public struct Reference: Hashable, Sendable {
        /// Нормализованный ключ: `article:257`, `rfc:6749`, `iso:27001`, `cve:2021-44228`.
        public let key: String
        /// Как написано в тексте.
        public let text: String

        public static func == (a: Reference, b: Reference) -> Bool { a.key == b.key }
        public func hash(into h: inout Hasher) { h.combine(key) }
    }

    public static func references(in text: String) -> [Reference] { [] }

    public static func unsupported(answer: String, sources: [String]) -> [Reference] { [] }
}
