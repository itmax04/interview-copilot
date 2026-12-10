import Foundation
import Testing
@testable import CopilotCore

/// COPILOT-41: the deterministic glued / split word detector (synthetic phrases only, a fake lexicon unless noted).
struct FakeLexicon: WordLexicon {
    let words: Set<String>
    init(_ words: String) { self.words = Set(words.lowercased().split(separator: " ").map(String.init)) }
    func knows(_ word: String) -> Bool { words.contains(word) }
}

@Suite struct GluedWordsTests {
    private func run(_ text: String, _ words: String, terms: [String] = []) -> GluedWordsResult {
        GluedWords(lexicon: FakeLexicon(words), terms: terms).repair(text)
    }

    // MARK: R-03 repairs

    @Test("R-03: an unknown word = preposition + known word is split")
    func gluedPreposition() {
        let r = run("Що відбувається відсервера?", "що відбувається від сервера")
        #expect(r.text == "Що відбувається від сервера?")
        #expect(r.repairs == [GluedWordsRepair(heard: "відсервера", meant: "від сервера")])
        #expect(r.suspects.isEmpty)
    }

    @Test("R-03: the longest preposition wins, the case of the first letter is kept")
    func gluedAtSentenceStart() {
        #expect(run("Отпотока — как это работает?", "от потока как это работает о тпотока").text
                == "От потока — как это работает?")
        #expect(run("Щотаке поліморфізм?", "що таке поліморфізм").text == "Що таке поліморфізм?")
    }

    @Test("R-03: a conjunction or particle glued to the end of a word is split")
    func tailGlued() {
        #expect(run("Різниця між масивомі списком?", "різниця між масивом і списком").text == "Різниця між масивом і списком?")
        #expect(run("Можноли так сделать?", "можно ли так сделать").text == "Можно ли так сделать?")
    }

    @Test("R-03: a word boundary moved by one letter is moved back")
    func shiftedBoundary() {
        #expect(run("Що таке черг аповідомлень?", "що таке черг черга повідомлень").text == "Що таке черга повідомлень?")
        #expect(run("Що таке ти пданих?", "що таке ти тип даних").text == "Що таке тип даних?")
        #expect(run("Что такое пул потоко вв проекте?", "что такое пул потоков в проекте").text
                == "Что такое пул потоков в проекте?")
    }

    @Test("R-03: preposition + word whose join is a known term is joined; an unknown second part is joined too")
    func splitTermJoined() {
        #expect(run("Розкажіть про при ведення типів.", "розкажіть про при ведення приведення типів",
                    terms: ["приведення типів"]).text == "Розкажіть про приведення типів.")
        #expect(run("Расскажите про за мыкание.", "расскажите про за замыкание").text == "Расскажите про замыкание.")
    }

    @Test("R-03: a preposition before a pronoun or a word whose join is no term stays apart")
    func noFalseJoin() {
        #expect(run("Яке питання до мене?", "яке питання до мене домене", terms: ["домен"]).text == "Яке питання до мене?")
        #expect(run("Це на рівні сервера.", "це на рівні нарівні сервера").text == "Це на рівні сервера.")
    }

    @Test("R-03: prefix compounds stay whole — case government decides (held-out false splits, COPILOT-41 P-05)")
    func prefixCompounds() {
        #expect(run("Що таке підграф?", "що таке під граф").text == "Що таке підграф?")
        #expect(run("Що таке надклас?", "що таке над клас").text == "Що таке надклас?")
        #expect(run("Що таке недетермінований алгоритм?", "що таке не детермінований алгоритм").text
                == "Що таке недетермінований алгоритм?")
        #expect(run("Що відбувається піднавантаженням?", "що відбувається під навантаженням").text
                == "Що відбувається під навантаженням?")
        #expect(run("Робота відпотоків.", "робота від потоків").text == "Робота від потоків.")
    }

    @Test("R-03: a sentence-initial conjunction is split only before a question or function word")
    func startConjunction() {
        #expect(run("Ачому так повільно?", "а чому так повільно").text == "А чому так повільно?")
        #expect(run("Алокація — що це?", "а локація що це").text == "Алокація — що це?")
    }

    @Test("R-03: a shifted boundary wins over a one-letter tail («схемаб ази» is not «схема б ази»)")
    func shiftBeforeTail() {
        #expect(run("Що таке схемаб ази?", "що таке схема бази ази б").text == "Що таке схема бази?")
    }

    // MARK: R-03 / R-04 known words

    @Test("R-03: session and profile terms are always known, also in other forms")
    func sessionTermsKnown() {
        let r = run("Як працює кубернетес? Що віддокерконтейнера?", "як працює що від",
                    terms: ["Кубернетес", "докер-контейнер"])
        #expect(r.suspects.isEmpty)
        #expect(run("Розкажіть про роботу дозвадочинства.", "розкажіть про роботу до", terms: ["звадочинство"]).text
                == "Розкажіть про роботу до звадочинства.")
    }

    @Test("R-04: a word whose other form the dictionary knows is known — no split, no mark")
    func otherFormKnown() {
        let r = run("Что такое транзакция?", "что такое транзакции транзакцию за")
        #expect(r.text == "Что такое транзакция?")
        #expect(r.suspects.isEmpty)
    }

    @Test("R-04: built-in IT stems cover words missing in every form, including prefix compounds")
    func itStems() {
        let r = run("Наследование и подзапрос — что это?", "и что это на следование под запрос")
        #expect(r.text == "Наследование и подзапрос — что это?")
        #expect(r.suspects.isEmpty)
        #expect(GluedWords.itStems.count >= 100)
    }

    // MARK: R-03 suspects

    @Test("R-03: other unknown words of 5+ letters are suspects; short words and names mid-sentence are not")
    func suspects() {
        let r = run("Що таке фрубляція і кдж у Зорянського?", "що таке і у")
        #expect(r.suspects == ["фрубляція"])
        #expect(r.text == "Що таке фрубляція і кдж у Зорянського?")
    }

    @Test("R-03: Latin words, digits and hyphenated parts are left alone")
    func latinIgnored() {
        let r = run("Що таке Kubernetes 2.0 і REST-API?", "що таке і")
        #expect(r.text == "Що таке Kubernetes 2.0 і REST-API?")
        #expect(r.suspects.isEmpty)
    }

    @Test("R-03: repair is idempotent and changes nothing in a clean sentence")
    func idempotent() {
        let words = "що відбувається від сервера"
        let once = run("Що відбувається відсервера?", words).text
        #expect(run(once, words).text == once)
        #expect(run(once, words).repairs.isEmpty)
    }

    // MARK: R-05 mark, log, prompt, gate

    @Test("R-05: suspects are marked « (?)» once, as whole words")
    func mark() {
        #expect(GluedWords.mark("Що таке фрубляція?", suspects: ["фрубляція"]) == "Що таке фрубляція (?)?")
        #expect(GluedWords.mark("Що таке фрубляція?", suspects: []) == "Що таке фрубляція?")
        #expect(GluedWords.mark("фрубляціям і фрубляція", suspects: ["фрубляція"]) == "фрубляціям і фрубляція (?)")
    }

    @Test("F-4: a glued conjunction is split at a sentence start, not after a comma")
    func conjunctionOnlyAtSentenceStart() {
        #expect(run("Добре. Ачому так?", "добре а чому так").text == "Добре. А чому так?")
        #expect(run("Добре, ачому так?", "добре а чому так").text == "Добре, ачому так?")
    }

    @Test("R-05: the log line has counts only")
    func logLine() {
        let r = run("Що таке фрубляція відсервера?", "що таке від сервера")
        // COPILOT-42 R-04: the line names its stage and the lead-in count.
        let line = GluedWords.logLine(turn: 7, stage: .deliver, result: r, ms: 3)
        #expect(line == "glued_words turn=7 stage=deliver repaired=1 leadin=0 suspects=1 ms=3")
    }

    @Test("R-05: the hint gets the rule for marked words only when the question has a mark")
    func hintRule() {
        let marked = PromptBuilder.user(question: "Що таке фрубляція (?)?", transcript: [], cards: [], baseCard: nil)
        let plain = PromptBuilder.user(question: "Що таке поліморфізм?", transcript: [], cards: [], baseCard: nil)
        #expect(marked.contains(PromptBuilder.suspectWordsNote))
        #expect(!plain.contains(PromptBuilder.suspectWordsNote))
        #expect(PromptBuilder.suspectWordsNote.contains("never explain"))
    }

    // MARK: R-02 catalog

    @Test("R-02: the catalog exists, covers both languages and every kind, and has no prompt example phrase")
    func catalog() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let text = try String(contentsOf: root.appendingPathComponent("evals/gluing/catalog.jsonl"), encoding: .utf8)
        let cases = try text.split(separator: "\n").map { try GluedWordsCatalogCase.decode(String($0)) }
        for lang in ["uk", "ru"] {
            for kind in ["glued", "tailglued", "split", "shift", "soundalike", "clean"] {
                #expect(cases.contains { $0.lang == lang && $0.kind == kind }, "\(lang) \(kind)")
            }
        }
        let examples = ["на слідування", "мокрые объекты", "свадочинство", "звучне рішення", "ціна посту", "апаріційне",
                        "стекомі купою", "процес відпотоку", "новіші потреби", "індексу бази даних", "Ще таки"]
        for c in cases { for e in examples { #expect(!c.text.lowercased().contains(e.lowercased()), "\(c.id)") } }
    }

    // MARK: R-01 system dictionaries

    @Test("R-01: the system spell checker knows uk and ru words and not their glued forms",
          .enabled(if: SystemSpellLexicon.hasLanguages(["uk", "ru"])))
    func systemLexicon() {
        let lexicon = SystemSpellLexicon(languages: ["uk", "ru"])
        #expect(lexicon.knows("потоку"))
        #expect(lexicon.knows("индекса"))
        #expect(!lexicon.knows("відсервера"))
        #expect(GluedWords(lexicon: lexicon).repair("Що відбувається відсервера?").text == "Що відбувається від сервера?")
    }
}

@MainActor
@Suite struct GluedWordsGateTests {
    final class Sink { var answered: [Turn] = [] }

    private func turn(_ text: String) -> Turn {
        Turn(id: 1, text: text, speechEndedAt: 0, firedAt: 0, forced: false)
    }

    @Test("R-05: the gate repairs the check input and the delivered question, and carries the suspects")
    func gateRepairs() async {
        let checker = ScriptedChecker([.verdict(.init(verdict: .question, clean: "Що таке фрубляція відсервера?"))])
        let sink = Sink()
        let g = QuestionGate(checker: checker, context: { QuestionCheckContext(subject: "", terms: []) })
        let detector = GluedWords(lexicon: FakeLexicon("що таке від сервера"))
        g.repair = { detector.repair($0) }
        g.onAnswer = { sink.answered.append($0) }
        await g.submit(turn("Що таке фрубляція відсервера?"))
        #expect(checker.recorded.first?.turnText == "Що таке фрубляція від сервера?")
        #expect(sink.answered.first?.question == "Що таке фрубляція від сервера?")
        #expect(sink.answered.first?.suspectWords == ["фрубляція"])
    }

    @Test("R-05: a turn answered without the gate (manual «Answer») is repaired and marked the same way")
    func repairsTurnOutsideTheGate() {
        let g = QuestionGate(checker: nil, context: { QuestionCheckContext(subject: "", terms: []) })
        var manual = turn("Що таке фрубляція відсервера?")
        manual.manual = true
        #expect(g.repaired(manual) == manual)
        let detector = GluedWords(lexicon: FakeLexicon("що таке від сервера"))
        g.repair = { detector.repair($0) }
        let out = g.repaired(manual)
        #expect(out.question == "Що таке фрубляція від сервера?")
        #expect(out.suspectWords == ["фрубляція"])
        #expect(out.glueRepaired)
    }

    @Test("R-05: a draft built on the glued text is not adopted once the gate repaired it or found suspects")
    func staleDraftRejected() async {
        let sink = Sink()
        let g = QuestionGate(checker: nil, context: { QuestionCheckContext(subject: "", terms: []) })
        let detector = GluedWords(lexicon: FakeLexicon("що таке від сервера"))
        g.repair = { detector.repair($0) }
        g.onAnswer = { sink.answered.append($0) }
        for raw in ["Що таке відсервера?", "Що таке фрубляція?"] {
            var manual = turn(raw)
            manual.manual = true
            await g.submit(manual)
            #expect(!QuestionCheck.draftAdoptable(draftText: raw, turn: sink.answered.last!), "\(raw)")
        }
        // A draft already built on the repaired text has the same words as the answer request.
        var manual = turn("Що таке відсервера?")
        manual.manual = true
        await g.submit(manual)
        #expect(QuestionCheck.draftAdoptable(draftText: "Що таке від сервера?", turn: sink.answered.last!))
    }

    @Test("R-05: a manual turn is repaired too; without a detector nothing changes")
    func manualAndNoDetector() async {
        let sink = Sink()
        let g = QuestionGate(checker: nil, context: { QuestionCheckContext(subject: "", terms: []) })
        g.onAnswer = { sink.answered.append($0) }
        var manual = turn("Що таке відсервера?")
        manual.manual = true
        await g.submit(manual)
        #expect(sink.answered.last?.question == "Що таке відсервера?")
        let detector = GluedWords(lexicon: FakeLexicon("що таке від сервера"))
        g.repair = { detector.repair($0) }
        await g.submit(manual)
        #expect(sink.answered.last?.question == "Що таке від сервера?")
    }
}
