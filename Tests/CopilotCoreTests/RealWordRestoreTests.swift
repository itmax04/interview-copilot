import Testing
@testable import CopilotCore

/// COPILOT-40: the question check restores misheard real words (synthetic phrases only).
@Suite struct RealWordRestoreTests {
    @Test("R-01: the answer starts with the misheard step, and the verdict is decided on the restored text")
    func promptShape() throws {
        let p = QuestionCheck.systemPrompt
        let schema = try #require(p.range(of: #"{"misheard": "#))
        let verdict = try #require(p.range(of: #""verdict": "question" | "incomplete" | "not_question""#))
        #expect(schema.upperBound <= verdict.lowerBound)
        #expect(p.contains("restored text"))
        #expect(p.contains("make no sense together"))
        // COPILOT-39 escape hatch: the model copied nonsense words «when it could not tell».
        #expect(!p.contains("when you cannot tell what was meant, keep the words as heard"))
        // COPILOT-38/39 rules that must stay.
        for text in ["word boundaries", "never insert a term", "missing a real question is worse", "3 words or fewer"] {
            #expect(p.contains(text), "\(text)")
        }
    }

    @Test("Live regression (q-uk-2): a short complete follow-up question is a question, not a fragment")
    func shortFollowUpStaysQuestion() {
        let p = QuestionCheck.systemPrompt
        #expect(p.contains("A short follow-up question that ends with a question mark"))
        #expect(p.contains("is a \"question\" even with nothing to restore"))
    }

    @Test("R-03: the prompt's examples are not the smoke phrases")
    func noSmokePhrases() {
        let p = QuestionCheck.systemPrompt.lowercased()
        for phrase in ["відпот", "від поток", "новіш", "ще таки", "індексу", "навіщо", "а друга"] {
            #expect(!p.contains(phrase), "\(phrase)")
        }
    }

    @Test("R-02: parse writes the restored words into clean when the model left the heard ones")
    func pairsApplied() {
        let r = QuestionCheck.parse(#"""
        {"misheard":[{"heard":"мокрые объекты","meant":"мок-объекты"},{"heard":"кот","meant":"код"}],
         "verdict":"question","clean":"Как вы тестируете кот через Мокрые объекты?"}
        """#)
        #expect(r == QuestionCheckResult(verdict: .question, clean: "Как вы тестируете код через мок-объекты?"))
    }

    @Test("R-02: a clean text that is already restored stays as it is")
    func alreadyRestored() {
        let r = QuestionCheck.parse(#"{"misheard":[{"heard":"cash in validation","meant":"cache invalidation"}],"verdict":"question","clean":"How do you handle cache invalidation?"}"#)
        #expect(r == QuestionCheckResult(verdict: .question, clean: "How do you handle cache invalidation?"))
    }

    @Test("R-02: a heard word inside another word is not replaced")
    func wholeWordsOnly() {
        let r = QuestionCheck.parse(#"{"misheard":[{"heard":"кот","meant":"код"}],"verdict":"question","clean":"Что такое котлин и где кот?"}"#)
        #expect(r?.clean == "Что такое котлин и где код?")
    }

    @Test("R-02: malformed or missing pairs change nothing", arguments: [
        #""misheard":"кот","#,
        #""misheard":[{"heard":"кот"}],"#,
        #""misheard":[{"heard":"","meant":"код"}],"#,
        #""misheard":[{"heard":"кот","meant":"кот"}],"#,
        #""misheard":[{"heard":"кот","meant":"  "}],"#,
        #""misheard":[],"#,
        "",
    ])
    func malformedPairs(prefix: String) {
        let r = QuestionCheck.parse(#"{"# + prefix + #""verdict":"question","clean":"Как вы тестируете кот?"}"#)
        #expect(r == QuestionCheckResult(verdict: .question, clean: "Как вы тестируете кот?"))
    }

    @Test("Review F1: pairs apply to the original clean in one pass — a restored word is never rewritten again")
    func chainedPairs() {
        let r = QuestionCheck.parse(#"{"misheard":[{"heard":"cash in validation","meant":"cache invalidation"},{"heard":"cache","meant":"кэш"},{"heard":"do","meant":"$0 \\do"}],"verdict":"question","clean":"How do you handle cash in validation?"}"#)
        #expect(r?.clean == #"How $0 \do you handle cache invalidation?"#)
    }

    @Test("Review F2: a heard phrase matches any whitespace between its words")
    func whitespaceInHeard() {
        let r = QuestionCheck.parse("{\"misheard\":[{\"heard\":\"мокрые объекты\",\"meant\":\"мок-объекты\"}],\"verdict\":\"question\",\"clean\":\"Как вы пишете мокрые\u{00A0} объекты?\"}")
        #expect(r?.clean == "Как вы пишете мок-объекты?")
    }

    @Test("R-02: a non-question keeps an empty clean")
    func nonQuestion() {
        let r = QuestionCheck.parse(#"{"misheard":[{"heard":"кот","meant":"код"}],"verdict":"incomplete","clean":"кот"}"#)
        #expect(r == QuestionCheckResult(verdict: .incomplete, clean: ""))
    }

    @Test("R-04: smokes may measure another check model; empty means the settings model")
    func smokeModel() {
        #expect(QuestionCheck.smokeModel(settings: "openai/gpt-oss-20b", environment: [:]) == "openai/gpt-oss-20b")
        #expect(QuestionCheck.smokeModel(settings: "openai/gpt-oss-20b", environment: ["INTERVIEWCOPILOT_CHECK_MODEL": "  "]) == "openai/gpt-oss-20b")
        #expect(QuestionCheck.smokeModel(settings: "openai/gpt-oss-20b",
                                         environment: ["INTERVIEWCOPILOT_CHECK_MODEL": " openai/gpt-oss-120b "]) == "openai/gpt-oss-120b")
    }
}
