import Foundation

/// COPILOT-36 R-01: how strictly the hint follows the owner's instructions, materials, bank cards and (top level) the
/// resume. `.standard` («По умолчанию») is today's behaviour byte for byte (R-02).
///
/// P-01 compile-only stub: the level model exists so the red tests compile; prompts, mechanics, persistence and the
/// no-material marker ignore it until P-02…P-05.
public enum AdherenceLevel: String, Codable, CaseIterable, Sendable {
    case free, standard, strict, materialsOnly

    /// Effective level: the session override, else the Settings default (R-01).
    public static func effective(session: AdherenceLevel?, settings: AdherenceLevel) -> AdherenceLevel {
        settings // P-01 stub: the session override is ignored (red test).
    }
}

/// COPILOT-36 R-05/R-09: why a hint carries the ⚠ «не из материалов» mark.
public enum NoMaterialsVerdict: String, Sendable, Equatable {
    /// No mark.
    case none
    /// The model started its answer with the marker line.
    case model
    /// Sources exist, but nothing passed the gates for this question (deterministic, no model needed).
    case code

    public var flagged: Bool { self != .none }
}

extension PromptBuilder {
    /// COPILOT-36 R-05: the exact first line the model writes when a strict-level answer is not supported by the given data.
    public static let noMaterialsMarker = "⟦no-materials⟧"

    /// COPILOT-36 R-03: the level rules added to the system prompt for this session type (empty for `.standard`).
    /// Each rule is an English constant per table cell that differs from today; sources and the resume rule depend on what
    /// the session type's prompt actually carries (regular calls have no cards or resume, exams no resume).
    public static func levelRules(_ level: AdherenceLevel, sessionType: SessionType, hasProfile: Bool) -> [String] {
        let regular = sessionType == .regular
        let sources = regular ? "<materials>" : "<materials>, <cards> and <active_topic>"
        var rules: [String] = []
        switch level {
        case .standard:
            return []
        case .free:
            rules.append("Adherence (free): \(sources) are background only. Use them when they help, but answer freely from your own knowledge; this replaces the guidance about them above.")
        case .strict:
            rules.append("Adherence (strict): \(sources) are the primary source. Build the answer on them and keep their facts, terms and wording; use your own knowledge only to fill a gap they leave. This replaces the guidance about them above; when they do not support the answer, still give a short, useful answer from your own knowledge.")
            if !regular {
                rules.append("A question-bank card given as the basis is the candidate's own prepared answer: stay close to it, keep its facts, structure and main wording, and add as little as possible.")
            }
        case .materialsOnly:
            rules.append("Adherence (materials only): \(sources) are the only source of facts. Use your own knowledge only to phrase, connect and translate them, never to add facts; this replaces the guidance about them above. When they do not cover the question, give a short answer limited to general, widely known points; never refuse.")
            if !regular {
                rules.append("A question-bank card given as the basis is the candidate's own prepared answer: use it almost verbatim and adapt only the language and the wording to the exact question.")
            }
            if sessionType == .interview || sessionType == .mock {
                rules.append("Never invent experience, employers, dates or numbers: facts about the candidate come only from the profile, cards, materials and interview history. When an experience question is not covered by them, do not answer a plain \"Yes\" and do not improvise: give an honest bridge in the first person (for example \"not in production, but…\" followed by what the candidate really knows or has done that is close).")
            }
        }
        return rules
    }

    /// The rules as bullet lines appended to a rule list (empty string when there are none).
    static func levelRuleBullets(_ level: AdherenceLevel, sessionType: SessionType, hasProfile: Bool) -> String {
        levelRules(level, sessionType: sessionType, hasProfile: hasProfile).map { "\n- \($0)" }.joined()
    }

    /// COPILOT-36 R-05: strips the marker line from a (possibly partial) streamed answer.
    /// P-01 stub: never strips (red test).
    public static func splitNoMaterials(_ text: String) -> (marked: Bool, rest: String) {
        (false, text)
    }

    /// COPILOT-36 R-05: final verdict for a finished hint. P-01 stub: never marks (red test).
    public static func noMaterialsVerdict(level: AdherenceLevel, sourcesExist: Bool, anyPassedGate: Bool,
                                          modelMarked: Bool) -> NoMaterialsVerdict {
        .none
    }
}
