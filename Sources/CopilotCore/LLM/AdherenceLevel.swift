import Foundation

/// COPILOT-36 R-01: how strictly the hint follows the owner's instructions, materials, bank cards and (top level) the
/// resume. `.standard` («По умолчанию») is today's behaviour byte for byte (R-02).
///
public enum AdherenceLevel: String, Codable, CaseIterable, Sendable {
    case free, standard, strict, materialsOnly

    /// COPILOT-36 R-06: hint sampling temperature; nil = the provider default (0.4), so `.free` / `.standard` requests are unchanged.
    public var hintTemperature: Double? {
        switch self {
        case .free, .standard: nil
        case .strict: 0.2
        case .materialsOnly: 0.1
        }
    }

    /// Effective level: the session override, else the Settings default (R-01).
    public static func effective(session: AdherenceLevel?, settings: AdherenceLevel) -> AdherenceLevel {
        session ?? settings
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

/// COPILOT-36 R-05: what the ⚠ verdict of one hint is computed from (decided when the request is built).
public struct NoMaterialsContext: Sendable, Equatable {
    public var level: AdherenceLevel
    /// The profile / session in use has materials or cards.
    public var sourcesExist: Bool
    /// A material, a card above the prompt gate or an active topic reached the prompt for this question.
    public var anyPassedGate: Bool

    public init(level: AdherenceLevel, sourcesExist: Bool, anyPassedGate: Bool) {
        self.level = level
        self.sourcesExist = sourcesExist
        self.anyPassedGate = anyPassedGate
    }

    public func verdict(modelMarked: Bool) -> NoMaterialsVerdict {
        PromptBuilder.noMaterialsVerdict(level: level, sourcesExist: sourcesExist, anyPassedGate: anyPassedGate, modelMarked: modelMarked)
    }
}

extension PromptBuilder {
    /// COPILOT-36 R-09: `hint_level level=<raw> no_materials=0|1 marker=model|code|none` — raw values only, no text.
    /// `marker` says which source flagged the hint (`none` when not flagged).
    public static func hintLevelLogLine(level: AdherenceLevel, verdict: NoMaterialsVerdict) -> String {
        "hint_level level=\(level.rawValue) no_materials=\(verdict.flagged ? 1 : 0) marker=\(verdict.rawValue)"
    }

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

    /// COPILOT-36 R-05: asked of the model only on strict levels and only when the prompt carries materials, cards or a topic.
    static let noMaterialsRule = "Output protocol — decide first: do the facts in <materials>, <cards> and <active_topic> above actually answer THIS question? If they are empty, about other topics, or only loosely related, they do NOT: then the very first line of your output MUST be exactly \(noMaterialsMarker) on a line of its own (the app removes it before display), followed by the bold title line and a short useful answer from general knowledge as usual. If they do answer it, never write that line."

    /// COPILOT-36 R-05: strips the marker from a (possibly partial) streamed answer. The marker is looked for on the first two
    /// non-blank lines (the model may put it before the bold title, after it, or inside it): a line that is only the marker
    /// (framing `**` / `_` and spaces tolerated) is dropped, a marker inside a line is cut out. A text that so far is only the
    /// start of the marker yields an empty `rest`, and a partial marker at the end of the last line is held back, so no piece
    /// of it is ever shown.
    public static func splitNoMaterials(_ text: String) -> (marked: Bool, rest: String) {
        let deco: Set<Character> = ["*", "_"]
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var out: [String] = []
        var marked = false, changed = false, seen = 0
        for (i, line) in lines.enumerated() {
            if line.allSatisfy(\.isWhitespace) { if !(out.isEmpty && !marked) || i > 0 { out.append(line) }; continue }
            guard seen < 2 else { out.append(line); continue }
            seen += 1
            let isLast = i == lines.count - 1
            var body = String(line.drop { deco.contains($0) || $0.isWhitespace })
            while let last = body.last, deco.contains(last) || last.isWhitespace { body.removeLast() }
            if body == noMaterialsMarker { marked = true; changed = true; continue }
            if line.contains(noMaterialsMarker) {
                marked = true; changed = true
                out.append(line.replacingOccurrences(of: "\\s*\(noMaterialsMarker)\\s*", with: "", options: .regularExpression)
                    .replacingOccurrences(of: "\\*\\*\\s+", with: "**")
                    .replacingOccurrences(of: "^\\s*\\*\\*\\*\\*\\s*", with: "", options: .regularExpression))
                continue
            }
            if isLast {
                // Still arriving: the whole text so far is a prefix of the marker (or only framing) → hold it back.
                if seen == 1, noMaterialsMarker.hasPrefix(body) { return (false, "") }
                if body.isEmpty || noMaterialsMarker.hasPrefix(body) { changed = true; continue }
                if let k = (1..<noMaterialsMarker.count).reversed().first(where: { line.hasSuffix(String(noMaterialsMarker.prefix($0))) }) {
                    out.append(String(line.dropLast(k))); changed = true; continue
                }
            }
            out.append(line)
        }
        guard changed else { return (false, text) }
        let rest = out.joined(separator: "\n")
        return marked ? (true, rest.trimmingCharacters(in: .whitespacesAndNewlines)) : (false, rest)
    }

    /// COPILOT-36 R-05: a source reached the hint prompt — a material at the prompt gate, a base card, a card above the
    /// card gate (0.62) or an active topic. Drives the deterministic `.code` verdict. `compactBudget: false` (strong model)
    /// mirrors `user`: every material and card given reaches the prompt.
    public static func anySourceReachedPrompt(materialScores: [Double], hasBaseCard: Bool, cardScores: [Double],
                                              hasTopic: Bool, compactBudget: Bool = true) -> Bool {
        let materialGate = compactBudget ? hintMaterialGate : -Double.infinity
        let cardGate = compactBudget ? 0.62 : -Double.infinity
        return materialScores.contains { $0 >= materialGate } || hasBaseCard || cardScores.contains { $0 >= cardGate } || hasTopic
    }

    /// COPILOT-36 R-05: final verdict for a finished hint. Only strict levels and only when sources exist (nothing to be
    /// grounded on → never ⚠). Sources exist but none passed the gates → `.code`; otherwise the model's marker decides.
    public static func noMaterialsVerdict(level: AdherenceLevel, sourcesExist: Bool, anyPassedGate: Bool,
                                          modelMarked: Bool) -> NoMaterialsVerdict {
        guard level == .strict || level == .materialsOnly, sourcesExist else { return .none }
        if !anyPassedGate { return .code }
        return modelMarked ? .model : .none
    }
}
