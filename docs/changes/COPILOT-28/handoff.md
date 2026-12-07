# COPILOT-28: Handoff

ID: COPILOT-28-handoff · Branch: `feat/copilot-28-slurred-speech-accuracy` · Status: **in_progress**

## Completed Steps
- **P-01 (`f045ea0`):** Created `feat/copilot-28-slurred-speech-accuracy` branch and `docs/changes/COPILOT-28/{intent,spec,plan,handoff}.md`.
  - Checks: `swift test` — NOT RUN (docs-only step).
- **P-02:** Implemented `SpeechClarityProcessor` (80 Hz high-pass rumble filter + 95th-percentile gain normalization with soft-knee `tanh` limiting) in `PCM16WAVEncoder`, switched `GroqWhisperRecognizer.defaultModel` to `whisper-large-v3` with automatic same-key fallback to `whisper-large-v3-turbo` and 850-char `prompt`, widened live question `preRoll` (`420 ms`) and `hangoverMs` (`480 ms`), and skipped redundant single-utterance `redecodeQuestion` and local 5-bit `whisper_history` overwrite when Cloud STT decoded the utterance.
  - Checks: `swift test` — PASS (784/784 tests in 124 suites).

## Next Step
- **P-03:** Add `SessionConfig.subject`, expose optional subject input on `NoSessionView` and `SessionWizard`, and upgrade `RecognitionVocabulary.prompt` (`limit = 800`) to extract unique domain terms across all cards + materials + `sessionSubject` + `recentTopics`.
