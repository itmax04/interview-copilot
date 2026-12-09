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

## P-01b / P-02 (done)
Code: `TurnDetector` (R-01 `isNewCompleteQuestion`, R-02 tail rule, R-05 `trailingFragments`, `takeUnglue()`, `markAnswered`, `glueReason`),
`AppSettings.separateQuestions` (default on, Settings toggle + English string), `TurnController`/`App`/`AnswerController` wiring and logs
(`turn_unglued reason= gap_ms= words=`, `turn_glued reason=tail|unfinished|window`), `QuestionGate.armAutoAnswer` limits (R-04),
`LatencyReport` counts glue lines (`glue: glued=N [...] unglued=N [...]`).

### Executor decisions (P-01b / P-02)
- **«Answered» for R-02** = the gate answered the turn with a `question` verdict: `App` calls `turns.markAnswered(true)` in `gate.onAnswer`
  and `markAnswered(false)` in `gate.onNoAnswer`. The detector alone (evals, tests, manual mode) has no verdict, so R-02 stays inactive
  there (old behaviour); R-01 and R-05 do not need it. `setDeliveredText` is NOT the signal in production (it fires before the check).
- **Continuation opener** (R-01/R-02) = first word is a continuation word **and starts lowercase** («и как…», «and when…»);
  a capitalised «А как вы их мониторите?» is a new question (P-01a test requires it).
- R-01/R-02 never apply when the previous text `looksUnfinished` (dangling «який» always glues, AC-01).
- R-05 un-glue reason is logged as `turn_unglued reason=fragments`; unglue reasons: `new_question|answered|fragments`.
- `QuestionGate.separateQuestions` default flipped to true (stub was false); `App` sets it from the setting. Per-chain limit keyed by turn id.
- **Old tests/evals changed because they contradict the approved spec (R-01 / R-04b):**
  `GlueRebuildTests.draftTurnID…` (continuation phrase now lowercase «и как…»: a capitalised complete question is a new turn);
  `QuestionCheckTests.incompleteThenSilenceAnswersThePendingTextOnce` and `resetCancelsTheAutoAnswer` (3-/2-word pending → 5 words,
  since < 4 words no longer arms); evals `preamble-pause-ru/uk/en` in `evals/turn/glue.jsonl` (statement preamble + complete question
  after a pause: turn 2 is now the question alone, `glued=false`; the gate's `pending` still carries the preamble to the check).
- Added tests: `gateVerdictDecidesWhetherALongerTailGlues`, `unglueIsReportedWithNumbersOnly` (TurnGlueTests),
  `glueLinesAreCountedByReason` (HintTimingTests).

### Verified (P-01b / P-02)
- `swift build && swift test --no-parallel`: PASS, 988 tests (P-01a red tests all green).
- `scripts/run-evals.sh turn turn-glue turn-manual`: PASS (turn 36 cases, turn-glue 49 cases, turn-manual 21 cases; premature 0, missed 0).
- `scripts/check-localization.sh`: PASS (0 missing, 0 format mismatches).
- Full pipeline, secret-scan, build-app, independent review, Desktop copy: NOT RUN (P-04).

## P-04 — full checks, independent review, Desktop (2026-12-09)
- Full pipeline on `65ce837`: `swift test --no-parallel` 988 tests / 153 suites EXIT=0; `scripts/run-evals.sh` EXIT=0 (turn 36 cases,
  turn-glue 49, turn-manual 21: premature 0, missed 0; bank, filter-text, exam-followup, memory, materials PASS); `secret-scan.sh`
  EXIT=0 (0 findings); `check-localization.sh` EXIT=0; `build-app.sh` EXIT=0. Groq question-check eval: NOT RUN (no `GROQ_API_KEY`).
- Independent review (relay-review): standard tier (no named strong reason; flag-gated, rule-based change), one fresh subagent on
  Sonnet medium, 6 tool calls, diff `9086213..HEAD`, static read only. Verdict **approve with fixes**, 0 critical. Flag off == old
  behaviour confirmed by reading; Clear/pause/reset, once-per-chain and log privacy: no problem found. Findings:
  1. 3-word `incomplete` question («Объясни ACID» without «?») is no longer auto-answered (min 4 words, R-04b). **Kept — approved
     spec default (H-01); watch at H-02.** If it bites, lower `autoAnswerMinWords` to 3.
  2. A real continuation that is capitalised/long and ends with «?» after a previous text with no terminal punctuation is a new
     turn (R-01 heuristic: lowercase opener only; `looksUnfinished` = comma/continuation word). **Kept — spec heuristic;
     main thing to watch at H-02** (two hints instead of one; flag `separateQuestions` off restores old behaviour).
  3. Evals do not exercise R-02 «answered» (no gate verdict in `TurnEval`); covered by unit test
     `gateVerdictDecidesWhetherALongerTailGlues`. Not changed.
  4. Late `question` verdict of an earlier turn could mark the new glue turn answered. **Fixed:** `c8fe276`
     (`markAnswered(_:turnID:)`, `App` passes `turn.id`; test `lateVerdictOfAnEarlierTurnDoesNotMarkTheNewTurn`, compile-red first).
  5. R-05 fragment cap also splits a chopped unfinished question after 3 fragments (rare, per spec). Not changed.
  6. `glueReason` log value approximate (log accuracy only). Not changed.
  - Changed old tests/evals (`GlueRebuildTests.draftTurnID…`, two `QuestionCheckTests`, `preamble-pause-*` evals): reviewer agrees
    they follow R-01/R-04b; the capitalisation heuristic is the fragile part (finding 2).
- After the fix (`c8fe276`): `swift test --no-parallel` 989 tests PASS, evals turn/turn-glue/turn-manual PASS, secret-scan 0,
  l10n 0 missing, `build-app.sh` EXIT=0 (full evals not re-run: only `TurnDetector.markAnswered` signature changed).
- Desktop: app not running → `~/Desktop/InterviewCopilot.app` replaced from `dist/` of `c8fe276` via `ditto --noextattr --noqtn`;
  `codesign --verify --deep --strict` PASS; `cmp` of the binary PASS.

## H-02 — owner call (prepared 2026-12-09)
Run on the Desktop build (`separateQuestions` is on by default; nothing to switch). A normal practice call, ≥ 10 questions, with
these three moments (tell the executor the approximate start/end time):
1. **Three separate questions ~3 s apart** (each a full question, ≥ 4 words, with a question tone) — expect three separate hints,
   one per question, no merged hint.
2. **A lead-in with a tail:** begin a question, stop in the middle for ~2 s («Расскажите про … который …»), then finish it —
   expect ONE hint for the whole question (nothing lost).
3. **Several short fragments** («Ну… / Да… / Хорошо… / Продолжим»), pauses ~1.5 s — expect no repeated auto answers and no
   pile of hints.
Also say one short imperative once («Объясни ACID», 3 words, no question mark) — finding 1: note whether a hint appears.
Look for: separate hints per question; ≤ 1 auto answer per chain; no real continuation split into two hints or lost.
Executor audit by numbers (transcript text is not read):
```bash
/usr/bin/log show --info --predicate 'subsystem == "com.itmax04.interviewcopilot"' --start "<YYYY-MM-DD HH:MM:SS>" --end "<YYYY-MM-DD HH:MM:SS>" > evals/results/latency-pid<PID>.log
.build/debug/copilot-eval latency --log evals/results/latency-pid<PID>.log
```
(`evals/results/` is git-ignored; `swift build` first if the binary is missing.) Check in the report: `glue: glued=N [tail/unfinished/window]
unglued=N [new_question/answered/fragments]`, `auto_after_wait` count per chain, any `turn_glued` with `gap_ms` > 2000 on complete
questions (must be 0, AC-05), total p50/p90 against COPILOT-33 baseline.

## H-02 audit — owner call PID 76961 (2026-12-09 08:36–08:39, `separateQuestions` on)
Numbers only (log in git-ignored `evals/results/latency-pid76961.log`; transcript not read). 12 turns, 10 hints, 0 rate limits.
- `copilot-eval latency`: total p50 **2645** / p90 6749 ms (COPILOT-33 baseline 2.6–2.9 s; PID 62089 was 3369); check p50 491;
  first token p50 486; paths auto=7, auto_after_wait=2, forced=1. `precheck` reused 1/10 (flag `checkOnPartial` still off-worthy).
- Glue: **0 `turn_glued`, 0 `turn_unglued`**, all 12 turns `glued=0`. Gaps between `turn_end` were 9–28 s, so the glue window
  (4 s) was never entered: **the owner scenarios «three questions ~3 s apart» and «lead-in + tail» were NOT exercised** →
  AC-01/AC-03 stay proven by tests/evals only; AC-05 glue part NOT RUN live.
- Auto-answer: `auto_after_wait` once on turn 9 and once on turn 12, each a single chain, ≈ 4.1 s after the check (R-04 OK, once per
  chain). Verdicts: question 7, not_question 3, incomplete 1, auto_after_wait 2. Short turns 8 and 10 (3–4 words, `not_question`)
  gave no hint and no repeated auto-answer; turn 11 was a forced press (3 words).
- Verdict: no regression seen, but the fix itself is unproven live. A second short call is needed for the glue scenarios
  (say three full questions with ~3 s pauses, then a lead-in with a 2 s mid-pause).

## H-02 audit 2 — owner call PID 77697 (2026-12-09 08:41–08:43) — «модель теряется при смене тем, не отвечает»
Numbers from `evals/results/latency-pid77697.log` (git-ignored); the saved session was read locally on the owner's request,
no speech text copied here. 12 turns, 9 hints shown, total p50 2599 / p90 6898 ms, 0 rate limits. Session `subject` and
`terms` empty, type `regular`.
- **Glue fix works:** `turn_unglued reason=new_question` ×3 (gaps 2776 / 2768 / 1937 ms) — turns 1→2→3→4 became separate
  hints. Short tails still glue (turn 3: 1 word, turn 9: 3 words; check `incomplete`, no rebuild, no auto-answer — R-04 OK).
- **F-1 «refuses to answer» (turns 11, 12; 7 and 6 words):** check `not_question` → 4 s `auto_after_wait` → hint request
  sent **unforced**, so the prompt carries `PromptBuilder.nonQuestionGate`; the hint model replied the no-answer marker →
  `AnswerController` removed the entry and logged `not_a_question`. The owner saw the question appear and vanish with no hint.
  Cause: an auto-answer is the gate's decision to answer, but the LLM keeps a veto. Fix candidate: deliver `auto_after_wait`
  (and `fail_open`) turns with the forced prompt (no «—» option) — or, for regular calls, the narrow exam no-answer rule.
- **F-2 topic mixing from a stale tail (turn 10, also turn 4):** the glued tail of an answered question (turn 9, 3 words,
  `incomplete`) stays in `QuestionGate.pending`; the next, new-topic question (turn 10, 10 words) is checked with
  `pending_words=13` and its clean heading includes the old topic → the hint answered the new question framed in the old
  branch of law. Turn 4 the same shape (`pending_words=6` = 1 leftover + 5). Fix candidate: a new turn that is not a
  continuation drops pending tails that belong to an already answered chain (or such tails never enter `pending`).
- **F-3** turn 7: 2-word garbled phrase → `not_question`; owner pressed the key 10 s later (turn 8, forced).
- **F-4 (known, out of scope):** STT garbles the branch-of-law term (turns 1–2, the owner repeated the question 3×);
  session `terms` empty. Hint facts cite wrong articles/codes (seen in turns 6, 9, 10) — hint-model facts, separate task.

## Audit 2 fixes — F-1 and F-2 (2026-12-09)
- **Done:** red tests `c6b9651` (`QuestionGateAuditFixTests`, 8 cases, synthetic; 3 red as intended: auto_after_wait /
  fail_open still unforced, stale tail in `pending`), fix `8b6dc68`.
  - F-1: `QuestionGate.deliver(mustAnswer:)` marks `auto_after_wait` and check-failure `fail_open` turns `Turn.mustAnswer`;
    `Turn.answerRequired = forced || mustAnswer`. `AnswerController` builds the hint with `forced: turn.answerRequired`
    (forced prompt: no «—» option, `forcedRule`), does not adopt an unforced draft for such a turn, and if the model still
    replies «—» the entry stays with status «Модель не дала ответа» + Retry (log `no_answer_kept`) instead of being removed.
  - F-2: a tail checked `incomplete`/`not_question` as a continuation of an answered question tags `pending` with its chain
    (`tailChain`); the next turn that does not continue that chain clears `pending` first (log `pending_dropped turn= chain=
    words=`). A superseded in-flight tail check of an answered chain is not carried into another turn either.
- **Verified:** `swift build` PASS; `swift test --no-parallel` 997 tests PASS; `run-evals.sh turn turn-glue turn-manual`
  PASS (36/49/21 cases, premature 0, missed 0); `check-localization.sh` 0 missing; `secret-scan.sh` 0 findings;
  `build-app.sh` EXIT=0. Desktop: app not running → `~/Desktop/InterviewCopilot.app` replaced from `dist/` of `8b6dc68`
  (`ditto --noextattr --noqtn`), `codesign --verify --deep --strict` PASS, `cmp` binary PASS. Groq check eval and full
  `run-evals.sh`: NOT RUN. Review: self-review of the diff only (not independent).
- **Executor decisions:**
  - Veto removed only for `auto_after_wait` and `fail_open` with a checker (timeout / rate limit / http / parse). A plain
    `question` verdict keeps the «—» option (the gate said «question», the hint model's «—» there is a rare second
    opinion, no audit evidence against it). `fail_open reason=no_key` keeps the veto: without a key there is no gate and
    «—» is the only filter (otherwise every utterance would get a hint).
  - Forced prompt reused for `mustAnswer` (its `forcedRule` text says the candidate asked; acceptable wording, no new prompt).
  - A glue rebuild (continuation with an earlier version) that gets «—» keeps the old COPILOT-22 behaviour (previous version
    restored), also for `mustAnswer` — nothing is lost there.
  - Manual / forced turns unchanged (forced «—» still removes the entry, as before). No existing test changed.
  - F-2 edge kept: if an unanswered lead-in and an answered-chain tail were both pending, a new turn drops both (rare).

## Retest audit — owner call PID 84744 (2026-12-09 09:02–09:06), build `8b6dc68`
Numbers from the unified log (metrics category, read locally; no speech text copied). 16 turns, 13 automatic hints
(all `question` verdicts), 2 forced (turn 12, turn 16 regenerate), total p50 2058 / max 3877 ms (was p50 2599 / p90 6898
in PID 77697). `not_a_question` 0, `no_answer_kept` 0 — no entry vanished.
- **F-2 PASS (live):** turn 10 got a 2-word glued tail (`not_question`, too short to auto-answer); the next new turn 11
  logged `pending_dropped turn=11 chain=10 words=2` and was checked with `pending_words=2` (its own words only).
- **F-1 not exercised:** 0 `auto_after_wait`. The only candidate, turn 4 (7 words, `not_question` → auto-answer armed),
  was cancelled because the session was ended and restarted 2 s later (`session end` 09:02:43, `session start` 09:02:46;
  reset of the gate is expected). F-1 is covered by unit tests only.
- Glue: `turn_unglued` ×5 (`new_question` ×2, `answered` ×3), one glued tail (turn 10). Turn 11 (2 words, `not_question`)
  had no auto-answer by R-04 (under 4 words); owner pressed the key (turn 12, forced) — same shape as F-3, by design.

## F-1 check call PID 85541 (2026-12-09 09:09–09:10), build `8b6dc68`
5 turns (5–14 words), all checked `question` at once (check p50 323 ms), hints for turns 1–4 total 1558–2423 ms; turn 5
checked at 09:10:16 together with `session end` (no hint expected). 0 `auto_after_wait`, 0 `not_a_question`,
0 `no_answer_kept`. The statement-like phrasings were recognised as questions, so F-1 was again not exercised live; it is
covered by `QuestionGateAuditFixTests` only.

## Next
Owner decision: accept F-1 on unit tests (two calls without a vanished entry) and push + PR, or one more live try. F-1 live check so far not exercised (F-2 passed in PID 84744). Owner retest (same Desktop build): 1) a question that the check calls `not_question`/`incomplete` and that waits 4 s must
get a hint, never appear and vanish (log `auto_after_wait`, no `not_a_question` on that turn; `no_answer_kept` if the model
still refused); 2) ask a question, add a short tail («и ещё…»), then switch to a new topic — the new heading must not carry
the old topic (log `pending_dropped`, check `pending_words` = new turn only); 3) a lead-in + continuation of a new question
still merges. Then audit by numbers. No push.
