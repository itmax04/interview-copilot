# COPILOT-28: Handoff

ID: COPILOT-28-handoff · Branch: `feat/copilot-28-slurred-speech-accuracy` · Status: **in_progress**

## Completed Steps
- **P-01 (`f045ea0`):** Created `feat/copilot-28-slurred-speech-accuracy` branch and `docs/changes/COPILOT-28/{intent,spec,plan,handoff}.md`.
  - Checks: `swift test` — NOT RUN (docs-only step).
- **P-02 (`2416bd0`):** Implemented `SpeechClarityProcessor`, `whisper-large-v3` default with `turbo` fallback and 850-char `prompt`, wider live utterance padding, and 0-ms single-utterance cloud redecode/history skip.
  - Checks: `swift test` — PASS (784/784).
- **P-03 (`a24ff2c`):** Added `SessionConfig.subject`, optional subject field in `NoSessionView` and `SessionWizardView`, `LiveSessionVocabulary`, and rare-term round-robin `RecognitionVocabulary.prompt` (`limit = 800`).
  - Checks: `scripts/check-localization.sh` — PASS; `swift test --filter "RecognitionVocabulary|ParakeetParitySTT|Session"` — PASS.
- **P-04 (`f563746`):** Fixed `FollowUpDetector.isExamFollowUp` and `bareAspectNouns` / internal reflexive handling in `ScreenshotTask.swift` so standalone nominal exam tickets always open a new root ticket.
  - Checks: `swift test --filter "ExamFollowUp|ScreenshotTask"` — PASS (14/14); `scripts/run-evals.sh exam-followup` — PASS (`48/48`).
- **P-05:** Added phonetic/domain ASR reconstruction rule and compound multi-part ticket coverage rule in `PromptBuilder` across `exam`, `interview`, and `regular` modes, removed `⚠️ Не розчув точно` / `<stt_warning>`, gated RAG relevance in `hintRequest` (`cards >= 0.62`, `materials >= 0.52`, compact root history/transcript), added `SessionPrompt.subject`, and wired `ReconstructedHeading.extract` auto-retitle + `ActiveTopic` + `InterviewMemory` + `LiveSessionVocabulary` sync in `AnswerController` / `App.swift`.
  - Checks: `swift test --filter "UnderstoodLine|ExamAnswerPrompt|ExamFollowUp|Materials|InterviewMemory|LLMTests"` — PASS.

## Next Step
- **P-06:** Add `SlurredSpeechAccuracyTests.swift`, run full repository verification (`swift test && scripts/run-evals.sh && scripts/secret-scan.sh && scripts/check-localization.sh && scripts/build-app.sh`), and refresh signed `/Users/macbook/Desktop/InterviewCopilot.app`.
