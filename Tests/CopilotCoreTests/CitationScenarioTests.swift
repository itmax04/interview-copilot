import Testing
@testable import CopilotCore

/// COPILOT-35 P-06 (AC-04): the scenario checks themselves (the live run needs the owner's key).
@Suite("COPILOT-35 P-06 — citation scenarios (AC-04)")
struct CitationScenarioTests {
    @Test("shape: 5 legal + 1 legal with number, 4 technical + 1 technical with number; every request carries the citation rule")
    func shape() {
        let all = PromptScenarios.citationScenarios
        #expect(all.count == 11)
        #expect(all.filter { $0.name.contains("право") }.count == 6)
        #expect(all.filter { $0.name.contains("техн.") }.count == 5)
        #expect(all.filter { $0.name.contains("номер в материале") }.count == 2)
        #expect(Set(all.map(\.language)) == ["uk", "ru", "en"])
        for s in all {
            let r = PromptScenarios.request(s)
            #expect(r.system.contains(PromptBuilder.citationRule), "\(s.name)")
        }
    }

    @Test("check: unsupported number fails, supported and number-free pass, expected number must be kept")
    func checks() {
        let check = PromptScenarios.citationCheck(sources: ["Загальна позовна давність — три роки (ст. 257 ЦК України)."], expect: "article:257")
        #expect(check("**Строк — три роки (ст. 257 ЦК).**") == nil)
        #expect(check("**Строк — три роки, ст. 261 ЦК.**") != nil)
        #expect(check("**Строк — три роки за Цивільним кодексом.**") != nil)  // expected number dropped
        #expect(check("—") != nil)
        let free = PromptScenarios.citationCheck(sources: ["q"])
        #expect(free("**Це регулює закон про захист персональних даних, без номера.**") == nil)
        #expect(free("**Це RFC 6749.**") != nil)
    }
}

@Suite("COPILOT-35 P-06 — citation reminder in the user message")
struct CitationReminderTests {
    private let profile = Profile(name: "p", resume: "r", job: "j", stories: "s")

    @Test("a plain hint turn ends its task with the short reminder; flag off and follow-ups do not get it twice")
    func reminder() {
        let plain = PromptBuilder.hintRequest(question: "q q q", transcript: [], cards: [], baseCard: nil, profile: profile, redactPII: false)
        #expect(plain.messages[0].text.contains(PromptBuilder.citationReminder))
        let off = PromptBuilder.hintRequest(question: "q q q", transcript: [], cards: [], baseCard: nil, profile: profile, redactPII: false, strictCitations: false)
        #expect(!off.messages[0].text.contains(PromptBuilder.citationReminder))
        let fu = PromptBuilder.hintRequest(question: "а статья?", transcript: [], cards: [], baseCard: nil, profile: profile, redactPII: false,
                                           followUp: FollowUpContext(isFollowUp: true))
        #expect(!fu.messages[0].text.contains(PromptBuilder.citationReminder))
        #expect(Citation.references(in: PromptBuilder.citationReminder).isEmpty)
    }
}
