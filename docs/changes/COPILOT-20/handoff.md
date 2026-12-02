# COPILOT-20: Handoff

Branch: `feat/copilot-20-mock-carryover-v2` (from `main` at 3122efd, after COPILOT-22, -23 and -21) · Links: [intent.md](intent.md), [spec.md](spec.md), [plan.md](plan.md)
The first attempt `feat/copilot-20-mock-carryover` (intent only, cut from the COPILOT-19 tip) is left untouched.

## Status
Intent (2025-11-25) kept unchanged. Spec and plan written against current `main` (2026-12-02), status draft. No code changed. Not pushed.
**H-0 accepted by the owner on 2026-12-02 («Принимаю»)** with the six defaults in `plan.md` unchanged (they close Q1–Q4 of the intent).

## Steps
| Step | What | Commit | Checks |
|---|---|---|---|
| Intent | `intent.md` (D1; Q1–Q4 open) | on `main` | Docs only |
| Spec + plan | `spec.md` (F-1…F-15, R-01…R-17, AC-01…AC-15), `plan.md` (P-01…P-08, H-0, H-1, H-2) | 85476dd | Docs only: build, tests, evals NOT RUN |
| H-0 | Owner accepted the six defaults (2026-12-02) | this handoff commit | — |
| P-01 | DONE. Baseline on the branch (code identical to `main` 3122efd; the branch differs only in `docs/changes/COPILOT-20/`). No code changed. Light tier | commit adding this row (see `git log`) | Quick: `swift build` PASS, `swift test` PASS (644 tests in 108 suites, one run, 14.5 s). Evals: `scripts/run-evals.sh` PASS (all sets, exit 0) |

## Baseline (P-01, for comparison in P-02…P-08)
- Build: `swift build` PASS (62.7 s, clean compile of the changed tree).
- Tests: `swift test` 644 tests in 108 suites, all passed (first run). The load-sensitive test «COPILOT-17 R-07: a speculative draft does not wait for Whisper…» and the `QuestionRedecoder` suite (COPILOT-15 P-04) passed on the first run; **no flake reproduced**, so no rerun was needed. Keep watching these two.
- Evals (`scripts/run-evals.sh`, all sets; exit 0; logs in `evals/results/`, not in Git):
  - `turn` (36 cases, T=1000 ms): premature 0 (0.0%), missed 0/26 (0.0%), mean latency 791 ms; draft hits 23, mean start 500 ms, wasted requests 3. PASS.
  - `turn-glue` (42 cases): premature 0 (0.0%), missed 0/42 (0.0%); draft hits 0. PASS.
  - `bank` (bge-m3-q8, 20 cards, 51 cases, threshold 0.74): top1 94.9% (en 12/13, ru 12/13, uk 13/13), top3 100.0%, false 0/12 (0.0%); index 2496 ms, query 21 ms. PASS.
  - `filter-text`: 236/236 correct. PASS.
  - `exam-followup`: 48/48 correct. PASS.
  - `memory`: returns to topic 8/8, new topics with extra old 0/2. PASS.
  - `materials`: AC-05 found in top-4 23/24 (≥90%), unrelated with fragments 2/8 (≤3/8). PASS.
- Localization, secrets, `build-app.sh`, snapshots: not part of P-01 (run in P-05/P-08).

## Executor decisions
- Cut from `main`, not from the old COPILOT-20 chain (same reasoning as COPILOT-21/-23 v2). Intent copied unchanged; its Q1–Q4 answered by defaults in the spec.
- **Q4 cannot be done as written:** `ReviewComment` has no score (F-3). Replaced by session order among answered exchanges with a non-empty `better`, cap 10.
- Generation is a button, not automatic after the review (D1: nothing unasked; saves 2–3 free-quota calls and protects a following live session). Blocked while any session is live.
- The mock question stored in the record is the speech-recognised synthetic voice, not the text the model generated (F-2); no attempt to recover it, the owner edits before accepting.
- Phrasings: the carry-over call returns 1–2 same-language phrasings; the uk/ru/en preparation stays the owner's «Подготовить» (cards saved `prepared: false`) to avoid extra quota use.
- Source mark: card tag `mock:<date>` (the only field the writer preserves, F-6) with a badge in `QuestionsView` (F-10); facts/style as a dated block with `[mock:<session id>]` in the heading, extended per session, removable by hand.
- Duplicate check uses the existing matcher and `bankThreshold`; for a non-active target profile a temporary index is built (F-7). Without the embedding model proposals are shown as new with a notice.
- Style notes are capped at 5 and carry a warning: `<owner_instructions>` outrank style rules for every hint (F-8). Facts are capped at 8 × 300 characters because `stories.md` goes into every hint prompt whole.
- Number check is a digit-sequence rule against the answer, profile and question; placeholders from `ReviewPrompt.placeholders` block «Принять» until edited.
- Not verified (F-12): whether the mock re-ask after a pause creates a second exchange with the same question; covered by the in-batch dedupe anyway.
- PauseGate and hotkeys: no change (nothing here runs in a live session).

## Next step
P-02 (core model, selection, merge, writers) — standard tier (Sonnet 5.5 medium), in a new session. Branch `feat/copilot-20-mock-carryover-v2`; compare against the baseline above (Quick + Evals must stay equal).
