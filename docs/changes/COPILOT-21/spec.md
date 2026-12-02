# COPILOT-21: Spec

ID: COPILOT-21-spec · Status: **draft** · Version: 1 · Date: 2026-12-02
Links: [intent.md](intent.md), [plan.md](plan.md), [handoff.md](handoff.md)

## Starting point
Branch `feat/copilot-21-pause-all-v2` from `main` at 0dfced1 (COPILOT-22 and COPILOT-23 merged). The intent (D1–D9, Q1–Q3) was written on the
old branch `feat/copilot-21-pause-all` (cut before them) and is copied unchanged. Facts below were checked in the code of this commit.

| # | Fact | Where | Effect |
|---|---|---|---|
| F-1 | Pause is `ListeningController.togglePause` (`.listening` ↔ `.paused`, capture off) plus, in `App.togglePause`: `answers.cancel()`, `turns.stop()` on pause, `turns.start()` on resume. Without a live session it does nothing | `ListeningController.swift`, `App.swift` `togglePause` | base of the feature |
| F-2 | Pause has a hotkey (⌃⌥P) and a menu item; the overlay has no pause button. The overlay text «Пауза: ничего не слушаю и не отправляю.» exists | `PanelView.swift`, `MenuLayout.swift` | D7 adds a button |
| F-3 | `App.handle(HotkeyAction)` and `handle(MenuAction)` block only `.answerNow/.strongModel/.screenshot` in a test call; nothing blocks them when paused | `App.swift` | D2 needs one guard |
| F-4 | Model paths: `turns.forceTurn`, `turns.answerFiltered` (chat «Вопрос», voice question, phrase fallback), `answers.refine` (chat «Уточнить»), `answers.askStrongModel`, `takeScreenshot`, `answers.answerPhrase`, `answers.prefetch` (draft, stopped by `turns.stop`), owner-answer exchange, `Уточнение голосом` | `App.swift`, `AnswerController`, `TurnController` | D2 list; `.session` chat mode only adds a note (no model) |
| F-5 | Mock interview voice: `InterviewerController` serves a local page; Chrome plays the question audio (`state.current.audio == (stage == .speaking)`), the page polls `state`. The app cannot stop playback directly; it can change what `state` says | `InterviewerController.swift` | D3 goes through `state` |
| F-6 | `MicMutedInterval` (Codable, `apply/close/contains`) and `SessionRecord.micMutedIntervals` with review text exist (COPILOT-18) | `MicMutedInterval.swift`, `SessionStore.swift`, `SessionReview.swift` | D5 follows the same pattern |
| F-7 | While paused `callSpeaking` and `partialText` are reset; the transcriber is paused via `StreamingTranscriber.paused` | `ListeningController.swift` | D6 base |
| F-8 | COPILOT-23: voice question availability depends on the listening phase | `VoiceQuestionAvailability` | check Q1/paused combination in P-02 |

## Requirements
- **R-01 (D1, D7, D8)** Overlay button «Пауза» right before «Микрофон» (icon pause.fill ↔ play.fill, title «Пауза» ↔ «Продолжить»), hotkey ⌃⌥P unchanged, tooltip with the hotkey. Paused state: amber (`IC.amber`) button and the status line «Пауза». No reminders, no auto-resume. Hidden without a live session and during the test call (Q3).
- **R-02 (D2)** One pure function `PauseGate.allows(_ action:, paused:)` in Core lists the actions blocked while paused: answerNow, strongModel, screenshot, chat submit in modes question/refine, voice question, voice clarify, owner answer (⌃⌥A, starts the owner mic exchange), phrase click. `App.handle`, `chatSubmit`, the phrase callback and the buttons use it. Blocked buttons are disabled with tooltip «На паузе»; a blocked hotkey logs `pause_blocked action=…` (no text). Chat mode «Сессия» (a note, no model) stays allowed.
- **R-03 (D4)** At the moment of pause: `answers.cancel()` and `turns.stop()` (as now), plus cancel of a voice recording/decode, a screenshot in flight, voice-clarify disarm (Q1); hints already shown stay.
- **R-04 (D3)** In a mock interview pausing makes `state` report `paused: true`, `audio: false`; the page stops playback at once and shows «Пауза»; the generation task of the next question is cancelled; no new question is requested until resume. Resume re-asks the interrupted question from its start (or requests the next one if none was in flight).
- **R-05 (D5)** `PausedInterval` (Core, same shape as `MicMutedInterval`) stored as `SessionRecord.pausedIntervals` (decodeIfPresent, default `[]`; old records load). Opened on pause, closed on resume or at session end. The review shows «Пауза 12:03–12:05» and does not report missing answers or silence inside an interval. No text or audio is stored.
- **R-06 (D6)** Resume starts clean: detector reset, `callSpeaking` false, no pending question from before the pause; only audio after the resume is heard.
- **R-07 (D9)** Every session starts unpaused; the state is not persisted. A session end while paused closes the interval.
- **R-08 (Q2)** «Микрофон выкл.» is unchanged by a pause or resume.
- **R-09** No request to any provider leaves while paused: test with a fake provider chain that counts calls across every path of R-02 (injected-gate level in Core; app-target paths by review).
- **R-10** Strings Russian in code as one literal, English lines added, `check-localization.sh` PASS; Reduce Motion respected; VoiceOver labels on the button; no new dependency; log lines carry no text.

## Acceptance criteria
| AC | Req | Criterion | Evidence |
|---|---|---|---|
| AC-01 | R-01 | Button exists, order, states, hidden without session/test call | UI snapshots (viewed), review |
| AC-02 | R-02 | `PauseGate` blocks exactly the listed actions when paused and none when not | `PauseGateTests` |
| AC-03 | R-02, R-09 | No provider request on any listed path while paused | `PauseGateTests` + fake chain, review of `App` guards |
| AC-04 | R-03 | Pause cancels generation, recording, decode, screenshot; shown hints stay | review, H-1 |
| AC-05 | R-04 | Mock interview: `state` while paused has `audio=false`, `paused=true`; no question requested | test of the state encoding if separable, review, H-1 |
| AC-06 | R-05 | `PausedInterval` apply/close/contains; record round-trips; old record loads; review text shows the interval | `PausedIntervalTests`, `SessionReview` tests |
| AC-07 | R-06, R-07, R-08 | Clean resume, unpaused start, mic-off state kept | review, H-1 |
| AC-08 | R-10 | Localization, secrets, Reduce Motion | scripts, review |
| AC-09 | — | Existing behaviour unchanged: evals equal to the P-01 baseline | `scripts/run-evals.sh` |
| AC-10 | — | Full check passes | full command |
| AC-11 | all | Owner live check H-1 | owner |
