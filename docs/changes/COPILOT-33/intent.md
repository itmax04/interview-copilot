# COPILOT-33: Intent — hint latency

ID: COPILOT-33-intent · Status: **approved** (owner pick, 2026-12-08) · Date: 2026-12-08 · Previous: COPILOT-32

## Problem
COPILOT-32 made answers start by themselves (live call PID 22089: 0 key presses), but it added a step: every
automatic turn now waits for the Groq question check (`openai/gpt-oss-20b`, p50 499 ms, p90 546 ms) before the hint
request starts. The time from the interviewer's last word to the first hint token is the number the owner feels.
Known pieces (numbers from `docs/changes/COPILOT-32/handoff.md`, live audits):

1. **Pause.** `TurnDetector` closes a turn after a 1000 ms pause (600 ms after «?»).
2. **Whisper wait (unverified).** The idea backlog in `.relay/handoff.md` records a ~1.4 s Whisper wait before every
   hint (`TurnController.emit` → `redecodeQuestion`). Not measured on the current `main`.
3. **Question check.** p50 ≈ 0.5 s, runs after the redecode, before the hint.
4. **Hint LLM.** `openai/gpt-oss-120b` on Groq: call PID 14337 hit the free-tier TPM limit (8000) twice;
   `first_token` 0.5–1.9 s after `turn_end`. Call PID 22089: 0 rate limits. A spare Groq model with its own TPM
   bucket exists (COPILOT-27 R-10, `AppSettings.groqBackup`, default `llama-3.3-70b-versatile`) — whether it
   took over in PID 14337 and how long the 429 cost is not checked yet.
5. **Glued continuations.** A continuation regenerates the hint (1–2 per call), spending TPM again.

No per-stage breakdown exists today: the log has `turn_end`, `question_check … ms`, `first_token … ms_from_speech_end`,
but not one line per turn that splits the total into pause / redecode / check / LLM queue / first token.

## Goal
- **Measure first:** one numbers-only log line per answered turn with the stage times (speech end → turn end →
  redecode done → check verdict → request sent → first token), plus a script/eval that reports p50/p90 per stage from
  a unified log, so every change is judged by numbers, not by one call.
- **Cut the waits that are not needed**, for example (candidates, chosen after the measurement): run the question
  check on the provisional text in parallel with the Whisper redecode; start the hint request speculatively on a
  `question` verdict instead of after every step; shorten the redecode on a clean streaming final.
- **TPM headroom:** keep hints coming when `gpt-oss-120b` hits 429 (spare model / key rotation already in
  `ProviderChain` — verify defaults and the 429 path), and avoid spending TPM on hints that are thrown away.
- **No quality loss:** recognition accuracy, question-check verdicts and the COPILOT-32 auto-answer behaviour stay as
  they are (existing tests and evals pass; the owner's next call has 0 forced key presses or the same as before).

## Also in scope (small)
- AC-02 / AC-12 of COPILOT-32 — live Groq eval of the question check (`copilot-eval question-check`, synthetic 50
  cases + 3 owner clips, git-ignored) — run when the owner provides `GROQ_API_KEY` in the environment; the result is
  also a latency baseline for the check.

## Non-goals (this task)
- Changing the STT engine or buying a cloud STT; new LLM providers or paid tiers (ADR-0001 unchanged).
- UI redesign (separate task; the owner has the ImageGen prompt and screenshots on the Desktop).
- Changing what the hint says (prompt content, length, style).
- Raising `TurnDetector` pause thresholds' sensitivity in a way that splits questions (a lost or split question is
  worse than 200 ms).

## Notes
- Unmerged branch `claude/copilot-32-local-gate-bench-cc1b57` (local-first question gate, option 2, not adopted)
  may hold latency numbers for a local check; read it before designing a parallel/local check.
- Evidence must come from the unified log of a real call (numbers only, no transcript text) plus unit tests with
  mocked timing.
