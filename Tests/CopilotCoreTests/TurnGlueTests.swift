import Foundation
import Testing
@testable import CopilotCore

/// COPILOT-22 P-03: склейка оборванных вопросов в `TurnDetector` (R-04 детектор, R-05, R-06, R-08, R-15a).
@Suite("TurnDetector glue — COPILOT-22 R-05, R-06, R-08")
struct TurnGlueTests {
    /// Говорит собеседник: [start, end], итог приходит сразу (как после повторного распознавания).
    func say(_ d: inout TurnDetector, _ text: String, _ start: Double, _ end: Double, utterance: Int? = nil) {
        d.interviewerStartedSpeaking(at: start)
        d.interviewerStoppedSpeaking(at: end)
        d.phraseFinal(text, speechEnd: end, utterance: utterance)
    }

    func fireNext(_ d: inout TurnDetector, from: Double, until: Double) -> Turn? {
        var t = from
        while t <= until {
            if let turn = d.tick(at: t) { d.setDeliveredText(turn.text, forTurn: turn.id); return turn }
            t += 10
        }
        return nil
    }

    /// Первый ход: «Расскажите про ваш опыт с очередями сообщений.» 0–3000, срабатывает в 4000.
    func firstTurn(_ d: inout TurnDetector) -> Turn {
        say(&d, "Расскажите про ваш опыт с очередями сообщений.", 0, 3000, utterance: 1)
        return fireNext(&d, from: 3000, until: 5000)!
    }

    @Test func continuationKeepsIdAndJoinsText() {
        var d = TurnDetector()
        let first = firstTurn(&d)
        #expect(first.isContinuation == false)
        #expect(first.previousText.isEmpty)
        say(&d, "Особенно про надёжность доставки.", 5500, 7500, utterance: 2)
        let second = fireNext(&d, from: 7500, until: 9000)
        #expect(second?.id == first.id)
        #expect(second?.isContinuation == true)
        #expect(second?.previousText == first.text)
        #expect(second?.newPartText == "Особенно про надёжность доставки.")
        #expect(second?.text == first.text + " Особенно про надёжность доставки.")
        #expect(second?.utterances == [2])
        #expect(second?.firedAt == 8500)
        // Следующий независимый ход получает следующий id (id не расходуется на продолжение).
        say(&d, "Ещё один совсем другой вопрос для вас.", 20_000, 22_000)
        #expect(fireNext(&d, from: 22_000, until: 24_000)?.id == first.id + 1)
    }

    @Test func forcedRepeatAfterGlueKeepsFullTextAndHasNoUtterances() {
        var d = TurnDetector()
        let first = firstTurn(&d)
        say(&d, "Особенно про надёжность доставки.", 5500, 7500, utterance: 2)
        let second = fireNext(&d, from: 7500, until: 9000)
        #expect(second?.utterances == [2])
        let repeated = d.force(at: 10_000)
        #expect(repeated?.text == second?.text)
        #expect(repeated?.text.hasPrefix(first.text) == true)
        #expect(repeated?.utterances.isEmpty == true)   // иначе повторное распознавание вернёт только вторую часть
    }

    @Test func deliveredTextReplacesProvisional() {
        var d = TurnDetector()
        let first = firstTurn(&d)
        d.setDeliveredText("Расскажите про ваш опыт с очередями сообщений!", forTurn: first.id)
        say(&d, "Особенно про надёжность доставки.", 5500, 7500)
        let second = fireNext(&d, from: 7500, until: 9000)
        #expect(second?.previousText == "Расскажите про ваш опыт с очередями сообщений!")
        #expect(second?.text == "Расскажите про ваш опыт с очередями сообщений! Особенно про надёжность доставки.")
        // Чужой id ничего не меняет.
        d.setDeliveredText("чужой", forTurn: 99)
        #expect(d.force(at: 10_000)?.text == second?.text)
    }

    @Test func windowEdge() {
        var inside = TurnDetector()
        let a = firstTurn(&inside)   // firedAt 4000
        say(&inside, "Мне важно понять, как вы делили сервисы.", a.firedAt + 3900, a.firedAt + 5500)
        #expect(fireNext(&inside, from: 9500, until: 12_000)?.isContinuation == true)

        var outside = TurnDetector()
        let b = firstTurn(&outside)
        say(&outside, "Мне важно понять, как вы делили сервисы.", b.firedAt + 4100, b.firedAt + 5700)
        let late = fireNext(&outside, from: 9700, until: 12_000)
        #expect(late?.isContinuation == false)
        #expect(late?.id == b.id + 1)
        #expect(late?.text == "Мне важно понять, как вы делили сервисы.")
    }

    @Test func chainOfThreeAndWindowRestart() {
        var d = TurnDetector()
        _ = firstTurn(&d)                                   // fired 4000
        say(&d, "Именно про распределённую часть системы.", 7000, 9000)
        let second = fireNext(&d, from: 9000, until: 11_000)!   // fired 10000
        // 10000 + 3500 внутри нового окна, хотя от первого хода прошло больше 4000 мс.
        say(&d, "И про то, как вы её отлаживали.", 13_500, 15_000)
        let third = fireNext(&d, from: 15_000, until: 17_000)
        #expect(third?.isContinuation == true)
        #expect(third?.id == second.id)
        #expect(third?.previousText == second.text)
        #expect(third?.text.hasPrefix("Расскажите про ваш опыт") == true)
        #expect(third?.text.hasSuffix("И про то, как вы её отлаживали.") == true)
    }

    @Test func ownerSpeechBlocksGlue() {
        var d = TurnDetector()
        _ = firstTurn(&d)
        d.setOwnerSpeaking(true, at: 4500)   // собеседник молчит — это не эхо
        d.setOwnerSpeaking(false, at: 5500)
        say(&d, "А что было самым сложным в нём?", 6000, 7500)
        let t = fireNext(&d, from: 7500, until: 9000)
        #expect(t?.isContinuation == false)
        #expect(t?.text == "А что было самым сложным в нём?")
    }

    @Test func echoDuringContinuationDoesNotBlock() {
        var d = TurnDetector()
        _ = firstTurn(&d)
        d.interviewerStartedSpeaking(at: 4500)
        d.setOwnerSpeaking(true, at: 4600)    // микрофон слышит динамики
        d.interviewerStoppedSpeaking(at: 6500)
        d.setOwnerSpeaking(false, at: 6550)
        d.phraseFinal("Нас интересуют индексы и планы запросов.", speechEnd: 6500)
        #expect(fireNext(&d, from: 6500, until: 8500)?.isContinuation == true)
    }

    @Test func backchannelInsideWindowIsDropped() {
        var d = TurnDetector()
        _ = firstTurn(&d)
        say(&d, "Хорошо, спасибо.", 4800, 5300)
        #expect(d.pendingText.isEmpty)
        #expect(fireNext(&d, from: 5300, until: 12_000) == nil)
        // Бэкченнел, потом продолжение: одно склеенное без бэкченнела.
        say(&d, "Особенно про повторную доставку.", 6000, 8000)
        let t = fireNext(&d, from: 8000, until: 10_000)
        #expect(t?.isContinuation == true)
        #expect(t?.text.contains("Хорошо") == false)
        #expect(t?.newPartText == "Особенно про повторную доставку.")
    }

    @Test func backchannelOutsideWindowIsKept() {
        var d = TurnDetector()
        _ = firstTurn(&d)
        say(&d, "Хорошо, спасибо.", 9000, 9500)   // 5000 мс после хода — вне окна
        #expect(d.pendingText == "Хорошо, спасибо.")
    }

    @Test func shortContinuationGlues() {
        var d = TurnDetector()
        let first = firstTurn(&d)
        say(&d, "в продакшене?", 4500, 5500)
        let t = fireNext(&d, from: 5500, until: 8000)
        #expect(t?.isContinuation == true)
        #expect(t?.firedAt == 6100)   // пауза после «?» — 600 мс
        #expect(t?.text == first.text + " в продакшене?")

        // Не бэкченнел из 1–2 слов вне продолжения по-прежнему не ход.
        var plain = TurnDetector()
        say(&plain, "в продакшене?", 0, 1000)
        #expect(fireNext(&plain, from: 1000, until: 5000) == nil)
    }

    @Test func discardedPhraseNeverStartsContinuation() {
        var d = TurnDetector()
        _ = firstTurn(&d)
        d.interviewerStartedSpeaking(at: 4500)
        d.interviewerStoppedSpeaking(at: 5000)
        d.phraseDiscarded(speechEnd: 5000)
        #expect(d.pendingText.isEmpty)
        #expect(fireNext(&d, from: 5000, until: 12_000) == nil)
        // Позже — настоящая новая фраза; окно считается от её начала, а не от шума.
        say(&d, "Нас интересуют индексы и планы запросов.", 8500, 10_500)   // 4500 мс после хода
        let t = fireNext(&d, from: 10_500, until: 12_500)
        #expect(t?.isContinuation == false)
    }

    @Test func wordCapStopsGluing() {
        var cfg = TurnDetector.Config()
        cfg.glueMaxWords = 12
        var d = TurnDetector(config: cfg)
        let first = firstTurn(&d)   // 7 слов
        say(&d, "Особенно про надёжность доставки и повторную отправку сообщений.", 5500, 8000)   // 8 слов, всего 15 > 12
        let t = fireNext(&d, from: 8000, until: 10_000)
        #expect(t?.isContinuation == false)
        #expect(t?.id == first.id + 1)

        var ok = TurnDetector(config: cfg)
        _ = firstTurn(&ok)
        say(&ok, "Особенно про надёжность доставки.", 5500, 7500)   // 7 + 4 = 11
        #expect(fireNext(&ok, from: 7500, until: 9500)?.isContinuation == true)
    }

    @Test func endGlueAndResetEndWindow() {
        var d = TurnDetector()
        _ = firstTurn(&d)
        d.endGlue()
        say(&d, "Особенно про надёжность доставки.", 5500, 7500)
        #expect(fireNext(&d, from: 7500, until: 9500)?.isContinuation == false)

        var r = TurnDetector()
        _ = firstTurn(&r)
        r.reset()
        say(&r, "Особенно про надёжность доставки.", 5500, 7500)
        #expect(fireNext(&r, from: 7500, until: 9500)?.isContinuation == false)

        // endGlue во время накопленного продолжения: текст остаётся, но становится новым ходом.
        var m = TurnDetector()
        _ = firstTurn(&m)
        say(&m, "Особенно про надёжность доставки.", 5500, 7500)
        m.endGlue()
        let t = fireNext(&m, from: 7500, until: 9500)
        #expect(t?.isContinuation == false)
        #expect(t?.text == "Особенно про надёжность доставки.")
    }

    @Test func filteredLineAndRepeatAreNotEligible() {
        var d = TurnDetector()
        _ = d.forceText("Это отфильтрованная строка про микросервисы.", at: 1000)
        say(&d, "Особенно про надёжность доставки.", 2000, 4000)
        #expect(fireNext(&d, from: 4000, until: 6000)?.isContinuation == false)

        var r = TurnDetector()
        _ = firstTurn(&r)
        let repeated = r.force(at: 4500)      // нечего ждать: повтор всего хода
        #expect(repeated?.forced == true)
        #expect(repeated?.isContinuation == false)
        say(&r, "Особенно про надёжность доставки.", 5000, 7000)
        #expect(fireNext(&r, from: 7000, until: 9000)?.isContinuation == false)
    }

    @Test func forceRepeatsWholeLastTurn() {
        var d = TurnDetector()
        _ = firstTurn(&d)
        say(&d, "Особенно про надёжность доставки.", 5500, 7500)
        let glued = fireNext(&d, from: 7500, until: 9000)!
        d.setDeliveredText("Итоговый переписанный текст целого вопроса.", forTurn: glued.id)
        let again = d.force(at: 9500)
        #expect(again?.text == "Итоговый переписанный текст целого вопроса.")   // не последняя фраза
        #expect(again?.forced == true)
    }

    @Test func forceOnPendingIsEligibleForGlue() {
        var d = TurnDetector()
        say(&d, "Расскажите о вашем опыте с Docker", 0, 1500)
        let forced = d.force(at: 2200)
        #expect(forced?.forced == true)
        #expect(forced?.isContinuation == false)
        d.setDeliveredText(forced!.text, forTurn: forced!.id)
        say(&d, "и ещё про оркестрацию контейнеров.", 3500, 5500)
        let t = fireNext(&d, from: 5500, until: 7500)
        #expect(t?.isContinuation == true)
        #expect(t?.id == forced?.id)
    }

    @Test func draftOfContinuationIsJoinedAndNeedsDeliveredPrevious() {
        var d = TurnDetector()
        say(&d, "Расскажите про ваш опыт с очередями сообщений.", 0, 3000, utterance: 1)
        var first: Turn?
        var t = 3000.0
        while first == nil { first = d.tick(at: t); t += 10 }   // без setDeliveredText
        say(&d, "Особенно про надёжность доставки.", 5500, 7500, utterance: 2)
        #expect(d.gluePrefix == first?.text)
        #expect(d.draft(at: 7600) == nil)                       // прошлый ход ещё не доставлен
        d.setDeliveredText("Расскажите про ваш опыт с очередями сообщений.", forTurn: first!.id)
        let snap = d.draftSnapshot(at: 7600)
        #expect(snap?.text == "Расскажите про ваш опыт с очередями сообщений. Особенно про надёжность доставки.")
        #expect(snap?.utterances == [2])
        let turn = fireNext(&d, from: 7600, until: 9000)
        #expect(turn?.text == snap?.text)   // ход принимает черновик
    }

    @Test func draftOfOrdinaryTurnIsUnchanged() {
        var d = TurnDetector()
        say(&d, "Расскажите про ваш опыт с очередями сообщений.", 0, 3000)
        #expect(d.draft(at: 3200) == "Расскажите про ваш опыт с очередями сообщений.")
        #expect(d.gluePrefix == nil)
    }

    @Test func gluePrefixIsNilWithoutContinuation() {
        var d = TurnDetector()
        _ = firstTurn(&d)
        #expect(d.gluePrefix == nil)   // нечего клеить: pending пуст
    }
}

/// COPILOT-34 P-01a: separate complete questions must not be glued (R-01, R-02, R-05, R-07). Red until P-01b.
/// «Answered» = the delivered text was set (`setDeliveredText`), as `TurnController` does after the hint starts.
@Suite("TurnDetector glue — COPILOT-34 separate questions")
struct SeparateQuestionsTests {
    func detector(separate: Bool = true) -> TurnDetector {
        var cfg = TurnDetector.Config()
        cfg.separateQuestions = separate
        return TurnDetector(config: cfg)
    }

    func say(_ d: inout TurnDetector, _ text: String, _ start: Double, _ end: Double) {
        d.interviewerStartedSpeaking(at: start)
        d.interviewerStoppedSpeaking(at: end)
        d.phraseFinal(text, speechEnd: end)
    }

    /// Fires the next turn; `answered` marks it as delivered (the hint started).
    func fireNext(_ d: inout TurnDetector, from: Double, until: Double, answered: Bool = true) -> Turn? {
        var t = from
        while t <= until {
            if let turn = d.tick(at: t) {
                if answered { d.setDeliveredText(turn.text, forTurn: turn.id) }
                return turn
            }
            t += 10
        }
        return nil
    }

    static let q1 = "Как вы настраиваете репликацию в Postgres?"
    static let q2 = "Чем отличаются транзакции от блокировок?"
    static let q3 = "Что такое составной индекс в базе данных?"

    // MARK: R-01

    @Test func threeCompleteQuestions35SecondsApartAreThreeTurns() {
        var d = detector()
        say(&d, Self.q1, 0, 2500)
        let a = fireNext(&d, from: 2500, until: 5000)
        say(&d, Self.q2, (a?.firedAt ?? 0) + 3500, (a?.firedAt ?? 0) + 6000)
        let b = fireNext(&d, from: (a?.firedAt ?? 0) + 6000, until: (a?.firedAt ?? 0) + 9000)
        say(&d, Self.q3, (b?.firedAt ?? 0) + 3500, (b?.firedAt ?? 0) + 6000)
        let c = fireNext(&d, from: (b?.firedAt ?? 0) + 6000, until: (b?.firedAt ?? 0) + 9000)
        #expect([a?.id, b?.id, c?.id] == [1, 2, 3])
        #expect([a?.isContinuation, b?.isContinuation, c?.isContinuation] == [false, false, false])
        #expect(b?.text == Self.q2)
        #expect(c?.text == Self.q3)
    }

    @Test func completeQuestionInsideTheWindowStartsANewTurn() {
        var d = detector()
        say(&d, Self.q1, 0, 2500)
        let a = fireNext(&d, from: 2500, until: 5000)
        say(&d, Self.q2, (a?.firedAt ?? 0) + 1000, (a?.firedAt ?? 0) + 3000)
        let b = fireNext(&d, from: (a?.firedAt ?? 0) + 3000, until: (a?.firedAt ?? 0) + 6000)
        #expect(b?.isContinuation == false)
        #expect(b?.id == (a?.id ?? 0) + 1)
        #expect(b?.text == Self.q2)
    }

    // MARK: R-02

    @Test func questionAfterAnsweredTurnWithFourWordsAndMarkIsANewTurn() {
        var d = detector()
        say(&d, "Расскажите про ваш опыт с очередями сообщений.", 0, 3000)
        let a = fireNext(&d, from: 3000, until: 5000)   // answered
        say(&d, "А как вы их мониторите?", (a?.firedAt ?? 0) + 1500, (a?.firedAt ?? 0) + 3000)
        let b = fireNext(&d, from: (a?.firedAt ?? 0) + 3000, until: (a?.firedAt ?? 0) + 6000)
        #expect(b?.isContinuation == false)
        #expect(b?.id == (a?.id ?? 0) + 1)
    }

    @Test func leadInWithTwoWordTailTwoSecondsLaterStillGlues() {
        var d = detector()
        say(&d, "Расскажите про ваш опыт с очередями сообщений.", 0, 3000)
        let a = fireNext(&d, from: 3000, until: 5000)   // answered
        say(&d, "в продакшене?", (a?.firedAt ?? 0) + 2000, (a?.firedAt ?? 0) + 3200)
        let b = fireNext(&d, from: (a?.firedAt ?? 0) + 3200, until: (a?.firedAt ?? 0) + 6000)
        #expect(b?.isContinuation == true)
        #expect(b?.id == a?.id)
        #expect(b?.text == "Расскажите про ваш опыт с очередями сообщений. в продакшене?")
    }

    @Test func danglingLeadInWithLongTailGlues() {
        var d = detector()
        say(&d, "Розкажіть мені про сервіс, який", 0, 2000)
        let a = fireNext(&d, from: 2000, until: 6000)
        #expect(a != nil)
        say(&d, "використовує черги повідомлень для платежів?", (a?.firedAt ?? 0) + 1500, (a?.firedAt ?? 0) + 4000)
        let b = fireNext(&d, from: (a?.firedAt ?? 0) + 4000, until: (a?.firedAt ?? 0) + 8000)
        #expect(b?.isContinuation == true)
        #expect(b?.id == a?.id)
    }

    @Test func unansweredLeadInKeepsGluingLongerTails() {
        var d = detector()
        say(&d, "Расскажите про ваш опыт с очередями сообщений.", 0, 3000)
        let a = fireNext(&d, from: 3000, until: 5000, answered: false)
        say(&d, "Особенно про надёжность доставки.", (a?.firedAt ?? 0) + 1500, (a?.firedAt ?? 0) + 3500)
        let b = fireNext(&d, from: (a?.firedAt ?? 0) + 3500, until: (a?.firedAt ?? 0) + 7000)
        #expect(b?.isContinuation == true)
        #expect(b?.id == a?.id)
    }

    @Test func backchannelIsStillDroppedWithTheFlagOn() {
        var d = detector()
        say(&d, Self.q1, 0, 2500)
        let a = fireNext(&d, from: 2500, until: 5000)
        say(&d, "Хорошо, спасибо.", (a?.firedAt ?? 0) + 800, (a?.firedAt ?? 0) + 1300)
        #expect(d.pendingText.isEmpty)
        #expect(fireNext(&d, from: (a?.firedAt ?? 0) + 1300, until: (a?.firedAt ?? 0) + 9000) == nil)
    }

    /// R-02 with the gate signal: after a `question` verdict a 4+ word phrase without «?» is a new turn; a held-back
    /// (`incomplete`) lead-in keeps gluing it. Without any signal the detector keeps the old behaviour.
    @Test func gateVerdictDecidesWhetherALongerTailGlues() {
        for (answered, glued) in [(true, false), (false, true)] {
            var d = detector()
            say(&d, "Расскажите про ваш опыт с очередями сообщений.", 0, 3000)
            let a = fireNext(&d, from: 3000, until: 5000)
            d.markAnswered(answered)
            say(&d, "Особенно про надёжность доставки.", (a?.firedAt ?? 0) + 1500, (a?.firedAt ?? 0) + 3500)
            let unglue = d.takeUnglue()
            let b = fireNext(&d, from: (a?.firedAt ?? 0) + 3500, until: (a?.firedAt ?? 0) + 7000)
            #expect(b?.isContinuation == glued)
            #expect(unglue?.reason == (glued ? nil : "answered"))
        }
    }

    /// A late `question` verdict of turn N must not mark turn N+1 as answered (review finding 4).
    @Test func lateVerdictOfAnEarlierTurnDoesNotMarkTheNewTurn() {
        var d = detector()
        say(&d, "Расскажите про ваш опыт с очередями сообщений.", 0, 3000)
        let a = fireNext(&d, from: 3000, until: 5000)
        d.markAnswered(false)
        say(&d, "Особенно про надёжность доставки.", (a?.firedAt ?? 0) + 1500, (a?.firedAt ?? 0) + 3500)
        d.markAnswered(true, turnID: (a?.id ?? 0) - 1)   // verdict of some other, earlier turn
        let unglue = d.takeUnglue()
        let b = fireNext(&d, from: (a?.firedAt ?? 0) + 3500, until: (a?.firedAt ?? 0) + 7000)
        #expect(unglue == nil)
        #expect(b?.isContinuation == true)
    }

    @Test func unglueIsReportedWithNumbersOnly() {
        var d = detector()
        say(&d, Self.q1, 0, 2500)
        let a = fireNext(&d, from: 2500, until: 5000)
        say(&d, Self.q2, (a?.firedAt ?? 0) + 1000, (a?.firedAt ?? 0) + 3000)
        #expect(d.takeUnglue() == TurnDetector.Unglue(reason: "new_question", gapMs: 1000, words: 5))
        #expect(d.takeUnglue() == nil)
    }

    // MARK: R-05

    /// Lead-in (not answered), then `count` two-word fragments 300 ms apart; returns the next turn.
    func fragmentPile(count: Int) -> (first: Turn?, next: Turn?) {
        var d = detector()
        say(&d, "Расскажите про ваш опыт с очередями сообщений.", 0, 3000)
        let a = fireNext(&d, from: 3000, until: 5000, answered: false)
        let fragments = ["про черги", "в Kafka", "и Rabbit", "у проді"]
        var t = (a?.firedAt ?? 0) + 1000
        for f in fragments.prefix(count) {
            say(&d, f, t, t + 700)
            t += 1000
        }
        return (a, fireNext(&d, from: t, until: t + 6000))
    }

    @Test func threeFragmentsStillGlue() {
        let r = fragmentPile(count: 3)
        #expect(r.next?.isContinuation == true)
        #expect(r.next?.id == r.first?.id)
    }

    @Test func fourConsecutiveFragmentsAreNotGlued() {
        let r = fragmentPile(count: 4)
        #expect(r.next != nil)
        #expect(r.next?.isContinuation == false)
        #expect(r.next?.id == (r.first?.id ?? 0) + 1)
    }

    // MARK: R-07

    @Test func flagOffKeepsGluingSeparateQuestions() {
        var d = detector(separate: false)
        say(&d, Self.q1, 0, 2500)
        let a = fireNext(&d, from: 2500, until: 5000)
        say(&d, Self.q2, (a?.firedAt ?? 0) + 3500, (a?.firedAt ?? 0) + 6000)
        let b = fireNext(&d, from: (a?.firedAt ?? 0) + 6000, until: (a?.firedAt ?? 0) + 9000)
        #expect(b?.isContinuation == true)
        #expect(b?.id == a?.id)
        #expect(b?.text == Self.q1 + " " + Self.q2)
    }

    @Test func flagOffKeepsGluingFourFragments() {
        var d = detector(separate: false)
        say(&d, "Расскажите про ваш опыт с очередями сообщений.", 0, 3000)
        let a = fireNext(&d, from: 3000, until: 5000, answered: false)
        var t = (a?.firedAt ?? 0) + 1000
        for f in ["про черги", "в Kafka", "и Rabbit", "у проді"] { say(&d, f, t, t + 700); t += 1000 }
        let b = fireNext(&d, from: t, until: t + 6000)
        #expect(b?.isContinuation == true)
        #expect(b?.id == a?.id)
    }
}
