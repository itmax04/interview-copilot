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
| P-02 | DONE. Core model, selection, merge, writers (standard tier). `Review/Carryover.swift` (proposal/state model, `CarryoverRules`, `SessionCarryover` state machine, `CarryoverSelection`, `CarryoverMerge`), `Review/CarryoverWriter.swift`, `ProfileLibrary.writeQuestions(_:of:)`, `SessionRecord.carryover` (`try?` decode). No UI, no model calls, no app-target change. 7 English strings added | commit adding this row (see `git log`) | Quick: `swift build` PASS; `swift test` PASS (683 tests in 110 suites = 644 baseline + 39 new: `CarryoverTests` 23, `CarryoverWriterTests` 16; one run, 12.5 s; no flake reproduced). Evals: `scripts/run-evals.sh` PASS, every line equal to the P-01 baseline (turn 36 cases premature 0 missed 0/26 mean 791 ms, draft hits 23; turn-glue 42; bank top1 94.9% top3 100% false 0/12; filter-text 236/236; exam-followup 48/48; memory 8/8 and 0/2; materials 23/24 and 2/8). Localization: `scripts/check-localization.sh` PASS (884 keys, 0 missing, 0 format mismatches). Secrets scan, `build-app.sh`, snapshots: not part of P-02 (NOT RUN) |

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
- **P-02 decisions.**
  - Proposal edits are tracked as `fields` vs `original`; `isEdited` decides the new card status (`approved` unedited, `own` edited, R-11). `needsEdit` is recomputed on every edit through `CarryoverRules.needsEdit` (placeholders in any used field, bank answer outside 20…1200 characters); P-03's validator must use the same function.
  - «Добавить формулировки» ignores answer-only flags (length, placeholders in the answer) because the answer is not written, but still refuses placeholders in the phrasings. «Заменить ответ» and a new card follow `needsEdit`. A merge proposal never offers «new card» (no silent duplicate); `allowedActions` encodes this, and `SessionCarryover.canAccept` is the single accept guard for the UI and the controller.
  - `SessionCarryover.markAccepted` runs only after a successful write and re-checks `canAccept`; a failed write calls `markFailed` (stays pending with the error text). Accepted items are final (no restore, no edit); rejected can be restored.
  - `CarryoverMerge.resolve` builds the index only over cards that have an answer (as the live matcher does), embeds the first question of each pending bank proposal, drops in-batch duplicates at the same threshold (kept = earliest), and returns `unavailable` when there is no builder or the embedder throws (all new + notice). `retarget` applies the merges to pending bank proposals only and ignores `duplicates` (in-batch dedupe does not depend on the target profile).
  - Writer reads the CURRENT file, parses it, changes one thing, writes via `QuestionBankWriter` — so, as in the Profile window, comments and unknown keys in `questions.yaml` are not preserved (existing behaviour of the writer; cards, tags, status, prepared are). An unparsable file → `Failure.unparsable`, nothing written. A missing `questions.yaml` is treated as an empty bank. `ProfileLibrary.writeQuestions` refuses a profile whose folder is gone (never recreates a deleted profile).
  - Idempotency: a second «new card» with the same tag, first question and answer is `unchanged`; a second fact line (case/dash/space-insensitive) in the same session block is `unchanged`; the block is found by the `[mock:<session id>]` marker in a `## Из ИИ-собеседования …` heading and extends until the next `#` heading, so text the owner wrote below it stays intact. The block heading is a data constant (not a localized string) so the owner can find it in both UI languages.
  - Tag and block date = the session's start date (`CarryoverWriter.Source`), not the acceptance date.
  - **For P-04 (named risk):** `CarryoverWriter.apply` does read-modify-write of `questions.yaml` outside any lock shared with the Profile window's own save of the same file (`ProfileLibrary`'s lock covers only each write). The controller must run apply on one serial path and, for the active profile, reload `BankController` right after; it is the concurrency reason that may raise P-04 to strong.
  - Not built in P-02 (belongs to P-03/P-04): the generation step planner (AC-09 evidence names it in Core; it lands with the prompt in P-03), the `matchCards` temporary-index plumbing, logs.
- PauseGate and hotkeys: no change (nothing here runs in a live session).

## Next step
P-03 (core generation prompt, tolerant parser, validator, accept guard) — standard tier (Sonnet 5.5 medium), in a new session. Branch `feat/copilot-20-mock-carryover-v2`; Quick + Evals must stay equal to the baseline above. Reuse from P-02: `CarryoverRules` (caps, `placeholders`, `hasPlaceholder`, `needsEdit` — the validator must call these, not duplicate them), `CarryoverProposal(id:kind:exchangeID:fields:)`, `CarryoverSelection.candidates/batches`.
