# COPILOT-21: Intent — one overlay button that silences all sound and stops the model completely

ID: COPILOT-21-intent · Status: **draft** (owner decisions D1–D9 of 2026-11-30) · Version: 1 · Date: 2026-11-30 · Owner: itmax04
Links: spec.md (next), plan.md (next), [handoff.md](handoff.md)

## Problem
During a session the owner wants one button that makes Copilot stop hearing anything and stop producing anything: no call
audio, no microphone, no model output, until the same button is pressed again.

The app already has two related controls, and neither is enough:
- **«Пауза»** (⌃⌥P, menu bar; COPILOT-01 S-08; `App.togglePause`, `ListeningController.togglePause`): stops call and
  microphone capture, cancels the hint being generated (`answers.cancel()`) and stops turn detection (`turns.stop()`). Gaps:
  1. it has no overlay button, only the menu bar item and the hotkey;
  2. while paused, manual actions still reach the model: screenshot, chat, «Сильная модель», «Ответить сейчас»
     (`App.handle`, `takeScreenshot`, `toggleChat`, `answers.askStrongModel`, `turns.forceTurn`), although the overlay says
     «Пауза: ничего не слушаю и не отправляю»;
  3. in a mock interview the model interviewer (`InterviewerController`) is not silenced by it.
- **«Микрофон выкл.»** (⇧⌘M, COPILOT-18 D2–D7): ignores only the owner's microphone; the call is still heard.

## Decisions (brainstorm, 2026-11-30)
- **D1** Extend the existing «Пауза» instead of adding a new mode. No third mute state next to «Пауза» and «Микрофон выкл.».
- **D2** While paused, nothing reaches any model: automatic hints, «Ответить сейчас», screenshot, chat and «Сильная модель» are
  blocked; their buttons and hotkeys are visibly disabled. The overlay text «ничего не слушаю и не отправляю» becomes true.
- **D3** In a mock interview, pausing stops the interviewer's voice immediately (mid-word) and it asks nothing until resumed.
- **D4** At the moment of pausing: the generation in progress is cancelled; hints already shown stay on screen.
- **D5** Audio during the pause is not captured or recognised. Session history and review get a mark of the paused interval
  (for example «Пауза 12:03–12:05»), so the review does not read it as silence or a missing answer.
- **D6** Resuming starts clean: only audio after the resume is heard; nothing tries to answer what was said during the pause.
  A missed question can be asked in the chat.
- **D7** An overlay toolbar button «Пауза» placed right before «Микрофон»; the hotkey stays ⌃⌥P.
- **D8** Indicator only: a clear paused state on the button and the status line; no reminders, no auto-resume.
- **D9** Every session starts unpaused; the state is not remembered between sessions.

## Desired outcome
- One click (or ⌃⌥P) during a live session or a mock interview silences Copilot completely, and one more click brings it back.
- While paused no request goes to any provider; this is covered by tests.
- The review and history show the paused intervals.

## Scope
In: the overlay button and its states (D7, D8); blocking every model path while paused (D2); the mock interviewer (D3);
cancel-on-pause behaviour (D4); history/review marks (D5); clean resume (D6); session start state (D9); interaction with
«Микрофон выкл.», «Уточнение голосом», the test call and the menu bar item (checked in the spec).
Out: changing the system or Meet mute, new hotkeys, cloud features, pushing anything, touching system security settings.

## Open for the spec (executor defaults)
- **Q1** While paused, does «Уточнение голосом» (⇧⌘U) disarm? Default: yes, pausing disarms it and the button is disabled.
- **Q2** «Микрофон выкл.» state across a pause: Default: kept as it was; resuming restores it unchanged.
- **Q3** Test call: Default: the overlay button is hidden during the test call, as for «Микрофон».
