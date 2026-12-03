# COPILOT-26: Intent — one key answers the question; manual mode by default

ID: COPILOT-26-intent · Status: **draft** (owner decisions D1–D10 of 2026-12-03) · Version: 1 · Date: 2026-12-03 · Owner: itmax04
Links: spec.md (next), plan.md (next), [handoff.md](handoff.md), [COPILOT-21 intent](../COPILOT-21/intent.md),
[COPILOT-22 intent](../COPILOT-22/intent.md), [COPILOT-23 intent](../COPILOT-23/intent.md)

## Problem
The owner reports that the model "takes in every word of the interviewer and does not know when to stop and answer", so they
have to control it by hand. The owner first asked for a button that silences all system audio (call + microphone). That button
already exists: «Пауза» (⌃⌥P, COPILOT-21, in `main`). It does not fix the problem, because it needs two presses per question
and nothing is heard while it is on.

Symptoms the owner still sees on the current `main` (all modes: live call, mock interview, exam):
1. **Starts early**: the hint starts mid-question while the interviewer is still talking.
2. **Answers everything**: preamble, a story about the company and the question become one answer.
3. **Answers small talk**: «ок, спасибо», other participants.

The automatic turn detection (`TurnDetector`: pause T = 1000 ms, 600 ms after «?») and the COPILOT-22 question extraction did not
remove these symptoms. A manual mode exists (session switch «Автоответ на вопросы» off + ⌃⌥↩ «Ответить сейчас»: the detector
collects everything since the last turn, the press fires it), but the owner did not know about it: it is off by default, the
hotkey is a chord and the overlay does not show it.

## Decisions (brainstorm, 2026-12-03)
- **D1** Accuracy beats speed: a hint 1–2 s later on the whole question is better than an early hint on half of it.
- **D2** Direction: "one press per question". No new mute mode; the owner presses one key when the question is over.
- **D3** The key is a single key, not a chord (for example right ⌥ or an F-key); the spec picks it and checks it against
  Meet, Zoom, Chrome and macOS shortcuts. The overlay also gets a visible «Ответить» button for it.
- **D4** Pressed while the interviewer is still talking: wait for the end of the current phrase, show «Жду конца фразы…» on the
  button, then answer.
- **D5** Manual mode is the default for a new session in every mode; the «Автоответ на вопросы» switch stays in the session
  wizard and the overlay.
- **D6** What goes to the model on a press: everything the interviewer said since the previous press (previous answer); the
  model picks out the question from it (COPILOT-22 D1, «Не вопрос» for small talk).
- **D7** Before the press the overlay shows the collected text as a «Слышу: …» line (last words of the interviewer), so the
  owner sees what will be sent.
- **D8** Safety net in manual mode: an explicit question (the phrase ends with «?») followed by about 2 s of interviewer silence
  is answered automatically, as if the key was pressed. Other pauses never trigger an answer in manual mode.
- **D9** «Пауза» (⌃⌥P) stays as it is; the new button goes next to it.
- **D10** Work starts now (no trial of the existing manual mode first); a live check at the end.

## Desired outcome
- In a default session no hint appears until the owner presses the key, except for an explicit «?» question after ~2 s of
  silence.
- One press gives one hint on the question asked since the previous press, not on the preamble or small talk.
- A press during the interviewer's phrase waits for its end.
- Checked by tests, evals (`copilot-eval turn`) and one live check by the owner.

## Scope
In: the single-key hotkey and the overlay «Ответить» button with its states (D3, D4); manual mode as the default (D5); the
text window since the previous press (D6); the «Слышу: …» line (D7); the explicit-question safety net with its own wait (D8);
interaction with «Пауза», «Микрофон выкл.», «Голосовой ввод», «Уточнение голосом», the mock interviewer and the exam mode
(checked in the spec); history, review and help text.
Out: a new mute mode; changing the automatic mode's thresholds; an LLM end-of-turn judge; hold-to-talk; cloud features;
pushing anything; system security settings.

## Open for the spec (executor defaults)
- **Q1** Which single key: default — right ⌥ tapped alone (no other key in between), with a settings fallback to an F-key if a
  conflict is found; the existing ⌃⌥↩ keeps working.
- **Q2** A press while a hint is already being generated for the same text: default — ignored; with new text since the press —
  the new question becomes a new hint.
- **Q3** Exam mode (COPILOT-24/25) and the mock interview: default — the same manual default; the spec checks that the mock
  interviewer's own turn-taking is not affected.
- **Q4** Existing sessions with a saved «Автоответ» choice: default — the new default applies to new sessions only; a saved
  `lastSessionConfig` is not rewritten.
