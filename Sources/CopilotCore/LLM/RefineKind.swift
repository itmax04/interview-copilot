import Foundation

/// Код уточнения ответа (COPILOT-24 R-07): какая кнопка или режим дали новую версию. В журнал и историю идёт только код,
/// текст указания не сохраняется.
public enum RefineKind: String, Codable, Sendable, Equatable, CaseIterable {
    case short, detail, example, custom

    /// Код по подписи чипа под ответом; неизвестная подпись и текст из чата — `custom`.
    public static func forChip(_ chip: String) -> RefineKind {
        switch chip {
        case "Короче": return .short
        case "Подробнее": return .detail
        case "Пример": return .example
        default: return .custom
        }
    }
}
