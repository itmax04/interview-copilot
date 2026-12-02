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

@Suite("COPILOT-25 — тема экзамена без вопросительного знака")
struct ExamTopicRuleTests {
    @Test func examPromptTreatsTopicAsQuestion() {
        let exam = PromptBuilder.system(profile: nil, redactPII: true, session: SessionPrompt(type: .exam))
        #expect(exam.contains("a topic name, a term or a ticket title"))
        #expect(exam.contains("never refuse or say that the topic is missing"))
        let r = PromptBuilder.hintRequest(question: "Ще таки цивільне право.", transcript: [], cards: [], baseCard: nil, profile: nil,
                                          redactPII: true, session: SessionPrompt(type: .exam))
        #expect(r.messages[0].text.contains("a topic name, a term or a ticket title"))
        // Не экзамен — правила нет.
        let mock = PromptBuilder.hintRequest(question: "Цивільне право.", transcript: [], cards: [], baseCard: nil, profile: nil,
                                             redactPII: true, session: SessionPrompt(type: .mock))
        #expect(!mock.messages[0].text.contains("a topic name, a term or a ticket title"))
        #expect(!PromptBuilder.system(profile: nil, redactPII: true, session: SessionPrompt(type: .mock)).contains("a topic name, a term"))
    }

    @Test func topicAnswerCheck() {
        #expect(PromptScenarios.examTopicAnswer("—") != nil)
        #expect(PromptScenarios.examTopicAnswer("❓ Що таке цивільне право?\nЦієї теми немає в матеріалах.\n**Приклад:** немає прикладу для цієї теми зараз.") != nil)
        #expect(PromptScenarios.examTopicAnswer("❓ Що таке цивільне право?\n**Цивільне право — галузь приватного права.**\n**Приклад:** купівля телефону в магазині є цивільним договором купівлі-продажу.") == nil)
    }
}
