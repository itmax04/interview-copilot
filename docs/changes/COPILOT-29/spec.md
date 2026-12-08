# COPILOT-29: Spec — Perfect STT clarity

ID: COPILOT-29-spec · Status: **approved** · Date: 2026-12-08 · Links: [intent.md](intent.md), [plan.md](plan.md), [handoff.md](handoff.md)

## Requirements

### Audio
- **R-01 (Linear clarity processor):** `SpeechClarityProcessor.enhance` has no per-sample non-linearity. It applies a
  2nd-order Butterworth high-pass at 70 Hz (biquad), then linear peak normalisation to `targetPeak = 0.88` with at
  most +24 dB. When the clip has an isolated burst (peak > 2 × the 95th percentile of 20 ms window peaks), it uses a
  smooth per-window gain envelope (5 ms look-ahead attack, 80 ms release) that scales amplitude linearly and keeps
  every window peak ≤ 0.88.
- **R-02 (Quiet syllables survive VAD):** `StreamingTranscriber.microphoneVAD.minSpeechDB = −55 dBFS` (the adaptive
  `noiseFloor + margin` raises it in noisy rooms). Live question channel: `preRoll = 0.45 s`, `hangoverMs = 460`.
- **R-03 (Softer Silero gate):** Silero threshold 0.35; local decoding accepts a segment when its max speech
  probability ≥ 0.38. With cloud STT active (Groq / Deepgram / Speechmatics), only short non-speech noise is dropped
  (max < 0.25); a segment ≥ 600 ms with speech energy is never dropped.
- **R-04 (No silence inside question audio):** `QuestionAudioRange.audio(for:ring:)` reads the ring only when every
  gap between neighbouring utterances is ≤ 600 ms; otherwise it joins the stored utterances with 160 ms of zeros.

### Whisper prompt and confidence
- **R-05 (Coherent prompt):** for a full bank or an active session subject/topic, `RecognitionVocabulary.prompt`
  returns 1–3 short grammatical sentences in the session language (uk / ru / en): the last reconstructed question of
  the session as the previous line («Попереднє питання: …»), the session subject, and whole card phrases / domain
  bigrams (no clipped words). The prompt is ≤ 420 UTF-8 bytes; the Groq prompt clip cuts at sentence boundaries.
- **R-06 (verbose_json and confidence retry):** `GroqWhisperRecognizer` requests `response_format = verbose_json`
  (`temperature = 0`, explicit `language`), parses `avg_logprob`, `compression_ratio`, `no_speech_prob`. When
  `avg_logprob < −0.45`, `compression_ratio > 2.4` or `no_speech_prob > 0.6`, it makes one retry on the same key
  (without the prompt, or on the other model if there was no prompt) and keeps the result with the better
  `avg_logprob`. Confident clips cost 0 extra ms.

### Follow-ups and exam
- **R-07 (Glued follow-ups):** `FollowUpDetector` and `TurnDetector.isShortFollowUp` split a glued leading «а»
  («адруга», «атретя», «аякщо», «ачому», «авцьому», …) before checking, and treat ordinal transitions («а друга»,
  «друга стаття», «третій пункт») and «а в …» continuations («а в кримінальному праві?») as follow-ups.
- **R-08 (Context for short questions):** in `PromptBuilder.user` with `compactBudget`, the shown suggestion in
  `<interview_history>` keeps 190 characters on root turns (was 110), and a question of ≤ 4 words always carries
  `<active_topic>` (the previous topic when the detector decided it was a new question).
- **R-09 (Exam never answers «—» to subject matter):** in exam mode «—» is allowed only for pure connection checks
  («Алло, мене чути?») and a bare thanks/acknowledgement; any phrase with subject words, even a garbled fragment,
  gets an answer.

## Acceptance criteria
- **AC-01:** a pure 900 Hz sine after `SpeechClarityProcessor.enhance` has THD < 1 %; a loud sine is not saturated;
  quiet speech next to a loud burst is raised without clipping. (R-01)
- **AC-02:** −48 dBFS speech over a −70 dBFS floor opens `microphoneVAD`; the Silero policy keeps a 1.6 s segment with
  low probabilities when cloud STT is active and drops short non-speech noise. (R-02, R-03)
- **AC-03:** a 4.2 s silent gap produces `.joined` audio with a 160 ms gap; short gaps still read the ring. (R-04)
- **AC-04:** the Whisper prompt is sentence-shaped, starts with the previous question, contains whole bigrams and is
  ≤ 420 UTF-8 bytes; `verbose_json` is parsed and a low-confidence result triggers exactly one retry. (R-05, R-06)
- **AC-05:** «Адруха», «Адруга стаття», «а друга», «третій пункт» are follow-ups for `TurnDetector` and
  `FollowUpDetector`; `exam-followup` eval stays 100 %; the exam prompt forbids «—» for subject fragments and short
  questions carry `<active_topic>`. (R-07…R-09)
- **AC-06:** `swift test && scripts/run-evals.sh && scripts/secret-scan.sh && scripts/check-localization.sh && scripts/build-app.sh`
  passes; the signed app is copied to the Desktop and passes `codesign --verify --deep --strict`.
