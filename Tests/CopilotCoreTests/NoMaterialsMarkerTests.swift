import Foundation
import Testing
@testable import CopilotCore

/// COPILOT-36 AC-02 (R-05): the ⟦no-materials⟧ line is stripped from the stream at any chunk boundary; the flag comes from
/// the model line or, deterministically, from code; never on «Свободно» / «По умолчанию» or without any materials and cards.
@Suite("COPILOT-36 — no-material marker (AC-02)")
struct NoMaterialsMarkerTests {
    private let m = PromptBuilder.noMaterialsMarker

    @Test("marker line stripped, flag set; plain answers untouched")
    func split() {
        #expect(PromptBuilder.splitNoMaterials("\(m)\n**Ізоляція**\n- пункт") == (true, "**Ізоляція**\n- пункт"))
        #expect(PromptBuilder.splitNoMaterials("  \(m)\n\n**Ізоляція**") == (true, "**Ізоляція**"))
        #expect(PromptBuilder.splitNoMaterials("**\(m)**\n**Ізоляція**") == (true, "**Ізоляція**"))
        #expect(PromptBuilder.splitNoMaterials("**Ізоляція**\n- пункт") == (false, "**Ізоляція**\n- пункт"))
        #expect(PromptBuilder.splitNoMaterials(PromptBuilder.noAnswerMarker) == (false, PromptBuilder.noAnswerMarker))
    }

    @Test("streamed answer split at any chunk boundary never shows a piece of the marker")
    func streaming() {
        for full in ["\(m)\n**Ізоляція**\n- Read Committed", "**Ізоляція**\n- Read Committed", "\(m)\n—"] {
            let final = PromptBuilder.splitNoMaterials(full)
            let chars = Array(full)
            for i in 0...chars.count {
                let partial = PromptBuilder.splitNoMaterials(String(chars[0..<i])).rest
                #expect(final.rest.hasPrefix(partial), "prefix \(i) of \(full.debugDescription) shows \(partial.debugDescription)")
            }
        }
        #expect(PromptBuilder.splitNoMaterials("\(m)\n**Ізоляція**\n- Read Committed").marked)
    }

    @Test("marker in or after the title line is stripped, never becomes the heading (AC-04 fix)")
    func markerNearTitle() {
        #expect(PromptBuilder.splitNoMaterials("**\(m)** **Kafka**\n- пункт") == (true, "**Kafka**\n- пункт"))
        #expect(PromptBuilder.splitNoMaterials("**\(m) Kafka**\n- пункт") == (true, "**Kafka**\n- пункт"))
        #expect(PromptBuilder.splitNoMaterials("**Kafka**\n\(m)\n- пункт") == (true, "**Kafka**\n- пункт"))
        #expect(PromptBuilder.splitNoMaterials("**Kafka**\n  **\(m)**\n- пункт") == (true, "**Kafka**\n- пункт"))
        #expect(PromptBuilder.splitNoMaterials("**Kafka** \(m)\n- пункт") == (true, "**Kafka**\n- пункт"))
        #expect(PromptBuilder.splitNoMaterials("\n\n  \(m)\n**Kafka**") == (true, "**Kafka**"))
        // far below the title the text is the model's own: untouched
        let late = "**Kafka**\n- а\n- б\n- в \(m)"
        #expect(PromptBuilder.splitNoMaterials(late) == (false, late))
        for full in ["**\(m)** **Kafka**\n- Read Committed", "**\(m) Kafka**\n- Read", "**Kafka**\n\(m)\n- Read Committed",
                     "**Kafka**\n  **\(m)**\n- Read", "**Kafka** \(m)\n- Read"] {
            let final = PromptBuilder.splitNoMaterials(full)
            let chars = Array(full)
            for i in 0...chars.count {
                let partial = PromptBuilder.splitNoMaterials(String(chars[0..<i])).rest
                #expect(!partial.contains("⟦") && !partial.contains("no-mat"), "prefix \(i) of \(full.debugDescription) shows \(partial.debugDescription)")
                // a title may be shown early; once the marker line is complete the rest never contradicts the final text
                if i >= chars.count - 1 { #expect(final.rest.hasPrefix(partial) || partial.hasPrefix(final.rest)) }
            }
        }
    }

    @Test("the marker rule is an explicit decision protocol the model cannot read as optional (AC-04 c)")
    func ruleWording() {
        let rule = PromptBuilder.noMaterialsRule
        #expect(rule.contains(m))
        #expect(rule.contains("MUST"))
        #expect(rule.contains("very first line"))
        #expect(rule.contains("do NOT") || rule.contains("do not"))
        #expect(rule.contains("never write that line"))
    }

    @Test("verdict: model marker or code case only on strict levels with sources")
    func verdict() {
        for level in [AdherenceLevel.strict, .materialsOnly] {
            #expect(PromptBuilder.noMaterialsVerdict(level: level, sourcesExist: true, anyPassedGate: false, modelMarked: false) == .code)
            #expect(PromptBuilder.noMaterialsVerdict(level: level, sourcesExist: true, anyPassedGate: false, modelMarked: true) == .code)
            #expect(PromptBuilder.noMaterialsVerdict(level: level, sourcesExist: true, anyPassedGate: true, modelMarked: true) == .model)
            #expect(PromptBuilder.noMaterialsVerdict(level: level, sourcesExist: true, anyPassedGate: true, modelMarked: false) == .none)
            #expect(PromptBuilder.noMaterialsVerdict(level: level, sourcesExist: false, anyPassedGate: false, modelMarked: true) == .none,
                    "nothing to be grounded on → never ⚠")
        }
        for level in [AdherenceLevel.free, .standard] {
            for passed in [true, false] {
                for marked in [true, false] {
                    #expect(PromptBuilder.noMaterialsVerdict(level: level, sourcesExist: true, anyPassedGate: passed, modelMarked: marked) == .none)
                }
            }
        }
        #expect(NoMaterialsVerdict.code.flagged && NoMaterialsVerdict.model.flagged && !NoMaterialsVerdict.none.flagged)
    }

    private let profile = Profile(name: "p", resume: "r", job: "j", stories: "s")
    private func prompt(_ level: AdherenceLevel, materials: [MaterialHit] = [], cards: [CardScore] = [],
                        topic: ActiveTopic? = nil) -> String {
        let r = PromptBuilder.hintRequest(question: "А чому?", transcript: [], cards: cards, baseCard: nil, profile: profile,
                                          redactPII: false, materials: materials,
                                          followUp: FollowUpContext(isFollowUp: topic != nil, activeTopic: topic), adherence: level)
        return r.system + "\n" + r.messages[0].text
    }

    @Test("marker rule asked only on strict levels when the prompt carries materials, cards or an active topic")
    func markerRuleInPrompt() {
        let mat = [MaterialHit(source: "n.md", text: "Repeat Read бачить знімок.", score: 0.7)]
        let card = [CardScore(card: BankCard(id: "c", questions: ["Q?"], answer: "A."), score: 0.8)]
        let topic = ActiveTopic(rootQuestion: "Ізоляція транзакцій")
        for level in AdherenceLevel.allCases {
            let strict = level == .strict || level == .materialsOnly
            #expect(prompt(level, materials: mat).contains(m) == strict, "\(level) materials")
            #expect(prompt(level, cards: card).contains(m) == strict, "\(level) cards")
            #expect(prompt(level, topic: topic).contains(m) == strict, "\(level) topic")
            #expect(!prompt(level).contains(m), "\(level) nothing given → no marker rule")
        }
    }

    @Test("R-09 log line carries raw values only; latency report counts hints and ⚠ per level")
    func logLine() {
        #expect(PromptBuilder.hintLevelLogLine(level: .strict, verdict: .model) == "hint_level level=strict no_materials=1 marker=model")
        #expect(PromptBuilder.hintLevelLogLine(level: .materialsOnly, verdict: .code) == "hint_level level=materialsOnly no_materials=1 marker=code")
        #expect(PromptBuilder.hintLevelLogLine(level: .standard, verdict: .none) == "hint_level level=standard no_materials=0 marker=none")
        let log = """
        x [metrics] hint_level level=strict no_materials=1 marker=model
        x [metrics] hint_level level=strict no_materials=0 marker=none
        x [metrics] hint_level level=standard no_materials=0 marker=none
        """
        let r = LatencyReport.parse(log)
        #expect(r.levelHints == ["strict": 2, "standard": 1] && r.levelFlagged == ["strict": 1])
        #expect(r.render().contains("levels: standard=1 ⚠0 strict=2 ⚠1"))
    }

    @Test("P-07 review M2: the code verdict counts only what reached the prompt (material ≥ 0.52, card ≥ 0.62, base card, topic)")
    func gatesReachedPrompt() {
        let g = PromptBuilder.hintMaterialGate
        #expect(!PromptBuilder.anySourceReachedPrompt(materialScores: [0.47, 0.51], hasBaseCard: false, cardScores: [0.61], hasTopic: false))
        #expect(PromptBuilder.anySourceReachedPrompt(materialScores: [g], hasBaseCard: false, cardScores: [], hasTopic: false))
        #expect(PromptBuilder.anySourceReachedPrompt(materialScores: [], hasBaseCard: false, cardScores: [0.62], hasTopic: false))
        #expect(PromptBuilder.anySourceReachedPrompt(materialScores: [], hasBaseCard: true, cardScores: [], hasTopic: false))
        #expect(PromptBuilder.anySourceReachedPrompt(materialScores: [], hasBaseCard: false, cardScores: [], hasTopic: true))
        #expect(!PromptBuilder.anySourceReachedPrompt(materialScores: [], hasBaseCard: false, cardScores: [], hasTopic: false))
        // Strong model (no compact budget): every material / card given reaches the prompt.
        #expect(PromptBuilder.anySourceReachedPrompt(materialScores: [0.47], hasBaseCard: false, cardScores: [], hasTopic: false, compactBudget: false))
        #expect(PromptBuilder.anySourceReachedPrompt(materialScores: [], hasBaseCard: false, cardScores: [0.5], hasTopic: false, compactBudget: false))
    }
}
