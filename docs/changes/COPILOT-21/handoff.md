# COPILOT-21: Handoff

Branch: `feat/copilot-21-pause-all-v2` (from `main` at 0dfced1, after COPILOT-22 and COPILOT-23) · Links: [intent.md](intent.md), [spec.md](spec.md), [plan.md](plan.md)
The first attempt `feat/copilot-21-pause-all` (intent only, cut before 22 and 23) is left untouched.

## Status
Intent (2026-11-30) copied unchanged. Spec and plan written against current `main` (2026-12-02), status draft. No code changed. Not pushed.

## Steps
| Step | What | Commit | Checks |
|---|---|---|---|
| Intent | `intent.md` copied from the old branch unchanged | see `git log` | Docs only |
| Spec + plan | `spec.md` (F-1…F-8, R-01…R-10, AC-01…AC-11), `plan.md` (P-01…P-08, H-0, H-1, H-2) | see `git log` | Docs only: build, tests, evals NOT RUN |

## Executor decisions
- Cut from `main`, not from the old COPILOT-20 chain (same reasoning as COPILOT-23 v2).
- Q1–Q3 intent defaults kept; extra defaults for H-0: resume re-asks the interrupted mock question; chat mode «Сессия» stays allowed.
- Paused intervals follow the `MicMutedInterval` pattern (F-6); mock interviewer is silenced through its `state` poll, since the app does not control Chrome's playback (F-5).

## Next step
H-0 — the owner reads spec and plan and answers only what should change (the five defaults in plan.md). Then P-01.
