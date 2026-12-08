# COPILOT-32: Plan — question check, owner-sound leak, noise bench and classifier

ID: COPILOT-32-plan · Status: **waiting for owner (H-01)** · Date: 2026-12-08 · Spec: [spec.md](spec.md)

Branch `feat/copilot-32-non-speech-filter` (from COPILOT-31 `159d46e`). The uncommitted classifier draft
(`VocalSoundClassifier.swift`, `StreamingTranscriber.swift`, `ListeningController.swift` `filterVocalNoise`,
`VocalNoiseReplayTests.swift`, `scripts/replay-vocal-noise.sh`) stays uncommitted and untouched until P-04; P-01…P-03
commit only their own files (`git add <paths>`, never `-A`). Commit after every step; no push.

## Owner checkpoints
- **H-01 — spec and plan (now):** the owner approves `spec.md` and this plan, in particular: the verdict set and
  pill strings (R-01, R-07), fail-open on any check failure (R-04), the 1.2 s budget (R-06), 90 s / 600-char pending
  window (R-03), manual turns bypassing the check (R-09). Executor stops here.
- **H-02 — before P-03 downloads:** the owner allows the first run of the open-noise download (ESC-50 clips from
  GitHub at a pinned commit, SHA256 checked) and says whether local recordings of discarded segments exist.
- **H-03 — P-06:** the owner's live retest (AC-08).

Owner action meanwhile: enable «Сохранять аудио вопросов на этом Mac» on the next calls; after P-03 also the
discarded-segment setting (R-12).

## Steps
1. **P-01 — Question check (R-01…R-09; AC-01…AC-03), standard.**
   - a. Failing tests: `Tests/CopilotCoreTests/QuestionCheckTests.swift` (parse, fail-open, pending window, bypass,
     draft rule). Check: `swift test --filter QuestionCheckTests` FAILS.
   - b. Core: `Sources/CopilotCore/Turns/QuestionCheck.swift` — request builder (prompt with the bias rule, JSON
     verdict), parser, `PendingQuestionText` (R-03), `RetryHint`-based 429 window (R-05); `groqCheck` in
     `Sources/CopilotCore/Settings/AppSettings.swift` (`ModelIDs`); request through the existing Groq provider
     (`Sources/CopilotCore/LLM/Providers.swift`, `ProviderChain` single-step, timeout 1.2 s). Check:
     `swift build && swift test`.
   - c. Wiring: `Sources/InterviewCopilot/App.swift` `turnCompleted` → check → `AnswerController.handle` with the clean
     text (`Turn` gets `cleanQuestion`; raw text kept for the transcript); `Sources/InterviewCopilot/AnswerController.swift`
     `handle` uses `clean` for `history.begin`/`applyGlue`/follow-up detection/match, draft adoption only after
     `question`; `TurnController.emit`/`deliver` unchanged except passing `manual`/`forced` through; `generation` bump
     clears the pending text. `question_check` log (R-08). Check: `swift build && swift test`.
   - d. Pill: `Sources/InterviewCopilot/Panel/PanelView.swift` (+ overlay view) status pill states with `IC`/`ICDark`,
     Reduce Motion; strings in `Resources/en.lproj/Localizable.strings`; `UISnapshots.swift` cases. Check:
     `swift build && swift test && scripts/check-localization.sh`.
   - e. Eval: `evals/question-check/cases.jsonl` (synthetic) + `copilot-eval question-check` in
     `Sources/copilot-eval/main.swift`; run for each candidate model, choose the model, record numbers (AC-02).
     Check: `swift run -c release copilot-eval question-check --model <id>` (NOT RUN without a Groq key).
2. **P-02 — Owner-sound leak in «Звонок» (R-10, R-11; AC-04), standard.** Read the unified log of the owner's latest
   call (`owner_final`, `filtered reason=…`, `turn_end`, `speech_gate`) and `ListeningController.swift` call-channel
   wiring, capture source resolution (`Sources/CopilotCore/Audio/AudioSourceResolver.swift`, `SystemAudioCapture.swift`), `TurnDetector`
   owner/interviewer handling. Write the diagnosis with evidence; fix; regression test (synthetic events). If no call
   log with the symptom exists, ask at H-03 for one and mark NOT RUN. Check: `swift build && swift test`.
3. **P-03 — Bench (R-12, R-13; AC-05), standard. Needs H-02.** Discarded-segment recording setting
   (`AppSettings`, `ListeningController.saveQuestionAudio` path, `QuestionAudioStore`, numbers-only sidecar);
   `copilot-eval noise-bench` + `scripts/replay-vocal-noise.sh` (synthetic set into a git-ignored folder, SHA256
   pinned); baseline run. Check: `swift build && swift test && swift run -c release copilot-eval noise-bench`.
4. **P-04 — Window-trimming classifier (R-14, R-15; AC-06), standard.** Finish the uncommitted draft: per-window
   labels, cut nonverbal windows from the segment, `filtered reason=nonverbal`, same decision for partials; commit the
   draft files now (after review of their content); bench after vs baseline. Check: `swift build && swift test &&
   swift run -c release copilot-eval noise-bench`.
5. **P-05 — Parakeet agreement (R-16; AC-06), standard.** Candidate rule on the bench; adopt only with no loss of
   quiet ru/uk questions; decision with numbers in the handoff. Check: `copilot-eval noise-bench`.
6. **P-06 — Full checks, review, app, owner retest (AC-07, AC-08), standard.** `swift test && scripts/run-evals.sh &&
   scripts/secret-scan.sh && scripts/check-localization.sh && scripts/build-app.sh`; independent review (relay-review);
   Desktop copy with `ditto --noextattr --noqtn` + `codesign --verify --deep --strict`; H-03 owner retest.
