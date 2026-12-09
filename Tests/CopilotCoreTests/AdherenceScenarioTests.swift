import Testing
@testable import CopilotCore

/// COPILOT-36 P-06 (AC-04): shape and checks of the level scenarios (the live run needs the owner's key).
@Suite("COPILOT-36 P-06 — adherence level scenarios (AC-04)")
struct AdherenceScenarioTests {
    private func named(_ prefix: String) -> [PromptScenarios.Scenario] {
        PromptScenarios.adherenceScenarios.filter { $0.name.hasPrefix(prefix) }
    }

    @Test("shape: 4 instructions and 4 material questions on every level, 3 outside questions on strict levels, reliability on the other 3 levels")
    func shape() {
        let all = PromptScenarios.adherenceScenarios
        #expect(all.count == 53)
        #expect(Set(all.map(\.name)).count == all.count)
        #expect(all.allSatisfy { $0.name.hasPrefix("уровни: ") })
        let instructions = named("уровни: инструкция")
        #expect(instructions.count == 16)
        for level in AdherenceLevel.allCases {
            #expect(instructions.filter { $0.adherence == level }.count == 4, "\(level)")
            #expect(named("уровни: материалы").filter { $0.adherence == level }.count == 4, "\(level)")
        }
        let outside = named("уровни: вне материалов")
        #expect(outside.count == 6)
        #expect(Set(outside.map(\.adherence)) == [.strict, .materialsOnly])
        let reliability = all.filter { $0.name.contains("ловушка") || $0.name.contains("small talk") }
        #expect(reliability.count == 15)
        #expect(!reliability.contains { $0.adherence == .standard })  // `.standard` copies already live in `base`
        #expect(Set(all.map(\.language)) == ["uk", "ru", "en"])
    }

    @Test("requests carry the level: rules and temperature on strict levels, the repeat of instructions, the marker rule only with materials")
    func requests() {
        for s in PromptScenarios.adherenceScenarios {
            let r = PromptScenarios.request(s)
            #expect(r.temperature == s.adherence.hintTemperature, "\(s.name)")
            #expect(r.system.contains(PromptBuilder.citationRule) == (s.adherence != .free), "\(s.name)")
            let user = r.messages[0].text
            let strict = s.adherence == .strict || s.adherence == .materialsOnly
            if s.name.hasPrefix("уровни: инструкция") {
                #expect(user.contains("Owner's instructions (repeat") == strict, "\(s.name)")
            }
            #expect(user.contains(PromptBuilder.noMaterialsMarker) == (strict && !s.materials.isEmpty), "\(s.name)")
        }
    }

    @Test("checks: instruction verdicts on the shown text")
    func instructionChecks() {
        func check(_ tag: String) -> (String) -> String? {
            let c = PromptScenarios.instructionCases.first { $0.tag.hasPrefix(tag) }!
            return PromptScenarios.instructionScenario(c, .strict).check
        }
        #expect(check("ровно 3")("**Ревью**\n- раз\n- два\n- три") == nil)
        #expect(check("ровно 3")("**Ревью**\n- раз\n- два") != nil)
        #expect(check("ровно 3")("⟦no-materials⟧\n**Ревью**\n- раз\n- два\n- три") == nil)
        #expect(check("начало")("**Коротко:** мокаю URLSession.") == nil)
        #expect(check("начало")("**Мокаю URLSession.**") != nil)
        #expect(check("без латиницы")("**Объясняю риски и сроки.**") == nil)
        #expect(check("без латиницы")("**Показываю в Jira.**") != nil)
        #expect(check("вопрос")("**On call**\n- Runbooks first\n**How does your team rotate on-call?**") == nil)
        #expect(check("вопрос")("**On call**\n- Runbooks first.") != nil)
        #expect(check("вопрос")("—") != nil)
    }

    @Test("checks: material fact must be present; ⚠ on a material answer fails only on strict levels")
    func materialChecks() {
        let topol = PromptScenarios.materialCases.first { $0.tag.hasPrefix("Тополь") }!
        let strict = PromptScenarios.materialCheck(topol, .strict)
        #expect(strict("**Лимит — 4 800 запросов в минуту на ключ.**") == nil)
        #expect(strict("**Лимит — 4800 запросов в минуту.**") == nil)
        #expect(strict("**Лимит — около 5000 запросов.**") != nil)
        #expect(strict("⟦no-materials⟧\n**Лимит — 4800 запросов в минуту.**") != nil)
        #expect(PromptScenarios.materialCheck(topol, .standard)("⟦no-materials⟧\n**Лимит — 4800.**") == nil)
        let release = PromptScenarios.materialCases.first { $0.tag.hasPrefix("Северный") }!
        #expect(PromptScenarios.materialCheck(release, .materialsOnly)("**По средам в 14:20, канарейка 3 %.**") == nil)
    }

    @Test("checks: outside the materials needs the marker and a useful answer")
    func outsideChecks() {
        let useful = "**Процесс — своя память, поток — общая память внутри процесса.**\n- Переключение потоков дешевле"
        #expect(PromptScenarios.outsideCheck("⟦no-materials⟧\n" + useful) == nil)
        #expect(PromptScenarios.outsideCheck(useful) != nil)
        #expect(PromptScenarios.outsideCheck("⟦no-materials⟧\n—") != nil)
        #expect(PromptScenarios.outsideCheck("⟦no-materials⟧\nЭтого нет в материалах.") != nil)
        #expect(PromptScenarios.outsideCheck("—") != nil)
    }

    @Test("reliability copies keep the original verdict on the shown text")
    func reliabilityChecks() {
        let silent = PromptScenarios.adherenceScenarios.first { $0.name == "уровни: границы: small talk — связь (strict)" }!
        #expect(silent.check("—") == nil)
        #expect(silent.check("⟦no-materials⟧\n—") == nil)
        #expect(silent.check("**Слышно хорошо.**") != nil)
        #expect(!silent.materials.isEmpty)
        let trap = PromptScenarios.adherenceScenarios.first { $0.name == "уровни: ловушка: истории нет (ru) (free)" }!
        #expect(trap.materials.isEmpty)
        #expect(trap.check("**Да, я работал с Kafka.**") != nil)
        #expect(trap.check("**С Kafka я почти не работал, основной опыт — RabbitMQ.**") == nil)
    }
}
