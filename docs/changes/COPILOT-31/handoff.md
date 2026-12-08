# COPILOT-31: Handoff

ID: COPILOT-31-handoff · Branch: `feat/copilot-31-prompt-bias-partials` (from COPILOT-30 `ac6e8b0`) · Status: **in progress**

## Goal
Spec R-01…R-06, AC-01…AC-05: the Whisper prompt cannot pull a confident decode toward unrelated bank words (decided by
an eval), no grey partial for noise or sound tags, short quiet noise dropped before Groq.

## Calibration numbers (PID 25477, numbers only)
Kept finals: −25.3…−53.2 dBFS; median of the finals ≈ −33.5. Quietest kept: utt 22 (2530 ms, −53.2), utt 32
(2850 ms, −48.0), utt 51 (3490 ms, −50.7), utt 52 (2370 ms, −51.0, Silero max 0.16). Noise (`filtered
reason=hallucination`, 26 clips): 910–2490 ms, −41.3…−61.1 dBFS, Silero max 0.18–1.00.
Rule «< 2400 ms and ≥ 20 dB below the median» (threshold ≈ −53.5): drops 19 of 26 noise clips, keeps every final
(utt 52 has a 2.5 dB margin). With 18 dB it would drop 23 of 26 but leave utt 52 only 0.5 dB of margin.

## Progress
- P-01: branch and docs — commit `25942b2`.
- P-03 scaffolding (done before the tests because the eval needs it; production wiring is not done):
  `Sources/CopilotCore/STT/PromptPolicy.swift` (`PromptFingerprint` — bytes/terms/sentences/FNV-1a hash;
  `PromptBiasGuard` — `bankOnlyStems`, `suspects`, `confirmed`, 5-letter stems), `copilot-eval stt-prompt`
  (`Sources/copilot-eval/main.swift`, policies none / bank / context / guarded, clean + white noise SNR 6 dB, local
  `ggml-large-v3-q5_0.bin`), `evals/stt-prompt/cases.json` (19 synthetic exam questions: 13 «decoy» — the bank holds
  a near-sounding rare phrase, 6 «term» — the bank holds the spoken rare term), `scripts/make-prompt-fixtures.py`
  (macOS `say` → `evals/audio/stt-prompt/`, git-ignored; audio generated).
- P-02 tests written: `Tests/CopilotCoreTests/PromptBiasPartialTests.swift` (R-01 log line, R-05 tracker + rule,
  R-06 cloud drop, AC-03 retest timeline, R-04 partial gating on both Whisper and Parakeet paths, gate gets level).
  They reference APIs that do not exist yet → expected compile failure.

## Planned API for P-04 (what the tests expect)
- `GroqWhisperRecognizer.promptLogLine(call:prompt:) -> String` = `groq_prompt call=<c> ` + `PromptFingerprint(clipPromptToWhisperBudget(prompt)).logFields`; log it with `Log.metrics` for every `callGroqSync` (first, turbo_429, retry_400, retry_noprompt / retry_altmodel).
- `Sources/CopilotCore/Filter/SpeechLevel.swift`: `SpeechLevelTracker` (lock-protected, window 9, min 3 finals, only finals ≥ 1000 ms, `level` = median, `record(dBFS:durationMs:)`, `reset()`); `SpeechLevel.isQuietShort(durationMs:energyDB:sessionSpeechDB:)` (< 2400 ms and energy ≤ level − 20; nil level → false).
- `SileroSpeechGate.accepts(_ stats, durationMs:, energyDB:, cloudSTT:, sessionSpeechDB: Float? = nil)` — cloud + quiet-short → false; instance `accepts(samples, cloudSTT:, sessionSpeechDB:)` adds `level=<x|-> quiet=0|1` to `speech_gate`.
- `StreamingTranscriber`: `public let speechLevel = SpeechLevelTracker()` (record after `.final` with the gate's audio dBFS; reset on `setPaused(true)`? — decide), `setSpeechGate(withLevel: ([Float], Float?) -> Bool)` (old `setSpeechGate(([Float]) -> Bool)` stays as a wrapper), `setPartialSpeechCheck(([Float]) -> Bool)`; partial emission (both `nativeMultilingual` and Whisper branches) skips text where `HallucinationFilter.isLikely(text, audioSeconds:)` or every word `isSoundTag`; until an utterance passes: skip if quiet-short by rms of the audio so far, or the check returns false; passed utterances are not re-checked. Recognition/language detection still runs; only emission is suppressed.
- `ListeningController.swift:516, 1168` → `setSpeechGate(withLevel:)` with `sessionSpeechDB`; question transcriber `setPartialSpeechCheck { g.isSpeech($0) }` when the Silero gate is on.
- R-03 prompt policy: decide from the eval numbers (below), add a test, then implement in `GroqWhisperRecognizer.transcribe` and/or `RecognitionVocabulary.prompt` / `App.updateRecognitionPrompt`.

## Executor decisions
- Quiet-short margin 20 dB, not the 18 dB of the audit proposal: utt 52 (a real phrase, 2370 ms, −51.0 dBFS) would
  sit 0.5 dB from the threshold at 18 dB.
- Silero is not used for the cloud pre-drop: on the retest it gave noise up to 1.00 and real speech 0.16.

- The eval uses local `whisper-large-v3` q5_0 as a proxy for Groq `whisper-large-v3` (same model family; the Groq
  key is only readable from the signed app, and the eval should not spend the owner's quota).
- The cloud pre-drop lives in the Silero gate closure (only it knows whether cloud STT is on); with the neural gate
  setting off there is no pre-drop.

## Checks
- `swift build -c release --product copilot-eval` with `PromptPolicy.swift` + `stt-prompt`: PASS (built).
- `copilot-eval stt-prompt --verbose` (run 1, uncommitted tree on `25942b2`): RUNNING when this handoff was written;
  output → scratchpad `stt-prompt-run1.txt` of session ef01394e (may be gone). If absent, rerun:
  `swift run -c release copilot-eval stt-prompt --verbose` (≈ 114 decodes; needs `python3 -I scripts/make-prompt-fixtures.py` first).
- P-02 `swift build --build-tests` on `e728ff3`: **FAIL** (intended) — compile errors only for the missing APIs: no
  `SpeechLevel` / `SpeechLevelTracker`, no `GroqWhisperRecognizer.promptLogLine`, no `setPartialSpeechCheck`,
  no `setSpeechGate(withLevel:)`, no `sessionSpeechDB:` argument (plus follow-on type-inference errors).

## Next
1. Record the eval numbers (summary lines `stt-prompt: <policy> WER … bank_intrusions … decoy_words … term_hits …`)
   here, choose the R-03 policy (rule: no more bank intrusions than «none»; prefer «context» unless «bank»/«guarded»
   win term hits without intrusions — «guarded» costs one extra Groq call per suspect decode), write its test.
3. P-03/P-04 implementation per «Planned API»; `swift build && swift test`; commit after each.
4. P-05: full pipeline, independent review (relay-review), rebuild app, Desktop copy
   (`rm -rf ~/Desktop/InterviewCopilot.app; ditto --noextattr --noqtn dist/InterviewCopilot.app ~/Desktop/InterviewCopilot.app; codesign --verify --deep --strict`),
   docs (ARCHITECTURE.md COPILOT-31 paragraph + task index row, AGENTS.md §10 `groq_prompt`, evals/README.md `stt-prompt`),
   short Russian report to the owner. No push.
