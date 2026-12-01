# COPILOT-23: Intent — manual question tools: voice input of the interviewer (Gemini-style) and click a phrase to answer it

ID: COPILOT-23-intent · Status: **draft** (owner decisions D1–D9 of 2026-11-30) · Version: 1 · Date: 2026-11-30 · Owner: itmax04
Links: spec.md (next), plan.md (next), [handoff.md](handoff.md), [COPILOT-22 intent](../COPILOT-22/intent.md)

## Problem
The automatic turn detection decides on its own where a question starts and ends (see COPILOT-22: too long, cut off, hints on
non-questions). COPILOT-22 improves the automatic side; the owner also wants to take control by hand when it matters:
1. say in advance "this is the question": record the interviewer's voice, turn it into text and get an answer to exactly that;
2. correct afterwards: when a hint answers the wrong thing, point at the phrase that was the question.

Today the only manual tools are «Ответить сейчас» (⌃⌥↩, answers what the detector has collected), the «Auto Generate» switch
(turns only by hand) and the typed chat.

## Reference
The owner's example is Gemini's voice input (screenshots shared in the chat on 2026-11-30, not stored in the repository): a mic
button with a hotkey in the tooltip («Начать голосовой ввод (⌘⇧D)»); while recording, the input field shows a live level strip,
a ■ stop button and a ↑ send button. The style source stays Apple HIG plus the COPILOT-09 references (`IC`/`ICDark`); Gemini is a
behaviour reference only.

## Decisions (brainstorm, 2026-11-30)
- **D1** A separate «Голосовой ввод» mode in the overlay chat field: a mic button with a global hotkey; pressing it starts
  recording and opens the chat field if it is closed.
- **D2** Only the interviewer is recorded (call audio); the owner's microphone never goes into this text.
- **D3** Recording starts from the beginning of the call phrase that is sounding at the moment of the press (the app already
  listens to the call, so the start of the question is not lost); if the call is silent, from the next phrase.
- **D4** While recording, the field shows a live level strip and two buttons, as in Gemini: **■** stops and puts the recognised text
  into the chat field to edit, then the owner sends it (↑ or Return); **↑** stops and builds the answer at once.
- **D5** While recording, automatic hints wait: the turn detector does not end the question on a pause and no automatic hint starts.
  Recording stops by itself after 60 s (text goes into the field, as with ■).
- **D6** The answer is a normal hint for a new question in the history, memory and review (the recorded text is the question).
- **D7** Click on a call phrase in the transcript builds a new hint from that phrase only; it becomes the next version of the
  current question (arrows), as voice clarification does. One phrase per click; no multi-select.
- **D8** Order: after COPILOT-22, before COPILOT-21.
- **D9** The earlier idea «Начало вопроса» + «Ответить» (two presses) is replaced by D1–D5.

## Scope
In: the mic button, hotkey, recording state and level strip in the chat field (D1, D4); call-only capture from the start of the
current phrase (D2, D3); pausing automatic hints while recording (D5); history/review (D6); clickable call phrases (D7);
interaction with «Пауза», «Микрофон выкл.», «Уточнить», Auto Generate and the mock interview (checked in the spec).
Out: dictating with the owner's own microphone, multi-phrase selection, cloud speech recognition, pushing anything.

## Open for the spec (executor defaults)
- **Q1** Hotkey: default — a free global combination chosen in the spec and checked against Meet/Chrome/macOS shortcuts
  (Gemini's ⌘⇧D is Chrome's "bookmark all tabs", so it is not taken as is).
- **Q2** Recognition: default — the same whole-segment Parakeet re-decode used for turns (`QuestionRedecoder`), so the text matches
  automatic turns in quality.
- **Q3** In a mock interview and the test call the mic button is hidden (the interviewer there is the app itself).
