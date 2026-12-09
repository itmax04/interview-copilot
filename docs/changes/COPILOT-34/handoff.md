# COPILOT-34: Handoff

ID: COPILOT-34-handoff · Branch: `feat/copilot-34-question-glue` (from `feat/copilot-33-hint-latency` `9086213`) ·
Status: **H-01 approved 2026-12-09 (all defaults); P-01a red tests done, production logic not implemented (P-01b next)**

## Identity
- Base: `feat/copilot-33-hint-latency` `9086213` (not pushed). Tree clean at the start.

## Goal and scope
`intent.md`: fix gluing of separate complete questions and repeated auto-answers on fragments (owner run PID 62089,
2026-12-09). Other causes of that run (STT legal terms, hint facts, screenshot prompt) are out of scope.

## Done
- Branch created; `intent.md`, `spec.md`, `plan.md`, this handoff written from reading `TurnDetector.phraseFinal` /
  `activeGluePrefix`, `TurnController.emit`, `QuestionGate.submit` / `armAutoAnswer`.
- **P-01a (red tests + evals)**: `Tests/CopilotCoreTests/TurnGlueTests.swift` — new suite `SeparateQuestionsTests` (11 tests),
  new `Tests/CopilotCoreTests/QuestionGateChainTests.swift` (4 tests), 7 invented cases appended to `evals/turn/glue.jsonl`
  (`sep-q-ru/uk/en`, `frag4-ru/en`, `dangling-uk/en`). Compile-only stubs, behaviour unchanged: `TurnDetector.Config`
  `separateQuestions=false`, `glueNewQuestionMinWords=4`, `glueTailMaxWords=3`, `fragmentGlueMax=3`; `QuestionGate`
  `separateQuestions=false`, `autoAnswerMinWords=4`. Tests set the flag explicitly.

## Executor decisions (P-01a)
- «Answered» in detector tests = `setDeliveredText` was called (what `TurnController` does); unanswered lead-in = fired without it.
- Dangling lead-in («який») + long tail **with «?»** must glue (AC-01): R-01 must not apply when the previous text `looksUnfinished`.
- `TurnEval` builds `TurnDetector.Config()` — P-01b must make the **Config default** `separateQuestions = true` (AppSettings
  wiring then overrides), otherwise the new eval cases stay red.
- `QuestionGate.separateQuestions` stub defaults to false so old gate tests stay green; if P-02 flips the default to true,
  `incompleteThenSilenceAnswersThePendingTextOnce` (3-word pending) in `QuestionCheckTests` needs a ≥ 4-word text.

## Verified
- `swift build --build-tests` PASS. New tests only: 6 of 15 FAIL on assertions (red as intended), 9 PASS (guards: flag-off,
  backchannel, 3 fragments, 2-word tail, dangling lead-in, unanswered lead-in, 4-word pending arms).
- Red: `threeCompleteQuestions35SecondsApartAreThreeTurns`, `completeQuestionInsideTheWindowStartsANewTurn`,
  `questionAfterAnsweredTurnWithFourWordsAndMarkIsANewTurn`, `fourConsecutiveFragmentsAreNotGlued` (TurnDetector glues:
  ids 1/1/1, `isContinuation` true); `secondIncompleteInOneChainDoesNotAutoAnswerAgain` (2 answers / 2 waits),
  `pendingUnderFourWordsDoesNotArmTheAutoAnswer` (armed) (QuestionGate).
- `swift test --no-parallel`: 985 tests, only those 6 fail (14 issues); the other 979 PASS.
- `scripts/run-evals.sh turn-glue`: 49 cases, 5 new FAIL (`sep-q-ru/uk/en`, `frag4-ru/en`), 2 new guards PASS
  (`dangling-*`), all 42 old PASS. `turn`, `turn-manual`, full checks NOT RUN (no production change).

## Open (H-01 questions to the owner)
1. A phrase glues onto an answered turn only if it is a short tail (≤ 3 words) or the previous text is unfinished;
   a complete question («?» + ≥ 4 words) is a new turn. Thresholds 3 / 4 OK?
2. Should a question the check marks `question` always end gluing (R-03, uses the check as arbiter, +1 Groq call
   latency on borderline phrases) — or rules only first (recommended)?
3. Auto-answer on `incomplete`: once per chain, not under 4 words total — OK? Fragment cap 3?
4. Flag `separateQuestions` on by default (recommended) or off like COPILOT-33 flags?

## Next
P-01b (standard, new session): `TurnDetector` new-question / tail / fragment-cap rules, `turn_unglued` / `turn_glued reason`,
`AppSettings.separateQuestions` wiring; make the red tests and `turn-glue` green. Then P-02 (`QuestionGate`). No push.
