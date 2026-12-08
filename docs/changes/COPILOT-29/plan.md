# COPILOT-29: Plan — Perfect STT clarity

ID: COPILOT-29-plan · Status: **ready_for_review** · Date: 2026-12-08 · Spec: [spec.md](spec.md)

No owner checkpoints (`H-…`) inside the plan: the owner brief fixed every value. The live check after delivery is the owner's.

## Steps
1. **P-01 — Branch and docs:** `feat/copilot-29-perfect-stt-clarity` from `feat/copilot-28-slurred-speech-accuracy` (`61a6528`); intent, spec, plan, handoff. Check: none.
2. **P-02 — Linear clarity processor + verbose_json confidence retry (R-01, R-06):** `CloudSTTProvider.swift`. Check: `swift build && swift test`.
3. **P-03 — VAD and Silero gate (R-02, R-03):** `StreamingTranscriber.swift`, `SpeechGate.swift`, `ListeningController.swift`. Check: `swift build && swift test`.
4. **P-04 — Coherent Whisper prompt (R-05):** `QuestionBank.swift` (`RecognitionVocabulary.prompt`). Check: `swift build && swift test`.
5. **P-05 — Joined question audio (R-04):** `QuestionAudioRange.swift`. Check: `swift build && swift test`.
6. **P-06 — Glued follow-ups, short-question topic, exam «—» (R-07…R-09):** `ScreenshotTask.swift`, `TurnDetector.swift`, `PromptBuilder.swift`, `AnswerController.swift`. Check: `swift test && scripts/run-evals.sh exam-followup turn`.
7. **P-07 — Tests, docs, full checks, signed app on the Desktop (AC-01…AC-06):** `Tests/CopilotCoreTests/PerfectSTTClarityTests.swift`, AGENTS/ARCHITECTURE notes. Check: full pipeline + `codesign --verify --deep --strict`.
