import Foundation

/// Куда девать фразу микрофона, которую отпечаток голоса признал «чужой» (`TranscriptEvent.foreignVoice` канала владельца).
///
/// COPILOT-32 R-10/R-11: раньше такая фраза при тишине в звонке > 2 с шла вопросом собеседника (маршрут «Всё сразу»,
/// a45f63b). Кашель, шмыганье, смех владельца — не голос, CAM++ даёт им низкое сходство с отпечатком, и в режиме «Звонок»
/// звук владельца становился вопросом интервьюера. В «Звонке» собеседник слышен только из приложения звонка, поэтому
/// микрофон там — только канал владельца: чужой голос на нём не вопрос. Маршрут остаётся для «Весь Mac», где звонок может
/// идти по телефону на громкой связи (для комнаты и телефона есть режим «Микрофон / Громкая связь», COPILOT-27 R-06).
public enum ForeignMicRoute {
    public enum Decision: Equatable, Sendable {
        /// Отдать как вопрос собеседника.
        case question
        /// Отбросить; причина — для лога (`call_mode`, `call_active`).
        case drop(reason: String)

        public var logValue: String {
            switch self {
            case .question: "question"
            case .drop(let reason): "drop_\(reason)"
            }
        }
    }

    /// Звонок должен молчать столько перед концом фразы микрофона, чтобы она могла быть чужим голосом в комнате.
    public static let callSilenceMs: Double = 2000

    /// - Parameters:
    ///   - mode: режим источника, выбранный владельцем (`QuickAudioMode.from(setting)`; Auto — тоже «Звонок»).
    ///   - callSpeaking: в звонке сейчас идёт речь.
    ///   - msSinceCallSpeech: от конца последней речи в звонке до конца фразы микрофона, мс.
    public static func decide(mode: QuickAudioMode, callSpeaking: Bool, msSinceCallSpeech: Double) -> Decision {
        guard mode == .allSystem else { return .drop(reason: "call_mode") }
        guard !callSpeaking, msSinceCallSpeech > callSilenceMs else { return .drop(reason: "call_active") }
        return .question
    }
}
