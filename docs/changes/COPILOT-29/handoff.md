# COPILOT-29: Handoff

ID: COPILOT-29-handoff · Branch: `feat/copilot-29-perfect-stt-clarity` (from `61a6528`) · HEAD `e1d61c6` · Status: **in progress (final checks + Desktop copy left)**

## Goal
Owner brief 2026-12-08 (spec R-01…R-09, AC-01…AC-06): clean STT on quiet, slurred and glued speech while keeping
answer latency ~1.7–2.2 s. Final deliverable: signed `dist/InterviewCopilot.app` copied to
`/Users/macbook/Desktop/InterviewCopilot.app` with `ditto --noextattr --noqtn` and `codesign --verify --deep --strict`.

## Completed steps
- **P-01 (`0452a46`):** branch, intent/spec/plan/handoff.
- **P-02 (`c9aaeff`):** `CloudSTTProvider.swift` — linear `SpeechClarityProcessor` (70 Hz biquad HPF, one gain to 0.88 ≤ +24 dB,
  burst gain envelope 5 ms look-ahead attack / 80 ms release, no `tanh`); `GroqWhisperRecognizer` `verbose_json`,
  `WhisperResult` + `parseResponse`, one low-confidence retry; `maxPromptUTF8Bytes = 420`; sentence-aware clip.
- **P-03 (`66286bc`):** `microphoneVAD.minSpeechDB = −55`; live `preRoll 0.45 s`, `hangoverMs 460` (`ListeningController`);
  `SileroSpeechGate` threshold 0.35, `accepts(_:cloudSTT:)`; `cloudSTTActiveFlag` from the STT badge; owner channel stays local rule.
- **P-04 (`86f915c`):** `RecognitionVocabulary.prompt` → sentences («Попереднє питання: … Предмет: … Ключові терміни: …»), card phrase chunks.
- **P-05 (`afb26a6`):** `QuestionAudioRange` joins with 160 ms gaps when any pause > 600 ms.
- **P-06 (`ac7b6f1`):** `FollowUpDetector.splitGluedConjunction` / `isOrdinalFollowUp` / `isShortQuestion`, «а в/а у» starts,
  `TurnDetector.isShortFollowUp`; `PromptBuilder` 190-char compact history, `<active_topic>` for ≤ 4-word questions,
  `examNoAnswerRule` / `examNonQuestionGate` / `examUnforcedReminder`; `AnswerController.previousTopic`; 10 eval cases in
  `evals/exam-followup/cases.jsonl`.
- **P-07 review fixes (`e1d61c6`):** «а в/а у/а во» is a follow-up only with a ≤ 3-word tail («А в чем разница между TCP и UDP?» is new);
  prompt clip splits at «.?!…» + space (keeps «Node.js», no «?.»); low confidence uses duration-weighted `no_speech_prob`;
  no retry when already on turbo after 429 without a prompt. Tests added in `PerfectSTTClarityTests`.
- **P-07 (`ac79154`):** `Tests/CopilotCoreTests/PerfectSTTClarityTests.swift` (14 tests), biquad odd-reflection warm-up, AGENTS /
  ARCHITECTURE / CLAUDE.md notes.

## Executor decisions
- Burst detection uses the **95th** percentile of 20 ms window peaks (brief said 98th): in 1–2 s clips (50–100 windows) a click
  straddling two windows *is* the 98th percentile. Burst = peak > 2 × p95.
- Low-confidence insurance = one Groq retry on the same key (no prompt; or the other model when no prompt was sent), best
  `avg_logprob` wins. **Gemini audio fallback not implemented:** it sends call audio to a new processor and needs an ADR-0001
  amendment and an owner decision. `averageTokenProbability` of cloud results stays 0.99 (a lower value would trigger the
  local language re-check at `StreamingTranscriber.swift:580` and add latency).
- Silero with cloud STT: keep ≥ 600 ms segments with RMS ≥ −60 dBFS regardless of probability; otherwise drop only max < 0.25.
- Ordinal follow-up = ordinal alone or + one list unit («друга стаття»); «Перша стаття Конституції України», «Треті особи…» stay new.
- Exam «—» also allowed for bare greetings with no subject words (same spirit as «Дякую / Добре»).
- Test `steadyRoomNoise…` (was `roomNoiseDoesNotOpen…`) rewritten: −50 dBFS steady room noise is now rejected by the adaptive floor
  after the 3 s noise window, not by the absolute floor.

## Independent review
Standard tier (Sonnet, medium), one pass over `61a6528..ac79154`, 11 tool calls: no blocking bugs. Fixed: findings 1, 2, 5.
Not changed: 3 (strong-model path gets `previousTopic` for a short non-follow-up — same semantics as the hint path, intended);
4 (cloud keeps ≥ 600 ms segments ≥ −60 dBFS regardless of Silero — required by R-03; risk: room noise ≥ 0.6 s reaches Groq and
relies on `HallucinationFilter`; confirm with `scripts/run-evals.sh filter` and the live test); 6 (info: short new questions also
see `<active_topic>`, prompt tells the model to ignore it when the question has its own subject).

## Checks (against `ac79154` unless noted)
- `swift test` (at `ac7b6f1`, before the new test file): PASS 791/791. Targeted runs after: `PerfectSTTClarity|SlurredSpeech` PASS 21/21.
- `scripts/run-evals.sh exam-followup turn turn-glue turn-manual` (at P-06): PASS (exam-followup 58/58).
- At `e1d61c6`: `swift test` 805 tests — 803 PASS, 2 timing tests FAIL under load (`TurnRedecodeTests` «A pass over the budget gives nil…»,
  `OwnerAnswerRedecodeTests` «…speculative draft does not wait for Whisper…», 0.72 s vs 0.7 s) while a release build ran in the
  background; both suites rerun alone 3×: PASS 17/17. Not touched by this change.
- Full pipeline on `ac79154` was started in the background; its result was not read (superseded). **Full pipeline on `e1d61c6`: NOT RUN.**
- Desktop copy + `codesign --verify --deep --strict`: NOT RUN.
- Live owner test: NOT RUN (owner's).

## Open
- Audio evals `scripts/run-evals.sh filter voice` (Silero threshold change) — NOT RUN; they need local models.
- No push / PR yet (CLAUDE.md: push only with the owner's permission).

## Next
1. Run on `e1d61c6` (nothing else running): `swift test && scripts/run-evals.sh && scripts/secret-scan.sh && scripts/check-localization.sh && scripts/build-app.sh`.
2. `rm -rf /Users/macbook/Desktop/InterviewCopilot.app && ditto --noextattr --noqtn /Users/macbook/Developer/interview-copilot/dist/InterviewCopilot.app /Users/macbook/Desktop/InterviewCopilot.app && codesign --verify --deep --strict /Users/macbook/Desktop/InterviewCopilot.app`.
3. Record results here, set Status `ready_for_review`, update `plan.md` status, commit. No push without the owner's permission.
4. Owner: live test (latency must stay ~1.7–2.2 s; watch `groq_whisper low_confidence` and `filtered reason=vad` in the log).
