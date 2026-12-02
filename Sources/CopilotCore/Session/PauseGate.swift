import Foundation

/// Что нельзя делать на паузе (COPILOT-21 D2, R-02): чистое правило, чтобы «ни один запрос к модели не уходит» проверялось без UI.
public enum PauseGate {
    /// Действия, которые приводят к запросу к модели (или к записи звука для него).
    public enum Action: Equatable, Sendable, CaseIterable {
        case answerNow, strongModel, screenshot
        case chatQuestion, chatRefine
        /// Заметка в чате («Сессия») — без модели.
        case chatNote
        case voiceQuestion, voiceClarify, ownerAnswer
        case phraseClick
    }

    public static func allows(_ action: Action, paused: Bool) -> Bool {
        guard paused else { return true }
        switch action {
        case .chatNote: return true
        case .answerNow, .strongModel, .screenshot, .chatQuestion, .chatRefine,
             .voiceQuestion, .voiceClarify, .ownerAnswer, .phraseClick: return false
        }
    }

    /// Хоткей → действие; `nil` — хоткей на паузе не ограничивается (панель, пауза, чат, Clear, стрелки, микрофон, новая сессия).
    public static func action(for hotkey: HotkeyAction) -> Action? {
        switch hotkey {
        case .answerNow: .answerNow
        case .strongModel: .strongModel
        case .screenshot: .screenshot
        case .voiceQuestion: .voiceQuestion
        case .voiceClarify: .voiceClarify
        case .ownerAnswer: .ownerAnswer
        default: nil
        }
    }
}
