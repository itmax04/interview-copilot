# COPILOT-28: Handoff

ID: COPILOT-28-handoff · Branch: `feat/copilot-28-slurred-speech-accuracy` · Status: **in_progress**

## Completed Steps
- **P-01 (`f045ea0`):** Created `feat/copilot-28-slurred-speech-accuracy` branch and `docs/changes/COPILOT-28/{intent,spec,plan,handoff}.md`.
  - Checks: `swift test` — NOT RUN (docs-only step).
- **P-02 (`2416bd0`):** Implemented `SpeechClarityProcessor`, `whisper-large-v3` default with `turbo` fallback and 850-char `prompt`, wider live utterance padding, and 0-ms single-utterance cloud redecode/history skip.
  - Checks: `swift test` — PASS (784/784).
- **P-03:** Added `SessionConfig.subject` (persisted via `defaultsForNext()`), optional subject field in `NoSessionView` and `SessionWizardView`, `LiveSessionVocabulary`, and rare-term round-robin `RecognitionVocabulary.prompt` (`limit = 800`) covering all cards/materials + `sessionSubject` + `recentTopics`.
  - Checks: `scripts/check-localization.sh` — PASS (`0 missing`); `swift test --filter "RecognitionVocabulary|ParakeetParitySTT|Session"` — PASS.

## Next Step
- **P-04:** Fix `FollowUpDetector.isExamFollowUp` in `ScreenshotTask.swift` so standalone multi-word nominal exam tickets open a new root ticket while keeping 100% pass rate on `evals/exam-followup/cases.jsonl`.
