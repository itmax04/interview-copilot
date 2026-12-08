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
        #expect(names.filter { $0.contains("экзамен") }.count == 9)
        for s in PromptScenarios.examScenarios {
            let r = PromptScenarios.request(s)
            #expect(r.maxTokens >= 400)
            #expect(!r.system.contains("Example line (COPILOT-24 R-03)"))
        }
        // «Пример» и «Короче» идут с экзаменными указаниями; защита уточнения применяется только к ним.
        let refined = PromptScenarios.examScenarios.filter { $0.refine != nil }
        #expect(refined.count == 2)
        let noMarker = "**Приклад:** це нова відповідь без службового рядка питання, достатньої довжини для перевірки."
        #expect(refined.allSatisfy { PromptScenarios.refineGuardIssue($0, text: noMarker) == nil })
        #expect(PromptScenarios.refineGuardIssue(PromptScenarios.examScenarios[0], text: noMarker) == nil)
    }
}

@Suite("COPILOT-27 R-08 — тема без вопросительного знака как вопрос во всех режимах")
struct ExamTopicRuleTests {
    @Test func allModesTreatNamedTopicsAsQuestions() {
        for type in [SessionType.exam, .mock, .interview, .regular] {
            let sys = PromptBuilder.system(profile: nil, redactPII: true, session: SessionPrompt(type: type))
            #expect(sys.contains("standalone topic name, term, concept or ticket title"), "\(type)")
            #expect(sys.contains("never refuse or say that the topic is missing"), "\(type)")
            let r = PromptBuilder.hintRequest(question: "Ще таки цивільне право.", transcript: [], cards: [], baseCard: nil, profile: nil,
                                              redactPII: true, session: SessionPrompt(type: type))
            #expect(r.messages[0].text.contains("standalone topic name, term, concept or ticket title"), "\(type)")
        }
    }

    @Test func topicAnswerCheck() {
        #expect(PromptScenarios.examTopicAnswer("—") != nil)
        #expect(PromptScenarios.examTopicAnswer("**Цивільне право**\nЦієї теми немає в матеріалах.") != nil)
        #expect(PromptScenarios.examTopicAnswer("**Поняття цивільного права**\nЦивільне право — галузь приватного права.\n- Регулює майнові та немайнові відносини.") == nil)
    }
}
