# COPILOT-31: Handoff

ID: COPILOT-31-handoff · Branch: `feat/copilot-31-prompt-bias-partials` (from COPILOT-30 `ac6e8b0`) · Status: **merged into main**

## Delivery

[PR #12](https://github.com/itmax04/interview-copilot/pull/12) merged into `main` on 2026-12-08. The merge commit is `8377b09`, and the reviewed implementation commit is `c32cd51` on `feat/copilot-31-review-fixes`. `gh pr view 12` showed `MERGED`. After `git fetch origin main`, `git merge-base --is-ancestor c32cd51 origin/main` exited successfully.

The Desktop app was updated from the signed `c32cd51` build. Its executable matched the release build. Strict signature verification passed after removing Finder metadata added by iCloud File Provider. iCloud may reapply that metadata. The Desktop copy was launched on 2026-12-08. Before launch, its executable matched the release build and passed `codesign --verify --deep`. The running process path confirmed it was the Desktop copy.

## Post-merge noise report (2026-12-08)

The owner reports that coughs and other non-speech sounds still produce text. Reviewed the Desktop process PID 80254, session 11:36:33–11:37:40 CET, using unified-log metrics and counts from the matching saved session. Of 14 segments, four were rejected before Groq, ten were decoded (two additional retries), five were rejected as hallucinations and five became finals. Four saved finals were questions; the remaining one-word final, utt 9 at 11:37:20, did not start a new turn. Its 1650 ms clip measured −28.6 dBFS against a −27.0 dBFS session level, with Silero max 0.52. Later clips 10–13 reached Groq and were rejected after decoding, including clips 11–12 with Silero peaks 0.96 and 1.00. These events establish the processing path, not acoustic ground truth. No corresponding saved question audio was found. The log does not identify which interim text was displayed.

Next: reproduce with labeled cough/laughter/noise and real speech controls; score interim display, final transcript and cloud submission separately. Check quiet and short speech before changing thresholds.

## Review fixes on `feat/copilot-31-review-fixes`

Base: `e1e79a5` (the merged COPILOT-31 implementation). The six findings came from reviewing COPILOT-31 against its original COPILOT-30 base, `ac6e8b0`.

- Each queued final reads and updates the calibration of the source that supplied its audio. Changing source or starting a session replaces the tracker. Resuming the same source retains it.
- Sound-only partials are suppressed at any duration. The final-result duration policy is preserved.
- A low-confidence decode retains the entire previous question and subject, including continuation sentences. A context-only first request retries with that context on turbo. If already on turbo after a rate limit, the identical retry is skipped.
- The prompt eval matches complete normalized words and terms. It counts intrusion candidates only when the sent prompt and source cards both contain them. Regression cases cover the ru-d03 substitution and the conjunction inserted when rendering a term list. Inflected forms that differ after WER normalization are distinct.

Verification on the review-fix branch:

- `swift test --skip-build --no-parallel`: 838 tests in 128 suites passed. An earlier parallel run on the final code exceeded the existing one-second TurnRedecodeTests wall-clock limit (1.077 s). The test passed in the full serial run.
- `scripts/run-evals.sh`: all eight default suites passed. `copilot-eval stt-prompt`: 114 local decodes, zero bank intrusions for every policy. Bank achieved 8.3% WER and 44/54 term hits vs 10.7% and 40/54 without a prompt.
- `scripts/secret-scan.sh`: zero findings. `scripts/check-localization.sh`: zero missing translations and format mismatches. `scripts/build-app.sh` and `codesign --verify --deep --strict dist/InterviewCopilot.app`: passed.
- Independent review: one full-diff pass plus a focused concurrency pass. The eval now excludes formatter-only conjunctions; the reviewer confirmed closure. No outstanding findings. No live call or external Groq request in this verification.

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
- P-03/P-04 implemented (see «Eval numbers», «Executor decisions»): `groq_prompt` log on every Groq call (R-01),
  R-03 policy (bank prompt first, context-only low-confidence retry), `SpeechLevel.swift` (R-05), quiet-short cloud
  pre-drop + `speech_gate level= quiet=` (R-06), partial gating in `StreamingTranscriber` (R-04), `ListeningController`
  wiring (`installSpeechGate(on:)`: gate with level + `setPartialSpeechCheck` Silero `isSpeech`).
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

## Eval numbers (`copilot-eval stt-prompt --verbose`, run 1, local large-v3 q5_0, 19 cases × clean/noisy)
| policy | WER | bank_intrusions | decoy_words | term_hits |
|---|---|---|---|---|
| none | 10.7% (27/252) | 0 | 0 | 46/54 |
| bank | 8.3% (21/252) | 0 | 0 | 49/54 |
| context | 12.7% (32/252) | 0 | 0 | 48/54 |
| guarded | 9.9% (25/252) | 0 | 0 | 47/54 |

decodes=114, guard_retries=24 of 38 decodes (the guard would add a Groq call to 63% of utterances).

## Executor decisions
- **R-03 policy = «bank» for the first Groq call, «context» for the low-confidence retry.** Evidence: on the eval no
  policy intrudes (0 = «none»), «bank» wins WER (8.3% vs 10.7% none, 12.7% context) and term hits (49 vs 46/48);
  «guarded» is worse than «bank» on both and costs an extra call on 24 of 38 decodes. The pre-agreed rule (prefer
  «context» unless «bank» wins term hits without intrusions) therefore keeps the bank prompt. Change: the
  low-confidence retry (`GroqWhisperRecognizer.lowConfidenceRetryPrompt`) now sends only the context sentences
  (previous question, subject) instead of no prompt — the bank bias is gone from the retry, and a quiet short
  follow-up keeps the previous question (R-03 second clause). No context sentences → retry without prompt, as before.
  Log name `retry_context` added to the R-01 list (`first|turbo_429|retry_400|retry_noprompt|retry_context|retry_altmodel`).
  Limit: the synthetic `say` audio did not reproduce the field substitution (0 intrusions for every policy), so the
  field case stays open for the owner retest; `groq_prompt` hashes now show which prompt each decode got.
- AC-03 test threshold 16 of 26, not 18: R-05's running window of 9 finals (spec) drops to −41.7 dBFS after the run of
  ≈ −42 finals (utt 25–27), so 3 more noise clips pass than with the audit's whole-session median (19 of 26). Every
  kept final stays; the quietest short final (utt 52) is 16.8 dB below its level (3.2 dB margin).
- `speechLevel` is reset on `setVADConfig` (source changed), not on pause: pauses happen inside one session (cloud
  chain switches, owner turns) and the level stays valid.
- Partial gating applies to the question transcriber only through `installSpeechGate(on:)`; the owner transcriber has
  no partials (`partialInterval = 3600`) and keeps the strict local Silero rule without a level.
- Quiet-short margin 20 dB, not the 18 dB of the audit proposal: utt 52 (a real phrase, 2370 ms, −51.0 dBFS) would
  sit 0.5 dB from the threshold at 18 dB.
- Silero is not used for the cloud pre-drop: on the retest it gave noise up to 1.00 and real speech 0.16.

- The eval uses local `whisper-large-v3` q5_0 as a proxy for Groq `whisper-large-v3` (same model family; the Groq
  key is only readable from the signed app, and the eval should not spend the owner's quota).
- The cloud pre-drop lives in the Silero gate closure (only it knows whether cloud STT is on); with the neural gate
  setting off there is no pre-drop.
- Review (approve with fixes) — applied: **N1** both `.partial` emission sites in `StreamingTranscriber` re-check
  `u == utterance && utteranceStart != nil` after `partialAllowed(...)` (the Silero check may take time; a stale partial
  must not land after the final). **N5** `PromptBiasPartialTests` positive controls: the same audio with speech text
  gives ≥ 1 partial on both paths; the same quiet utterance without recorded levels gives ≥ 1 partial.
- Review — accepted without change: **N2** noise finals feeding the session median (bounded by the 9-final median;
  a noise final is rare after the pre-drop). **N3** `terms` over-counts for a term containing «and/и/та» (log field
  only, no behaviour). **N4** FNV-1a hash is not anonymity for guessable prompts (only numbers are logged; the hash
  just lets the owner compare calls). **N6** no network-level test of the retry branch (`callGroqSync` has no
  injection point; the pure helpers `lowConfidenceRetryPrompt` / `promptLogLine` are tested).

- **Retest fix (`73e7982`): multi-word Whisper outro phrases are dropped at any clip length.** `HallucinationFilter.outroPhrases`
  = the listed phrases with ≥ 2 words except «thank you»; an exact whole-text match is a hallucination without the 2.5 s cap.
  Single-word thanks («дякую», «спасибо», «you», «bye») and «thank you» keep the 2.5 s cap; a question that only contains
  the phrase is kept (`SpeechFilterTests.multiWordOutroIsDroppedOnLongClips`). The same check covers grey partials
  (`StreamingTranscriber.partialAllowed`). Evidence (retest PID 43975): both filler finals were 6010 / 7790 ms, above
  the 2.5 s filter cap and the 2400 ms quiet-short limit; a Silero rule would miss utt 2 (max 0.53, chunks 2) and the
  COPILOT-31 calibration had noise up to Silero 1.00, so the rule is text-only.
- **Retest 2 fix (`c902dc4`): a whole-text single-word filler or sound tag is dropped at any length when Groq flagged
  the first decode low-confidence.** `Transcription.isLowConfidence` (cloud only) = `WhisperResult.isLowConfidence` of
  the first Groq decode, kept even when the retry won (all three leftovers had a winning retry); the final filter in
  `StreamingTranscriber` passes it to `HallucinationFilter.isLikely(_:audioSeconds:lowConfidence:)`, which then skips
  the 2.5 s cap. Confident decodes keep the cap; a low-confidence real question is not a whole-text filler and stays
  (`SpeechFilterTests.lowConfidenceFillerIsDroppedAtAnyLength`, `PerfectSTTClarityTests.cloudLowConfidenceFlag`).
  Evidence: retest 2 utt 2 / 5 / 40 (4950 / 5250 / 3010 ms), every one with `groq_whisper low_confidence`. Grey
  partials are local and carry no flag; they keep the earlier gating.
- **Retest 3 fix 1: hyphens and dashes split words, and an interjection-only final is dropped at any length.**
  `HallucinationFilter.normalize` turns `- ‐ ‑ ‒ – —` into spaces (it used to delete them, which glued three «кхм»
  into one word the `interjection` regex could not match); `isLikely` drops a text whose every word is an interjection
  before the 2.5 s cap; «ахем» joins the regex. Sound-event words («Сміх») keep the 2.5 s cap unless low-confidence:
  the existing `SoundTagFilterTests.realShortSpeechIsKept` expects `!isLikely("Сміх", 3.0)`, so only interjections —
  which are never a question — lose the cap. Evidence: retest 3 utt 12 (3350 ms, −21.0 dBFS, confident decode, above
  the cap). Kept: a hyphenated word in a question («купівлі-продажу», «будь-ласка», «що-небудь»), an interjection
  followed by words, «Хмара-хмара» (`SoundTagFilterTests.hyphenatedInterjectionsAreDropped`). Grey partials go through
  the same `isLikely` and get the same rule.
- **Retest 3 fix 2: the session speech level is known from the first final ≥ 1 s (`SpeechLevelTracker.minFinals` 3 → 1).**
  Evidence: retest 1 utt 3 (1970 ms, −54.8 dBFS) and retest 3 utt 5 (1130 ms, −57.2 dBFS) were the 2nd clip of their
  session with `level=-`; the first finals were −34.3 / −29.9 dBFS, so both are 20.5 / 27.3 dB below and now drop as
  quiet-short before Groq (`PromptBiasPartialTests.earlyQuietFillerIsDropped`). Calibration replay (PID 25477 timeline,
  `scratchpad/sim.py`): minimum 1, 2 or 3 finals give the same result — 0 of 27 kept finals lost, 16 of 26 noise clips
  dropped (AC-03 test unchanged). Residual risk, accepted: while the level rests on 1–2 finals, a loud first final
  (≥ −31.0 dBFS; 1 of 27 kept finals in the calibration, −25.3) would drop a real short final as quiet as utt 52
  (2370 ms, −51.0) if it came next; from the 3rd final the median is as before. Thresholds (2400 ms, 20 dB, 1000 ms)
  unchanged — no new evidence for them. Partial gating uses the same `speechLevel.level`, so it also applies from the
  2nd utterance; `gateReceivesSessionLevel` now expects `nil` only for the first gate call.
- **Retest 4 fix A: a text with no letter or digit is a hallucination at any length.** `HallucinationFilter.isLikely`
  returns true for a non-empty text made only of punctuation/symbols; an empty text still returns false (handled earlier
  by the transcriber, `SpeechFilterTests` line «`!isLikely("", 0.5)`» kept). Digits count as content («2?», «1990»).
  Evidence: retest 4 utt 1 (852 ms, −57.3 dBFS, first clip, level unknown) emitted a «.» final that joined turn 1.
  Applies to grey partials too (same `isLikely`). Test: `SpeechFilterTests.punctuationOnlyTextIsDropped`.
- **Retest 4 fix B: the uk/ru «attention on screen» filler joins the multi-word outro phrases (dropped at any length).**
  Evidence: retest 1 utt 3 (1970 ms), retest 3 utt 5 (1130 ms), retest 4 utt 8 (2170 ms, −43.6 dBFS, only 10.9 dB below
  the level, so quiet-short cannot catch it; it became turn 2 and started a hint). Whole-text match only — a question
  that contains the phrase plus more words is kept. Test: `SpeechFilterTests.attentionOnScreenFillerIsDroppedAtAnyLength`.

## Retest audit (PID 43975, Desktop app on `dc4aa2b`, 2026-12-08 09:39–09:40, numbers only)
Groq `whisper-large-v3`, cloud for every utterance; no local STT finals. Grey partials are not logged, so only finals
are attributable.
| utt | class | audio_ms | dBFS | Silero max/mean/chunks | level | quiet | keep | groq_prompt | result |
|---|---|---|---|---|---|---|---|---|---|
| 1 | real question | 2810 | −34.3 | 1.00/0.64/6 | – | 0 | 1 | first 443baaec | final |
| 2 | thanks-for-watching filler | 7790 | −19.5 | 0.53/0.12/2 | – | 0 | 1 | first 9032b96d | final, glued into turn 1 |
| 3 | «attention» filler (not in the list) | 1970 | −54.8 | 0.91/0.50/5 | – | 0 | 1 | first 4e1253ca + retry_context 8a9dd76f (avg_logprob −1.01, context_won) | final, glued into turn 1 |
| 4 | thanks-for-watching filler | 6010 | −38.1 | 0.19/0.06/0 | −34.3 | 0 | 1 | first 4e1253ca | final |
| 5 | — | 950 | −43.1 | 0.14/0.10/0 | −36.2 | 0 | 1 | first + retry_context | filtered hallucination |
| 6 | — | 970 | −45.5 | 0.11/0.08/0 | −36.2 | 0 | 1 | first + retry_context | filtered hallucination |
Hypothesis confirmed: both filler finals were longer than 2.5 s (filter cap) and 2400 ms (quiet-short), so neither
rule applied. Open, not fixed: utt 3 (−54.8 dBFS, 20.5 dB below utt 1) passed because the session level needs 3 finals
(`level=-`); it glued 3 junk words into the first question. Candidate follow-up: a level from the first final.

## Retest 2 audit (PID 49273, Desktop app on `5c10d3b`, 2026-12-08 09:51–09:57, numbers only)
Owner verdict: live check passed, questions recognised much better, one question misrecognised. All STT via Groq
`whisper-large-v3`; 20 finals, 16 turns, 1 owner self-test final.
- Outro rule works: `filtered reason=hallucination` on clips longer than both old caps — utt 7 (6430 ms, −41.3 dBFS,
  only the new rule can drop it), utt 18 (3910 ms), utt 4 (2830 ms); 11 hallucination drops in total. No multi-word
  outro final reached the screen.
- Quiet-short pre-drop (R-06): 13 clips `quiet=1 keep=0` (910–1590 ms, −48.8…−60.1 dBFS), none sent to Groq.
- Remaining fillers (all finals, all after a Groq `low_confidence` retry):
  | utt | class | audio_ms | dBFS | Silero max/mean/chunks | level | retry | result |
  |---|---|---|---|---|---|---|---|
  | 2 | single-word thanks | 4950 | −39.9 | 0.71/0.10/2 | – | noprompt_won (avg_logprob −0.47) | final, provisional turn 1 had 7 words, joined redecode (13090 ms) cut it to 5 |
  | 5 | single-word thanks | 5250 | +0.8 (clipped) | 0.57/0.11/2 | – | noprompt_won (−0.47) | same |
  | 40 | laughter sound tag | 3010 | −38.0 | 0.68/0.28/6 | −35.0 | context_won (−0.90) | final, no turn |
  Single-word thanks and sound tags keep the 2.5 s cap by design (`73e7982`); all three were > 2.5 s.
- Misrecognised question: utt 22 (turn 8), 3150 ms, −34.5 dBFS, Silero 1.00/0.81/11, `groq_prompt first` terms=3
  hash ad47aaac, no low_confidence — a confident near-sounding word substitution (not a bank term); the interviewer
  repeated it, utt 23 decoded correctly.
- Latency: `phrase_end_to_final_ms` 1136–1801 for turns 2–16 (first two turns 7079 / 10661 during warm-up and the
  joined redecode).
- Owner chose to fix the three leftovers → `c902dc4` (see «Executor decisions»).

## Next (state at `c902dc4`)
1. Full pipeline on `c902dc4` was started in the background; output →
   `/private/tmp/claude-501/-Users-macbook-Developer-interview-copilot/ff686827-e94f-4815-aed6-d7d91b214f1a/scratchpad/pipeline2.txt`
   (last line `EXIT=<n>`). If absent, incomplete or failed, rerun in the background:
   `swift test --no-parallel && scripts/run-evals.sh && scripts/secret-scan.sh && scripts/check-localization.sh && scripts/build-app.sh`.
2. App not running → `rm -rf ~/Desktop/InterviewCopilot.app && ditto --noextattr --noqtn dist/InterviewCopilot.app ~/Desktop/InterviewCopilot.app && codesign --verify --deep --strict ~/Desktop/InterviewCopilot.app`.
3. Record PASS/FAIL under Checks, commit; tell the owner (Russian) what to check in retest 3: no single «спасибо» / laughter
   tag on screen even on long noise. No push; merge/PR is the owner's decision.

## Retest 3 audit (PID 56405, Desktop app on `c902dc4`, 2026-12-08 10:10–10:14, numbers only)
Owner verdict: live check passed — questions recognised without errors, answers better. Groq `whisper-large-v3` only.
- 8 finals, 5 turns (turn 1 glued twice: 4 → 15 → 18 words); `phrase_end_to_final_ms` 1101–1609 for every final.
- 10 `filtered reason=hallucination` (712–3810 ms); 9 of them after `groq_whisper low_confidence`, none of the low-confidence
  decodes reached the screen. utt 14 (3810 ms, −43.1 dBFS, Silero 0.40/0.11/1, retry context_won) is the new
  `c902dc4` rule at work (> 2.5 s). 13 quiet-short clips dropped before Groq (`quiet=1 keep=0`).
- No single-word thanks, outro or laughter tag in the finals. Two leftovers (finals):
  | utt | class | audio_ms | dBFS | Silero max/mean/chunks | level | why it passed |
  |---|---|---|---|---|---|---|
  | 5 | «attention» filler (same class as retest 1 utt 3) | 1130 | −57.2 | 1.00/0.80/5 | – | not in the phrase list; session level not ready (< 3 finals); glued 3 words into turn 1 |
  | 12 | hyphenated cough interjection («кхм» ×3 joined by hyphens) | 3350 | −21.0 | 1.00/0.36/5 | −31.9 | hyphens removed by `normalize` → one word the interjection regex does not match; also > 2.5 s and confident |
- Candidate follow-ups (not done): (1) split hyphenated repeats in `HallucinationFilter.normalize` (or allow repeated
  interjection groups) and drop interjection-only finals at any length; (2) session level from the first final (or
  1–2 finals) so the quiet-short rule covers the first seconds — retest 1 utt 3 (−54.8 dBFS) and retest 3 utt 5
  (−57.2 dBFS) would both be dropped.

## Retest 4 audit (PID 64153, Desktop app on `8337687`, 2026-12-08 10:35:56–10:36:33, numbers only)
Short exam session (≈ 40 s, 10 clips): 3 finals, 2 turns, 7 filtered (5 `hallucination`, 2 `vad` quiet-short).
- Fix 2 works: from the 2nd final on the gate has a level (`level=-32.7` after utt 5, `-38.1` after utt 8); utt 6
  (1030 ms, −55.2) and utt 10 (970 ms, −59.3) dropped `quiet=1 keep=0` before Groq.
- No interjection or sound tag on screen. 5 `hallucination` drops (1010–14090 ms; 4 after `groq_whisper low_confidence`);
  the log carries no text, so which rule fired is not visible.
- Turn 1 question is clean on screen (redecode of the joined 3522 ms audio, 6 → 4 words; bank card matched 0.776).
- Leftovers:
  | utt | class | audio_ms | dBFS | level | why it passed |
  |---|---|---|---|---|---|
  | 1 | punctuation-only final (no letters) | 852 | −57.3 | – (first clip) | `normalize` gives "" and `isLikely` returns false for an empty text; the final was emitted, joined into turn 1 (provisional 6 words), and took 8975 ms phrase_end_to_final |
  | 8 | «attention on screen» filler (3rd time: retest 1 utt 3, retest 3 utt 5) | 2170 | −43.6 | −32.7 (10.9 dB below) | not in the phrase list, low-confidence retry `context`, too loud for quiet-short; became turn 2, hint started, then `not_a_question` |
- Side effect: utt 8 fed the level (−32.7 → −38.1), so utt 9 (1430 ms, −57.7) was 19.6 dB below and went to Groq (then
  dropped as `hallucination`) — accepted N2 (noise finals feed the median).
- Candidate fixes (not done): (1) drop a final with no letter or digit (punctuation only) before emission; (2) add the
  uk/ru «attention on screen» filler to the multi-word outro phrases (any length) — three retests, never a question.

## Checks
- Merged into `main` by the owner's decision (2026-12-08): PR #11, merge commit `b4ad58e` (COPILOT-26…31).
- Retest 4 fixes (`ad9cb27`: punctuation-only finals dropped, uk/ru «attention on screen» filler added to outro
  phrases): quick `swift test` 832 PASS. Full pipeline on `ad9cb27` (`swift test --no-parallel && run-evals &&
  secret-scan && check-localization && build-app`, `EXIT=0`): **PASS** — 832 tests in 128 suites, 0 failures (no
  wall-clock flake); turn/draft PASS (all sets), bank top1 94.9% top3 100% false 0/12, filter-text 236/236,
  exam-followup 58/58, memory 8/8 · 0/2, materials 23/24; secret-scan 0 findings; l10n 1008 keys 0 missing 0 format
  mismatches; `OK: dist/InterviewCopilot.app`.
- Desktop copy (app not running, `ditto --noextattr --noqtn`) + `codesign --verify --deep --strict`: **PASS** (exit 0).
- Next retest 5 checks: no final made only of punctuation; no «attention on screen» filler line; cough interjections
  still absent; quiet fillers in the 2nd clip dropped (`quiet=1 keep=0`). Not verified: live audio.
- Retest 3 fixes (`8602d10` interjections, `8337687` level from the first final): new tests red before each fix
  (20 + 2 issues in `SoundTagFilterTests.hyphenatedInterjectionsAreDropped`; 5 issues in `PromptBiasPartialTests`), green
  after; `swift build && swift test` PASS after each (829, then 830 tests in 128 suites).
- Full pipeline on `8337687` (`swift test --no-parallel && run-evals && secret-scan && check-localization && build-app`,
  `EXIT=0`): **PASS** — 830 tests in 128 suites, 0 failures (no wall-clock flake); turn/draft PASS, bank top1 94.9% top3
  100% false 0/12, filter-text 236/236, exam-followup 58/58, memory 8/8 · 0/2, materials 23/24; secret-scan 0 findings;
  l10n 1008 keys 0 missing 0 format mismatches; `OK: dist/InterviewCopilot.app`.
- Desktop copy (app not running, `ditto --noextattr --noqtn`) + `codesign --verify --deep --strict`: **PASS** (exit 0).
- Next retest 4 checks: no cough interjections (hyphenated or not) on screen, even on long clips; no junk words glued
  to the first question (log: the 2nd clip of the session shows `speech_gate … level=<number>`, quiet fillers
  `quiet=1 keep=0`). Not verified: live audio.
- Full pipeline on `c902dc4` (`swift test --no-parallel && run-evals && secret-scan && check-localization && build-app`,
  output `scratchpad/pipeline2.txt`, `EXIT=0`): **PASS** — `swift test` 828 tests in 128 suites, 0 failures (no wall-clock
  flake this run); evals: turn/draft PASS (all sets), bank top1 94.9% top3 100% false 0/12 PASS, filter-text 236/236,
  exam-followup 58/58, memory 8/8 · 0/2 PASS, materials 23/24 PASS; secret-scan 0 findings; l10n 1008 keys, 0 missing,
  0 format mismatches; release build complete; `OK: /Users/macbook/Developer/interview-copilot/dist/InterviewCopilot.app`.
- Desktop copy (app not running; `ditto --noextattr --noqtn`) + `codesign --verify --deep --strict ~/Desktop/InterviewCopilot.app`: **PASS** (exit 0).
- Retest 2 fix `c902dc4`: new tests failed to compile before the fix (no `lowConfidence:` / `Transcription.isLowConfidence`);
  after: targeted suites 60/60, `swift test` 828 tests in 128 suites PASS.
- Retest fix `73e7982`: `swift build` PASS; `swift test` 826 tests — 825 PASS, 1 FAIL `TurnRedecodeTests` wall-clock
  (1.20 s vs < 1.0, load ≈ 7), PASS alone with `SpeechFilterTests` / `SoundTagFilterTests` (39/39). New test red before the fix (6 issues).
- Full pipeline on `73e7982` (`swift test --no-parallel && run-evals && secret-scan && check-localization && build-app`):
  **PASS** (EXIT=0) — 826 tests in 128 suites, filter-text 236/236, exam-followup 58/58, memory 8/8 0/2, materials 23/24,
  secret-scan 0 findings, l10n 1008 keys 0 missing 0 format mismatches, `OK: dist/InterviewCopilot.app`. Desktop copy
  (app not running) + `codesign --verify --deep --strict`: PASS.
- Next retest checks: no thanks-for-watching / outro filler on screen (final or grey); watch for short quiet fillers in
  the first 2 finals of a session (utt 3 class, `speech_gate … level=-`).
- `swift test` after P-03/P-04: PASS (823 tests, 128 suites), `PromptBiasPartialTests` 12/12.
- `swift build -c release --product copilot-eval` with `PromptPolicy.swift` + `stt-prompt`: PASS (built).
- `copilot-eval stt-prompt --verbose` (run 1, tree of `e728ff3`): PASS — numbers above.
- P-02 `swift build --build-tests` on `e728ff3`: **FAIL** (intended) — compile errors only for the missing APIs: no
  `SpeechLevel` / `SpeechLevelTracker`, no `GroqWhisperRecognizer.promptLogLine`, no `setPartialSpeechCheck`,
  no `setSpeechGate(withLevel:)`, no `sessionSpeechDB:` argument (plus follow-on type-inference errors).

- Review fixes N1/N5 (`dc4aa2b`): `swift build` PASS, `PromptBiasPartialTests` 14/14 PASS (12 + 2 controls; the
  sound-tag control runs both paths).
- P-05 full pipeline run 1 on `5fe4b50`: **FAIL** (EXIT=1) — `swift test` and all evals PASS, `secret-scan` printed
  «0 findings», then the chain stopped without error text; the checking session had stopped its own run at that point,
  so `check-localization` was most likely interrupted. Superseded by run 4 (same scripts, newer HEAD).
- Run 2 on `dc4aa2b`: **FAIL** — 1 of 825 tests, `TurnRedecodeTests` «A pass over the budget…» (1.71 s vs < 1.0 s
  wall-clock), PASS 3/3 alone. Run 3: **FAIL** — 3 wall-clock asserts (`TurnRedecodeTests` 2.58 s, `OwnerAnswerRedecodeTests`
  1.22 s vs 0.7, `ChainResilienceTests` 3.31 s vs 2.0); machine load average ≈ 10 on 8 cores from other apps. None of
  these suites is touched by COPILOT-31 (same pattern as COPILOT-29 run 1).
- Run 4 on `dc4aa2b`, `swift test --no-parallel && run-evals && secret-scan && check-localization && build-app`:
  **PASS** (EXIT=0) — 825 tests in 128 suites, evals PASS (filter-text 236/236, exam-followup 58/58, memory 8/8 0/2,
  materials 23/24), secret-scan 0 findings, l10n 1008 keys 0 missing 0 format mismatches, release build signed, `OK: dist/InterviewCopilot.app`.
- Desktop copy (`ditto --noextattr --noqtn`) + `codesign --verify --deep --strict ~/Desktop/InterviewCopilot.app`: PASS.
- Re-check of the Desktop copy later the same day: **FAIL** («resource fork, Finder information, or similar
  detritus»; macOS had added `com.apple.provenance` attributes, app not running); `dist/` still PASS. Recopied with the
  same `ditto` command → `codesign --verify --deep --strict`: PASS.
- Cause of the repeated Desktop FAIL (checked after `5c10d3b`): the Desktop is an iCloud Drive (File Provider) folder —
  files carry `com.apple.fileprovider.fpfs#P`, and after the copy the sync adds `com.apple.FinderInfo` to
  `Contents/Frameworks/whisper.framework` and `llama.framework` («Disallowed xattr com.apple.FinderInfo»). `dist/` stays
  PASS. Not a build defect; a strict-verify PASS on the Desktop only holds right after the copy. Owner's choice: keep
  the retest copy outside iCloud-synced folders (e.g. `~/Applications`) or run `dist/InterviewCopilot.app`.
- Independent review: closed (approve with fixes; N1/N5 applied, N2/N3/N4/N6 accepted — see «Executor decisions»).
- Not verified: AC on live audio (owner retest); the stt-prompt eval did not reproduce the bank substitution on
  synthetic audio, so R-03 is backed by the eval ranking only; wall-clock timing tests stay load-sensitive (pre-existing).

## Next (state at `dc4aa2b`)
Owner retest of the Desktop app: (1) no grey live text on sniffs/coughs/noise; (2) no bank-word substitutions in
confident questions; (3) log lines `groq_prompt call=… bytes= terms= sentences= hash=` on every Groq call and
`speech_gate … level= quiet=`; (4) quiet-short noise does not reach Groq. Then the owner decides on merge/PR. No push.

<!-- previous Next (state at 8aac96b) kept below for history -->

Done: P-03/P-04 (`5fe4b50`), docs (`8aac96b`: ARCHITECTURE paragraph + index row, AGENTS §10, evals/README `stt-prompt`).
1. P-05 full pipeline on `5fe4b50` (run 1): `swift test` and evals up to `materials` PASS when last seen, still RUNNING; output →
   `/private/tmp/claude-501/-Users-macbook-Developer-interview-copilot/bd99595c-e3be-4015-a6bc-c8d73e9c6d1f/scratchpad/pipeline1.txt`
   (last line `EXIT=<n>`). If absent or incomplete, rerun:
   `swift test && scripts/run-evals.sh && scripts/secret-scan.sh && scripts/check-localization.sh && scripts/build-app.sh`.
2. Independent review DONE (relay-review, standard → Sonnet medium, fresh subagent, 5 tool calls, diff `25942b2..HEAD`):
   **approve with fixes**, no important findings; Groq retry flow, thread safety, privacy and both partial emission sites
   confirmed. Fixes to apply in the new session (then `swift build && swift test`, commit, rerun the full pipeline):
   - N1 `StreamingTranscriber` partial sites: re-check `lock.withLock { u == utterance && utteranceStart != nil }` right
     after `partialAllowed(...)` (the Silero check widens the window in which a stale partial lands after the final).
   - N5 `PromptBiasPartialTests`: positive controls — same audio without recorded levels / with a speech text must give
     ≥ 1 partial (both `multilingual` arguments), so the «no partial» tests cannot pass vacuously.
   - Accepted without change (note in Executor decisions): N2 noise finals feeding the median (bounded, 9-final median),
     N3 `terms` over-count for a term containing «and/и/та» (log field only), N4 FNV-1a hash is not anonymity for
     guessable prompts (numbers only, accepted), N6 no network-level test of the retry branch (pure helpers tested;
     `callGroqSync` has no injection point).
3. Rebuild if code changed, Desktop copy:
   `rm -rf ~/Desktop/InterviewCopilot.app && ditto --noextattr --noqtn dist/InterviewCopilot.app ~/Desktop/InterviewCopilot.app && codesign --verify --deep --strict ~/Desktop/InterviewCopilot.app`.
4. Short Russian report to the owner: what changed, eval numbers + policy (bank first, context-only retry), retest
   checks (no grey text on sniffs, no bank-word substitutions, `groq_prompt` / `speech_gate level= quiet=` in the log). No push.
