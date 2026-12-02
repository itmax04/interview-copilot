# Handoff pointer

- Latest: `docs/changes/COPILOT-24/handoff.md` (branch `feat/copilot-24-exam-answers` from `main` 3285200): hints use cards and
  materials as a guide and add own knowledge (D1), every exam answer ends with an example (D2), refinements no longer rejected for a
  missing «❓» line (the cause of ~20 s «Подробнее» with Groq), chip code logged and stored. Intent, spec, plan written; waiting on
  H-0 (owner review of defaults in plan.md). Next: P-01 baseline (light), then P-02…P-04 (standard). No push.
- `main` (3285200) holds COPILOT-19…23 merged (PR 4–8); the per-task pointers that were here are history.
- Research 2026-12-02 (chat only; no repo changes, HEAD `e0af128`, tree clean; nothing measured — NOT RUN):
  - Gemini 4 Live (`gemini-4-live`, preview, released 2026-12-02): speech-to-speech, audio out; ru/uk not confirmed. Not a fit for
    hints; possible fit for the mock interviewer (`InterviewerController`). Owner did not decide.
- Idea backlog (not tasks yet, unverified): hint latency (Groq 429 on both keys, `gemini-3.8-flash` failing, ~1.4 s Whisper wait
  before every hint, 3 generations on one glued turn); hint as talking points that follow the owner's voice; hint robust to ASR
  errors (both engine texts + profile vocabulary to the LLM); bank cards drafted from each call's review.
