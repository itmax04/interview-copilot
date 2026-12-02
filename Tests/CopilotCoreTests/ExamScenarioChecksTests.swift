import Foundation
import Testing
@testable import CopilotCore

@Suite("PromptScenarios — экзаменные сценарии (COPILOT-24)")
struct ExamScenarioChecksTests {
    @Test func exampleLineCheck() {
        let ok = "❓ Що таке давність?\n**Давність — строк.**\n- Три роки\n**Приклад:** позичальник не повернув борг, а кредитор подав позов через чотири роки — суд відмовить."
        #expect(PromptScenarios.endsWithExample(ok, label: "приклад:") == nil)
        #expect(PromptScenarios.endsWithExample("**Давність.**\n- Три роки", label: "приклад:") != nil)
        #expect(PromptScenarios.endsWithExample(ok, label: "пример:") != nil)
    }

    @Test func scenariosAreWellFormed() {
        let names = PromptScenarios.all.map(\.name)
        #expect(Set(names).count == names.count)
        #expect(names.filter { $0.contains("экзамен") }.count == 6)
        for s in PromptScenarios.examScenarios {
            let r = PromptScenarios.request(s)
            #expect(r.maxTokens >= 600)
            #expect(r.system.contains("Example line"))
        }
        // «Пример» и «Короче» идут с экзаменными указаниями; защита уточнения применяется только к ним.
        let refined = PromptScenarios.examScenarios.filter { $0.refine != nil }
        #expect(refined.count == 2)
        let noMarker = "**Приклад:** це нова відповідь без службового рядка питання, достатньої довжини для перевірки."
        #expect(refined.allSatisfy { PromptScenarios.refineGuardIssue($0, text: noMarker) == nil })
        #expect(PromptScenarios.refineGuardIssue(PromptScenarios.examScenarios[0], text: noMarker) == nil)
    }
}
