# COPILOT-21: Handoff

Branch: `feat/copilot-21-pause-all` (from `feat/copilot-20-mock-carryover` at 07853e6) · Links: [intent.md](intent.md)

## Status
Intent drafted (2026-11-30) from the owner brainstorm; decisions D1–D9 recorded; Q1–Q3 open with executor defaults.

## Steps
| Step | What | Commit | Checks |
|---|---|---|---|
| Intent | `intent.md` written; CLAUDE.md points to COPILOT-21 | see `git log` | Docs only: build/tests NOT RUN |

## Executor decisions
- Branch name `feat/copilot-21-pause-all`.
- Branched from COPILOT-20 (intent only, Q1–Q4 still open there); COPILOT-19 still waits at H-1. COPILOT-21 does not depend on
  either.

## Next step
The owner reviews the intent and accepts the Q1–Q3 defaults or changes them; then write `spec.md` with acceptance criteria
(including a test that no provider request leaves while paused) and `plan.md` with H-checkpoints.
