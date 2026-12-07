# COPILOT-27: Handoff

Branch: `feat/copilot-27-parakeet-parity-v2` (from `feat/copilot-26-one-key-answer` at `ef27ae3`). No push.
Spec: [spec.md](spec.md) · Plan: [plan.md](plan.md).

## P-01 — Branch, docs, ADR-0001 amendment (2026-12-07)
- Created branch `feat/copilot-27-parakeet-parity-v2` from `ef27ae3`.
- Wrote `intent.md`, `spec.md`, `plan.md`, `handoff.md` from the owner's 16 brainstorm decisions.
- Added dated amendment `2026-12-07` to `docs/decisions/ADR-0001-stack.md` for native `URLSessionWebSocketTask` / HTTP cloud STT (Deepgram Nova-3, Speechmatics Real-Time, Groq Cloud Whisper) with local fallback and zero new packages.
- Checks: docs-only step (`swift test`: NOT RUN yet; run in P-02…P-07).
- Next: P-02 (local STT, pre-VAD normalization, language & Cyrillic vocabulary fixes).

## P-02 — Local STT, pre-VAD normalization, language & Cyrillic vocabulary fixes (2026-12-07; base commit 0831984)
- `SpeechGate.swift`: added `SileroSpeechGate.normalizedForVAD` before Core ML Silero chunk evaluation (preserving sub-silence `< WhisperEngine.silenceDB`) and tuned single-chunk threshold `0.9 → 0.78`.
- `QuestionRedecoder.swift`, `StreamingTranscriber.swift`: added `prompt` propagation to `QuestionRedecoder.run` and `HistoryPassScheduler`; preserved explicit session language (`self.language`) during whole-question re-decode even when `recognizer.nativeMultilingual == true`.
- `QuestionBank.swift` (`RecognitionVocabulary`), `App.swift`: added `RecognitionVocabulary.keywords` and `extraTexts` (`job`, `resume`, `stories`) combining Cyrillic domain terms and ASCII technical terms.
- `AppSettings.swift`, `SessionConfig.swift`, `ListeningController.swift`: defaulted `language = .uk`, `recognitionPromptFromBank = true`, `languageFilter = false` (`schemaVersion = 8` migration), and disabled speaker-channel `.call`/`.mic` gray-line drops in `ListeningController.filterReason`.
- Tests: `Tests/CopilotCoreTests/ParakeetParitySTTTests.swift` (3 new tests).
- Checks: `swift build` PASS; `swift test --filter "ParakeetParitySTTTests|TurnRedecodeTests|StreamingTranscriberTests|SpeechFilterTests|PreciseQuestionSettingTests|ManualDefaultTests"` PASS (61/61 tests in 12 suites).
- Next: P-03 (Cloud STT key storage, Groq Cloud Whisper, Deepgram Nova-3 & Speechmatics WebSocket streaming, coordinator wiring).

## P-03 — Cloud STT key storage & streaming coordinator (2026-12-07; base commit a45b421)
- `KeychainStore.swift`, `AppSettings.swift`: added `STTProviderID` (`deepgram`, `speechmatics`), `STTKeySlots` (`stt.deepgram`, `stt.speechmatics`, multi-slot compaction), `SecretStore` raw-account operations, and `cloudSTTEnabled` / `cloudSTTChain` settings without modifying LLM `ProviderID.allCases`.
- `CloudSTTProvider.swift` (new): `PCM16WAVEncoder` (in-memory 16 kHz mono WAV/PCM16), `STTKeyVerifier`, `CloudSTTHealth`, and `GroqWhisperRecognizer` (`whisper-large-v3-turbo` rotating saved Groq keys for finals/redecodes while keeping interim partials local and falling back seamlessly to local STT).
- `CloudStreamingSTT.swift` (new): `StreamingAGC`, `DeepgramProtocol` (`nova-3` WebSocket + `keyterm`), `SpeechmaticsProtocol` (`StartRecognition` + `additional_vocab`), and `CloudStreamingSession` with automatic disconnect failover.
- `ListeningController.swift`, `App.swift`: wired `CloudStreamingSession` and `GroqWhisperRecognizer` to the question channel only (keeping `ownerTranscriber` local), skipped redundant local redecode/Whisper history passes for cloud WebSocket utterances, and exposed `activeSTTBadge`.
- Tests: `Tests/CopilotCoreTests/CloudSTTTests.swift` (6 new tests).
- Checks: `swift build` PASS (0 warnings in changed files); `swift test --filter "CloudSTTTests|KeychainStoreTests|ParakeetParitySTTTests"` PASS (15/15 tests in 3 suites).
- Next: P-04 (smart `Auto Answer On` default, guaranteed `forced: true` press, 1-click audio source mode, ParakeetAI session hotkeys).
