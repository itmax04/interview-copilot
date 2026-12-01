# COPILOT-22: Intent — the hint answers the actual question, not everything that was heard

ID: COPILOT-22-intent · Status: **draft** (owner decisions D1–D4 of 2026-11-30) · Version: 1 · Date: 2026-11-30 · Owner: itmax04
Links: spec.md (next), plan.md (next), [handoff.md](handoff.md)

## Problem
The owner reports that the model "does not know where to stop": it takes in everything it hears. Symptoms the owner has seen
(brainstorm, 2026-11-30):
1. **Question too long.** Several phrases (a preamble, a story about the company, then the question) become one turn, and the
   hint answers all of it at once.
2. **Hints on non-questions.** Small talk, other participants, «ок, спасибо» get a hint.
3. **Question cut off.** The interviewer pauses to think for about a second, the turn ends (`TurnDetector`: pause T = 1000 ms,
   600 ms after «?», T + 1300 ms after a phrase that ends on a comma or a function word), and the hint starts on half a question.
   Once the turn has ended, the continuation becomes a separate turn.

Today the hint already starts with the «❓ …» line (COPILOT-15 R-10, `PromptBuilder.understoodLineRule`), but that line only
restates the whole utterance; and the model may answer `noAnswerMarker`, which shows «Не вопрос · ответить вручную».

This task covers the automatic side. The manual tools the owner also chose (click a phrase, «Начало вопроса») are COPILOT-23.

## Decisions (brainstorm, 2026-11-30)
- **D1** Pick out the question in the same hint request: the «❓» line names the question the interviewer actually asked, taken
  from the turn without the preamble, and the hint answers only that question. No extra request, no added latency or tokens.
- **D2** Non-questions are handled through D1: when the turn contains no question, the model replies `noAnswerMarker` and the
  overlay shows «Не вопрос · ответить вручную». No local word filter.
- **D3** A cut-off question is glued: when the interviewer continues shortly after the turn ended, the continuation joins the same
  question and the hint is rebuilt for the whole question. The time to the first hint does not change.
- **D4** Order: COPILOT-22, then COPILOT-23, then COPILOT-21 (task numbers stay as they are).

## Desired outcome
- On a long turn with a preamble the «❓» line shows only the question, and the hint answers only it.
- Small talk gets «Не вопрос», not a hint.
- A question with a thinking pause in the middle ends up as one question with one hint (the final one built from the whole text).
- Checked by evals (`copilot-eval turn`, synthetic turns in `evals/`) and one live check.

## Scope
In: the prompt rule for the «❓» line and answering only the extracted question (D1, D2); gluing a continuation to the previous
turn and rebuilding its hint (D3); the history, memory and review seeing one question, not two; evals.
Out: manual tools (COPILOT-23), the overlay pause (COPILOT-21), a separate extraction request, a local non-question filter,
changing T, pushing anything.

## Open for the spec (executor defaults)
- **Q1** Glue window: default 4 s after the turn ended, and only if the owner has not started answering (owner microphone).
- **Q2** How the rebuilt hint appears: default — if the first hint is still being generated, it is cancelled and replaced; if it
  has finished, the rebuilt one becomes the next version of the same question (arrows), as voice clarification does.
- **Q3** The answer bank is matched on the whole turn text, as today (no extraction before the bank lookup).
