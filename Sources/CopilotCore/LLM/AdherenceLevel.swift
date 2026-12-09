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
    /// P-01 stub: no rules yet (red test).
    public static func levelRules(_ level: AdherenceLevel, sessionType: SessionType, hasProfile: Bool) -> [String] {
        []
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
