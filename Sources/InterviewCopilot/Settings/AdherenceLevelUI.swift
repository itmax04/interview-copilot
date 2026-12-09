import CopilotCore
import Foundation

/// COPILOT-36 R-08: UI titles and one-line captions of the adherence levels (Russian literals, English in Localizable.strings).
extension AdherenceLevel {
    var title: String {
        switch self {
        case .free: L("Свободно")
        case .standard: L("По умолчанию")
        case .strict: L("Строго")
        case .materialsOnly: L("Только по материалам")
        }
    }

    var caption: String {
        switch self {
        case .free: L("Материалы как фон: модель смело дополняет ответ своими знаниями")
        case .standard: L("Материалы как ориентир плюс знания модели — как сейчас")
        case .strict: L("Опора на материалы и карточки, инструкции повторяются; без опоры — пометка ⚠")
        case .materialsOnly: L("Только факты из материалов, карточек и резюме; остальное — с пометкой ⚠")
        }
    }
}
