# COPILOT-21: Handoff

Branch: `feat/copilot-21-pause-all-v2` (from `main` at 0dfced1, after COPILOT-22 and COPILOT-23) · Links: [intent.md](intent.md), [spec.md](spec.md), [plan.md](plan.md)
The first attempt `feat/copilot-21-pause-all` (intent only, cut before 22 and 23) is left untouched.

## Status
Intent (2026-11-30) copied unchanged. Spec and plan written against current `main` (2026-12-02), status draft. No code changed. Not pushed. H-0 accepted by the owner on 2026-12-02 («Принимаю»): the five defaults stand. P-01 DONE. P-02 DONE (Core only). P-03 DONE (app wiring). P-04 DONE (mock interviewer).

## Steps
| Step | What | Commit | Checks |
|---|---|---|---|
| Intent | `intent.md` copied from the old branch unchanged | see `git log` | Docs only |
| Spec + plan | `spec.md` (F-1…F-8, R-01…R-10, AC-01…AC-11), `plan.md` (P-01…P-08, H-0, H-1, H-2) | see `git log` | Docs only: build, tests, evals NOT RUN |
| P-01 | Baseline on `main` 0dfced1, no code change | this commit | `swift build` PASS; `swift test`: first run 2 failures (timing: `QuestionRedecoder` suite, «a speculative draft does not wait for Whisper» — the known load-sensitive tests), rerun PASS (631 tests, 106 suites); `run-evals.sh` PASS, numbers below |
| P-02 | Core: `PauseGate` (`Action`, `allows`, `action(for: HotkeyAction)`), `PausedInterval`, `SessionRecord.pausedIntervals` (old files load), `TimelineEntry.Speaker.paused` + review line «the app was paused until …», `PauseTests` (+8). `VoiceQuestionAvailability` already gives `.disabled` when not listening (paused) — covered by a test, no code change. `App` and history window not touched (P-03/P-05) | this commit | `swift build` PASS; `swift test` PASS (639 = 631 + 8; first run had the known load-timing failure of «a speculative draft does not wait for Whisper», 0.79 s vs < 0.7 s, rerun PASS); `run-evals.sh` PASS, equal to P-01; localization PASS (0 missing) |
| P-03 | App wiring: `pauseAllows` guard (logs `pause_blocked action=…`, no text) in `handle(HotkeyAction)` (via `PauseGate.action(for:)`), `handle(MenuAction)` (answerNow, screenshot, ownerAnswer), `chatSubmit` (question/refine blocked, chat stays open; session note allowed), phrase click, `onAnswerFiltered`, `onAnswerNow`, quick refine chips, retry, and inside `toggleVoiceQuestion/Clarify/OwnerAnswering/takeScreenshot` (covers buttons). Pause: `answers.cancel`, `turns.stop` (cancels voice recording/decode, resets detector), screenshot task cancelled (also re-checked after each await), voice clarify disarmed (Q1). `SessionController.pauseChanged` opens/closes `PausedInterval`; `finish()` closes it. Resume: `turns.start()` on reset detector, `callSpeaking` false (existing); mic-off untouched | this commit | `swift build` PASS; `swift test` PASS (639, first run); `run-evals.sh` PASS (all lines PASS, same as P-01); localization PASS (0 missing). Not unit-tested: App-target guards (app target has no test hooks) — review in P-07, live check H-1 |
| P-04 | Mock interviewer. Core `InterviewerPause` (`audioPlays`, `resumeAction`, `Flags`), `AnswerCapture.restartSilence`. `InterviewerController.pauseChanged()` (called from `App.togglePause`): `state.paused`, `current.audio` false while paused, generation/TTS task cancelled (`generationInterrupted`), `nextQuestion` does not start on pause; tick frozen while paused (no trial timeout, no answer auto-finish, no 90 s close from silence of the page is kept first); POST `start/replay/ended/answered/retry` → 409 while paused. Resume: interrupted request is re-sent, speaking question gets a fresh `TestCallTrial` (re-asked from its start), answering restarts the silence timer. Page: `paused` → audio paused and rewound, `played` reset so it replays on resume, phase «Пауза», buttons disabled. `en.json` + `Localizable.strings` lines added | this commit | `swift build` PASS; `swift test` PASS (643 = 639 + 4; no flake this time); `run-evals.sh` PASS (0 FAIL, same as P-01); localization PASS (0 missing). Page JS not run in a browser; controller not unit-tested (app target): review P-07, live check H-1 step 5 |

## P-01 baseline (reference for AC-09)
`turn` (36 cases, T = 1000 ms): premature 0, missed 0/26, mean latency 791 ms; drafts hits 23, wasted 3. `turn-glue` (42): premature 0, missed 0/42. `bank` 51 cases top1 94.9 %, top3 100 %, false 0/12; `filter-text` 236/236; `exam-followup` 48/48; `memory` 8/8, 0/2; `materials` 23/24, 2/8. All PASS. Test count: 631.

## Executor decisions
- Cut from `main`, not from the old COPILOT-20 chain (same reasoning as COPILOT-23 v2).
- Q1–Q3 intent defaults kept; extra defaults for H-0: resume re-asks the interrupted mock question; chat mode «Сессия» stays allowed.
- P-02: `ownerAnswer` (⌃⌥A) added to the gate list and to spec R-02: it starts the owner-mic exchange, which is a model path. `SessionHistoryWindow` shows `.micOff` specially; `.paused` needs its own label in P-05 (it falls through to the generic row until then).
- Paused intervals follow the `MicMutedInterval` pattern (F-6); mock interviewer is silenced through its `state` poll, since the app does not control Chrome's playback (F-5).

- P-04: the 90 s page-contact timeout still runs while paused (the page keeps polling, so it does not fire). Resume in `answering` restarts the silence timer instead of finishing the answer at once. Status text on the page stays the existing «Слушание на паузе…» message; the button wording is P-05.
- P-03: blocked chat submit keeps the chat open (text not lost). Retry of a failed answer is treated as a model path (blocked on pause). `pauseAllows` reads `listening.phase == .paused` as the single source of truth.

## Next step
P-05 — UI: overlay button, disabled states with tooltip, status line, VoiceOver, strings + English, snapshots (plan.md).
