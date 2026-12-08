import Foundation

/// COPILOT-32 R-16 (candidate, `StreamingTranscriber.Config.parakeetAgreement`): the cloud Whisper returns a phrase while
/// local Parakeet on the same audio hears almost nothing — a Whisper hallucination on noise.
public enum ParakeetAgreement {
    /// «Almost nothing»: no word, or one word of at most this many letters («а», «мм», «ну»).
    public static let shortWordLetters = 3
    /// A cloud «phrase»: at least this many words. A one-word cloud final («Почему?») is never checked.
    public static let phraseWords = 2

    public static func words(_ text: String) -> [Substring] {
        text.split { !$0.isLetter && !$0.isNumber }
    }

    /// Whether the cloud text is worth a local pass at all (saves the Parakeet run on one-word finals).
    public static func needsCheck(cloud: String) -> Bool { words(cloud).count >= phraseWords }

    public static func isHallucination(local: String, cloud: String) -> Bool {
        guard needsCheck(cloud: cloud) else { return false }
        let heard = words(local)
        if heard.isEmpty { return true }
        return heard.count == 1 && heard[0].count <= shortWordLetters
    }
}
