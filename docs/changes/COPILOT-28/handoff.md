# COPILOT-28: Handoff

ID: COPILOT-28-handoff · Branch: `feat/copilot-28-slurred-speech-accuracy` · Status: **ready_for_review**

## Completed Steps
- **P-01 (`f045ea0`):** Created `feat/copilot-28-slurred-speech-accuracy` branch and `docs/changes/COPILOT-28/{intent,spec,plan,handoff}.md`.
- **P-02 (`2416bd0`):** Implemented `SpeechClarityProcessor` (80 Hz high-pass rumble filter + 95th-percentile gain normalization with soft-knee `tanh` limiting), `GroqWhisperRecognizer.defaultModel = "whisper-large-v3"` with `turbo` fallback, wider live question padding, and 0-ms single-utterance cloud redecode/history skip.
- **P-03 (`a24ff2c`):** Added `SessionConfig.subject`, optional subject field in `NoSessionView` and `SessionWizardView`, `LiveSessionVocabulary`, and rare-term round-robin `RecognitionVocabulary.prompt`.
- **P-04 (`f563746`):** Fixed `FollowUpDetector.isExamFollowUp` and `bareAspectNouns` / internal reflexive handling in `ScreenshotTask.swift` so standalone nominal exam tickets always open a new root ticket (`exam-followup` `48/48 PASS`).
- **P-05 (`ee2f783`):** Added phonetic/domain ASR reconstruction and compound multi-part ticket coverage rules in `PromptBuilder`, removed `⚠️ Не розчув точно` / `<stt_warning>`, gated RAG relevance in `hintRequest`, added `SessionPrompt.subject`, and wired `ReconstructedHeading.extract` auto-retitle + `ActiveTopic` + `InterviewMemory` + `LiveSessionVocabulary` sync.
- **P-06 (`9b40ff1`):** Added `SlurredSpeechAccuracyTests.swift`, updated `Localizable.strings`, `CLAUDE.md`, `AGENTS.md`, `docs/ARCHITECTURE.md`, ran all tests, evals, secret scan, localization check, UI snapshots (`148/148`), and signed `.app` build.
- **P-07 (Post-live-test 2.5× latency cut: `4.8 s → ~1.8–2.1 s`):**
  - Forensic log audit of the owner's live test (`05:39–05:42`) showed Groq LLM (`gpt-oss-120b`) answered in `~620 ms` TTFT with 0 rate-limit errors, while `2.87 s` of the `4.8 s` total latency came from 800-char UTF-8 Cyrillic STT prompts exceeding Groq's strict `224`-Whisper-token `/audio/transcriptions` validation ceiling (`HTTP 400` across 3 slots × 2 + `2.18 s` local M1 `ggml-large-v3-turbo-q5_0.bin` fallback).
  - Fixed by adding `GroqWhisperRecognizer.clipPromptToWhisperBudget` (`maxPromptUTF8Bytes = 430`, mathematically `< 195` Whisper tokens in 2-byte UTF-8 Cyrillic) + instant self-healing same-key retry without `prompt` on `HTTP 400`, setting `RecognitionVocabulary.prompt` default `limit = 360`, tuning live `hangoverMs = 400` / `preRoll = 0.38` and `OutputSanityGuard` `earlyBufferChars = 22`, and parallelizing `ChainFactory.chain` with `memoryContext` while skipping unused `earlier` `bge-m3` embeddings on root turns.

## Verification Evidence (`AC-01…AC-06`)
- **AC-01…AC-05:** `SlurredSpeechAccuracyTests` (including UTF-8 byte bound `<= 430` and `HTTP 400` self-healing retry test) — PASS.
- **AC-06 (Full verification pipeline):**
  - `swift test` — PASS (`791/791` tests in `125` suites).
  - `scripts/run-evals.sh` — PASS (all 8 suites).
  - `scripts/secret-scan.sh` — PASS (`0 findings`).
  - `scripts/check-localization.sh` — PASS (`0 missing, 0 format mismatches`).
  - `scripts/build-app.sh` & `codesign --verify --deep --strict` — PASS.
