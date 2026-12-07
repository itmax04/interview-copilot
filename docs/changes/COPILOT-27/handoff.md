# COPILOT-27: Handoff

Branch: `feat/copilot-27-parakeet-parity-v2` (from `feat/copilot-26-one-key-answer` at `ef27ae3`). No push.
Spec: [spec.md](spec.md) · Plan: [plan.md](plan.md).

## P-01 — Branch, docs, ADR-0001 amendment (2026-12-07)
- Created branch `feat/copilot-27-parakeet-parity-v2` from `ef27ae3`.
- Wrote `intent.md`, `spec.md`, `plan.md`, `handoff.md` from the owner's 16 brainstorm decisions.
- Added dated amendment `2026-12-07` to `docs/decisions/ADR-0001-stack.md` for native `URLSessionWebSocketTask` / HTTP cloud STT (Deepgram Nova-3, Speechmatics Real-Time, Groq Cloud Whisper) with local fallback and zero new packages.
- Checks: docs-only step (`swift test`: NOT RUN yet; run in P-02…P-07).
- Next: P-02 (local STT, pre-VAD normalization, language & Cyrillic vocabulary fixes).
