import Foundation
import Testing
@testable import CopilotCore

/// COPILOT-36 AC-01 (R-01, R-06, R-07): the level model, persistence, request temperature and budgets per level.
@Suite("COPILOT-36 — adherence level model and mechanics (AC-01)")
struct AdherenceLevelTests {
    @Test("four levels in order, raw values stable")
    func cases() {
        #expect(AdherenceLevel.allCases == [.free, .standard, .strict, .materialsOnly])
        #expect(AdherenceLevel.allCases.map(\.rawValue) == ["free", "standard", "strict", "materialsOnly"])
    }

    @Test("defaults: Settings «По умолчанию», session inherits")
    func defaults() {
        #expect(AppSettings().adherenceLevel == .standard)
        #expect(SessionConfig().adherence == nil)
    }

    @Test("effective level = session ?? settings")
    func effective() {
        #expect(AdherenceLevel.effective(session: nil, settings: .strict) == .strict)
        #expect(AdherenceLevel.effective(session: .free, settings: .strict) == .free)
        #expect(AdherenceLevel.effective(session: .materialsOnly, settings: .standard) == .materialsOnly)
    }

    @Test("AppSettings round trip keeps the level; an old file without the key gets .standard")
    func settingsCodable() throws {
        for level in AdherenceLevel.allCases {
            var s = AppSettings(); s.adherenceLevel = level
            let back = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(s))
            #expect(back.adherenceLevel == level, "\(level)")
        }
        let old = try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8))
        #expect(old.adherenceLevel == .standard)
    }

    @Test("SessionConfig round trip keeps the override; old JSON without the key → nil; next session inherits again")
    func sessionCodable() throws {
        for level in AdherenceLevel.allCases {
            var c = SessionConfig(); c.adherence = level
            let back = try JSONDecoder().decode(SessionConfig.self, from: JSONEncoder().encode(c))
            #expect(back.adherence == level, "\(level)")
        }
        let old = try JSONDecoder().decode(SessionConfig.self, from: Data("{}".utf8))
        #expect(old.adherence == nil)
    }

    // MARK: R-06 temperature

    private let profile = Profile(name: "p", resume: "r", job: "j", stories: "s")
    private func hint(_ level: AdherenceLevel, materials: [MaterialHit] = [], cards: [CardScore] = []) -> LLMRequest {
        PromptBuilder.hintRequest(question: "Що таке ізоляція транзакцій?", transcript: [], cards: cards, baseCard: nil,
                                  profile: profile, redactPII: false, materials: materials, adherence: level)
    }

    @Test("hint temperature: free / standard = provider default (nil → 0.4), strict 0.2, materialsOnly 0.1")
    func temperature() {
        #expect(hint(.free).temperature == nil)
        #expect(hint(.standard).temperature == nil)
        #expect(hint(.strict).temperature == 0.2)
        #expect(hint(.materialsOnly).temperature == 0.1)
        let strong = PromptBuilder.strongRequest(question: "q q q", transcript: [], cards: [], baseCard: nil, profile: profile,
                                                 redactPII: false, adherence: .materialsOnly)
        #expect(strong.temperature == nil, "strong model keeps its default")
    }

    @Test("providers send the request temperature for hints, 0.4 when nil, nothing to OpenAI reasoning models")
    func providerBodies() throws {
        defer { CustomEndpoint.shared.baseURL = nil }
        CustomEndpoint.shared.baseURL = ProviderEndpoints.customBaseURL("https://openrouter.ai/api/v1")
        func body(_ r: LLMRequest, _ provider: ProviderID = .custom, model: String = "m") throws -> [String: Any] {
            let req = try OpenAICompatibleProvider(provider).makeRequest(r, model: model, key: "k-test")
            return try #require(JSONSerialization.jsonObject(with: req.httpBody ?? Data()) as? [String: Any])
        }
        var strict = sampleRequest; strict.temperature = 0.2
        #expect(try body(sampleRequest)["temperature"] as? Double == 0.4)
        #expect(try body(strict)["temperature"] as? Double == 0.2)
        #expect(try body(strict, .groq)["temperature"] as? Double == 0.2)
        CustomEndpoint.shared.baseURL = ProviderEndpoints.customBaseURL("https://api.openai.com/v1")
        #expect(try body(strict, model: "gpt-5-mini")["temperature"] == nil)
    }

    // MARK: R-06 budgets (gate 0.52 / 0.62 unchanged on every level)

    private static let longText = (1...120).map { "слово\($0)" }.joined(separator: " ") // ~900 chars, no numbers
    private var hits: [MaterialHit] {
        (1...5).map { MaterialHit(source: "notes\($0).md", text: Self.longText, score: 0.70 - Double($0) * 0.01) }
            + [MaterialHit(source: "below-gate.md", text: "нижче порогу", score: 0.50)]
    }
    private func excerpts(_ text: String) -> [String] {
        text.components(separatedBy: "<excerpt source=").dropFirst().map {
            let body = $0.components(separatedBy: "\">\n").dropFirst().joined(separator: "\">\n")
            return body.components(separatedBy: "\n</excerpt>")[0]
        }
    }

    @Test("material excerpts: standard 3 × 280, strict 4 × 450, materialsOnly 4 × 600; below-gate never in")
    func materialBudgets() {
        let want: [AdherenceLevel: (Int, Int)] = [.free: (3, 280), .standard: (3, 280), .strict: (4, 450), .materialsOnly: (4, 600)]
        for (level, (count, chars)) in want {
            let user = hint(level, materials: hits).messages[0].text
            let ex = excerpts(user)
            #expect(ex.count == count, "\(level) count \(ex.count)")
            #expect(ex.allSatisfy { $0.count <= chars }, "\(level) chars")
            #expect(ex.contains { $0.count > chars - 40 }, "\(level) uses its budget")
            #expect(!user.contains("below-gate.md"), "\(level) gate")
        }
    }

    @Test("cards: standard ≤ 2 × 260, strict ≤ 2 × 400, materialsOnly ≤ 2 × 600; below 0.62 never in")
    func cardBudgets() {
        let cards = (1...3).map { CardScore(card: BankCard(id: "c\($0)", questions: ["Питання \($0)?"], answer: Self.longText), score: 0.80 - Double($0) * 0.01) }
            + [CardScore(card: BankCard(id: "low", questions: ["Низько?"], answer: "низько"), score: 0.60)]
        let want: [AdherenceLevel: Int] = [.free: 260, .standard: 260, .strict: 400, .materialsOnly: 600]
        for (level, chars) in want {
            let user = hint(level, cards: cards).messages[0].text
            let answers = user.components(separatedBy: "\nA: ").dropFirst().map { $0.components(separatedBy: "\n</card>")[0] }
            #expect(answers.count == 2, "\(level) count")
            #expect(answers.allSatisfy { $0.count <= chars }, "\(level) chars")
            #expect(answers.contains { $0.count > chars - 40 }, "\(level) uses its budget")
            #expect(!user.contains("id=\"low\""), "\(level) gate")
        }
    }
}
