# COPILOT-44: Handoff

ID: COPILOT-44-handoff · Branch: `feat/copilot-44-gemini-live-stt` (from `feat/copilot-43-review-repaired-text`
`c48c903`). Documents: `intent.md`, `spec.md`, `plan.md`.

## State
- P-01 done: intent, spec (stage A measure R-01…R-05, stage B integrate R-06…R-10), plan with tiers and owner
  checkpoints H-01…H-03. No code changed.
- Checks: none needed for documents only (NOT RUN: `swift build`, `swift test`).

## Executor decisions
- Measure first, integrate only on a decision rule fixed before the run (R-05), mirroring the COPILOT-19 bake-off
  thresholds (15 % relative WER, latency budget).
- The eval uses synthetic audio only, so a free Gemini key is acceptable for H-01; the live app needs a paid key
  (free-tier data is used by Google) — this goes into the privacy notice in stage B.
- Deepgram's failure is diagnosed by the same run (handshake status), not as a separate task: the baseline must work.
- Keys for the eval come from environment variables; the owner runs the keyed command (H-01).

## Next
P-02 `GeminiLiveProtocol` with red tests first, then P-03 `copilot-eval stt-cloud` (standard tier, new session).
