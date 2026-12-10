import Foundation
import Testing
@testable import CopilotCore

@Suite("COPILOT-15 P-10 — understood-question line (AC-08)")
struct UnderstoodLineTests {
    private func hint() -> LLMRequest {
        PromptBuilder.hintRequest(question: "Розкажіть про Combine", transcript: [], cards: [], baseCard: nil,
                                  profile: nil, redactPII: false)
    }

    @Test("Default hint prompt uses ParakeetAI bold heading format without «❓» line")
    func hintOmitsUnderstoodLineByDefault() {
        let s = hint().system
        #expect(!s.contains("❓"))
        #expect(s.contains("short **bold** topic or question heading"))
    }

    @Test("The strong-model path and the screenshot (coding) path are unchanged")
    func otherPathsUnchanged() {
        let strong = PromptBuilder.strongRequest(question: "q q q", transcript: [], cards: [], baseCard: nil, profile: nil, redactPII: false)
        #expect(!strong.system.contains("❓"))
        #expect(!PromptBuilder.screenshotRequest(image: Data([1]), language: nil).system.contains("❓"))
    }

    @Test("The rule applies in regular calls too and stays before the owner's instructions")
    func regularCall() {
        let r = PromptBuilder.system(profile: nil, redactPII: false, generalInstructions: "Be brief",
                                     session: SessionPrompt(type: .regular), understoodLine: true)
        let rule = r.range(of: "Output format of the hint")
        let owner = r.range(of: "Be brief")
        #expect(rule != nil && owner != nil && rule!.lowerBound < owner!.lowerBound)
    }

    @Test("split: the line and the answer, streaming partials, no line, the no-answer dash")
    func split() {
        let full = UnderstoodLine.split("❓ Що таке Combine?\n**Суть.**\nДеталі")
        #expect(full.line == "❓ Що таке Combine?")
        #expect(full.rest == "**Суть.**\nДеталі")
        let partial = UnderstoodLine.split("❓ Що таке Comb")
        #expect(partial.line == "❓ Що таке Comb")
        #expect(partial.rest.isEmpty)
        let none = UnderstoodLine.split("**Суть.**\nДеталі")
        #expect(none.line == nil && none.rest == "**Суть.**\nДеталі")
        #expect(UnderstoodLine.split("—").line == nil)
        #expect(UnderstoodLine.answer("❓ q\n\nanswer") == "answer")
    }

    @Test("split tolerates U+FE0F, markdown emphasis and leading whitespace; the line comes back clean")
    func splitTolerant() {
        let variants = [
            "❓\u{FE0F} Що таке Combine?\nВідповідь",
            "**❓ Що таке Combine?**\nВідповідь",
            "**❓\u{FE0F} Що таке Combine?**\nВідповідь",
            "  \n_❓ Що таке Combine?_\nВідповідь",
            "*❓ Що таке Combine?*\nВідповідь",
            "❓Що таке Combine?\nВідповідь",
            "❓ **Що таке Combine?**\nВідповідь",
        ]
        for v in variants {
            let r = UnderstoodLine.split(v)
            #expect(r.line == "❓ Що таке Combine?", "\(v)")
            #expect(r.rest == "Відповідь", "\(v)")
            #expect(UnderstoodLine.answer(v) == "Відповідь", "\(v)")
            #expect(UnderstoodLine.state(v) == "present", "\(v)")
        }
        // Потоковый кусок с открытым `**` и без перевода строки.
        #expect(UnderstoodLine.split("**❓ Що таке Comb").line == "❓ Що таке Comb")
        // Эмодзи не в начале — это не строка пересказа.
        #expect(UnderstoodLine.split("Відповідь ❓ далі").line == nil)
    }

    @Test("state: present, absent, malformed (marker without text); the no-answer dash is absent")
    func stateLabel() {
        #expect(UnderstoodLine.state("❓ q\na") == "present")
        #expect(UnderstoodLine.state("**Суть.**\nДеталі") == "absent")
        #expect(UnderstoodLine.state("—") == "absent")
        #expect(UnderstoodLine.state("❓\u{FE0F}\nДеталі") == "malformed")
        #expect(UnderstoodLine.state("**❓**\nДеталі") == "malformed")
    }

    @Test("Explicit understoodLine opt-in still bans earlier topics; default hint keeps compact focus rule")
    func promptRules() {
        let s = hint().system
        #expect(s.contains("Answer only what the speaker actually asks or requests"))
        let optIn = PromptBuilder.system(profile: Profile(name: "p"), redactPII: false, understoodLine: true)
        #expect(optIn.contains("never bring into it a topic, project"))
        #expect(optIn.contains("Begin the first line of the answer itself (after the"))
    }

    @Test("Eval helpers look at the answer, not at the understood line")
    func evalHelpers() {
        #expect(PromptScenarios.firstLine("❓ Так, питання\n**Combine — це…**") == "combine — це…")
        #expect(!PromptScenarios.confirmsPremise("❓ Так, ви працювали з Kafka?\nНі, не працював"))
    }
}

@Suite("PromptBuilder — материал как ориентир и пример в экзамене (COPILOT-24)")
struct ExamAnswerPromptTests {
    private func system(_ type: SessionType) -> String {
        PromptBuilder.system(profile: PromptScenarios.sampleProfile, redactPII: true, session: SessionPrompt(type: type))
    }

    @Test func guideRuleReplacesStrictGroundingAC01() {
        let exam = system(.exam)
        #expect(!exam.contains("Ground every answer FIRST"))
        #expect(exam.contains("are a guide") && exam.contains("from your own knowledge"))
        #expect(exam.contains("NEVER fabricate or guess specific article numbers"))
        let interview = system(.mock)
        #expect(!interview.contains("keep its facts and its meaning"))
        #expect(interview.contains("used as a guide") && interview.contains("expand"))
    }

    @Test func defaultExamOmitsMandatoryExampleFooterWhileKeepingSafetyRules() {
        let exam = system(.exam)
        #expect(!exam.contains("Example line (COPILOT-24 R-03)"))
        #expect(!exam.contains("⚠️") && exam.contains("Phonetic & domain ASR reconstruction") && exam.contains(PromptBuilder.noAnswerMarker))
        #expect(!system(.mock).contains("**Приклад:**"))
        #expect(!system(.regular).contains("**Приклад:**"))
        #expect(PromptBuilder.examQuickRefinements["Пример"]!.contains("**Приклад:**"))
    }

    @Test func examHintUsesStandardTokenBudgetAndCapsOversizedContext() {
        func tokens(_ t: SessionType) -> Int {
            PromptBuilder.hintRequest(question: "Що таке позовна давність?", transcript: [], cards: [], baseCard: nil, profile: nil,
                                      redactPII: true, session: SessionPrompt(type: t)).maxTokens
        }
        #expect(tokens(.exam) == AnswerStyle.standard.maxTokens)
        #expect(tokens(.mock) == AnswerStyle.standard.maxTokens)

        // Даже при огромном резюме и 5 больших материалах суммарный размер промпта укладывается в ~1 800 токенов Groq TPM.
        let hugeProfile = Profile(name: "Big", resume: String(repeating: "SwiftUI PostgreSQL ", count: 300),
                                  job: String(repeating: "Senior iOS ", count: 300),
                                  stories: String(repeating: "Payments migration ", count: 250))
        let bigMaterials = (1...5).map {
            MaterialHit(source: "doc\($0).md", text: String(repeating: "Цивільне право регулює відносини. ", count: 40), score: 0.8)
        }
        let req = PromptBuilder.hintRequest(question: "Позовна давність.", transcript: (1...8).map { "Репліка \($0) " + String(repeating: "слово ", count: 50) },
                                            cards: [], baseCard: nil, profile: hugeProfile, redactPII: true, materials: bigMaterials)
        let totalChars = req.system.count + req.messages[0].text.count
        #expect(totalChars < 13_500)
        // Обычный ход без гигантского резюме укладывается в ~1 800 токенов (~4,5 симв./токен в английских правилах).
        let typical = PromptBuilder.hintRequest(question: "Що таке позовна давність?", transcript: ["Добрий день", "Білет 4"],
                                                cards: [], baseCard: nil, profile: PromptScenarios.sampleProfile, redactPII: true)
        #expect(typical.system.count + typical.messages[0].text.count < 10_000)  // COPILOT-35: +~520 chars of citationRule, P-06 +~440 (was 8_600); COPILOT-38 +~340 title rule and «(?)» (was 9_500); COPILOT-39 +~280 misheard-question note (was 9_700)
    }

    @Test func quickRefinementByTypeAC04() {
        for chip in ["Короче", "Подробнее", "Пример"] {
            #expect(PromptBuilder.quickRefinement(chip, exam: true) == PromptBuilder.examQuickRefinements[chip])
            #expect(PromptBuilder.quickRefinement(chip, exam: false) == PromptBuilder.quickRefinements[chip])
            #expect(PromptBuilder.quickRefinement(chip, exam: true) != PromptBuilder.quickRefinement(chip, exam: false))
        }
        #expect(PromptBuilder.quickRefinement("без Kafka", exam: true) == nil)
        #expect(PromptBuilder.quickRefinement("без Kafka", exam: false) == nil)
        #expect(PromptBuilder.quickRefinements["Пример"]!.contains("bold first line"))
    }
}
