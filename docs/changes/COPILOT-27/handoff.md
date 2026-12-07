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
