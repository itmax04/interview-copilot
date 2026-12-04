import Foundation
import Testing
@testable import CopilotCore

@Suite("TurnDetector manual mode — COPILOT-26 R-02…R-06, R-10")
struct TurnDetectorTestsManual {
    func fired(_ r: TurnDetector.PressResult) -> Turn? {
        if case .fired(let turn) = r { return turn }
        return nil
    }

    @Test func pressFiresWholePendingAsUnforcedManualTurn() {
        var d = TurnDetector(manual: true)
        d.interviewerStartedSpeaking(at: 0)
        d.interviewerStoppedSpeaking(at: 2000)
        d.phraseFinal("Расскажите о себе.", speechEnd: 2000)
        d.interviewerStartedSpeaking(at: 2300)
        d.interviewerStoppedSpeaking(at: 4000)
        d.phraseFinal("Почему вы выбрали проект?", speechEnd: 4000)
        let turn = fired(d.press(at: 4500))
        #expect(turn?.text == "Расскажите о себе. Почему вы выбрали проект?")
        #expect(turn?.forced == false)
        #expect(turn?.manual == true)
        #expect(d.pendingText.isEmpty)
    }

    @Test func pressWithNothingNewDoesNotRepeatPreviousTurn() {
        var d = TurnDetector(manual: true)
        d.phraseFinal("Расскажите о себе.", speechEnd: 1000)
        #expect(fired(d.press(at: 1500)) != nil)
        #expect(d.press(at: 3000) == .nothingNew)
    }

    @Test func pressWhileSpeakingWaitsForSettleAndKeepsPhrase() {
        var d = TurnDetector(manual: true)
        d.interviewerStartedSpeaking(at: 0)
        #expect(d.press(at: 1000) == .waiting)
        d.interviewerStoppedSpeaking(at: 2000)
        d.phraseFinal("Что вы делали в проекте?", speechEnd: 2000)
        #expect(d.tick(at: 2240) == nil)
        #expect(d.tick(at: 2250)?.text == "Что вы делали в проекте?")
    }

    @Test func secondPressWhileWaitingFiresAtOnceWithPending() {
        var d = TurnDetector(manual: true)
        d.interviewerStartedSpeaking(at: 0)
        d.interviewerStoppedSpeaking(at: 1000)
        d.phraseFinal("Расскажите о проекте.", speechEnd: 1000)
        d.interviewerStartedSpeaking(at: 1200)
        #expect(d.press(at: 1500) == .waiting)
        #expect(fired(d.press(at: 1600))?.text == "Расскажите о проекте.")
    }

    @Test func waitEndsAfterMaxWaitEvenIfInterviewerKeepsSpeaking() {
        var d = TurnDetector(manual: true)
        d.phraseFinal("Расскажите о проекте.", speechEnd: 1000)
        d.interviewerStartedSpeaking(at: 1200)
        #expect(d.press(at: 1500) == .waiting)
        #expect(d.tick(at: 16_499) == nil)
        #expect(d.tick(at: 16_500)?.text == "Расскажите о проекте.")
    }

    @Test func cancelledPressNeverFires() {
        var d = TurnDetector(manual: true)
        d.interviewerStartedSpeaking(at: 0)
        #expect(d.press(at: 100) == .waiting)
        d.cancelPendingPress()
        d.interviewerStoppedSpeaking(at: 1000)
        d.phraseFinal("Расскажите о проекте.", speechEnd: 1000)
        #expect(d.tick(at: 1500) == nil)
        #expect(d.tick(at: 5000) == nil)
    }

    @Test func noGlueWithPreviousPressTurn() {
        var d = TurnDetector(manual: true)
        d.phraseFinal("Расскажите о проекте.", speechEnd: 1000)
        _ = d.press(at: 1500)
        d.interviewerStartedSpeaking(at: 2000)
        d.interviewerStoppedSpeaking(at: 2500)
        d.phraseFinal("и про CI?", speechEnd: 2500)
        let turn = fired(d.press(at: 3000))
        #expect(turn?.text == "и про CI?")
        #expect(turn?.isContinuation == false)
        #expect(turn?.id == 2)
    }

    @Test func safetyNetFiresQuestionAfterTwoSecondsOfSilence() {
        var d = TurnDetector(manual: true)
        d.interviewerStartedSpeaking(at: 0)
        d.interviewerStoppedSpeaking(at: 2000)
        d.phraseFinal("Сколько лет вы работали с Python?", speechEnd: 2000)
        #expect(d.tick(at: 3990) == nil)
        let turn = d.tick(at: 4000)
        #expect(turn?.text == "Сколько лет вы работали с Python?")
        #expect(turn?.manual == true)
        #expect(turn?.forced == false)
    }

    @Test func safetyNetNeedsQuestionMarkAndThreeWords() {
        var d = TurnDetector(manual: true)
        d.phraseFinal("Почему?", speechEnd: 1000)
        #expect(d.tick(at: 10_000) == nil)
        var e = TurnDetector(manual: true)
        e.phraseFinal("Расскажите о проекте.", speechEnd: 1000)
        #expect(e.tick(at: 10_000) == nil)
    }

    @Test func manualPendingKeepsNewestHundredFiftyWords() {
        var d = TurnDetector(manual: true)
        d.phraseFinal(Array(repeating: "alpha", count: 100).joined(separator: " "), speechEnd: 1000)
        let beta = Array(repeating: "beta", count: 100).joined(separator: " ")
        d.phraseFinal(beta, speechEnd: 2000)
        #expect(fired(d.press(at: 2500))?.text == beta)
    }

    @Test func heardSnapshotShowsLastTwelveWordsWithEllipsis() {
        #expect(TurnDetector.heardSnapshot("один два три") == "один два три")
        let words = (1...15).map { "w\($0)" }
        #expect(TurnDetector.heardSnapshot(words.joined(separator: " ")) == "…" + (4...15).map { "w\($0)" }.joined(separator: " "))
    }

    @Test func automaticModeIsUnchangedByManualPaths() {
        var d = TurnDetector()
        d.phraseFinal("Расскажите о себе, пожалуйста.", speechEnd: 2000)
        #expect(d.tick(at: 3000)?.manual == false)
    }

    @Test func secondPressWithEmptyPendingKeepsWaiting() {
        var d = TurnDetector(manual: true)
        d.interviewerStartedSpeaking(at: 0)
        #expect(d.press(at: 500) == .waiting)
        #expect(d.press(at: 900) == .waiting)   // review P-09 R2: ждать нечего отправлять — ожидание не сбрасывается
        d.interviewerStoppedSpeaking(at: 2000)
        d.phraseFinal("Что вы делали в проекте?", speechEnd: 2000)
        #expect(d.tick(at: 2300)?.text == "Что вы делали в проекте?")
    }

    @Test func newPhraseDuringSettleExtendsTheWait() {
        var d = TurnDetector(manual: true)
        d.interviewerStartedSpeaking(at: 0)
        #expect(d.press(at: 500) == .waiting)
        d.interviewerStoppedSpeaking(at: 1000)
        d.phraseFinal("Расскажите о проекте.", speechEnd: 1000)
        #expect(d.tick(at: 1100) == nil)   // settle 250 мс ещё не прошёл
        d.interviewerStartedSpeaking(at: 1150)   // собеседник продолжил до его окончания
        #expect(d.tick(at: 1300) == nil)
        d.interviewerStoppedSpeaking(at: 2000)
        d.phraseFinal("А что с тестами?", speechEnd: 2000)
        #expect(d.tick(at: 2300)?.text == "Расскажите о проекте. А что с тестами?")
    }

    @Test func pressInsideSafetyWindowGivesOneTurn() {
        var d = TurnDetector(manual: true)
        d.phraseFinal("Как вы работали с Kafka?", speechEnd: 1000)
        #expect(d.tick(at: 1500) == nil)
        #expect(fired(d.press(at: 1600)) != nil)
        #expect(d.tick(at: 5000) == nil)
    }

    @Test func lostFinalDoesNotBlockPressForever() {
        var d = TurnDetector(manual: true)
        d.phraseFinal("Расскажите о себе.", speechEnd: 1000)
        d.interviewerStartedSpeaking(at: 2000)
        d.interviewerStoppedSpeaking(at: 3000)   // итог так и не пришёл (R-38)
        let late = 3000 + TurnDetector.Config().staleFinalMs + 500
        #expect(fired(d.press(at: late))?.text == "Расскажите о себе.")
    }
}

@Suite("TurnDetector manual mode — H-1 R5 «Слышу» + partial, R9 owner guard")
struct TurnDetectorTestsManualH1 {
    func fired(_ r: TurnDetector.PressResult) -> Turn? {
        if case .fired(let turn) = r { return turn }
        return nil
    }

    @Test func heardLineJoinsPendingAndPartial() {
        #expect(TurnDetector.heardLine(pending: "Расскажите о себе.", partial: "а ещё про") == "Расскажите о себе. а ещё про")
        #expect(TurnDetector.heardLine(pending: "", partial: "  привет  ") == "привет")
        #expect(TurnDetector.heardLine(pending: "один", partial: "") == "один")
        #expect(TurnDetector.heardLine(pending: "", partial: "").isEmpty)
    }

    @Test func heardLineKeepsLastTwelveWordsOfPendingPlusPartial() {
        let pending = (1...10).map { "p\($0)" }.joined(separator: " ")
        let line = TurnDetector.heardLine(pending: pending, partial: "q1 q2 q3 q4")
        #expect(line == "…" + (3...10).map { "p\($0)" }.joined(separator: " ") + " q1 q2 q3 q4")
    }

    @Test func partialIsNotPartOfWhatAPressSends() {
        var d = TurnDetector(manual: true)
        d.phraseFinal("Расскажите о себе.", speechEnd: 1000)
        // partial живёт вне детектора: pendingText и ход нажатия его не содержат.
        #expect(TurnDetector.heardLine(pending: d.pendingText, partial: "и о проекте") == "Расскажите о себе. и о проекте")
        #expect(fired(d.press(at: 1500))?.text == "Расскажите о себе.")
    }

    @Test func ownerSpeechAfterQuestionSuppressesSafetyNet() {
        var d = TurnDetector(manual: true)
        d.phraseFinal("Сколько лет вы работали с Python?", speechEnd: 2000)
        d.setOwnerSpeaking(true, at: 2500)
        d.setOwnerSpeaking(false, at: 3500)
        #expect(d.tick(at: 4500) == nil)
        #expect(d.tick(at: 20_000) == nil)
    }

    @Test func safetyNetFiresWhenOwnerStaysSilent() {
        var d = TurnDetector(manual: true)
        d.phraseFinal("Сколько лет вы работали с Python?", speechEnd: 2000)
        #expect(d.tick(at: 4000)?.text == "Сколько лет вы работали с Python?")
    }

    @Test func pressStillWorksAfterOwnerStartedAnswering() {
        var d = TurnDetector(manual: true)
        d.phraseFinal("Сколько лет вы работали с Python?", speechEnd: 2000)
        d.setOwnerSpeaking(true, at: 2500)
        d.setOwnerSpeaking(false, at: 3500)
        #expect(fired(d.press(at: 5000))?.text == "Сколько лет вы работали с Python?")
    }

    @Test func nextInterviewerPhraseRearmsSafetyNet() {
        var d = TurnDetector(manual: true)
        d.phraseFinal("Сколько лет вы работали с Python?", speechEnd: 2000)
        d.setOwnerSpeaking(true, at: 2500)
        d.setOwnerSpeaking(false, at: 3500)
        d.interviewerStartedSpeaking(at: 6000)
        d.interviewerStoppedSpeaking(at: 7500)
        d.phraseFinal("А с Django?", speechEnd: 7500)
        #expect(d.tick(at: 9500)?.text == "Сколько лет вы работали с Python? А с Django?")
    }

    @Test func echoOfSpeakersDoesNotSuppressSafetyNet() {
        var d = TurnDetector(manual: true)
        d.interviewerStartedSpeaking(at: 0)
        d.interviewerStoppedSpeaking(at: 2000)
        d.phraseFinal("Сколько лет вы работали с Python?", speechEnd: 2000)
        d.setOwnerSpeaking(true, at: 2050)   // эхо в пределах echoGraceMs
        d.setOwnerSpeaking(false, at: 2300)
        #expect(d.tick(at: 4100)?.text == "Сколько лет вы работали с Python?")
    }
}

extension TurnDetectorTestsManualH1 {
    @Test func ownerStartingBeforeFinalArrivesStillSuppressesNet() {
        var d = TurnDetector(manual: true)
        d.interviewerStartedSpeaking(at: 0)
        d.interviewerStoppedSpeaking(at: 2000)
        d.setOwnerSpeaking(true, at: 2300)   // итог ещё распознаётся
        d.phraseFinal("Сколько лет вы работали с Python?", speechEnd: 2000)
        d.setOwnerSpeaking(false, at: 3500)
        #expect(d.tick(at: 6000) == nil)
    }
}
