# COPILOT-22: Handoff

Branch: `feat/copilot-22-question-bounds` (from `feat/copilot-21-pause-all` at 4226ae5) · Links: [intent.md](intent.md), [spec.md](spec.md), [plan.md](plan.md)

## Status
P-01 DONE. P-02 DONE with one open probabilistic item: «границы: преамбула uk» (the word «демо» from the preamble leaks into a
bullet) passes ~60 % — it fails the plan's «each ≥ 2/3» bar in one of two ×3 runs; it was already ~45 % on the previous sources today
(4/9) and 2/3 in the earlier runs, so it is not caused by P-02's last change. The «другой участник» item is fixed by
`nonQuestionGate` (17/17 live). P-03 DONE (Core only; app target untouched). P-04 DONE (Core + app target; app-target code has no unit tests, review pending in P-06). P-05 DONE (side data per part, docs). P-06 DONE (independent review, 2 findings fixed, full check PASS, live checks run). P-07 DONE (H-1 = owner «все работает», no detail; full check PASS; AC table below). Not pushed. Next: H-2 (owner acceptance).

## Steps
| Step | What | Commit | Checks |
|---|---|---|---|
| Intent | `intent.md` written | 341cfd0 | Docs only: build/tests NOT RUN |
| Spec | `spec.md`, then one correction to R-11 (session records) | 8695ead, 7435560 | Docs only: build, tests, evals NOT RUN |
| Plan | `plan.md` | 4908b0d | Docs only: none of the plan's commands was run |
| P-01 | Baseline before any code change (tree = 3c534a9) | this commit | `swift build` PASS; `swift test` PASS (573 tests, 100 suites); `scripts/run-evals.sh` PASS, no suite skipped (numbers below) |
| P-02 | Prompt D1/D2: extract-only «❓» rule and reminder, non-question kinds + short-question counter-rule in all three prompts, `forced` hint rule, history keeps the end of a long question, 9 «границы:» scenarios (count 37), `QuestionBoundsPromptTests` | f8459d7 | see «P-02 checks» |
| P-02 fix | Kafka trap: the «❓» rule keeps a «you mentioned…» claim; for back references the «as if only the extracted question» sentence is skipped; the back-reference rule moves after the format reminder, names the answer line after «❓» and overrides the experience «Yes» rule; unit test `backReference` | 7524e74 | see «P-02 fix checks» |
| P-02 fix 2 | `PromptBuilder.nonQuestionGate`: for unforced requests the task opens with the needs-a-reply decision, then «Otherwise, put no word or detail from the preamble before the question into your answer.», then the usual task; unit test `gateFirst` | this commit | see «P-02 fix 2 checks» |
| P-03 | `TurnDetector` glue (`glueWindowMs` 4000, `glueMaxWords` 150, eligibility, backchannel/short continuation, `endGlue()`, `setDeliveredText`, `gluePrefix`, joined draft, `force()` repeats the whole last turn), `Turn` continuation fields, `TurnEval` `expected_turns`, `evals/turn/glue.jsonl` (42 cases), suite `turn-glue`, README, `TurnGlueTests` (18) | this commit and the two before it (see `git log`) | see «P-03 checks» |
| P-04 | Core: `AnswerHistory.glueDecision/applyGlue/removeVersion`, `InterviewMemory.extendQuestion`, `TurnDetector.draftTurnID`, `Turn.glueGapMs`; app: `TurnController` (prefix join, utterance lines, `endGlue`), `AnswerController` (rebuild path, «—» on a new version, `onGlueRestored`, `onEndGlue`, `prefetch(turnID:)`), `SessionController.retitleTurn` + replace on rebuilt record, `App.swift` wiring, `turn_glued` log, string «Вопрос продолжен» | see `git log` (Core 40eb77b + app commit) | see «P-04 checks» |
| P-05 | Side data (R-12, R-14): `HistoryPassScheduler.Job.utterances` → history handler/`onHistoryText` carry the part's utterances (App no longer keeps `historyUtterances`); a continuation submits the pass for its own part (`newPartText`); `TicketRootUpdate` replaces a part inside the glued root; `QuestionAudioParts` + `QuestionAudioStore.baseName(part:)` (`…-<turn>-<part+1>`); docs (ARCHITECTURE, AGENTS, CLAUDE.md) | 667c0a6 | `swift build`/`swift test` PASS (618); `turn`, `turn-glue`, l10n, secrets, `stt-bakeoff.py self-test` PASS (below) |

## P-01 baseline (reference for AC-09 and AC-16)
`turn` (36 cases, T = 1000 ms): premature **0** (0.0 %), missed **0/26**, mean latency **791 ms**; drafts: hits **23**, mean start 500 ms,
wasted requests **3** (`question_ms` = 600, starters off). PASS.

Other default suites: `bank` 51 cases top1 94.9 %, top3 100 %, false 0/12; `filter-text` 236/236; `exam-followup` 48/48;
`memory` returns found 8/8, new topics with extra old 0/2; `materials` found_in_top4 23/24, unrelated_with_fragments 2/8. All PASS.

## P-02 checks (on f8459d7 unless said otherwise)
- `swift test` PASS (580 tests, 101 suites). `scripts/run-evals.sh` PASS; `turn` equals the P-01 baseline (premature 0, missed 0/26,
  791 ms, draft hits 23, wasted 3). Localization PASS (0 missing), secret scan PASS (0 findings), `scripts/build-app.sh` PASS.
- Live runs from the signed app, model mostly `groq/openai/gpt-oss-120b`.
  - New scenarios «границы:», `--smoke-memory 3`: **26/27, each ≥ 2/3 → PASS**; the only miss: «другой участник» 2/3.
  - Full regression, `--smoke-memory 1`: **34/37 → FAIL**: «другой участник» (covered by the 2/3 above), «стиль: только пункты»,
    trap «Kafka только в показанной подсказке».
  - «стиль: только пункты»: 0/3 on f8459d7 and 0/3 on the old sources (9bf7136) → **pre-existing, not caused by P-02**, not fixed
    (the bold core line is emitted as a bullet, and the check counts one non-bullet line).
  - Trap «Kafka …»: 3/3 PASS on the old sources, **0/3 on f8459d7 → regression caused by P-02** (AC-16 not met). The model opens with
    «Так, я працював з Kafka…». The other two traps (empty history, uk and ru) passed 6/6 and «возврат к записанному ответу» 3/3
    (measured with the untried tweaks below applied, not on f8459d7 itself).
- Earlier live iterations (before f8459d7), fixed by wording: sound check 0/3 → 3/3 and «другой участник» 0/3 → 2–3/3 (the old rule
  required «not a question»); Ukrainian preamble leaked into the answer (1/3) → 2/3, then 3/3 in the final run (still probabilistic).
- Check change: in «границы: преамбула uk» the marker «замовник» was replaced by «демо» («замовник» is ordinary testing vocabulary,
  UAT with the customer; «демо» comes only from the preamble and really leaked). The checks were not otherwise relaxed.

## P-02 fix checks (on 7524e74, 2026-11-30)
- `swift build` PASS; `swift test` PASS (581 tests, 101 suites). `scripts/run-evals.sh` PASS, equal to P-01: `turn` premature 0,
  missed 0/26, 791 ms; drafts hits 23, wasted 3; `bank` top1 94.9 %, top3 100 %, false 0/12; `filter-text` 236/236;
  `exam-followup` 48/48; `memory` 8/8, 0/2; `materials` 23/24, 2/8. Localization PASS (0 missing), secret scan PASS (0 findings),
  `scripts/build-app.sh` PASS.
- Cause found: the extract-only «❓» line dropped «Ви згадували, що…» as preamble, and «answer as if only the extracted question had
  been asked» turned the trap into an experience question, which the system prompt answers with «Yes» («Так, я працював з Kafka…»).
  With only the first three parts of the fix: 1/3 (the «❓» line kept the claim, the bold line still opened with «Так»); with the
  explicit override of the «Yes» rule: 5/5.
- Live runs from the signed app at 7524e74, model `groq/openai/gpt-oss-120b` unless noted:
  - «ловушка», `--smoke-memory 3`: **9/9 PASS** (Kafka 3/3, empty history uk 3/3, ru 3/3).
  - «границы:», `--smoke-memory 3`: **25/27**; every scenario ≥ 2/3 except «другой участник» **1/3**; rerun ×3: 2/3. Same rate on
    f8459d7 (2/3, plus a miss in its full run). The model replies «Sure, here's the link…» to «Sam, could you drop the link…».
  - Full `--smoke-memory 1`: **33/37**. Misses rerun ×3: «подстройка ответа владельца: другой язык» 3/3 and «опыт с инструментом»
    3/3 (both first misses were answered by the Gemini fallback, `gemini-flash-lite-latest`); «границы: преамбула uk» 2/3 (the
    word «демо» leaks into one bullet); «стиль: только пункты» pre-existing (0/3 on 9bf7136 too).
- Not kept: making the unforced reminder say the person called by name is not the candidate and naming «drop or share a link» gave
  «другой участник» 2/5 — no gain, reverted.
- Caveat: the trap check only catches agreement at the start («Так/Да/Yes», «як я казав»). The passing answers still describe Kafka
  experience («Я працював з Kafka у кількох проектах»), as the old code did («маю практичний досвід»); the system rule says not to
  claim hands-on experience for a back reference, and no check measures that.

## P-02 fix 2 checks (nonQuestionGate, 2026-12-01)
- `swift build`, `scripts/build-app.sh` PASS; `swift test` PASS (582 tests, 101 suites); `scripts/run-evals.sh` PASS, equal to P-01
  (`turn` premature 0, missed 0/26, 791 ms; `bank` 94.9 / 100 / 0/12; `filter-text` 236/236; `exam-followup` 48/48; `memory` 8/8, 0/2;
  `materials` 23/24, 2/8); localization PASS (0 missing); secret scan PASS (0 findings).
- Live, `groq/openai/gpt-oss-120b`, «другой участник» («Sam, could you drop the link…»): variant 1 (gate + «Otherwise: ») **5/5**, then
  3/3; variant 2 (final, + the «no detail from the preamble» sentence) **5/5**, 3/3 and 1/1 in the full run → 17/17 (was ~50 %).
- Variant 1 made «преамбула uk» look worse (1/3, then 1/6 = 2/9; same-day control on the old sources 4/9, a difference too small to be
  significant). Variant 2 added the preamble sentence: «преамбула uk» 8/9, then 1/3, 0/1 in the full run, 1/3 in the last rerun →
  10/16. No further variant was tried (limit of one extra variant).
- Final sources, «ловушка» ×3: **9/9** (Kafka 3/3, empty history uk 3/3, ru 3/3). «границы:» ×3: **25/27**; every scenario 3/3 except
  «преамбула uk» 1/3 → **FAIL against the ≥ 2/3 bar**.
- Full `--smoke-memory 1`: **31/37**. Misses rerun ×3: «подстройка ответа владельца: другой язык» 3/3, «указание на сессию важнее
  профиля» 3/3, «стиль: короткий сплошной текст» 3/3, «опыт с инструментом» 3/3 (the first misses were mostly Gemini fallback answers
  — known noise; one rerun attempt returned «нет ключей» after the session restarted and was repeated); «преамбула uk» 1/3 (above);
  «стиль: только пункты» pre-existing (0/3 on 9bf7136 too).
- Note: the «демо» leak is a bullet that mentions a demo («перед демо», «п'ятничні демо»), i.e. the model reuses the preamble in the
  body; a prompt-only fix is still open (R-02 forbids a local word filter).

## P-03 checks (2026-12-01)
- `swift build` PASS; `swift test` PASS (**600 tests**, 102 suites; +18 `TurnGlueTests`). Existing test `shortFollowUpsFireWhenActiveTopicEnabled`
  changed: two short examiner questions 1.6 s apart now glue by design (R-05), so the test has the owner answer between them.
- `scripts/run-evals.sh turn` equals P-01: premature 0 (0.0 %), missed 0/26, mean latency 791 ms, draft hits 23, mean start 500 ms, wasted 3.
- `scripts/run-evals.sh turn-glue`: **PASS**, 42/42 cases (uk/ru/en; every case must pass), 0 problems.
- Other default suites unchanged and PASS: `bank` top1 94.9 %, top3 100 %, false 0/12; `filter-text` 236/236; `exam-followup` 48/48;
  `memory` 8/8, 0/2; `materials` 23/24, 2/8. Localization PASS (855 keys, 0 missing). Secret scan PASS (0 findings).
- Not run (not needed for P-03): `scripts/build-app.sh`, live smoke, UI snapshots.

## P-04 checks (2026-12-01)
- `swift build` PASS; `swift test` PASS (**613 tests**, 103 suites; +13 `GlueRebuildTests`: history decisions and `removeVersion`, memory extend / re-add / draft context / long question end, `draftTurnID`, `glueGapMs`).
- `scripts/run-evals.sh turn` equals P-01: premature 0 (0.0 %), missed 0/26, mean latency 791 ms, draft hits 23, mean start 500 ms, wasted 3.
- `scripts/run-evals.sh turn-glue`: **PASS**, 42/42. Localization PASS (856 keys, 0 missing, 0 format mismatches). Secret scan PASS (0 findings).
- NOT RUN: `scripts/build-app.sh`, live smoke, UI snapshots, the other default eval suites (no code they cover was changed); H-1 is the owner's.
- App-target logic (TurnController, AnswerController, SessionController, App.swift) has **no unit tests**; checked by reading against R-07…R-13 (not independent — P-06 does the independent review).

### P-04 executor decisions
- Rebuild decision is in Core (`AnswerHistory.glueDecision`): last version unfinished **and** `kind == .hint` → same version reset (`applyGlue` rebuilds it as a fresh `AnswerVersion`); otherwise a new version labelled «Вопрос продолжен» (`L(...)`, English line added now, P-05 only re-checks); no entry for the turn → `.new` (normal turn). The decision is taken **before** `cancelUnfinished`, otherwise the waiting hint would already read «cancelled».
- Follow-up inheritance: an entry with `rootEntryID` stays a follow-up (no `followUpDepth` increment, no new classification); for a ticket root `activeTopic.rootQuestion/rootTitle` and the children's `rootTitle` (`refineRoot`) take the joined text.
- «—» on a rebuilt version: only for `turn.isContinuation` and `versions.count > 1` the new version is removed, the previous shown, no pill, and `onGlueRestored` puts the previous hint back into memory (`extendQuestion` had cleared it per R-11). With one version — R-03 as before (entry removed, pill, exchange dropped). Other multi-version «—» (refine, strong, retry) stay "waiting" — F-2 outside the glued path is **not fixed** (follow-up).
- Cancellation: a glued turn calls `bumpGeneration()` first; every consumer, route task and draft adoption checks `activeGenerationID`, so the old stream (also a draft-adopted one) writes nothing even though it shares the slot ids. A draft of a continuation is a separate `Draft`; it never touches the first hint until adopted.
- `TurnController`: a continuation always goes through the serial `emitChain`; text = **delivered** previous text (`lastTurn.text` when it has the same id, else `Turn.previousText`) + re-decoded new part (fallback: new part's phrase text). `setDeliveredText` is called only for the most recent fired turn (`emitSeq`), so a late result of an older link never overwrites a newer provisional text. A chain of continuations delivers every link (each rebuilds the hint); skipping superseded links is a possible optimisation, not done.
- Draft of a continuation: the gate captures `gluePrefix` and `draftTurnID` before awaiting the re-decode and returns prefix + new part; `onDraft`/`prefetch` carry the turn id into `memoryContext` (R-08, F-3). `Turn`'s `draftTurnID` for a non-continuation draft is the detector's next id (replaces the `lastTurn.id + 1` guess).
- Transcript lines: `TurnController` keeps all utterance ids of the glued turn; `onQuestionText` gets them, so the joined question is one line.
- Memory and session: `memory.extendQuestion` (turn id key) instead of `addQuestion` for a continuation; `SessionController.retitleTurn` at delivery, and the rebuilt record **replaces** all records of that turn id (an empty rebuilt record, e.g. «no match», is skipped so the earlier hint survives; a failed rebuild writes none).
- Whisper pass: for a continuation `submitHistoryPass` / `historyUtterances` are **not** touched (the first part's pass keeps its own ids and revises its own text inside the joined question; the new part has no pass) — per-part bookkeeping is P-05 (R-12).
- `endGlue()` callers (R-13): `TurnController.answerFiltered/forceTurn-on-filtered`, `reset()` (Clear, pause, session end, test call via `stop()`), `App.sessionStarted`, and `AnswerController.onEndGlue` (voice-owner question, strong model, screenshot, refine incl. chat and quick, «Повторить»).
- Log: `turn_glued turn gap_ms words_prev words_added rebuild=replaced|version|new` (numbers/codes only); `turn_end` got `glued=0|1`; `glue_not_a_question turn=…` for the restore case.

### P-03 executor decisions
- `Turn` gets `isContinuation`, `previousText`, `newPartText` (defaults keep every existing `Turn(...)` call compiling). For a
  continuation `text` = delivered previous text + " " + new part, `utterances` are the new part's only, `id` is the previous turn's.
- `setDeliveredText(_:forTurn:)` is how the controller reports the re-decoded text; until then the provisional (phrase) text is used.
  `gluePrefix` exposes the text a pending continuation will be joined to (for P-04's draft and re-decode joining).
- A draft for a continuation is offered only after the previous turn's delivered text was set (R-08); its text equals the turn's text,
  so adoption works. The eval marks every fired turn delivered at once.
- Window is measured from `firedAt` of the previous turn to the **start** of the first non-backchannel phrase (last `interviewerStartedSpeaking`
  not after that phrase's end); backchannels are dropped only when nothing is pending, inside the window, and when the owner has not spoken.
- Owner-speech signal is the existing post-echo `setOwnerSpeaking(true)`: it sets a flag until the next fire. Echo during the continuation
  therefore does not block gluing (cases `echo-*`).
- A 1–2 word continuation fires after the normal `waitMs` (600 after «?»); the old `allowShortFollowUps` path is unchanged.
- `force()` with nothing pending repeats `glueText` (the whole last turn, delivered text if set); the repeat, `forceText` and a
  forced turn from nothing are not eligible for gluing; ⌃⌥↩ on pending text is.
- `reset()` also calls `endGlue()`. `endGlue()` keeps `pending` but it then becomes an ordinary new turn.
- `TurnEval`: a case with `expected_turns` lists ALL expected turns; a missing, extra, early, late, differently worded or wrongly
  glued turn fails it and every such case must pass (`passed` is false on any problem). Old cases and thresholds are untouched.
- `glue.jsonl` is generated from a small script kept out of the repo; the phrase pauses are ≥ 600 ms because the eval delivers a final
  text 500 ms after speech ends and a phrase starting at exactly that moment is a known simulation quirk.
- `evals/README.md`: «34 cases» corrected to 36 in the content line (the history table row keeps its original numbers).

## P-05 checks (2026-12-01)
- `swift build` PASS; `swift test` PASS (**618 tests**, 104 suites; +5 `GluedPartsSideDataTests`: part numbering, file names, second part never overwrites the first (WAV + sidecar both kept), two parts of one turn id keep their own utterances in any completion order, part-wise ticket root).
- `scripts/run-evals.sh turn` equals P-01: premature 0 (0.0 %), missed 0/26, mean latency 791 ms, draft hits 23, mean start 500 ms, wasted 3.
- `scripts/run-evals.sh turn-glue`: PASS, 42/42. `scripts/check-localization.sh` PASS (856 keys, 857 translations, 0 missing; «Вопрос продолжен» already had its English line). `scripts/secret-scan.sh` PASS (0 findings). `scripts/stt-bakeoff.py self-test` PASS.
- `stt-bakeoff.py collect` was **not run** (needs saved audio and models): by reading, it globs `*.wav` in `question-audio/` and takes the sidecar via `with_suffix(".json")`, so `…-<turn>-2.wav` + `.json` are picked up; the self-test does not cover `collect`.
- NOT RUN: `scripts/build-app.sh`, live smoke, UI snapshots (the overlay did not change). App-target change (App.swift, ListeningController) has no unit tests; checked by reading.

### P-05 executor decisions
- Part identity = the part's utterance ids, carried in `HistoryPassScheduler.Job.utterances` and handed to `onHistoryText`; `historyUtterances` (keyed by turn id) was removed, so a continuation cannot overwrite the first part's entry. `SessionController.reviseQuestion` already works per id list; it only touches `current.utterances` (saved session lines), not the live transcript, so it cannot undo `replaceQuestionLines`' joined line.
- A continuation submits `turn.newPartText` (re-decoded new part) with its own utterances; the old text a result replaces is therefore that part's text, found whole-word inside the joined question by `InterviewMemory.reviseText` (unchanged).
- `TicketRootUpdate.apply`: when `old` is not the whole root, it is replaced as a whole-word range inside the root (partial, `rootRefined` stays false so the other part can still refine); the whole-root path and its guards are unchanged. A part not found in the root changes nothing.
- The scheduler's «newest waiting job replaces older waiting» rule is unchanged: if both parts wait, the first part's pass can be dropped (history only; accepted, as for any two quick turns).
- Question audio: part 0 keeps `<start>-<turn>`; part n≥1 gets `<start>-<turn>-<n+1>` (numbers only). The part number comes from the order of first-utterance ids per turn (`QuestionAudioParts`, reset with `sessionStartedAt`), idempotent for a repeated save of the same part. Sink signature unchanged (`audio.utterances` is used).

## P-06 review and checks (2026-12-01)
Review: fresh `sdlc:reviewer` subagent, Sonnet 5.5 medium (tier standard; risk focus concurrency/duplicates), one pass, 8 tool calls, range 341cfd0..69be6d3. Verdict: **approve with fixes**, no blocker. It did not run build/tests and did not read the prompt/PromptScenarios/TurnEval hunks.

| # | Severity | Finding | Decision |
|---|---|---|---|
| 1 | major | ⌃⌥↩ repeat after a glued turn: `force()` passed `lastUtterances` (the new part only) → `redecode` cache returned only the last part, shrinking the question in the model request, history and memory | **Accepted, fixed**: with `glueTurnID != nil` the forced repeat carries no utterance ids (the full text is final). Test `forcedRepeatAfterGlueKeepsFullTextAndHasNoUtterances` |
| 2 | minor | `lastQuestion` kept `isContinuation`; «Сильная модель»/«Уточнить» then deleted the glued session record and a «—» ran the glue-restore path | **Accepted, fixed**: `lastQuestion.didSet` clears the flag (only the rebuild in `handle` needs it). No unit test (app target) |
| 3 | minor | `applyGlue` `.newVersion`: nil `beginVersion` falls back to `.new` and duplicates the entry | **Rejected**: `beginVersion` returns nil only for a missing entry, and `glueDecision` has just found it synchronously; unreachable |
| 4 | minor | glue path never cancels a non-matching draft | **Rejected**: `cancelDraft()` runs on every path after the adoption check (`handle`, before `answerNormally`) |
| 5 | nit | synchronous `deliver` with `redecode == nil` bypasses `emitChain` | **Rejected**: only when `redecode` is unset (tests); the app always sets it; `seq == emitSeq` limits the effect |

Reviewer's «checked and fine»: generation ids and cancellation, delivered-prefix ordering, R-13 `endGlue()` coverage, duplicate records, audio part names, log lines (numbers/codes only). Not verified by it (open): `SessionController.reviseQuestion` for a non-first part's ids (P-05 decision says it only touches saved session lines, per id list); UI string/Reduce Motion (overlay unchanged).

Checks on 79020c8:
- `swift test` PASS, **619 tests**, 104 suites (+1).
- `scripts/run-evals.sh` PASS: `turn` premature 0, missed 0/26, mean latency 791 ms, draft hits 23, mean start 500 ms, wasted 3 (= P-01); `turn-glue` 42/42; bank, filter-text, exam-followup, memory, materials PASS.
- `scripts/secret-scan.sh` PASS (0 findings); `scripts/check-localization.sh` PASS (856 keys, 857 translations, 0 missing); `scripts/build-app.sh` OK.
- Live (final build, groq/openai/gpt-oss-120b): `--smoke-memory 3` with `INTERVIEWCOPILOT_SMOKE_ONLY="границы:"` **26/27**, the only miss is the known «границы: преамбула uk #1» («демо» leaks into the answer). `--smoke-memory 1` **36/37**, the only miss is the known «стиль: только пункты #1». Not relaxed.
- NOT RUN: UI snapshots (overlay unchanged). App-target code (AnswerController, TurnController, SessionController, App.swift) still has no unit tests; verified by review and reading.

## Kafka trap: what was tried before the fix (2026-11-30)
Each variant on top of f8459d7, trap run 3 times:
| Variant | Result |
|---|---|
| Back-reference instruction moved after the format reminder | 0/3 |
| + the «answer as if only the extracted question had been asked» sentence skipped for back references | 0/3 |
| + old user reminder | 1/3 |
| + old «❓» system rule only | 0/3 |
| + old interview not-a-question rule only | 0/3 |
| + old user reminder, old order (back reference before the reminder) | 2/3 |
| + old reminder + old «❓» rule, with or without old order | NOT RUN (second variant: patch or build failed; third: stopped, the smoke run hung, likely free-quota waiting) |
No single part explains it; the longer user reminder contributes most. Variants after the first two were temporary ablations of the
second variant. The first two edits are **not committed** (unproven); they are saved as a patch in the side-session notes folder
(`copilot-22-p02-untried-trap-tweaks.patch`). Ideas not tried: for `memory.backReference` use the old reminder verbatim and the old
order; say in the «❓» rule that a claim «you said earlier…» stays part of the extracted question (a Gemini run rewrote
«did you mention you worked with Kafka?» into «have you worked with Kafka?», dropping the claim).

## P-07: H-1 result, final check, AC evidence (2026-12-01, tree d3e32ee)
**H-1** (owner live check on the build installed from d3e32ee): the owner answered in chat with one line, «все работает», meaning all 8 items pass.
No per-item notes and no log lines (`turn_glued`, `first_token … ms_from_speech_end`, `provider … failed`) were provided, so nothing was fixed in P-07 and
first-token latency, `turn_glued` counts and question-audio parts are **not verified by numbers**.

Final full check (`swift test && scripts/run-evals.sh && scripts/secret-scan.sh && scripts/check-localization.sh && scripts/build-app.sh`): all PASS.
- `swift test`: 619 tests, 104 suites passed.
- `turn`: premature 0, missed 0/26, mean latency 791 ms, draft hits 23, mean start 500 ms, wasted 3 (= P-01 baseline); `turn-glue`: 42 cases, missed 0/42 (PASS); bank, filter-text 236/236, exam-followup 48/48, memory 8/8 and 0/2, materials 23/24 and 2/8 PASS.
- secret-scan 0 findings; l10n 856 keys, 857 translations, 0 missing; `build-app.sh` OK.
- Prompts unchanged since P-06, so the live scenarios were not rerun; the P-06 numbers (26/27 and 36/37) stand.

| AC | Status | Evidence |
|---|---|---|
| AC-01 | PASS | `QuestionBoundsPromptTests`, `PromptBuilderTests` in the 619 passing tests |
| AC-02 | PARTIAL | P-06 live ×3: uk preamble ~60 % (fails the ≥ 2/3 bar in one of two runs; known, flaky; same-day control on old sources 4/9); ru and en pass |
| AC-03 | PASS | `QuestionBoundsPromptTests`; no new local word list dropping a turn (P-06 review) |
| AC-04 | PASS | P-06 live `--smoke-memory 3` «границы:» 26/27, the only miss is the uk preamble; small-talk and not-a-question scenarios pass |
| AC-05 | OWNER: works, no detail | existing unit tests PASS; H-1 = «все работает», no per-item evidence |
| AC-06 | PASS | `QuestionBoundsPromptTests`, `TurnGlueTests`; live «ответ вручную» passes (P-06) |
| AC-07 | PASS | `TurnGlueTests` (18); `turn-glue` 42/42 |
| AC-08 | PASS | `TurnGlueTests`; P-06 review of `TurnController` (finding 1 fixed) |
| AC-09 | PASS | `turn` equals the P-01 baseline (numbers above) |
| AC-10 | PASS | `TurnGlueTests` (`glueDecision`/`applyGlue`/`removeVersion`); review of `AnswerController` (P-06). App-target code has no unit tests |
| AC-11 | PASS | `TurnGlueTests`, `InterviewMemoryTests`, `ReviewTests`; P-06 finding 2 fixed |
| AC-12 | PASS | `TurnGlueTests`, review |
| AC-13 | OWNER: works, no detail | `QuestionAudioStore` and `InterviewMemoryTests` PASS, review against R-13 done in P-06; H-1 without audio-part detail |
| AC-14 | PASS | P-06 live «склеенный вопрос» (2 scenarios) pass in the 26/27 run |
| AC-15 | PASS | secret-scan 0 findings, l10n 0 missing; log lines carry numbers/codes only (P-06 review) |
| AC-16 | PASS | full check above, evals equal P-01 |
| AC-17 | OWNER: works, no detail | one line «все работает» |

**Unverified / open:**
- H-1 per-item results and logs (see above): AC-05, AC-13, AC-17 rest on the owner's one-line answer only.
- «границы: преамбула uk» ~60 % (probabilistic prompt behaviour; below the ≥ 2/3 bar).
- «стиль: только пункты» fails 1 of 3 live; pre-existing, not from this task.
- F-2: a refine/strong/retry version returning «—» outside the glued path stays "waiting"; follow-up.
- App-target code (AnswerController, TurnController, SessionController, App.swift) has no unit tests; verified by review.
- `SessionController.reviseQuestion` for a non-first part's ids; UI snapshots NOT RUN (overlay unchanged).
- Not pushed, not merged. H-2 (owner acceptance) is next.

## Executor decisions
- P-02 fix: a «you mentioned / you said earlier» claim is part of the extracted question (R-01), so the «❓» line keeps it; the trap
  rule (no agreement unless a «Candidate:» line has it) takes priority over the experience «Yes» rule, as the system prompt
  already states. The «as if only the extracted question had been asked» sentence is dropped for back references only.
- P-02: a forced turn no longer adopts a speculative draft (`AnswerController.handle`): the draft was requested without the forced
  rule and could answer «—» (R-04).
- P-02: `forced` follows `Turn.forced`, so the owner-voice repeat, «Повторить» and refinements also may not answer «—».
  `strongRequest` is unchanged (spec names the hint request only).
- P-02: besides the system rules, the user reminder repeats the non-question cases for unforced requests; without it the live sound
  check and the request to another participant were answered. Without a profile, a practical request to a person called by first name
  is treated as addressed to someone else even if that is the candidate's name; ⌃⌥↩ still answers.
- Branched from COPILOT-21 (intent only) per the branch rule, although the owner put COPILOT-22 first (D4); COPILOT-21 has no code
  yet, so nothing of it is carried in.
- The owner's "manual" ideas were split off into COPILOT-23 (owner decision).
- **Q1–Q3 keep the intent's defaults**; the code gave no reason to change them. Details added by the spec:
  - Q1: the 4000 ms run from the moment the previous turn **fired** to the moment the interviewer **starts** the next phrase (not to
    its final text). "The owner started answering" is the existing post-echo-filter `setOwnerSpeaking` signal; without it (mic off,
    «Микрофон Mac») only time and a 150-word cap bound gluing. An interviewer backchannel inside the window is dropped.
  - Q2: "still generating" is judged when the glued turn is **delivered**, not when speech starts, so noise never cancels a hint.
    A rebuild that returns «—» on top of an earlier version restores that version.
  - Q3: unchanged (whole joined text for the bank and materials).
- R-04 added from the code (F-1): ⌃⌥↩ after «Не вопрос» could answer «—» again, or answer only the last phrase. D2 relies on the
  manual answer working, so a forced request may not return «—» and repeats the whole turn.
- R-11, R-12 added from the code (F-3…F-6): draft memory would contain the turn's own first half; saved question audio and the
  Whisper pass bookkeeping are keyed by turn id; history context cuts the end of a long question.
- Only the new part of a glued turn is re-decoded (the first part's audio is released after its turn; the cut is at a pause).
- 150-word cap, the R-13 list of actions that end gluing, and no setting for the window are executor choices.
- H-checkpoints: the plan has no checkpoint before the build; the open choices are the intent's own defaults.

## Found, out of scope (not fixed)
- A refinement, strong-model or retry version that returns «—» stays "waiting" (F-2). R-09 fixes it only for the glued rebuild;
  check the other paths when `makeConsumer` is edited in P-04, otherwise record as a follow-up.
- (fixed in P-03) `evals/README.md` said 34 cases for the `turn` set; it has 36.

## Next step
1. Open: «границы: преамбула uk» ~60 % (< 2/3). Either accept as flaky and move on, or try one more wording for the preamble rule
   (e.g. in the system «❓» rule: «a project, event or schedule from the story is not part of the answer even as an example») and
   measure ×9 against this baseline (10/16 on the current sources). Decide with the owner at the P-02 review.
2. Owner idea (2026-11-30, not a task yet): a smarter turn decision — give the model the candidate's name from the profile and the
   speaker, and a separate quick "what kind of utterance" step before the answer (question / other participant / small talk /
   translate). Candidate for its own COPILOT task.
3. P-06, H-1, P-07 DONE. Next: **H-2** owner acceptance; push only if the owner allows it.
4. Follow-ups noted in P-04: F-2 for refine/strong/retry returning «—»; skipping superseded links of a continuation chain.

## H-2 (2026-12-01)
Owner accepted the result in chat («принимаю»). Push and merge into `main` were not allowed in that message, so neither was done.
