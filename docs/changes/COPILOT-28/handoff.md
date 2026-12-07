# COPILOT-28: Handoff

ID: COPILOT-28-handoff · Branch: `feat/copilot-28-slurred-speech-accuracy` · Status: **in_progress**

## Completed Steps
- **P-01:** Created `feat/copilot-28-slurred-speech-accuracy` branch and `docs/changes/COPILOT-28/{intent,spec,plan,handoff}.md`.
  - Checks: `swift test` — NOT RUN (docs-only step).

## Next Step
- **P-02:** Implement `SpeechClarityProcessor`, switch `GroqWhisperRecognizer` to `whisper-large-v3` with `whisper-large-v3-turbo` fallback and 850-char prompt, widen live question padding, and skip redundant single-utterance redecode and local `whisper_history` overwrite on cloud-decoded utterances.
