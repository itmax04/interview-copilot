# COPILOT-21: Handoff

Branch: `feat/copilot-21-pause-all-v2` (from `main` at 0dfced1, after COPILOT-22 and COPILOT-23) · Links: [intent.md](intent.md), [spec.md](spec.md), [plan.md](plan.md)
The first attempt `feat/copilot-21-pause-all` (intent only, cut before 22 and 23) is left untouched.

## Status
Intent (2026-11-30) copied unchanged. Spec and plan written against current `main` (2026-12-02), status draft. No code changed. Not pushed. H-0 accepted by the owner on 2026-12-02 («Принимаю»): the five defaults stand. P-01 DONE. P-02 DONE (Core only).

## Steps
| Step | What | Commit | Checks |
|---|---|---|---|
| Intent | `intent.md` copied from the old branch unchanged | see `git log` | Docs only |
| Spec + plan | `spec.md` (F-1…F-8, R-01…R-10, AC-01…AC-11), `plan.md` (P-01…P-08, H-0, H-1, H-2) | see `git log` | Docs only: build, tests, evals NOT RUN |
| P-01 | Baseline on `main` 0dfced1, no code change | this commit | `swift build` PASS; `swift test`: first run 2 failures (timing: `QuestionRedecoder` suite, «a speculative draft does not wait for Whisper» — the known load-sensitive tests), rerun PASS (631 tests, 106 suites); `run-evals.sh` PASS, numbers below |
| P-02 | Core: `PauseGate` (`Action`, `allows`, `action(for: HotkeyAction)`), `PausedInterval`, `SessionRecord.pausedIntervals` (old files load), `TimelineEntry.Speaker.paused` + review line «the app was paused until …», `PauseTests` (+8). `VoiceQuestionAvailability` already gives `.disabled` when not listening (paused) — covered by a test, no code change. `App` and history window not touched (P-03/P-05) | this commit | `swift build` PASS; `swift test` PASS (639 = 631 + 8; first run had the known load-timing failure of «a speculative draft does not wait for Whisper», 0.79 s vs < 0.7 s, rerun PASS); `run-evals.sh` PASS, equal to P-01; localization PASS (0 missing) |

## P-01 baseline (reference for AC-09)
`turn` (36 cases, T = 1000 ms): premature 0, missed 0/26, mean latency 791 ms; drafts hits 23, wasted 3. `turn-glue` (42): premature 0, missed 0/42. `bank` 51 cases top1 94.9 %, top3 100 %, false 0/12; `filter-text` 236/236; `exam-followup` 48/48; `memory` 8/8, 0/2; `materials` 23/24, 2/8. All PASS. Test count: 631.

## Executor decisions
- Cut from `main`, not from the old COPILOT-20 chain (same reasoning as COPILOT-23 v2).
- Q1–Q3 intent defaults kept; extra defaults for H-0: resume re-asks the interrupted mock question; chat mode «Сессия» stays allowed.
- P-02: `ownerAnswer` (⌃⌥A) added to the gate list and to spec R-02: it starts the owner-mic exchange, which is a model path. `SessionHistoryWindow` shows `.micOff` specially; `.paused` needs its own label in P-05 (it falls through to the generic row until then).
- Paused intervals follow the `MicMutedInterval` pattern (F-6); mock interviewer is silenced through its `state` poll, since the app does not control Chrome's playback (F-5).

## Next step
P-03 — app wiring: guards in `App.handle` (hotkey and menu), `chatSubmit`, phrase callback; pause cancels recording/decode/screenshot and disarms voice clarify; interval open/close in `SessionController`; clean resume (plan.md).
