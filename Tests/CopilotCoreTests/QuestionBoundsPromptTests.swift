import Foundation
import Testing
@testable import CopilotCore

@Suite("COPILOT-22 P-02 — question bounds in the prompt (AC-01, AC-03, AC-06, AC-11)")
struct QuestionBoundsPromptTests {
    private func request(profile: Profile? = nil, type: SessionType = .interview, forced: Bool = false) -> LLMRequest {
        PromptBuilder.hintRequest(question: "Розкажіть про Combine", transcript: [], cards: [], baseCard: nil, profile: profile,
                                  redactPII: false, session: SessionPrompt(type: type), forced: forced)
    }

    private var allSystems: [String] {
        [request(), request(profile: Profile(name: "p")), request(type: .regular), request(type: .exam)].map(\.system)
    }

    @Test("Every hint prompt focuses on the extracted question without preamble and omits «❓»")
    func extractOnly() {
        for s in allSystems {
            for text in ["Answer only what the speaker actually asks or requests in the current utterance",
                         "without preamble, story, greetings or filler", "Keep any constraint stated earlier",
                         "cover all of them", "the latest wording wins", "do not mention details from the preamble"] {
                #expect(s.contains(text), "\(text)")
            }
            #expect(!s.contains("❓"))
            #expect(!s.contains("restated as you understood it"))
        }
    }

    @Test("The user reminder matches the extract-only rule; the request stays a single message")
    func reminder() {
        let r = request()
        #expect(r.messages.count == 1)
        let user = r.messages[0].text
        #expect(user.contains("answer ONLY the question or topic extracted from the current utterance"))
        #expect(user.contains("Write the answer as if only the extracted question had been asked"))
        #expect(user.contains("clients, product, plans or schedule (unless replying \"—\")."))
        #expect(!user.contains("restatement"))
    }

    @Test("A back reference keeps its claim, drops «as if only», and the no-agreement rule comes last")
    func backReference() throws {
        for s in allSystems { #expect(s.contains("that claim is part of the question, not preamble")) }
        let user = PromptBuilder.hintRequest(question: "Ви згадували, що працювали з Kafka?", transcript: [], cards: [], baseCard: nil,
                                             profile: nil, redactPII: false, memory: MemoryContext(backReference: true)).messages[0].text
        #expect(!user.contains("as if only the extracted question had been asked"))
        #expect(user.contains("Do not mention anything else the speaker told about their company"))
        let rule = "never begin with \"Так\", \"Да\" or \"Yes\" (including right under any bold title line)"
        #expect(user.contains(rule))
        let reminder = try #require(user.range(of: "Format reminder")), claim = try #require(user.range(of: rule))
        #expect(reminder.lowerBound < claim.lowerBound)
        #expect(user.contains("This overrides the rule that an answer about experience begins with \"Yes\""))
    }

    @Test("All three system prompts list the non-question kinds and the short-question counter-rule")
    func nonQuestions() {
        for s in allSystems {
            #expect(s.contains(PromptBuilder.realQuestionRule))
            // COPILOT-29 R-09: в экзамене «—» только для проверки связи и голого «Дякую / Добре».
            if s.contains("live exam copilot") {
                #expect(s.contains(PromptBuilder.examNoAnswerRule))
                #expect(s.contains("reply with exactly \"—\""))
                #expect(!s.contains("a statement with no question or request"))
                continue
            }
            for text in ["greetings and goodbyes", "sound, screen and connection checks", "thanks and acknowledgements («ок, спасибо»)",
                         "talk addressed to another participant", "remarks about the call's own logistics",
                         "a statement with no question or request", "reply with exactly \"—\"",
                         "even when it is worded as a question or a request"] {
                #expect(s.contains(text), "\(text)")
            }
            #expect(s.contains(PromptBuilder.realQuestionRule))
        }
        #expect(PromptBuilder.realQuestionRule.contains("«Почему?», «А если нагрузка вырастет?»"))
        #expect(PromptBuilder.realQuestionRule.contains("«Расскажите о себе.»"))
    }

    @Test("An unforced task opens with the needs-a-reply gate; a forced one has no gate",
          arguments: [SessionType.interview, .regular, .exam])
    func gateFirst(type: SessionType) throws {
        let task = switch type {
        case .regular: "Write what the user can say next."
        case .exam: "Write the student's accurate exam answer."
        default: "Write the candidate's answer."
        }
        let plain = request(type: type).messages[0].text
        let gateText = type == .exam ? PromptBuilder.examNonQuestionGate : PromptBuilder.nonQuestionGate
        let gate = try #require(plain.range(of: gateText + " Otherwise, put no word or detail from the preamble before the question into your answer. " + task))
        #expect(plain.components(separatedBy: task).count == 2)
        #expect(plain[..<gate.lowerBound].range(of: task) == nil)
        #expect(!request(type: type, forced: true).messages[0].text.contains(gateText))
    }

    @Test("A forced request must be answered: no allowed dash in the message, the system part is unchanged",
          arguments: [SessionType.interview, .regular, .exam])
    func forced(type: SessionType) {
        let plain = request(type: type), forced = request(type: type, forced: true)
        #expect(forced.system == plain.system)
        #expect(forced.messages[0].text.contains(PromptBuilder.forcedRule))
        #expect(forced.messages[0].text.contains("Replying \"—\" is not allowed now"))
        #expect(!forced.messages[0].text.contains("unless replying"))
        #expect(!plain.messages[0].text.contains("explicitly asked"))
        let reminder = type == .exam ? PromptBuilder.examUnforcedReminder : PromptBuilder.unforcedReminder
        #expect(plain.messages[0].text.contains(reminder))
        #expect(!forced.messages[0].text.contains(reminder))
        #expect(plain.messages[0].text.contains("(unless replying \"—\")"))
    }

    @Test("History keeps the end of a long question; a short one is untouched")
    func historyKeepsEnd() {
        let memory = InterviewMemory()
        memory.addQuestion("Короткий вопрос?", turnID: 1)
        memory.addQuestion(String(repeating: "преамбула ", count: 60) + "Как вы тестируете релиз?", turnID: 2)
        let items = memory.context(for: "А дальше?").recent
        #expect(items.first?.question == "Короткий вопрос?")
        let long = items.last?.question ?? ""
        #expect(long.count == InterviewMemory.maxQuestionChars)
        #expect(long.hasPrefix("…") && long.hasSuffix("Как вы тестируете релиз?"))
        let exact = String(repeating: "я", count: InterviewMemory.maxQuestionChars)
        #expect(InterviewMemory.historyQuestion(exact) == exact)
    }

    @Test("Live scenarios: nine synthetic «границы:» cases, only the manual one is forced")
    func scenarios() {
        let bounds = PromptScenarios.all.filter { $0.name.hasPrefix("границы:") }
        #expect(bounds.count == 9)
        #expect(bounds.filter(\.forced).map(\.name) == ["границы: ответ вручную"])
        for s in bounds {
            #expect(PromptScenarios.request(s).messages[0].text.contains(PromptBuilder.forcedRule) == s.forced, "\(s.name)")
        }
    }

    @Test("Scenario verdicts: preamble words fail in bold heading or body; both halves must be covered")
    func verdicts() {
        let ok = "**Пошук причини повільного SQL-запиту**\nСмотрю план запроса."
        #expect(PromptScenarios.extraction(ok, topic: ["sql"], preamble: ["офис"]) == nil)
        #expect(PromptScenarios.extraction("**SQL после переезда в офис**\nПлан.", topic: ["sql"], preamble: ["офис"]) != nil)
        #expect(PromptScenarios.extraction("**Как ищете медленный SQL**\nПоздравляю с новым офисом.", topic: ["sql"], preamble: ["офис"]) != nil)
        #expect(PromptScenarios.extraction("**Про команду**\nОтвет.", topic: ["sql"], preamble: ["офис"]) != nil)
        #expect(PromptScenarios.extraction("Смотрю план SQL.", topic: ["sql"], preamble: ["офис"]) != nil)
        let both = "**Кэш каталога при меняющихся ценах**\nКэш с коротким TTL, цены — отдельно."
        #expect(PromptScenarios.covers(both, [["кэш"], ["цен"]]) == nil)
        #expect(PromptScenarios.covers("**Кэш каталога**\nКэш и цены.", [["кэш"], ["цен"]]) != nil)
        #expect(PromptScenarios.covers("**Кэш и цены**\nТолько кэш.", [["кэш"], ["цен"]]) != nil)
    }
}
