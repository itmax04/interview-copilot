# COPILOT-29: Handoff

ID: COPILOT-29-handoff · Branch: `feat/copilot-29-perfect-stt-clarity` (from `61a6528`) · HEAD `98a1327` (checks) · Status: **ready_for_review**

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
- Full pipeline on `ac79154` was started in the background; its result was not read (superseded).
- **Final full pipeline on `98a1327` (2026-12-08)** — `swift test && scripts/run-evals.sh && scripts/secret-scan.sh && scripts/check-localization.sh && scripts/build-app.sh`:
  - Run 1: **FAIL** at `swift test` — «805 tests in 126 suites failed after 16.300 seconds with 3 issues» (load average ~6):
    `OwnerAnswerRedecodeTests` «…speculative draft does not wait for Whisper…» (1.88 s vs < 0.7), `OwnerAnswerRedecodeTests`
    «…a stalled Whisper does not stall the question…» (2.31 s vs < 1.5), `ChainResilienceTests.dailyLimitIsNotWaitedFor` (2.49 s vs < 2.0).
    All three are wall-clock timing tests in code this change does not touch. The pipeline stopped there.
  - Rerun alone `swift test --filter "OwnerAnswerRedecodeTests|ChainResilienceTests|TurnRedecodeTests"` 3×: **PASS** 26/26 each time.
  - Run 2 (whole pipeline again, nothing else running): **PASS**, exit 0. `swift test`: 805/805 passed. Evals: turn 36/42/21 cases
    premature 0 missed 0; bank top1 94.9 % top3 100 % false 0/12; filter-text 236/236; exam-followup 58/58; memory 8/8, 0/2;
    materials 23/24, unrelated 2/8 — all PASS. `secret-scan.sh`: PASS. `check-localization.sh`: 1008 keys, 0 missing, 0 format
    mismatches — PASS. `build-app.sh`: «OK: …/dist/InterviewCopilot.app» — PASS.
  - Note: the timing tests stay flaky under CPU load (now three of them); a follow-up could widen their budgets or use a test clock.
- Desktop copy: `rm -rf … && ditto --noextattr --noqtn dist/InterviewCopilot.app /Users/macbook/Desktop/InterviewCopilot.app &&
  codesign --verify --deep --strict /Users/macbook/Desktop/InterviewCopilot.app` — **PASS** (exit 0, no output) right after the copy.
  Re-check later the same day: **FAIL** «resource fork, Finder information, or similar detritus not allowed». The Desktop is
  synced by iCloud (`com.apple.fileprovider.fpfs#P`), which added `com.apple.FinderInfo` to the bundle, `whisper.framework` and
  `llama.framework` after the copy. `dist/InterviewCopilot.app` still verifies (PASS). The build is fine; the Desktop copy picks up
  attributes from iCloud sync. Owner decision needed: keep the copy outside the iCloud-synced Desktop, or recopy before each launch.
- Live owner test: NOT RUN (owner's).

## Open
- Audio evals `scripts/run-evals.sh filter voice` (Silero threshold change) — NOT RUN; they need local models.
- No push / PR yet (CLAUDE.md: push only with the owner's permission).

## Next
1. Owner: review and live test (latency must stay ~1.7–2.2 s; watch `groq_whisper low_confidence` and `filtered reason=vad` in the log).
2. Optional: audio evals `scripts/run-evals.sh filter voice` with local models (NOT RUN).
3. Push / PR only with the owner's permission.
