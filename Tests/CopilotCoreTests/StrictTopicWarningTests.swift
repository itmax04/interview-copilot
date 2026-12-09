import Testing
@testable import CopilotCore

/// COPILOT-37 R-14: тема, созданная для нового длинного вопроса, не считается найденным источником —
/// при пустом поиске по материалам строгий режим ставит ⚠.
@Suite("Строгий режим и новая тема — COPILOT-37 R-14")
struct StrictTopicWarningTests {
    static let longQuestion = "Расскажите подробно, как вы организовали миграцию базы данных без простоя"

    @Test func freshTopicOfNewQuestionIsNotASource() {
        let fresh = ActiveTopic(rootQuestion: Self.longQuestion)
        let previous = ActiveTopic(rootQuestion: "Прошлый вопрос про кэширование")
        let topic = FollowUpContext.promptTopic(question: Self.longQuestion, isFollowUp: false, active: fresh, previous: previous)
        #expect(topic == nil)
        let passed = PromptBuilder.anySourceReachedPrompt(materialScores: [], hasBaseCard: false, cardScores: [], hasTopic: topic != nil)
        for level in [AdherenceLevel.strict, .materialsOnly] {
            #expect(NoMaterialsContext(level: level, sourcesExist: true, anyPassedGate: passed).verdict(modelMarked: false) == .code)
        }
    }

    @Test func followUpAndShortQuestionKeepTheirTopic() {
        let active = ActiveTopic(rootQuestion: "Корень"), previous = ActiveTopic(rootQuestion: "Прошлый")
        #expect(FollowUpContext.promptTopic(question: "А почему?", isFollowUp: true, active: active, previous: previous) == active)
        #expect(FollowUpContext.promptTopic(question: "А индексы?", isFollowUp: false, active: active, previous: previous) == previous)
        let passed = PromptBuilder.anySourceReachedPrompt(materialScores: [], hasBaseCard: false, cardScores: [], hasTopic: true)
        #expect(NoMaterialsContext(level: .strict, sourcesExist: true, anyPassedGate: passed).verdict(modelMarked: false) == .none)
    }
}
