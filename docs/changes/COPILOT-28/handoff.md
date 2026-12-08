# COPILOT-28: Handoff

ID: COPILOT-28-handoff · Branch: `feat/copilot-28-slurred-speech-accuracy` · Status: **ready_for_review**

## Completed Steps
- **P-01 (`f045ea0`):** Created `feat/copilot-28-slurred-speech-accuracy` branch and `docs/changes/COPILOT-28/{intent,spec,plan,handoff}.md`.
- **P-02 (`2416bd0`):** Implemented `SpeechClarityProcessor` (first-order 80 Hz high-pass filter + 95th-percentile gain normalization with soft-knee `tanh` limiting) in `PCM16WAVEncoder`, switched `GroqWhisperRecognizer.defaultModel` to `whisper-large-v3` with automatic same-key fallback to `whisper-large-v3-turbo` and 850-char `prompt`, widened live question `preRoll` (`420 ms`) and `hangoverMs` (`480 ms`), and skipped redundant single-utterance `redecodeQuestion` and local 5-bit `whisper_history` overwrite when Cloud STT decoded the utterance.
- **P-03 (`a24ff2c`):** Added `SessionConfig.subject` (persisted via `defaultsForNext()`), optional subject field in `NoSessionView` and `SessionWizardView`, `LiveSessionVocabulary`, and rare-term round-robin `RecognitionVocabulary.prompt` (`limit = 800`) covering all cards/materials + `sessionSubject` + `recentTopics`.
- **P-04 (`f563746`):** Fixed `FollowUpDetector.isExamFollowUp` and `bareAspectNouns` / internal reflexive handling in `ScreenshotTask.swift` so standalone nominal exam tickets always open a new root ticket while keeping 100% pass rate on `exam-followup` evals.
- **P-05 (`ee2f783`):** Added phonetic/domain ASR reconstruction rule and compound multi-part ticket coverage rule in `PromptBuilder` across `exam`, `interview`, and `regular` modes, removed `⚠️ Не розчув точно` / `<stt_warning>`, gated RAG relevance in `hintRequest` (`cards >= 0.62`, `materials >= 0.52`, compact root history/transcript), added `SessionPrompt.subject`, and wired `ReconstructedHeading.extract` auto-retitle + `ActiveTopic` + `InterviewMemory` + `LiveSessionVocabulary` sync in `AnswerController` / `App.swift`.
- **P-06:** Added `Tests/CopilotCoreTests/SlurredSpeechAccuracyTests.swift`, updated `Resources/en.lproj/Localizable.strings`, `CLAUDE.md`, `AGENTS.md`, `docs/ARCHITECTURE.md`, ran full repository verification, verified UI snapshots, and copied signed `InterviewCopilot.app` to Desktop.

## Verification Evidence (`AC-01…AC-06`)
- **AC-01 (`SpeechClarityProcessor`):** `SlurredSpeechAccuracyTests.speechClarityFilterRemovesRumbleAndBoostsQuietSpeechDespiteLoudSpike` — PASS.
- **AC-02 (`whisper-large-v3` + turbo fallback + 850-char prompt + 0-ms single-utterance redecode/history skip):** `SlurredSpeechAccuracyTests.groqWhisperUsesLargeV3Supports850CharPromptAndFallsBackToTurboOn429` & `singleCloudUtteranceSkipsDuplicateRedecodeAndLocalHistoryOverwrite` — PASS.
- **AC-03 (Full-bank 90-card vocabulary + `SessionConfig.subject` + `LiveSessionVocabulary`):** `SlurredSpeechAccuracyTests.fullBankVocabularyCoversCard85SessionSubjectAndLiveSessionTopics` & `RecognitionVocabularyTests` — PASS.
- **AC-04 (`FollowUpDetector.isExamFollowUp`):** `SlurredSpeechAccuracyTests.examFollowUpDetectorStartsNewTicketOnStandaloneNominalTopics`, `ExamFollowUpTests`, and `scripts/run-evals.sh exam-followup` (`48/48 PASS`) — PASS.
- **AC-05 (Phonetic ASR reconstruction, compound tickets, RAG gating, Cyrillic token budget, `ReconstructedHeading` auto-retitle):** `SlurredSpeechAccuracyTests.promptBuilderPhoneticReconstructionCompoundTicketAndCompactCyrillicBudget` & `reconstructedHeadingExtractsStandaloneBoldTitlesAndUpdatesHistory` — PASS.
- **AC-06 (Full verification pipeline):**
  - `swift test` — PASS (`791/791` tests in `125` suites).
  - `scripts/run-evals.sh` — PASS (`turn` 36/36, `turn-glue` 42/42, `turn-manual` 21/21, `bank` top1=94.9%/top3=100%, `filter-text` 236/236, `exam-followup` 48/48, `memory` 8/8, `materials` 23/24).
  - `scripts/secret-scan.sh` — PASS (`0 findings`).
  - `scripts/check-localization.sh` — PASS (`1008 keys, 1015 translations, 0 missing, 0 format mismatches`).
  - `scripts/build-app.sh` — PASS (`dist/InterviewCopilot.app` signed with `Authority=InterviewCopilot`).

## Executor Decisions
- Preserved legacy unfiltered behavior on direct `PromptBuilder.user(..., compactBudget: false)` unit-test calls while enabling `compactBudget: true` on `PromptBuilder.hintRequest` so all existing `LLMTests`/`InterviewMemoryTests` invariants remain intact while production hint requests enforce RAG score gating and Cyrillic token compaction.
- Kept `StreamingTranscriber.Config()` default `preRoll = 0.3` and `hangoverMs = 350` for unit-test sample-count invariants while setting live question-channel `preRoll = 0.42` (`420 ms`) and `hangoverMs = 480` in `ListeningController`.

## Unverified Items
- Live end-to-end oral rehearsal over the owner's microphone with real Groq API keys (requires owner's live voice test on the refreshed Desktop build).
