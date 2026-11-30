# COPILOT-22: Handoff

Branch: `feat/copilot-22-question-bounds` (from `feat/copilot-21-pause-all` at 4226ae5) · Links: [intent.md](intent.md), [spec.md](spec.md), [plan.md](plan.md)

## Status
P-01 DONE. P-02 DONE with one open probabilistic item: the Kafka trap regression of f8459d7 is fixed in 7524e74 (trap 9/9 + 5/5);
«границы: small talk — другой участник» stays near 50 % (1/3 and 2/3 in the final runs, 2/4 on f8459d7) — below the plan's
«each ≥ 2/3» bar, not caused by the fix. P-03 not started. Not pushed. No independent review (planned in P-06).

## Steps
| Step | What | Commit | Checks |
|---|---|---|---|
| Intent | `intent.md` written | 341cfd0 | Docs only: build/tests NOT RUN |
| Spec | `spec.md`, then one correction to R-11 (session records) | 8695ead, 7435560 | Docs only: build, tests, evals NOT RUN |
| Plan | `plan.md` | 4908b0d | Docs only: none of the plan's commands was run |
| P-01 | Baseline before any code change (tree = 3c534a9) | this commit | `swift build` PASS; `swift test` PASS (573 tests, 100 suites); `scripts/run-evals.sh` PASS, no suite skipped (numbers below) |
| P-02 | Prompt D1/D2: extract-only «❓» rule and reminder, non-question kinds + short-question counter-rule in all three prompts, `forced` hint rule, history keeps the end of a long question, 9 «границы:» scenarios (count 37), `QuestionBoundsPromptTests` | f8459d7 | see «P-02 checks» |
| P-02 fix | Kafka trap: the «❓» rule keeps a «you mentioned…» claim; for back references the «as if only the extracted question» sentence is skipped; the back-reference rule moves after the format reminder, names the answer line after «❓» and overrides the experience «Yes» rule; unit test `backReference` | 7524e74 | see «P-02 fix checks» |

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
- `evals/README.md` says the `turn` set has 34 cases; `evals/turn/cases.jsonl` has 36 lines (correct it in P-03).

## Next step
1. Uncommitted in the working tree: `PromptBuilder.nonQuestionGate` — for unforced requests the task now starts with "First decide
   whether the current utterance needs a reply… a person called by name and asked to do something in the call → «—»", then
   "Otherwise: Write the candidate's answer." Built (`swift build`, `scripts/build-app.sh` PASS), **not live-tested, no unit test**.
   Test: `INTERVIEWCOPILOT_SMOKE_ONLY="другой участник" … --smoke-memory 5`; if ≥ 2/3, rerun «границы:» and «ловушка» ×3, full
   `--smoke-memory 1`, `swift test`, add a unit test, commit; otherwise revert it.
2. Owner idea (2026-11-30, not a task yet): a smarter turn decision — give the model the candidate's name from the profile and
   the speaker, and a separate quick "what kind of utterance" step before the answer (question / other participant / small talk /
   translate). Candidate for its own COPILOT task.
3. Then P-03 (not started). Run long smoke commands in the background.
