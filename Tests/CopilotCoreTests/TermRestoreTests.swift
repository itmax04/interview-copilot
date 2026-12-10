import Foundation
import Testing
@testable import CopilotCore

/// COPILOT-42: a misheard term is restored only to words the call already has (synthetic phrases only).
@Suite struct TermRestorePromptTests {
    @Test("R-01: restore only to an ordinary word or a term already in the input; never a new term")
    func restoreOnlyToKnownWords() {
        let p = QuestionCheck.systemPrompt
        #expect(p.contains("only to an ordinary word"))
        #expect(p.contains("already written in the pending phrases, the new text, the answered question or the term list"))
        #expect(p.contains("Never restore to a term that appears nowhere in the input"))
    }

    @Test("R-01: no example names a restored term that is absent from its own text")
    func noInventedExampleTerm() {
        let p = QuestionCheck.systemPrompt.lowercased()
        #expect(!p.contains("cache invalidation"))
        #expect(!p.contains("cash in validation"))
        // The new eval phrases must not be prompt examples either.
        for phrase in ["cash one", "кешуван", "кушуван", "кэширован", "все таке", "все-таки"] {
            #expect(!p.contains(phrase), "\(phrase)")
        }
    }

    @Test("R-01: a question repeated in the pending phrases is written once; a sound-alike lead-in is «what is»")
    func repeatedQuestionAndLeadIn() {
        let p = QuestionCheck.systemPrompt
        #expect(p.contains("repeat the same question heard differently"))
        #expect(p.contains("write that question once"))
        #expect(p.contains("sound like «Що таке» / «Что такое» and then names only a term"))
    }
}

@Suite struct NovelTermGuardTests {
    private func input(pending: String = "", _ text: String, answered: String? = nil, subject: String = "",
                       terms: [String] = []) -> QuestionCheckInput {
        QuestionCheckInput(pending: pending, turnText: text, answeredContext: answered, subject: subject, terms: terms)
    }

    @Test("R-02: an English term the input never had is novel")
    func inventedTermCaught() {
        let i = input(pending: "Все таке кешування.", "А що таке Cash One?")
        #expect(QuestionCheck.novelLatinWords(in: "Що таке cache invalidation?", input: i) == ["invalidation"])
        let r = QuestionCheck.guarded(QuestionCheckResult(verdict: .question, clean: "Що таке cache invalidation?"), input: i)
        #expect(r.novel == 1)
        #expect(r.result == QuestionCheckResult(verdict: .question, clean: "Все таке кешування. А що таке Cash One?"))
    }

    @Test("R-02: Latin words of the input, the term list and Cyrillic sound-alikes pass")
    func knownWordsPass() {
        #expect(QuestionCheck.novelLatinWords(in: "Как работает Kafka consumer group?",
                                              input: input("Как работает кафка консьюмер групп"))
                .isEmpty)
        #expect(QuestionCheck.novelLatinWords(in: "Що таке Docker і Kubernetes?",
                                              input: input("Що таке докер і кубернетес?")).isEmpty)
        #expect(QuestionCheck.novelLatinWords(in: "Що ви знаєте про VIPER?",
                                              input: input("Що ви знаєте про вайпер?", terms: ["VIPER — вайпер"])).isEmpty)
        #expect(QuestionCheck.novelLatinWords(in: "Розкажіть про SwiftUI і Combine",
                                              input: input(pending: "Розкажіть про SwiftUI", "і Combine")).isEmpty)
        #expect(QuestionCheck.novelLatinWords(in: "Що таке Redis?", input: input("Що таке Редіс?")).isEmpty)
        // Short words and acronyms are never novel (too short to tell).
        #expect(QuestionCheck.novelLatinWords(in: "Що таке API та SQL?", input: input("Що таке апі та ес кю ель?")).isEmpty)
    }

    @Test("R-02: split words, doubled consonants, soft g and ch are the same sound, not a new term")
    func soundVariantsPass() {
        let heard = [("WebSocket", "веб сокет"), ("TypeScript", "тайп скрипт"), ("commit", "комит"), ("buffer", "буфер"),
                     ("rollback", "ролбэк"), ("middleware", "мидлвар"), ("design", "дизайн"), ("schema", "схема"),
                     ("generics", "дженерики"), ("manager", "менеджер"), ("merge", "мердж"), ("Chrome", "хром"),
                     ("nginx", "энджинкс")]
        for (term, said) in heard {
            #expect(QuestionCheck.novelLatinWords(in: "Что такое \(term)?", input: input("Что такое \(said)?")).isEmpty, "\(term)")
        }
    }

    @Test("R-02: a verdict other than question, or a clean with nothing novel, is unchanged")
    func unchangedOtherwise() {
        let i = input("Що таке Cash One?")
        let incomplete = QuestionCheckResult(verdict: .incomplete, clean: "")
        #expect(QuestionCheck.guarded(incomplete, input: i).result == incomplete)
        let same = QuestionCheckResult(verdict: .question, clean: "Що таке Cash One?")
        #expect(QuestionCheck.guarded(same, input: i) == (same, 0))
    }

    @Test("R-02: the checker applies the guard and reports the count")
    func checkerApplies() async {
        let content = #"{"misheard":[{"heard":"Cash One","meant":"cache invalidation"}],"verdict":"question","clean":"Що таке cache invalidation?"}"#
        let escaped = String(data: try! JSONEncoder().encode(content), encoding: .utf8)!
        let t = MockTransport(status: 200, json: #"{"choices":[{"message":{"role":"assistant","content":"# + escaped + "}}]}")
        let checker = QuestionChecker(transport: t, keys: { ["k-test"] }, model: "openai/gpt-oss-20b")
        let outcome = await checker.check(input("Що таке Cash One?"))
        #expect(outcome.result == .verdict(QuestionCheckResult(verdict: .question, clean: "Що таке Cash One?")))
        #expect(outcome.novelTerms == 1)
    }
}

@Suite struct LeadInRepairTests {
    private func run(_ text: String, _ words: String = "що таке что такое", session: String = "uk") -> GluedWordsResult {
        GluedWords(lexicon: FakeLexicon(words), sessionLanguage: session).repair(text)
    }

    @Test("R-03: a short sentence after a sound-alike of «Що таке» is that question")
    func leadInRestored() {
        #expect(run("Все таке реплікація.").text == "Що таке реплікація?")
        #expect(run("Все-таки шардування?").text == "Що таке шардування?")
        #expect(run("Ще таке, ідемпотентність.").text == "Що таке ідемпотентність?")
        #expect(run("Все таки чиста архітектура").text == "Що таке чиста архітектура?")
        #expect(run("Ну добре. Все-таки балансувальник навантаження.").text == "Ну добре. Що таке балансувальник навантаження?")
        let r = run("Все таке реплікація.")
        #expect(r.leadIns == 1)
        #expect(r.repairs.count == 1)
    }

    @Test("R-03: a dot inside a term does not end the sentence")
    func dottedTerm() {
        #expect(run("Все-таки Node.js.").text == "Що таке Node.js?")
        #expect(run("Все таке реплікація...Далі.").text.contains("реплікація"))
    }

    @Test("R-03: Russian text, or the Russian session language, gives «Что такое»")
    func leadInRussian() {
        #expect(run("Всё-таки репликация?").text == "Что такое репликация?")
        #expect(run("Все-таки шардирование.", session: "ru").text == "Что такое шардирование?")
        // Ukrainian letters win over the session language.
        #expect(run("Все-таки реплікація.", session: "ru").text == "Що таке реплікація?")
    }

    @Test("R-03: real remarks stay — long sentences, pronouns and evaluative words, mid-sentence lead-ins")
    func realRemarksKept() {
        for text in ["Все-таки я думаю, що це краще.", "Все-таки цікаво.", "Все таки це важливо.", "Ще таке питання було?",
                     "Все-таки ви праві.", "Все-таки мы договорились.", "Я все-таки спитаю про кеш.",
                     "Все-таки варто поговорити про тести детальніше.", "Все-таки.", "Все-таки спробуємо ще раз.",
                     "Все-таки договорились.", "Всё таки вернёмся к архитектуре.", "Все-таки з іншого боку.",
                     "Все-таки на мою думку.", "Все-таки в цьому випадку.", "Все-таки складно.", "Все-таки вийшло.",
                     "Все-таки пропоную Kafka.", "Все-таки Kafka или RabbitMQ?", "Все-таки сделала."] {
            #expect(run(text).text == text, "\(text)")
        }
    }
}

@MainActor
@Suite struct TermRestoreLogTests {
    @Test("R-04: the log line carries the stage and the lead-in count, never the words")
    func logLine() {
        let r = GluedWordsResult(text: "Що таке реплікація?", repairs: [GluedWordsRepair(heard: "Все таке", meant: "Що таке")],
                                 suspects: ["фрубляція"], leadIns: 1)
        #expect(GluedWords.logLine(turn: 3, stage: .check, result: r, ms: 2)
                == "glued_words turn=3 stage=check repaired=1 leadin=1 suspects=1 ms=2")
        #expect(GluedWords.logLine(turn: 3, stage: .deliver, result: r, ms: 0)
                == "glued_words turn=3 stage=deliver repaired=1 leadin=1 suspects=1 ms=0")
    }

    @Test("R-02: a guarded continuation of an answered question keeps its heading, not the raw tail")
    func guardedContinuation() async {
        let checker = ScriptedChecker([.verdict(.init(verdict: .question, clean: "Що таке реплікація?")),
                                       .verdict(.init(verdict: .question, clean: "x"))], novel: [0, 1])
        let g = QuestionGate(checker: checker, context: { QuestionCheckContext(subject: "", terms: []) })
        var answered: [Turn] = []
        g.onAnswer = { answered.append($0) }
        await g.submit(Turn(id: 1, text: "Що таке реплікація?", speechEndedAt: 0, firedAt: 0, forced: false))
        await g.submit(Turn(id: 1, text: "Що таке реплікація? І шардування.", speechEndedAt: 1, firedAt: 1, forced: false,
                            isContinuation: true, newPartText: "І шардування."))
        #expect(answered.count == 2)
        #expect(answered.last?.cleanQuestion != "x")
    }

    @Test("R-03/R-04: the gate checks the lead-in-repaired text")
    func gateChecksRepairedLeadIn() async {
        let checker = ScriptedChecker([.verdict(.init(verdict: .question, clean: "Що таке реплікація?"))])
        let g = QuestionGate(checker: checker, context: { QuestionCheckContext(subject: "", terms: []) })
        let detector = GluedWords(lexicon: FakeLexicon("що таке реплікація"))
        g.repair = { detector.repair($0) }
        await g.submit(Turn(id: 1, text: "Все таке реплікація.", speechEndedAt: 0, firedAt: 0, forced: false))
        #expect(checker.recorded.first?.turnText == "Що таке реплікація?")
    }
}

@Suite struct CommonWordsTests {
    @Test("R-05: general words the macOS dictionaries miss are neither suspects nor split")
    func commonWordsKnown() {
        let detector = GluedWords(lexicon: FakeLexicon("чим ці підходи як ми дані ставляємо зі звоне со на"))
        let r1 = detector.repair("Чим різняться ці підходи?")
        #expect(r1.suspects.isEmpty)
        #expect(detector.repair("Як ми зіставляємо дані?").text == "Як ми зіставляємо дані?")
        #expect(detector.repair("Обсудим на созвоне.").text == "Обсудим на созвоне.")
        #expect(GluedWords.commonWords.contains("різняється"))
    }

    @Test("R-05: the particles «б» and «ж» stand alone (no boundary shift «могли б» → «мог либ»)")
    func particlesStandAlone() {
        let detector = GluedWords(lexicon: FakeLexicon("вы могли мог либ это сделать"))
        #expect(detector.repair("Вы могли б это сделать?").text == "Вы могли б это сделать?")
    }
}

@Suite struct TermRestoreEvalTests {
    @Test("R-01: the eval counts invented words and guard hits; the dataset has the new kinds")
    func summaryAndDataset() throws {
        func row(_ id: String, mustNot: [String], clean: String, novel: Int = 0) -> QuestionCheckEval.Row {
            let item = QuestionCheckEval.Case(id: id, language: "uk", kind: "invented", pending: nil, answered: nil, text: "t",
                                              subject: nil, terms: nil, expect: "question", mustContain: nil,
                                              mustNotContain: mustNot)
            return .init(item: item, outcome: QuestionCheckOutcome(result: .verdict(.init(verdict: .question, clean: clean)),
                                                                   model: "m", ms: 1, novelTerms: novel))
        }
        let s = QuestionCheckEval.summarize([
            row("a", mustNot: ["invalidation"], clean: "Що таке cache invalidation?"),
            row("b", mustNot: ["invalidation"], clean: "Що таке Cash One?", novel: 1),
        ])
        #expect(s.inventCases == 2 && s.noInvented == 1 && s.guarded == 1)
        #expect(s.misses == ["a:invented"])

        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let cases = try QuestionCheckEval.load(root.appendingPathComponent("evals/question-check/cases.jsonl"))
        let kinds = Set(cases.map(\.kind))
        for kind in ["invented", "leadin", "repeated"] { #expect(kinds.contains(kind), "\(kind)") }
        #expect(cases.filter { $0.mustNotContain != nil }.count >= 5)
        // No case is a prompt example (the eval measures generalisation).
        let prompt = QuestionCheck.systemPrompt.lowercased()
        for c in cases where c.kind == "invented" || c.kind == "leadin" || c.kind == "repeated" {
            #expect(!prompt.contains(c.text.lowercased()), "\(c.id)")
        }
    }
}

@Suite struct ITTermsPromptTests {
    @Test("R-06: the Whisper prompt is unchanged without IT terms and carries them when asked")
    func itTermsOptIn() {
        let cards = [BankCard(id: "c0", questions: ["Як ви організуєте архітектуру застосунку?"], answer: "")]
        let plain = RecognitionVocabulary.prompt(cards: cards, sessionSubject: "Співбесіда", recentTopics: ["Що таке GCD?"],
                                                 language: "uk")
        let same = RecognitionVocabulary.prompt(cards: cards, sessionSubject: "Співбесіда", recentTopics: ["Що таке GCD?"],
                                                itTerms: [], language: "uk")
        #expect(plain == same)
        let it = RecognitionVocabulary.prompt(cards: cards, sessionSubject: "Співбесіда", recentTopics: ["Що таке GCD?"],
                                              itTerms: RecognitionVocabulary.cyrillicITTerms["uk"]!, language: "uk")
        #expect(it.contains("кешування"))
        #expect(it.utf8.count <= RecognitionVocabulary.maxPromptUTF8Bytes)
        #expect(Set(RecognitionVocabulary.cyrillicITTerms.keys) == ["uk", "ru"])
    }
}
