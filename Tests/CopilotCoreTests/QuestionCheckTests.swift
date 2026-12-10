import Foundation
import Testing
@testable import CopilotCore

/// COPILOT-32 R-01…R-09, R-19 (AC-01, AC-09): question check before an automatic turn is answered. Synthetic data only.
@Suite struct QuestionCheckParseTests {
    @Test func parsesQuestionWithClean() {
        let r = QuestionCheck.parse(#"{"verdict":"question","clean":"Что такое паттерн Saga?"}"#)
        #expect(r == QuestionCheckResult(verdict: .question, clean: "Что такое паттерн Saga?"))
    }

    @Test func parsesFencedJSONAndOtherVerdicts() {
        #expect(QuestionCheck.parse("```json\n{\"verdict\":\"incomplete\",\"clean\":\"\"}\n```")?.verdict == .incomplete)
        #expect(QuestionCheck.parse(#"{"verdict":"not_question"}"#)?.verdict == .notQuestion)
        #expect(QuestionCheck.parse(#"Answer: {"verdict": "NOT_QUESTION", "clean": ""}"#)?.verdict == .notQuestion)
    }

    @Test func garbageOrEmptyCleanIsAParseFailure() {
        #expect(QuestionCheck.parse("Это вопрос") == nil)
        #expect(QuestionCheck.parse(#"{"verdict":"maybe","clean":"x"}"#) == nil)
        #expect(QuestionCheck.parse(#"{"verdict":"question","clean":"  "}"#) == nil)
        #expect(QuestionCheck.parse(#"{"verdict":"question"}"#) == nil)
        #expect(QuestionCheck.parse("") == nil)
    }

    @Test func promptCarriesTheBiasAndTermRules() {
        let system = QuestionCheck.systemPrompt
        #expect(system.contains("missing a real question is worse"))
        #expect(system.lowercased().contains("when in doubt"))
        #expect(system.contains("not_question"))
        #expect(system.contains("incomplete"))
        #expect(system.contains("never insert a term"))
    }

    /// P-08 (owner decision 2026-12-08): live call PID 14337 — 3 of 3 `not_question` verdicts were real 6–9-word
    /// questions. `not_question` is narrowed to junk / sound words / acknowledgements / small talk / ≤ 3 words without
    /// a request; a longer utterance addressed to the candidate is `question` or `incomplete`.
    @Test func promptNarrowsNotQuestionToJunkAndShortUtterances() {
        let system = QuestionCheck.systemPrompt
        #expect(system.contains("3 words or fewer"))
        #expect(system.contains("addressed to the candidate"))
        #expect(system.contains("is never \"not_question\""))
        #expect(system.contains("no question mark"))
        // The old catch-all («the speaker's own monologue without any request») is gone.
        #expect(!system.contains("the speaker's own monologue without any request"))
    }

    @Test func termCapIs80TermsAnd1200Chars() {
        let many = (1...200).map { "term\($0)" }
        let capped = QuestionCheck.cappedTerms(many)
        #expect(capped.count == 80)
        let long = (1...200).map { "очень-длинный-термин-номер-\($0)" }
        let cappedLong = QuestionCheck.cappedTerms(long)
        #expect(cappedLong.joined(separator: ", ").count <= 1200)
        #expect(cappedLong.first == long.first)
    }

    @Test func draftAdoptedOnlyForRawOrCleanTextOfTheTurn() {
        var turn = Turn(id: 3, text: "ну расскажите про сагу", speechEndedAt: 0, firedAt: 0, forced: false)
        turn.cleanQuestion = "Расскажите про паттерн Saga"
        #expect(QuestionCheck.draftAdoptable(draftText: "ну расскажите про сагу", turn: turn))
        #expect(QuestionCheck.draftAdoptable(draftText: "Расскажите про паттерн Saga", turn: turn))
        #expect(!QuestionCheck.draftAdoptable(draftText: "расскажите", turn: turn))
        #expect(turn.question == "Расскажите про паттерн Saga")
        turn.cleanQuestion = nil
        #expect(turn.question == "ну расскажите про сагу")
    }
}

@Suite struct PendingQuestionTextTests {
    @Test func accumulatesAndClears() {
        var p = PendingQuestionText()
        let t0 = Date(timeIntervalSince1970: 1000)
        p.append("Расскажите про", at: t0)
        p.append("ну", at: t0.addingTimeInterval(5))
        #expect(p.text(at: t0.addingTimeInterval(6)) == "Расскажите про ну")
        p.clear()
        #expect(p.text(at: t0.addingTimeInterval(6)).isEmpty)
    }

    @Test func dropsPhrasesOlderThan90Seconds() {
        var p = PendingQuestionText()
        let t0 = Date(timeIntervalSince1970: 1000)
        p.append("старое", at: t0)
        p.append("новое", at: t0.addingTimeInterval(60))
        #expect(p.text(at: t0.addingTimeInterval(91)) == "новое")
    }

    @Test func keepsAtMost600CharactersOldestFirst() {
        var p = PendingQuestionText()
        let t0 = Date(timeIntervalSince1970: 1000)
        p.append(String(repeating: "а", count: 400), at: t0)
        p.append(String(repeating: "б", count: 300), at: t0)
        let text = p.text(at: t0)
        #expect(text.count <= 600)
        #expect(text.hasPrefix("б"))
    }
}

@Suite struct QuestionCheckerTests {
    private func checker(_ transport: MockTransport, keys: [String] = ["k-test"], model: String = "llama-3.1-8b-instant",
                         budget: TimeInterval = 1.2, clock: ClockBox = ClockBox()) -> QuestionChecker {
        QuestionChecker(transport: transport, keys: { keys }, model: model, budget: budget, now: { clock.now })
    }

    private static func completion(_ content: String) -> String {
        let escaped = String(data: try! JSONEncoder().encode(content), encoding: .utf8)!
        return #"{"choices":[{"message":{"role":"assistant","content":"# + escaped + "}}]}"
    }

    private let input = QuestionCheckInput(pending: "Расскажите про", turnText: "свадочинство в цивильному процесі",
                                           answeredContext: nil, subject: "Цивільне право",
                                           terms: ["судочинство — свадочинство", "позовна давність"])

    @Test func returnsTheVerdictAndSendsSubjectAndTerms() async throws {
        let t = MockTransport(status: 200, json: Self.completion(#"{"verdict":"question","clean":"Розкажіть про судочинство в цивільному процесі"}"#))
        let outcome = await checker(t).check(input)
        guard case .verdict(let r) = outcome.result else { Issue.record("expected verdict, got \(outcome.result)"); return }
        #expect(r.verdict == .question)
        #expect(r.clean.contains("судочинство"))
        #expect(outcome.model == "llama-3.1-8b-instant")
        let request = try #require(t.requests.first)
        #expect(request.url?.absoluteString == "https://api.groq.com/openai/v1/chat/completions")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer k-test")
        let body = try #require(request.httpBody.flatMap { try JSONSerialization.jsonObject(with: $0) as? [String: Any] })
        #expect(body["model"] as? String == "llama-3.1-8b-instant")
        #expect((body["max_tokens"] as? Int ?? .max) <= 200)
        #expect(body["temperature"] as? Double == 0)
        #expect((body["response_format"] as? [String: String])?["type"] == "json_object")
        let messages = try #require(body["messages"] as? [[String: String]])
        let user = try #require(messages.last?["content"])
        #expect(user.contains("Цивільне право"))
        #expect(user.contains("судочинство — свадочинство"))
        #expect(user.contains("Расскажите про"))
        #expect(user.contains("свадочинство в цивильному процесі"))
    }

    @Test func gptOssGetsLowReasoningEffort() async throws {
        let t = MockTransport(status: 200, json: Self.completion(#"{"verdict":"not_question","clean":""}"#))
        _ = await checker(t, model: "openai/gpt-oss-20b").check(input)
        let body = try #require(t.requests.first?.httpBody.flatMap { try JSONSerialization.jsonObject(with: $0) as? [String: Any] })
        #expect(body["reasoning_effort"] as? String == "low")
    }

    @Test func requestRespectsTheTermCap() async throws {
        let t = MockTransport(status: 200, json: Self.completion(#"{"verdict":"not_question","clean":""}"#))
        var big = input
        big.terms = (1...300).map { "term\($0)" }
        _ = await checker(t).check(big)
        let body = try #require(t.requests.first?.httpBody.flatMap { try JSONSerialization.jsonObject(with: $0) as? [String: Any] })
        let user = try #require((body["messages"] as? [[String: String]])?.last?["content"])
        #expect(user.contains("term80"))
        #expect(!user.contains("term81"))
    }

    @Test func httpErrorFailsOpen() async {
        let t = MockTransport(status: 500, json: #"{"error":{"message":"boom"}}"#)
        #expect(await checker(t).check(input).result == .failOpen(.http))
    }

    @Test func garbageFailsOpen() async {
        let t = MockTransport(status: 200, json: Self.completion("I think it is a question"))
        #expect(await checker(t).check(input).result == .failOpen(.parse))
    }

    @Test func noKeyFailsOpen() async {
        let t = MockTransport(status: 200, json: "{}")
        #expect(await checker(t, keys: []).check(input).result == .failOpen(.noKey))
        #expect(t.requests.isEmpty)
    }

    @Test func timeoutFailsOpenWithinBudget() async {
        // COPILOT-37 R-19: the transport marks its own end; the check must return before it (event, not wall clock).
        let finished = Flag()
        let t = MockTransport { _ in
            Thread.sleep(forTimeInterval: 3.0)
            finished.set()
            return (200, Data(Self.completion(#"{"verdict":"question","clean":"x"}"#).utf8))
        }
        let outcome = await checker(t, budget: 0.15).check(input)
        #expect(outcome.result == .failOpen(.timeout))
        #expect(!finished.value)   // does not wait for the hung transport
    }

    @Test func rateLimitSkipsTheCheckForTheRetryWindow() async {
        let clock = ClockBox()
        let t = MockTransport { _ in (429, Data(#"{"error":{"message":"Rate limit reached. Please try again in 6s."}}"#.utf8)) }
        let c = checker(t, clock: clock)
        #expect(await c.check(input).result == .failOpen(.rateLimited))
        #expect(await c.check(input).result == .failOpen(.rateLimited))
        #expect(t.requests.count == 1)
        clock.now = clock.now.addingTimeInterval(7)
        _ = await c.check(input)
        #expect(t.requests.count == 2)
    }
}

final class ClockBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value = Date(timeIntervalSince1970: 1_000_000)
    var now: Date {
        get { lock.withLock { value } }
        set { lock.withLock { value = newValue } }
    }
}

/// Stub checker: answers from a script, records inputs.
final class ScriptedChecker: QuestionChecking, @unchecked Sendable {
    private let lock = NSLock()
    private var script: [QuestionCheckOutcome.Result]
    private(set) var inputs: [QuestionCheckInput] = []
    private var novel: [Int]
    init(_ script: [QuestionCheckOutcome.Result], novel: [Int] = []) {
        self.script = script
        self.novel = novel
    }
    func check(_ input: QuestionCheckInput) async -> QuestionCheckOutcome {
        let (next, count): (QuestionCheckOutcome.Result, Int) = lock.withLock {
            inputs.append(input)
            return (script.isEmpty ? .failOpen(.parse) : script.removeFirst(), novel.isEmpty ? 0 : novel.removeFirst())
        }
        return QuestionCheckOutcome(result: next, model: "stub", ms: 1, novelTerms: count)
    }
    var recorded: [QuestionCheckInput] { lock.withLock { inputs } }
}

@MainActor
@Suite struct QuestionGateTests {
    final class Sink {
        var answered: [Turn] = []
        var statuses: [QuestionCheckStatus?] = []
        var noAnswer = 0
    }

    private func gate(_ checker: QuestionChecking?, sink: Sink, clock: ClockBox = ClockBox()) -> QuestionGate {
        let g = QuestionGate(checker: checker, context: { QuestionCheckContext(subject: "System Design", terms: ["Saga"]) },
                             now: { clock.now })
        g.onAnswer = { sink.answered.append($0) }
        g.onStatus = { sink.statuses.append($0) }
        g.onNoAnswer = { sink.noAnswer += 1 }
        return g
    }

    private func turn(_ id: Int, _ text: String, continuation: Bool = false, previous: String = "", newPart: String? = nil) -> Turn {
        Turn(id: id, text: text, speechEndedAt: 0, firedAt: 0, forced: false,
             isContinuation: continuation, previousText: previous, newPartText: newPart)
    }

    @Test func fragmentThenContinuationGivesExactlyOneAnswerWithCleanHeading() async {
        let checker = ScriptedChecker([.verdict(.init(verdict: .incomplete, clean: "")),
                                       .verdict(.init(verdict: .question, clean: "Расскажите про паттерн Saga"))])
        let sink = Sink()
        let g = gate(checker, sink: sink)
        await g.submit(turn(1, "Расскажите про"))
        #expect(sink.answered.isEmpty)
        #expect(sink.statuses.last == .incomplete)
        // TurnDetector glued the continuation onto the unanswered fragment.
        await g.submit(turn(1, "Расскажите про паттерн сага", continuation: true, previous: "Расскажите про", newPart: "паттерн сага"))
        #expect(sink.answered.count == 1)
        let answered = sink.answered[0]
        #expect(answered.question == "Расскажите про паттерн Saga")
        #expect(answered.cleanQuestion == "Расскажите про паттерн Saga")
        #expect(!answered.isContinuation)   // nothing was answered before: a new entry, not a glue rebuild
        let second = checker.recorded[1]
        #expect(second.pending == "Расскажите про")
        #expect(second.turnText == "паттерн сага")
        #expect(second.answeredContext == nil)
        #expect(second.subject == "System Design")
        #expect(second.terms == ["Saga"])
        #expect(sink.statuses.last == .question)
        #expect(g.pendingText.isEmpty)
    }

    @Test func notQuestionStartsNothingAndStaysPending() async {
        let checker = ScriptedChecker([.verdict(.init(verdict: .notQuestion, clean: ""))])
        let sink = Sink()
        let g = gate(checker, sink: sink)
        await g.submit(turn(1, "кхм кхм"))
        #expect(sink.answered.isEmpty)
        #expect(sink.noAnswer == 1)
        #expect(sink.statuses == [.checking, .notQuestion])
        #expect(g.pendingText == "кхм кхм")
    }

    @Test func continuationOfAnAnsweredQuestionSendsItAsContext() async {
        let checker = ScriptedChecker([.verdict(.init(verdict: .question, clean: "Что такое Saga?")),
                                       .verdict(.init(verdict: .question, clean: "Что такое Saga и чем она лучше 2PC?"))])
        let sink = Sink()
        let g = gate(checker, sink: sink)
        await g.submit(turn(1, "что такое сага"))
        await g.submit(turn(1, "что такое сага и чем она лучше 2PC", continuation: true, previous: "что такое сага",
                            newPart: "и чем она лучше 2PC"))
        #expect(sink.answered.count == 2)
        #expect(sink.answered[1].isContinuation)
        #expect(sink.answered[1].question == "Что такое Saga и чем она лучше 2PC?")
        #expect(checker.recorded[1].answeredContext == "Что такое Saga?")
        #expect(checker.recorded[1].turnText == "и чем она лучше 2PC")
    }

    @Test func manualAndForcedTurnsBypassTheCheck() async {
        let checker = ScriptedChecker([])
        let sink = Sink()
        let g = gate(checker, sink: sink)
        var manual = turn(1, "ну")
        manual.manual = true
        await g.submit(manual)
        let forced = Turn(id: 2, text: "эээ", speechEndedAt: 0, firedAt: 0, forced: true)
        await g.submit(forced)
        #expect(sink.answered.map(\.id) == [1, 2])
        #expect(sink.answered.allSatisfy { $0.cleanQuestion == nil })
        #expect(checker.recorded.isEmpty)
    }

    @Test func failOpenAnswersTheRawTextWithoutAVerdictPill() async {
        let checker = ScriptedChecker([.failOpen(.timeout)])
        let sink = Sink()
        let g = gate(checker, sink: sink)
        await g.submit(turn(1, "что такое сага"))
        #expect(sink.answered.count == 1)
        #expect(sink.answered[0].question == "что такое сага")
        #expect(sink.answered[0].cleanQuestion == nil)
        #expect(sink.statuses.last == .some(nil))
    }

    /// Review P-06 #2: a fail-open after a pending lead-in answers the lead-in and the new turn, not the new turn alone.
    @Test func failOpenAfterAFragmentAnswersThePendingTextToo() async {
        let checker = ScriptedChecker([.verdict(.init(verdict: .incomplete, clean: "")), .failOpen(.timeout)])
        let sink = Sink()
        let g = gate(checker, sink: sink)
        await g.submit(turn(1, "Расскажите про"))
        await g.submit(turn(2, "индексы в Postgres"))
        #expect(sink.answered.count == 1)
        #expect(sink.answered[0].question == "Расскажите про индексы в Postgres")
        #expect(g.pendingText.isEmpty)
    }

    @Test func withoutACheckerTurnsAreAnsweredAsToday() async {
        let sink = Sink()
        let g = gate(nil, sink: sink)
        await g.submit(turn(1, "что такое сага"))
        #expect(sink.answered.map(\.text) == ["что такое сага"])
        #expect(sink.statuses.isEmpty)
    }

    @Test func resetClearsPendingText() async {
        let checker = ScriptedChecker([.verdict(.init(verdict: .incomplete, clean: ""))])
        let sink = Sink()
        let g = gate(checker, sink: sink)
        await g.submit(turn(1, "Расскажите про"))
        #expect(!g.pendingText.isEmpty)
        g.reset()
        #expect(g.pendingText.isEmpty)
    }

    // MARK: P-07 — auto-answer a stuck `incomplete` after 6 s (owner decision 2026-12-08, review #3)

    private func waitingGate(_ checker: QuestionChecking, sink: Sink, sleeper: ManualSleeper) -> QuestionGate {
        let g = QuestionGate(checker: checker, context: { QuestionCheckContext(subject: "System Design", terms: ["Saga"]) },
                             sleep: { await sleeper.sleep($0) })
        g.onAnswer = { sink.answered.append($0) }
        g.onStatus = { sink.statuses.append($0) }
        g.onNoAnswer = { sink.noAnswer += 1 }
        return g
    }

    @Test func autoAnswerWaitIsFourSeconds() {
        #expect(PendingQuestionText.autoAnswerAfter == 4)   // owner 2026-12-08: 6 s → 4 s
    }

    @Test func incompleteThenSilenceAnswersThePendingTextOnce() async {
        let checker = ScriptedChecker([.verdict(.init(verdict: .incomplete, clean: ""))])
        let sink = Sink()
        let sleeper = ManualSleeper()
        let g = waitingGate(checker, sink: sink, sleeper: sleeper)
        await g.submit(turn(1, "Расскажите про индексы в Postgres"))
        #expect(sink.answered.isEmpty)
        sleeper.fire()
        await g.autoAnswerWait?.value
        #expect(sleeper.requested == [PendingQuestionText.autoAnswerAfter])
        #expect(sink.answered.count == 1)
        #expect(sink.answered[0].id == 1)
        #expect(sink.answered[0].cleanQuestion == "Расскажите про индексы в Postgres")
        #expect(sink.answered[0].question == "Расскажите про индексы в Postgres")
        #expect(!sink.answered[0].isContinuation)
        #expect(sink.statuses.last == .question)
        #expect(g.pendingText.isEmpty)
        // Never twice: the wait is spent, nothing else is armed.
        sleeper.fire()
        await g.autoAnswerWait?.value
        #expect(sink.answered.count == 1)
        #expect(checker.recorded.count == 1)
    }

    @Test func continuationWithinTheWaitCancelsTheAutoAnswer() async {
        let checker = ScriptedChecker([.verdict(.init(verdict: .incomplete, clean: "")),
                                       .verdict(.init(verdict: .question, clean: "Расскажите про индексы в Postgres"))])
        let sink = Sink()
        let sleeper = ManualSleeper()
        let g = waitingGate(checker, sink: sink, sleeper: sleeper)
        await g.submit(turn(1, "Расскажите про"))
        let firstWait = g.autoAnswerWait
        await g.submit(turn(1, "Расскажите про индексы в Postgres", continuation: true, previous: "Расскажите про",
                            newPart: "индексы в Postgres"))
        #expect(sink.answered.count == 1)
        sleeper.fire()
        await firstWait?.value
        await g.autoAnswerWait?.value
        #expect(sink.answered.count == 1)
        #expect(sink.answered[0].question == "Расскажите про индексы в Postgres")
    }

    @Test func notQuestionNeverAutoAnswers() async {
        let checker = ScriptedChecker([.verdict(.init(verdict: .notQuestion, clean: ""))])
        let sink = Sink()
        let sleeper = ManualSleeper()
        let g = waitingGate(checker, sink: sink, sleeper: sleeper)
        await g.submit(turn(1, "ага, добре"))
        #expect(g.autoAnswerWait == nil)
        sleeper.fire()
        #expect(sink.answered.isEmpty)
        #expect(sleeper.requested.isEmpty)
    }

    /// P-08 (option 2): a `not_question` on ≥ 5 words arms the same 4 s auto-answer as `incomplete`.
    @Test func longNotQuestionArmsTheAutoAnswer() async {
        #expect(QuestionGate.notQuestionAutoAnswerMinWords == 5)
        let checker = ScriptedChecker([.verdict(.init(verdict: .notQuestion, clean: ""))])
        let sink = Sink()
        let sleeper = ManualSleeper()
        let g = waitingGate(checker, sink: sink, sleeper: sleeper)
        await g.submit(turn(1, "Хотелось бы услышать про ваш опыт с базами данных"))
        #expect(sink.answered.isEmpty)
        #expect(sink.statuses.last == .notQuestion)
        #expect(g.autoAnswerWait != nil)
        sleeper.fire()
        await g.autoAnswerWait?.value
        #expect(sleeper.requested == [PendingQuestionText.autoAnswerAfter])
        #expect(sink.answered.count == 1)
        #expect(sink.answered[0].cleanQuestion == "Хотелось бы услышать про ваш опыт с базами данных")
        #expect(sink.statuses.last == .question)
        #expect(g.pendingText.isEmpty)
    }

    @Test func fourWordNotQuestionDoesNotArm() async {
        let checker = ScriptedChecker([.verdict(.init(verdict: .notQuestion, clean: ""))])
        let sink = Sink()
        let sleeper = ManualSleeper()
        let g = waitingGate(checker, sink: sink, sleeper: sleeper)
        await g.submit(turn(1, "ага, понятно, хорошо, спасибо"))
        #expect(g.autoAnswerWait == nil)
        sleeper.fire()
        #expect(sink.answered.isEmpty)
        #expect(sleeper.requested.isEmpty)
    }

    @Test func longNotQuestionWaitIsCancelledByTheNextTurn() async {
        let checker = ScriptedChecker([.verdict(.init(verdict: .notQuestion, clean: "")),
                                       .verdict(.init(verdict: .question, clean: "Расскажите про индексы в Postgres"))])
        let sink = Sink()
        let sleeper = ManualSleeper()
        let g = waitingGate(checker, sink: sink, sleeper: sleeper)
        await g.submit(turn(1, "Ну вот хотелось бы поговорить немного"))
        let firstWait = g.autoAnswerWait
        #expect(firstWait != nil)
        await g.submit(turn(2, "Расскажите про индексы в Postgres"))
        sleeper.fire()
        await firstWait?.value
        await g.autoAnswerWait?.value
        #expect(sink.answered.count == 1)
        #expect(sink.answered[0].question == "Расскажите про индексы в Postgres")
    }

    @Test func longNotQuestionWaitIsCancelledByResetAndManualTurn() async {
        let checker = ScriptedChecker([.verdict(.init(verdict: .notQuestion, clean: "")),
                                       .verdict(.init(verdict: .notQuestion, clean: ""))])
        let sink = Sink()
        let sleeper = ManualSleeper()
        let g = waitingGate(checker, sink: sink, sleeper: sleeper)
        await g.submit(turn(1, "Ну вот хотелось бы поговорить немного"))
        let first = g.autoAnswerWait
        g.reset()
        await g.submit(turn(2, "Ну вот хотелось бы поговорить немного"))
        let second = g.autoAnswerWait
        var manual = turn(3, "Расскажите про индексы")
        manual.manual = true
        await g.submit(manual)
        sleeper.fire()
        await first?.value
        await second?.value
        #expect(sink.answered.map(\.id) == [3])
    }

    @Test func resetCancelsTheAutoAnswer() async {
        let checker = ScriptedChecker([.verdict(.init(verdict: .incomplete, clean: ""))])
        let sink = Sink()
        let sleeper = ManualSleeper()
        let g = waitingGate(checker, sink: sink, sleeper: sleeper)
        await g.submit(turn(1, "Расскажите про индексы в Postgres"))
        let wait = g.autoAnswerWait
        #expect(wait != nil)
        g.reset()
        sleeper.fire()
        await wait?.value
        #expect(sink.answered.isEmpty)
    }

    @Test func manualTurnCancelsTheAutoAnswer() async {
        let checker = ScriptedChecker([.verdict(.init(verdict: .incomplete, clean: ""))])
        let sink = Sink()
        let sleeper = ManualSleeper()
        let g = waitingGate(checker, sink: sink, sleeper: sleeper)
        await g.submit(turn(1, "Расскажите про"))
        let wait = g.autoAnswerWait
        var manual = turn(2, "Расскажите про индексы")
        manual.manual = true
        await g.submit(manual)
        sleeper.fire()
        await wait?.value
        #expect(sink.answered.map(\.id) == [2])
    }

    @Test func turnArrivingRightAtTheDeadlineGivesOneAnswer() async {
        let checker = ScriptedChecker([.verdict(.init(verdict: .incomplete, clean: "")),
                                       .verdict(.init(verdict: .question, clean: "Расскажите про индексы в Postgres"))])
        let sink = Sink()
        let sleeper = ManualSleeper()
        let g = waitingGate(checker, sink: sink, sleeper: sleeper)
        await g.submit(turn(1, "Расскажите про"))
        let wait = g.autoAnswerWait
        sleeper.fire()   // the deadline passes, but the main actor is still busy with the new turn
        await g.submit(turn(1, "Расскажите про индексы в Postgres", continuation: true, previous: "Расскажите про",
                            newPart: "индексы в Postgres"))
        await wait?.value
        #expect(sink.answered.count == 1)
        #expect(sink.answered[0].question == "Расскажите про индексы в Postgres")
    }
}

/// Test sleeper: `sleep` waits until `fire()` (the deadline passed); after `fire()` every sleep returns at once, so the
/// order of `fire()` and the wait task's start does not matter. Records the requested intervals.
final class ManualSleeper: @unchecked Sendable {
    private let lock = NSLock()
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private var asked: [TimeInterval] = []
    private var passed = false
    var requested: [TimeInterval] { lock.withLock { asked } }
    func sleep(_ seconds: TimeInterval) async {
        await withCheckedContinuation { c in
            let now = lock.withLock { () -> Bool in
                asked.append(seconds)
                if passed { return true }
                waiting.append(c)
                return false
            }
            if now { c.resume() }
        }
    }
    func fire() {
        let all = lock.withLock { () -> [CheckedContinuation<Void, Never>] in passed = true; let w = waiting; waiting = []; return w }
        all.forEach { $0.resume() }
    }
}

/// COPILOT-32 AC-02: the eval dataset loads and the summary counts what the handoff reports.
@Suite struct QuestionCheckEvalTests {
    @Test func datasetLoadsWithAllKinds() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let cases = try QuestionCheckEval.load(root.appendingPathComponent("evals/question-check/cases.jsonl"))
        #expect(cases.count >= 40)
        let kinds = Set(cases.map(\.kind))
        for kind in ["question", "short", "quiet", "exam", "misheard", "continuation", "incomplete", "junk", "smalltalk", "polite"] {
            #expect(kinds.contains(kind), "missing kind \(kind)")
        }
        #expect(Set(cases.map(\.language)) == ["ru", "uk", "en"])
        #expect(cases.contains { $0.id == "mis-uk-1" && ($0.terms ?? []).contains { $0.hasPrefix("судочинство") } })
        #expect(Set(cases.map(\.id)).count == cases.count)
    }

    @Test func summaryCountsQuestionsJunkTermsAndLatency() {
        func row(_ id: String, expect: String, must: [String]? = nil, _ result: QuestionCheckOutcome.Result, ms: Int) -> QuestionCheckEval.Row {
            let item = QuestionCheckEval.Case(id: id, language: "ru", kind: "x", pending: nil, answered: nil, text: "t",
                                              subject: nil, terms: nil, expect: expect, mustContain: must)
            return .init(item: item, outcome: QuestionCheckOutcome(result: result, model: "m", ms: ms))
        }
        let rows = [
            row("a", expect: "question", must: ["Kafka"], .verdict(.init(verdict: .question, clean: "Как работает Kafka?")), ms: 100),
            row("b", expect: "question", .failOpen(.timeout), ms: 1200),
            row("c", expect: "not_answer", .verdict(.init(verdict: .notQuestion, clean: "")), ms: 300),
            row("d", expect: "not_answer", .verdict(.init(verdict: .question, clean: "x")), ms: 200),
        ]
        let s = QuestionCheckEval.summarize(rows)
        #expect(s.questions == 2 && s.questionsDetected == 1)
        #expect(s.junk == 2 && s.junkRejected == 1)
        #expect(s.termCases == 1 && s.termsKept == 1)
        #expect(s.failOpen == 1)
        #expect(s.p50Ms == 200 && s.p90Ms == 300)
        #expect(!s.passed)
    }
}

/// H-03 retest: Groq shut down `llama-3.1-8b-instant` (2026-08-16), every check failed open with HTTP in ~50 ms.
@Suite struct QuestionCheckModelTests {
    @Test func defaultIsGptOss20b() {
        #expect(ModelIDs().groqCheck == "openai/gpt-oss-20b")
    }

    @Test func savedRetiredModelMigratesToTheDefault() throws {
        let saved = Data(#"{"groqCheck":"llama-3.1-8b-instant"}"#.utf8)
        #expect(try JSONDecoder().decode(ModelIDs.self, from: saved).groqCheck == "openai/gpt-oss-20b")
        let custom = Data(#"{"groqCheck":"qwen/qwen3.6-27b"}"#.utf8)
        #expect(try JSONDecoder().decode(ModelIDs.self, from: custom).groqCheck == "qwen/qwen3.6-27b")
    }
}

/// COPILOT-37 R-19: a thread-safe one-shot marker for event-based timing checks.
final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var raised = false
    func set() { lock.withLock { raised = true } }
    var value: Bool { lock.withLock { raised } }
}
