import Foundation
import Testing
@testable import CopilotCore

/// COPILOT-22 P-04: пересборка подсказки склеенного хода и один вопрос в памяти (R-09, R-11, AC-10, AC-11).
@Suite("Glue rebuild and one question — COPILOT-22 R-09, R-11")
struct GlueRebuildTests {
    private let label = "Вопрос продолжен"

    // MARK: AnswerHistory

    @Test("A hint that is still waiting or streaming is replaced in the same version")
    func unfinishedReplaced() {
        for status in [AnswerVersion.Status.waiting, .streaming] {
            var h = AnswerHistory()
            let ids = h.begin(question: "Расскажите про очереди.", turnID: 4, kind: .hint)
            h.update(entry: ids.entry, version: ids.version) { $0.text = "частичный"; $0.source = "Groq"; $0.status = status }
            #expect(h.glueDecision(turnID: 4) == .replace(entry: ids.entry, version: ids.version))
            let r = h.applyGlue(turnID: 4, question: "Расскажите про очереди. И про порядок сообщений?", label: label)
            #expect(r == .replaced(entry: ids.entry, version: ids.version))
            let e = h.entry(ids.entry)!
            #expect(e.versions.count == 1)
            #expect(e.versions[0].id == ids.version)
            #expect(e.versions[0].text.isEmpty && e.versions[0].source.isEmpty && e.versions[0].status == .waiting)
            #expect(e.versions[0].instruction == nil)
            #expect(e.question == "Расскажите про очереди. И про порядок сообщений?")
            #expect(h.current?.id == ids.entry)
        }
    }

    @Test("A finished hint (any final status) gets a new labelled version of the same question")
    func finishedNewVersion() {
        let finals: [AnswerVersion.Status] = [.complete, .failed("x"), .cancelled, .noMatch(["c1"])]
        for status in finals {
            var h = AnswerHistory()
            let ids = h.begin(question: "Q1?", turnID: 4, kind: .hint)
            h.update(entry: ids.entry, version: ids.version) { $0.text = "ответ"; $0.status = status }
            #expect(h.glueDecision(turnID: 4) == .newVersion(entry: ids.entry))
            guard case .version(let entry, let version) = h.applyGlue(turnID: 4, question: "Q1? Q2?", label: label) else {
                Issue.record("expected a new version"); continue
            }
            #expect(entry == ids.entry && version != ids.version)
            let e = h.entry(entry)!
            #expect(e.versions.count == 2)
            #expect(e.versions[0].text == "ответ")           // первая версия не тронута
            #expect(e.versions[1].instruction == label && e.versions[1].status == .waiting)
            #expect(e.selectedVersion == 1)
            #expect(e.question == "Q1? Q2?")
        }
    }

    @Test("A bank card is a finished hint: the rebuild is a new version")
    func bankCardNewVersion() {
        var h = AnswerHistory()
        let ids = h.begin(question: "Q?", turnID: 2, kind: .hint)
        h.update(entry: ids.entry, version: ids.version) { $0.kind = .bank; $0.status = .complete }
        #expect(h.glueDecision(turnID: 2) == .newVersion(entry: ids.entry))
    }

    @Test("A question removed by «—» (or of another turn) opens a new entry")
    func removedEntryNew() {
        var h = AnswerHistory()
        let ids = h.begin(question: "Эээ", turnID: 4, kind: .hint)
        h.remove(entry: ids.entry)
        #expect(h.glueDecision(turnID: 4) == .newEntry)
        #expect(h.applyGlue(turnID: 4, question: "Эээ, а что дальше?", label: label) == .new)
        #expect(h.entries.isEmpty)
        #expect(h.glueDecision(turnID: -1) == .newEntry)
    }

    @Test("The rebuild of a follow-up keeps the root link; the root of a ticket updates its children's title")
    func rootAndFollowUp() {
        var h = AnswerHistory()
        let root = h.begin(question: "Расскажите про статью.", turnID: 1, kind: .hint)
        h.update(entry: root.entry, version: root.version) { $0.status = .complete }
        let child = h.begin(question: "А исключения?", turnID: 2, kind: .hint, rootEntryID: root.entry, rootTitle: "Расскажите про статью.")
        h.update(entry: child.entry, version: child.version) { $0.status = .complete }
        _ = h.applyGlue(turnID: 2, question: "А исключения? И сроки?", label: label)
        #expect(h.entry(child.entry)?.rootEntryID == root.entry)
        #expect(h.entry(child.entry)?.question == "А исключения? И сроки?")
        // корень билета получает полный текст, у уточнений обновляется rootTitle
        _ = h.applyGlue(turnID: 1, question: "Расскажите про статью 12 кодекса.", label: label)
        #expect(h.entry(root.entry)?.question == "Расскажите про статью 12 кодекса.")
        #expect(h.entry(child.entry)?.rootTitle == AnswerHistory.title(for: "Расскажите про статью 12 кодекса."))
    }

    @Test("A late write to a replaced version id does not create a second version or a second entry")
    func noDuplicates() {
        var h = AnswerHistory()
        let ids = h.begin(question: "Q", turnID: 7, kind: .hint)
        h.update(entry: ids.entry, version: ids.version) { $0.status = .streaming }
        _ = h.applyGlue(turnID: 7, question: "Q more", label: label)
        #expect(h.entries.count == 1 && h.entries[0].versions.count == 1)
        // Второе продолжение до окончания первой пересборки — снова та же версия.
        _ = h.applyGlue(turnID: 7, question: "Q more more", label: label)
        #expect(h.entries.count == 1 && h.entries[0].versions.count == 1)
        #expect(h.entries[0].versions[0].id == ids.version)
    }

    @Test("removeVersion: the previous version is shown again; the last version takes the question with it")
    func removeVersion() {
        var h = AnswerHistory()
        let ids = h.begin(question: "Q1?", turnID: 4, kind: .hint)
        h.update(entry: ids.entry, version: ids.version) { $0.text = "первый"; $0.status = .complete }
        guard case .version(let entry, let version) = h.applyGlue(turnID: 4, question: "Q1? Q2?", label: label) else {
            Issue.record("expected a new version"); return
        }
        #expect(h.removeVersion(entry: entry, version: version) == .versionRemoved)
        #expect(h.entry(entry)?.versions.map(\.id) == [ids.version])
        #expect(h.entry(entry)?.current?.text == "первый")
        #expect(h.removeVersion(entry: entry, version: version) == .notFound)
        #expect(h.removeVersion(entry: entry, version: ids.version) == .entryRemoved)
        #expect(h.entries.isEmpty && h.selected == nil)
    }

    @Test("removeVersion keeps the selection on the same version when a later one is removed")
    func removeVersionSelection() {
        var h = AnswerHistory()
        let ids = h.begin(question: "Q", turnID: 1, kind: .hint)
        let v2 = h.beginVersion(of: ids.entry, kind: .strong)!
        let v3 = h.beginVersion(of: ids.entry, kind: .refine)!
        h.selectVersion(1)
        #expect(h.removeVersion(entry: ids.entry, version: v3) == .versionRemoved)
        #expect(h.entry(ids.entry)?.current?.id == v2)
        #expect(h.removeVersion(entry: ids.entry, version: ids.version) == .versionRemoved)
        #expect(h.entry(ids.entry)?.current?.id == v2)
    }

    // MARK: InterviewMemory

    @Test("extendQuestion updates the same exchange in place and clears its hint and cached embedding")
    func extendInPlace() {
        let m = InterviewMemory()
        let first = m.addQuestion("Расскажите про кэш.", turnID: 3)
        m.addQuestion("Другой вопрос про сети.", turnID: 4)
        m.setHint("• старая подсказка", forTurn: 3)
        var embedCalls = 0
        let embed: (String) -> [Float]? = { _ in embedCalls += 1; return [1, 0] }
        // эмбеддинг первого обмена кэшируется, когда он «старый» (за пределами последних обменов)
        for i in 0..<5 { m.addQuestion("filler \(i)", turnID: 10 + i) }
        _ = m.context(for: "кэш", embed: embed)
        let cached = embedCalls
        let r = m.extendQuestion("Расскажите про кэш. Если цены меняются каждую минуту?", turnID: 3)
        #expect(r.id == first && r.previousHint == "• старая подсказка")
        let all = m.all
        #expect(all.filter { $0.turnID == 3 }.count == 1)
        let e = all.first { $0.turnID == 3 }!
        #expect(e.question == "Расскажите про кэш. Если цены меняются каждую минуту?" && e.hint == nil)
        _ = m.context(for: "кэш", embed: embed)
        #expect(embedCalls > cached)    // кэш эмбеддинга сброшен — обмен посчитан заново
        #expect(all.count == 7)
    }

    @Test("extendQuestion re-adds an exchange that «—» dropped; it never becomes two exchanges")
    func extendAfterDrop() {
        let m = InterviewMemory()
        m.addQuestion("Эээ", turnID: 5)
        #expect(m.dropUnanswered(turnID: 5))
        #expect(m.all.isEmpty)
        let r = m.extendQuestion("Эээ, расскажите про очереди?", turnID: 5)
        #expect(m.all.count == 1 && m.all[0].id == r.id && m.all[0].turnID == 5)
        #expect(r.previousHint == nil)
        m.extendQuestion("Эээ, расскажите про очереди? И про порядок?", turnID: 5)
        #expect(m.all.count == 1)
    }

    @Test("A draft context excludes the turn's own extended exchange")
    func draftSeesNoOwnExchange() {
        let m = InterviewMemory()
        m.addQuestion("Старый вопрос.", turnID: 1)
        m.addAnswer("ответ владельца")
        m.addQuestion("Первая половина вопроса", turnID: 2)
        m.extendQuestion("Первая половина вопроса и вторая половина", turnID: 2)
        let ctx = m.context(for: "Первая половина вопроса и вторая половина", turnID: 2)
        #expect(ctx.recent.map(\.question) == ["Старый вопрос."])
        let noID = m.context(for: "Первая половина вопроса и вторая половина")
        #expect(noID.recent.count == 1)   // по тексту обмен тоже исключается (совпадает с последним)
    }

    @Test("A glued question over 350 characters keeps its end in history")
    func longQuestionKeepsEnd() {
        let m = InterviewMemory()
        let long = String(repeating: "история компании ", count: 40) + "как вы ищете причину медленного запроса?"
        m.addQuestion(long, turnID: 1)
        m.addAnswer("ок")
        m.addQuestion("следующий", turnID: 2)
        let q = m.context(for: "x", turnID: 2).recent[0].question
        #expect(q.hasPrefix("…") && q.hasSuffix("медленного запроса?") && q.count == InterviewMemory.maxQuestionChars)
    }

    // MARK: Draft turn id, gap

    @Test("draftTurnID is the previous id for a continuation and the next id otherwise")
    func draftTurnID() {
        var d = TurnDetector(config: .init(thresholdMs: 1000))
        #expect(d.draftTurnID == 1)
        d.interviewerStartedSpeaking(at: 0); d.interviewerStoppedSpeaking(at: 3000)
        d.phraseFinal("Расскажите про ваш опыт с очередями сообщений.", speechEnd: 3000, utterance: 1)
        var turn: Turn?
        var t = 3000.0
        while turn == nil, t < 6000 { turn = d.tick(at: t); t += 10 }
        guard let first = turn else { Issue.record("no first turn"); return }
        d.setDeliveredText(first.text, forTurn: first.id)
        #expect(d.draftTurnID == first.id + 1)
        d.interviewerStartedSpeaking(at: t + 1500); d.interviewerStoppedSpeaking(at: t + 3500)
        // COPILOT-34: a capitalised complete question is a new turn; a lowercase conjunction opener stays a continuation.
        d.phraseFinal("и как вы обеспечиваете порядок сообщений?", speechEnd: t + 3500, utterance: 2)
        #expect(d.draftTurnID == first.id)
        var second: Turn?
        var u = t + 3500
        while second == nil, u < t + 7000 { second = d.tick(at: u); u += 10 }
        #expect(second?.isContinuation == true)
        #expect(abs((second?.glueGapMs ?? 0) - (t + 1500 - first.firedAt)) < 1)
    }
}
