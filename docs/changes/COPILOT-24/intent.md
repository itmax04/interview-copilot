# COPILOT-24: Intent — answers use prepared material as a guide, exam answers end with an example, fast refinements

ID: COPILOT-24-intent · Status: **draft** (owner decisions D1–D2 of 2026-12-02) · Version: 1 · Date: 2026-12-02 · Owner: itmax04
Links: [spec.md](spec.md), [plan.md](plan.md), [handoff.md](handoff.md)

## Problem
Analysis of the owner's live exam session of 2026-12-02 (Ukrainian, type `exam`, 11 questions, 9 chip presses; numbers from the
session file and the system log only — no transcript text is copied here):

1. **«Подробнее» hangs for ~20 s or shows nothing.** All 3 refinements served by Groq were thrown away; all 6 served by Gemini took
   2.3–2.6 s to the first token. A refinement is built as a hint request (`purpose: .hint`), so `OutputSanityGuard` requires the
   «❓» line; the refine prompt ends with "Output only the new answer", `gpt-oss-120b` obeys and drops the «❓» line, and the guard
   rejects the answer only at the end of the stream (13–16 s, text already visible), clears it to «Уточняю ответ…» and retries on
   Gemini (`gemini-3.8-flash` then failed with 503 / a 7 s timeout before `flash-lite` answered). Result: 20.9 s and 22.6 s, and one
   refinement lost entirely (the next question cancelled the retry). Log: `output_guard_rejected reason=missing_understood_line
   provider=groq` ×3.
2. **«Пример» does not give a usable example.** The chip instruction is written for job interviews (resume, "how I would do it",
   a code snippet). In exam mode the model keeps the definition as the bold first line and adds the example as the 4th bullet;
   the owner then asked for an example by voice (twice), which works because the voice follow-up makes the example the lead.
3. **Which chip was pressed is not recorded** — the log has `refine quick=true` only and the session file has no field for it,
   so a refinement cannot be traced to its chip.
4. **The model follows prepared material too literally.** The exam prompt says "Ground every answer FIRST in <materials>, <cards>
   … keep its exact norms"; the interview prompt calls a card "the candidate's own prepared answer … keep its facts and its
   meaning". The owner wants the model to add its own knowledge.

## Decisions (owner, 2026-12-02)
- **D1** Prepared questions, answers (cards) and materials are a **guide**: they tell the model the direction and the key facts of
  the answer, not the text to repeat. The model must also add from its own knowledge (explanation, context, nuances, what the
  card leaves out), while not contradicting the precise facts the material gives.
- **D2** In an exam, **every answer ends with an example**.

## Executor decisions (from the analysis; the owner reviews them at H-0)
- **D3** Refinements are not rejected for a missing «❓» line (fixes problem 1).
- **D4** The «Пример» chip in an exam gives a new, more detailed example as the lead of the answer (fixes problem 2); the other chips
  keep the D2 example.
- **D5** The chip is logged and stored in the session record as a code (fixes problem 3).

## Desired outcome
- Pressing «Подробнее» with Groq first in the chain gives the refined answer in about the normal hint time, without
  «Уточняю ответ…» and without a lost version.
- An exam hint has the bold core, the details, and a final «Приклад: …» / «Пример: …» line; the owner never has to ask for an
  example by voice.
- With a matching card or material the answer keeps its key facts and adds explanation beyond it.
- Checked by unit tests, live prompt scenarios (`--smoke-memory`) and one owner exam session (H-1).

## Scope
In: hint system prompts (exam and interview) for D1; the exam prompt and token limit for D2; quick refinement instructions (D4);
the guard configuration for refinements (D3); refine logging and an optional session field (D5); prompt scenarios; docs.
Out (separate task, see handoff backlog): Groq 429 rate limits, `gemini-3.8-flash` 503/timeouts, the ~1.4 s Whisper wait before
every hint, three generations on one glued turn, STT term errors; the bank-only mode (shows a card verbatim by design); any push.
