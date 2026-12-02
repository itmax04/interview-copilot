# COPILOT-24: Handoff

Branch: `feat/copilot-24-exam-answers` (from `main` at 3285200) · Links: [intent.md](intent.md) · [spec.md](spec.md) · [plan.md](plan.md)

## Status
Intent, spec and plan drafted (2026-12-02) from the analysis of the owner's exam session of 2026-12-02 and the owner decisions
D1 (material is a guide, the model adds its own knowledge) and D2 (every exam answer ends with an example). H-0 accepted (see below); P-01/P-02 done, work continues P-03 → P-04.

## Steps
| Step | What | Commit | Checks |
|---|---|---|---|
| Docs | `intent.md`, `spec.md`, `plan.md`, this handoff | see `git log` | Docs only: build/tests NOT RUN |
| P-01 | Baseline (see "P-01 baseline" below) | see `git log` | see below |
| P-02 | `OutputSanityGuard.config(for:)` + `GenerationKind` (`requireUnderstoodLine` off for `refine`); `RefineKind` (`short/detail/example/custom`, `forChip`); `AnswerController.refine(kind:)` → log `refine turn=… quick=… kind=…`, guard config, `AnswerRecord.refine` → `TurnRecord.refine` (optional); chip handler passes `RefineKind.forChip`, chat «Уточнить» → `custom`. Tests: `OutputSanityGuardKindTests` (4), `TurnRecordRefineTests` (1) | see `git log` | `swift build` OK; `swift test` 718 tests PASS; `scripts/run-evals.sh` equal to P-01 (all 7 suites PASS, same numbers) |
| P-03 | Prompts: exam guide rule (R-01) and example line with labels/exceptions (R-03, follow-ups keep it); interview card/material guide wording (R-02); exam hint `maxTokens ≥ 600` (R-04); `PromptBuilder.quickRefinement(_:exam:)` + `examQuickRefinements` (Короче/Подробнее/Пример exam variants), interview «Пример» leads with the example (R-05); chip handler uses `AnswerController.quickRefinement` (session type). Tests: `ExamAnswerPromptTests` (4) | see `git log` | `swift test` 720 tests PASS (with P-04 tests); evals: see P-01 table, rerun after P-03 below |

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

## Next step
P-01 (baseline), then P-02…P-04 in a new session (standard tier, Sonnet 5.5 medium).
