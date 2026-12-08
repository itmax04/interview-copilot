# COPILOT-28: Plan — Slurred & fast speech accuracy

ID: COPILOT-28-plan · Status: **done** · Date: 2026-12-08 · Spec: [spec.md](spec.md)

## Steps
1. **P-01 — Branch & change docs (`f045ea0`):** Cut `feat/copilot-28-slurred-speech-accuracy` and commit `docs/changes/COPILOT-28/{intent,spec,plan,handoff}.md`.
2. **P-02 — Audio clarity, `whisper-large-v3`, and zero redundant redecode/history overwrite (`2416bd0`):** Implemented `SpeechClarityProcessor`, `whisper-large-v3` with `turbo` fallback and 850-char prompt, wider live utterance padding, and cloud utterance tracking in `StreamingTranscriber` / `ListeningController`. Check: `swift build && swift test` — PASS.
3. **P-03 — Full-bank vocabulary, `SessionConfig.subject`, and live session topic adaptation (`a24ff2c`):** Added `SessionConfig.subject` + start UI field, upgraded `RecognitionVocabulary.prompt` (`limit = 800`) to cover all cards/materials + `sessionSubject` + `recentTopics`. Check: `swift build && swift test` — PASS.
4. **P-04 — Fix `FollowUpDetector.isExamFollowUp` sticky-topic bug (`f563746`):** Separated standalone nominal exam ticket titles from genuine short follow-ups/aspect interruptions. Check: `swift test && scripts/run-evals.sh exam-followup` — PASS (`48/48`).
5. **P-05 — Phonetic ASR reconstruction, compound ticket coverage, auto-retitle, and Cyrillic token budget (`ee2f783`):** Updated `PromptBuilder`, added `ReconstructedHeading`, wired auto-retitle + `ActiveTopic` + `InterviewMemory` + `LiveSessionVocabulary` sync in `AnswerController` / `App.swift`. Check: `swift build && swift test` — PASS.
6. **P-06 — Tests, localization, docs, and signed Desktop app build:** Added `SlurredSpeechAccuracyTests.swift`, updated `en.lproj/Localizable.strings`, `CLAUDE.md`, `AGENTS.md`, `docs/ARCHITECTURE.md`, ran full checks (`swift test && scripts/run-evals.sh && scripts/secret-scan.sh && scripts/check-localization.sh && scripts/build-app.sh`), and refreshed `/Users/macbook/Desktop/InterviewCopilot.app`.
