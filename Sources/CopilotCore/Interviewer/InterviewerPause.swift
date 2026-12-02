import Foundation

/// COPILOT-21 R-04: what the mock interviewer reports and does around a pause. Pure, so it is testable without the app target.
public enum InterviewerPause {
    /// `state.current.audio`: the page may play the question only while it is being spoken and the app is not paused.
    public static func audioPlays(speaking: Bool, paused: Bool) -> Bool { speaking && !paused }

    /// What to do on resume. `generationInterrupted` is true when a question request was cancelled by the pause.
    public enum ResumeAction: Equatable, Sendable { case none, requestQuestion, replayQuestion, restartAnswerSilence }

    /// `stage` is the raw stage name (`thinking`, `speaking`, `answering`, ...).
    public static func resumeAction(stage: String, generationInterrupted: Bool) -> ResumeAction {
        switch stage {
        case "thinking": return generationInterrupted ? .requestQuestion : .none
        case "speaking": return .replayQuestion
        case "answering", "finishing": return .restartAnswerSilence
        default: return .none
        }
    }

    /// The `state` fields that depend on the pause, encodable on their own for tests.
    public struct Flags: Codable, Equatable, Sendable {
        public let paused: Bool
        public let audio: Bool
        public init(paused: Bool, speaking: Bool) {
            self.paused = paused
            audio = InterviewerPause.audioPlays(speaking: speaking, paused: paused)
        }
    }
}
