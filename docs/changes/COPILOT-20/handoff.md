# COPILOT-20: Handoff

Branch: `feat/copilot-20-mock-carryover-v2` (from `main` at 3122efd, after COPILOT-22, -23 and -21) · Links: [intent.md](intent.md), [spec.md](spec.md), [plan.md](plan.md)
The first attempt `feat/copilot-20-mock-carryover` (intent only, cut from the COPILOT-19 tip) is left untouched.

## Status
Intent (2025-11-25) kept unchanged. Spec and plan written against current `main` (2026-12-02), status draft. No code changed. Not pushed.
**Stopped at H-0:** the owner reviews the six defaults in `plan.md` (they close Q1–Q4 of the intent).

## Steps
| Step | What | Commit | Checks |
|---|---|---|---|
| Intent | `intent.md` (D1; Q1–Q4 open) | on `main` | Docs only |
| Spec + plan | `spec.md` (F-1…F-15, R-01…R-17, AC-01…AC-15), `plan.md` (P-01…P-08, H-0, H-1, H-2) | see `git log` | Docs only: build, tests, evals NOT RUN |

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
H-0: the owner accepts or changes the defaults. Then P-01 (baseline, light tier) in a new session — standard tier from P-02.
