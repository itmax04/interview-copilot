# COPILOT-24: Handoff

Branch: `feat/copilot-24-exam-answers` (from `main` at 3285200) · Links: [intent.md](intent.md) · [spec.md](spec.md) · [plan.md](plan.md)

## Status
Intent, spec and plan drafted (2026-12-02) from the analysis of the owner's exam session of 2026-12-02 and the owner decisions
D1 (material is a guide, the model adds its own knowledge) and D2 (every exam answer ends with an example). H-0 accepted (see below); P-01…P-03 done; P-04 scenarios coded, live runs NOT RUN.

## Steps
| Step | What | Commit | Checks |
|---|---|---|---|
| Docs | `intent.md`, `spec.md`, `plan.md`, this handoff | see `git log` | Docs only: build/tests NOT RUN |
| P-01 | Baseline (see "P-01 baseline" below) | see `git log` | see below |
| P-02 | `OutputSanityGuard.config(for:)` + `GenerationKind` (`requireUnderstoodLine` off for `refine`); `RefineKind` (`short/detail/example/custom`, `forChip`); `AnswerController.refine(kind:)` → log `refine turn=… quick=… kind=…`, guard config, `AnswerRecord.refine` → `TurnRecord.refine` (optional); chip handler passes `RefineKind.forChip`, chat «Уточнить» → `custom`. Tests: `OutputSanityGuardKindTests` (4), `TurnRecordRefineTests` (1) | see `git log` | `swift build` OK; `swift test` 718 tests PASS; `scripts/run-evals.sh` equal to P-01 (all 7 suites PASS, same numbers) |
| P-03 | Prompts: exam guide rule (R-01) and example line with labels/exceptions (R-03, follow-ups keep it); interview card/material guide wording (R-02); exam hint `maxTokens ≥ 600` (R-04); `PromptBuilder.quickRefinement(_:exam:)` + `examQuickRefinements` (Короче/Подробнее/Пример exam variants), interview «Пример» leads with the example (R-05); chip handler uses `AnswerController.quickRefinement` (session type). Tests: `ExamAnswerPromptTests` (4) | see `git log` | `swift test` 720 tests PASS (with P-04 tests); evals: see P-01 table, rerun after P-03 below |
| P-04 (code) | `PromptScenarios.examScenarios` (a)–(f) (synthetic: «позовна давність», «презумпція невинуватості»; `Scenario.followUp` added; `all = base + examScenarios`); `refineGuardIssue` applies the refine guard config to refine scenarios in `--smoke-memory` (AC-07). Tests: `ExamScenarioChecksTests`, counts in `InterviewMemoryTests` (43 scenarios, 7 refine) | see `git log` | `swift test` 720 PASS. live runs: see "P-04 live results" |
| P-05 | Docs: `docs/ARCHITECTURE.md` (paragraph «Exam answers and refinements» + task row), `AGENTS.md` (`refine … kind=` log event, `TurnRecord.refine`), `CLAUDE.md` latest task → COPILOT-24 | see `git log` | `swift build` OK; `swift test` 720 PASS; `scripts/check-localization.sh` 955 keys, 0 missing |
| P-06 | Independent review (fresh `sdlc:reviewer`, Sonnet 5.5 medium, standard tier: no security/data-loss/concurrency reason; 4 tool calls). Verdict **approve**, no P0/P1. N-1 (draft guard built inline) fixed: now `OutputSanityGuard.config(for: .draft, …)`, same values. N-2 (interview «Пример» now leads with the example) is intended per R-05. Not covered by the reviewer: live smoke, model obedience | see `git log` | Full check: `swift test` 720 PASS; `run-evals.sh` no FAIL (same numbers); `secret-scan.sh` 0 findings; `check-localization.sh` 0 missing; `build-app.sh` OK |

## P-01 baseline (before any change, `main`-equivalent code, signed app, 2026-12-02)
- Quick: `swift build` OK; `swift test` — 709 tests in 111 suites PASS.
- `scripts/run-evals.sh`: turn 36 cases premature 0 / missed 0 PASS; turn-glue 42 cases PASS; bank top1 94.9 % top3 100 % false 0/12 PASS;
  filter-text 236/236; exam-followup 48/48; memory 8/8 + 0/2; materials found_in_top4 23/24, unrelated_with_fragments 2/8 PASS.
  After P-02 and after P-03 the same numbers (all PASS).
- `--smoke-memory 3` (full, 37 scenarios): **104/111**. FAIL (7, model variance, all existing scenarios): «инструкция: язык ответа» #2 (groq),
  «подстройка ответа владельца: другой язык» #1 (gemini), «указание на сессию важнее профиля» #2 (groq), «стиль: только пункты» #1 #2 #3
  (gemini, gemini, groq), «стиль: подробный, факты те же» #1 (groq, 69 words < 70). AC-08 comparison: the same scenarios may fail again;
  anything else failing in P-04's full run is a regression to check. The baseline run did **not** apply the refine guard config.
  Full per-run log (synthetic data): scratchpad `p01.txt` of the session, not kept in the repo.

## P-04 live results (signed app, `--smoke-memory 3`, default chain, 2026-12-02)
- Round 0 (P-03 as committed), exam filter: 15/18. (a) 3/3, (b) 3/3, (c) 3/3, (d) 3/3, (e) 2/3, **(f) 1/3** — Gemini kept the bullet list and
  wrote 4 sentences for «Короче».
- Round 1 (one wording change: exam «Короче» says no bullets/heading, three sentences in total, under 45 words): exam filter **17/18** —
  (a) 3/3, (b) 3/3, (c) 3/3, (d) 3/3, (e) 2/3 (the one miss: the crude «same example as before» check), (f) 3/3. All (f) runs were served by Groq,
  so Gemini on «Короче» is not re-verified. `swift test` 720 PASS after the change.
- Full set ×3 (43 scenarios): **120/129**. The 9 FAILs: 8 are the same existing scenarios that failed in P-01 («инструкция: язык» 1,
  «указание на сессию важнее профиля» 2, «стиль: только пункты» 3, «стиль: подробный» 2) plus exam (e) #2. Old 37 scenarios: 103/111 vs 104/111 in P-01 —
  same scenarios, run variance, no new failing scenario (AC-08 holds). AC-07: refine scenarios (existing «уточнение: …» and e, f) ran with the
  refine guard config; no guard rejections in any of them, including Groq-served runs.
- AC-06 PASS (each ≥ 2/3), AC-07 PASS in smoke (H-1 log check still for the owner).

## Evidence from the analysis (numbers only)
- Session 2026-12-02 21:36–21:45, type `exam`, uk, source «Микрофон Mac»; binary
  `copilot-19-stt-bakeoff-v2/.build/arm64-apple-macosx/release/InterviewCopilot` (same code as `main` 3285200).
- Refinements: 9 (`refine … quick=true`). Groq-served 3/3 rejected with `output_guard_rejected reason=missing_understood_line
  provider=groq` 13–16 s after their first token; resulting first token of the kept version 20.9 s and 22.6 s; one version lost
  (turn 1, cancelled by the next turn). Gemini-served 6/6 first token 2.3–2.6 s.
- Hints: first token 4.5–6.3 s from speech end; `hint_wait_whisper` 14/14 waited 1.24–1.45 s and used Parakeet.
- Groq `429` ×6 in 9 min on both keys (inputs 3.0–5.6 k tokens); `gemini-3.8-flash` failed 2/2 (503, 7 s timeout).
- Turn 7 was glued twice → 3 generations in ~6 s.
- 5 phrases dropped by the voice filter (similarity 0.31–0.58) while «owner answering» was on — probably the owner; not verified.

## Executor decisions
- Branched from `main` (3285200), not from the old `feat/copilot-23-manual-question` (e0af128, intent only): `main` already holds
  COPILOT-23 v2 and every earlier task, and it is the code the owner ran.
- D3–D5 and the H-0 defaults come from the analysis; the owner reviews them at H-0.
- Latency findings (Groq 429, `gemini-3.8-flash`, Whisper wait, glue regenerations) are left out of this task (backlog below).

## Backlog (not tasks yet)
- Hint latency: Groq TPM 429 on both keys, `gemini-3.8-flash` as the primary Gemini model failing, the ~1.4 s Whisper wait before
  every hint with no gain, three generations for one glued turn.

## Owner checkpoints
- **H-0** (2026-12-02): owner answered «Да, начать» — the executor defaults (1)–(5) of plan.md are accepted unchanged.

## P-07 AC evidence (final; code unchanged since `1e8acd9`, full check rerun at `93d1b1f`: 720 tests PASS, evals 0 FAIL, secret-scan 0, l10n 0 missing, build-app OK)
| AC | Result | Evidence |
|---|---|---|
| AC-01 | PASS | `ExamAnswerPromptTests.guideRuleReplacesStrictGroundingAC01` (swift test 720 PASS) |
| AC-02 | PASS | `exampleRuleOnlyInExamAC02`, `examHintHasRoomForTheExampleAC02` |
| AC-03 | PASS | `OutputSanityGuardKindTests` (config per kind; no-«❓» answer passes refine, fails hint) |
| AC-04 | PASS | `quickRefinementByTypeAC04` |
| AC-05 | PASS | `TurnRecordRefineTests` (round trip, old JSON); log line `kind=` checked in code and review, no instruction text |
| AC-06 | PASS | live, exam filter ×3: (a) 3/3 (b) 3/3 (c) 3/3 (d) 3/3 (e) 2/3 (f) 3/3 after one wording round; (f) all Groq-served — Gemini on «Короче» not re-verified |
| AC-07 | PASS | smoke: refine scenarios ran with the refine guard config, no rejections; H-1 log: 0 `output_guard_rejected` in the owner's exam session, `refine … kind=` lines present |
| AC-08 | PASS | evals equal to P-01; full smoke 120/129, old 37 scenarios 103/111 vs 104/111, same scenarios failing (variance) |
| AC-09 | PASS | `swift test` 720, `run-evals.sh` no FAIL, `secret-scan.sh` 0, `check-localization.sh` 0 missing, `build-app.sh` OK |
| AC-10 | PASS (log) / owner's quality judgement pending H-2 | H-1 done by the owner 2026-12-02; log result above |

Unverified: Gemini obedience to exam «Короче»; example-line behaviour on real exam subjects/materials; real-session `refine kind=` log lines and session-file `refine` codes.

## H-1 owner live check — log result (2026-12-02 22:51–22:55, `~/Desktop/InterviewCopilot.app` built at 2c3642c, exam session, 5 turns)
- `output_guard_rejected` in the new process: **0** (grep over the last 60 min, pid of the new build). No «Уточняю ответ…» path was taken.
- `refine … kind=` lines present for all 8 refinements: `detail`, `short`, `example`, `detail`, `short`, `detail`, `example`, plus the earlier one on turn 1 (`detail`, `short`). Session file: `TurnRecord.refine` = detail/short/example on those records, `null` on hints.
- Example line: 5 of 5 hints end with «Приклад:»; refinements `detail` ×3 end with it, `short` ×2: one at the end of a one-paragraph answer (39 words), one as expected; `example` ×2: the example leads (no tail line), as designed.
- Refinement first token: Gemini-served 0.78–0.93 s (turns 4–5); Groq-served on turn 1: 9.2 s and 10.0 s — no guard rejection, so the delay is the provider, not the old «❓» retry. Hints on turns 1–3 had first token 14.8, 15.4, 18.2 s from speech end (turn 3 served by Gemini): **latency problem outside this task** (backlog: Groq 429, Whisper wait, glue); cause not verified in this check.
- Not covered by the log: the owner's judgement of example quality and of «material as a guide» (items 1, 2, 6 of the checklist) — waiting for the owner's words.

## H-2
Owner accepted COPILOT-24 on 2026-12-02 and allowed the push; branch pushed to `origin/feat/copilot-24-exam-answers` (not merged into `main`).

## Next step
Merge into `main` only on the owner's decision. (Was: H-2 — owner acceptance. Push and merge only on the owner's decision. Backlog: hint latency (Groq 429, Whisper wait, glue), slow Groq refinements on turn 1, provider order.
