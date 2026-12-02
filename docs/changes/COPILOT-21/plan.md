# COPILOT-21: Plan

ID: COPILOT-21-plan · Status: **draft** · Date: 2026-12-02
Links: [intent.md](intent.md) · [spec.md](spec.md) · [handoff.md](handoff.md)

Branch `feat/copilot-21-pause-all-v2` (from `main` at 0dfced1). Commit after every step; no push. After every step update `handoff.md`.
Commands that cannot run are written NOT RUN with the reason.

## Checks
| Name | Command |
|---|---|
| Quick | `swift build && swift test` |
| Evals | `scripts/run-evals.sh` (equal to P-01) |
| UI snapshots | `dist/InterviewCopilot.app/Contents/MacOS/InterviewCopilot --ui-snapshots <dir>` |
| Localization, secrets | `scripts/check-localization.sh` · `scripts/secret-scan.sh` |
| Full | `swift test && scripts/run-evals.sh && scripts/secret-scan.sh && scripts/check-localization.sh && scripts/build-app.sh` |

## Steps
| Step | What | Req | Check |
|---|---|---|---|
| P-01 | Baseline: quick check, evals; record test count and `turn`/`turn-glue` numbers | — | Quick, Evals |
| P-02 | **Core.** `PauseGate`, `PausedInterval`, `SessionRecord.pausedIntervals`, review text; tests `PauseGateTests`, `PausedIntervalTests`, review test; check `VoiceQuestionAvailability` with the paused phase | R-02, R-05 | Quick; Evals equal |
| P-03 | **App wiring.** Guards in `App.handle` (hotkey and menu), `chatSubmit`, phrase callback; pause cancels recording/decode/screenshot and disarms voice clarify; interval open/close in `SessionController`; clean resume; session end closes the interval | R-02, R-03, R-05, R-06, R-07, R-08, R-09 | Quick; review against R-03…R-09 |
| P-04 | **Mock interviewer.** `paused` in `state`, `audio` false while paused, page stops and shows «Пауза»; generation cancelled; resume re-asks | R-04 | Quick; review |
| P-05 | **UI.** Overlay button, disabled states with tooltip, status line, VoiceOver, strings + English; snapshots (paused/unpaused, light copy not needed: overlay is dark) | R-01, R-10 | Quick; Localization, secrets; snapshots viewed |
| P-06 | **Docs.** ARCHITECTURE (pause paragraph, task row), AGENTS (glossary, log events), CLAUDE.md latest task | R-10 | Quick; Localization |
| P-07 | Independent review of the diff (fresh subagent per `relay-review`; focus: any model path left open while paused, a stale task writing after resume, interval left open); fix findings; full check | all | Full |
| **H-1** | Owner live check (below) | AC-04, 05, 07, 11 | owner's answer |
| P-08 | Apply H-1 findings; full check; AC table; unverified list | all | Full |
| **H-2** | Owner acceptance; push only if allowed | — | owner |

Tiers: P-01 light; P-02…P-06 standard; P-07 review standard (strong only if the diff is large); P-08 standard. P-03 may be raised to strong
only for a named concurrency reason found in P-02.

**H-0 — owner review of spec and plan.** Defaults chosen: (1) pause disarms voice clarify (Q1); (2) mic-off kept across pause (Q2);
(3) button hidden in a test call (Q3); (4) resume in a mock interview re-asks the interrupted question from its start; (5) chat mode
«Сессия» (a note, no model) stays allowed while paused.

## H-1 — owner live check
Signed app, live session on a call:
1. Click the overlay «Пауза» (and ⌃⌥P): the button turns amber, status «Пауза», hints on screen stay.
2. While paused: ⌃⌥↩, ⌃⌥S, chat «Вопрос»/«Уточнить», «Сильная модель», ⌃⌥V, a phrase click → nothing is sent, buttons are disabled.
3. Pause during a streaming hint → the stream stops.
4. Resume → the interviewer's next question gives a hint; what was said during the pause does not.
5. Mock interview: pause mid-question → the voice stops at once; resume → the question repeats.
6. Mic off + pause + resume → mic stays off.
7. End the session and open the review → «Пауза hh:mm–hh:mm» is shown, no «missing answer» for that time.
