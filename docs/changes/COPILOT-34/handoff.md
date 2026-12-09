# COPILOT-34: Handoff

ID: COPILOT-34-handoff · Branch: `feat/copilot-34-question-glue` (from `feat/copilot-33-hint-latency` `9086213`) ·
Status: **documents written, waiting for owner H-01; no code changed**

## Identity
- Base: `feat/copilot-33-hint-latency` `9086213` (not pushed). Tree clean at the start.

## Goal and scope
`intent.md`: fix gluing of separate complete questions and repeated auto-answers on fragments (owner run PID 62089,
2026-12-09). Other causes of that run (STT legal terms, hint facts, screenshot prompt) are out of scope.

## Done
- Branch created; `intent.md`, `spec.md`, `plan.md`, this handoff written from reading `TurnDetector.phraseFinal` /
  `activeGluePrefix`, `TurnController.emit`, `QuestionGate.submit` / `armAutoAnswer`.

## Verified
- Documents only — `swift build` / `swift test` / evals NOT RUN (no code changed).

## Open (H-01 questions to the owner)
1. A phrase glues onto an answered turn only if it is a short tail (≤ 3 words) or the previous text is unfinished;
   a complete question («?» + ≥ 4 words) is a new turn. Thresholds 3 / 4 OK?
2. Should a question the check marks `question` always end gluing (R-03, uses the check as arbiter, +1 Groq call
   latency on borderline phrases) — or rules only first (recommended)?
3. Auto-answer on `incomplete`: once per chain, not under 4 words total — OK? Fragment cap 3?
4. Flag `separateQuestions` on by default (recommended) or off like COPILOT-33 flags?

## Next
Owner answers H-01 → P-01a red tests (standard, new session). No push.
