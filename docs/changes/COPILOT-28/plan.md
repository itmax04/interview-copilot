# COPILOT-28: Plan — Slurred & fast speech accuracy

ID: COPILOT-28-plan · Status: **in_progress** · Date: 2026-12-07 · Spec: [spec.md](spec.md)

## Steps
1. **P-01 — Branch & change docs:** Cut `feat/copilot-28-slurred-speech-accuracy` and commit `docs/changes/COPILOT-28/{intent,spec,plan,handoff}.md`.
2. **P-02 — Audio clarity, `whisper-large-v3`, and zero redundant redecode/history overwrite:** Implement `SpeechClarityProcessor`, `whisper-large-v3` with `turbo` fallback and 850-char prompt, wider live utterance padding, and cloud utterance ID tracking in `ListeningController`. Check: `swift build && swift test`.
3. **P-03 — Full-bank vocabulary, `SessionConfig.subject`, and live session topic adaptation:** Add `SessionConfig.subject` + start UI field, upgrade `RecognitionVocabulary.prompt` (`limit = 800`) to cover all cards/materials + `sessionSubject` + `recentTopics`. Check: `swift build && swift test`.
4. **P-04 — Fix `FollowUpDetector.isExamFollowUp` sticky-topic bug:** Separate standalone nominal exam ticket titles from genuine short follow-ups/aspect interruptions. Check: `swift test && scripts/run-evals.sh exam-followup`.
5. **P-05 — Phonetic ASR reconstruction, compound ticket coverage, auto-retitle, and Cyrillic token budget:** Update `PromptBuilder`, add `ReconstructedHeading`, wire auto-retitle + `ActiveTopic` + `recentTopics` sync in `AnswerController`. Check: `swift build && swift test`.
6. **P-06 — Tests, localization, docs, and signed Desktop app build:** Add `SlurredSpeechAccuracyTests.swift`, update `en.lproj/Localizable.strings`, `CLAUDE.md`, `docs/ARCHITECTURE.md`, run full checks (`swift test && scripts/run-evals.sh && scripts/secret-scan.sh && scripts/check-localization.sh && scripts/build-app.sh`), and refresh `/Users/macbook/Desktop/InterviewCopilot.app`.
