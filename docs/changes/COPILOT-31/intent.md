# COPILOT-31: Intent — prompt bias, grey partials of noise, noise before Groq

ID: COPILOT-31-intent · Status: **approved** (task from the COPILOT-30 retest audit, 2026-12-08) · Date: 2026-12-08 · Previous: COPILOT-30

## Problem
The owner's retest of COPILOT-30 (unified log, PID 25477, 08:49:41–08:55:15, exam session, audit at the end of
`docs/changes/COPILOT-30/handoff.md`; numbers only):

1. **Confident misrecognition.** utt 21 (3430 ms, −33.0 dBFS, Silero max 1.00) was decoded by Groq
   `whisper-large-v3` without the low-confidence retry into words that exist in the profile's card bank (one of them
   only once). The Whisper `prompt` is built from the rarest card phrases plus the previous question
   (`RecognitionVocabulary.prompt`). Hypothesis: the bank prompt pulls a confident decode toward bank words. It
   survived COPILOT-28 and COPILOT-29 and cannot be checked from the log because the prompt is not logged.
2. **Grey partials of noise.** While a sniff or cough lasts, the local engine's live partial
   (`StreamingTranscriber.runPartial` → `.partial`) is shown in grey; Silero and `HallucinationFilter` only judge the
   closed segment, so the partial appears first and disappears on `.discarded`.
3. **Silero floor never fires.** `SileroSpeechGate.normalizedForVAD` lifts −52…−61 dBFS noise to full scale: on the 26
   noise clips of the retest Silero max was 0.18–1.00, while one real phrase (utt 52) had max 0.16. Energy separates
   better: kept speech −25…−53 dBFS, noise −41…−61 dBFS (19 of 26 at ≤ −53.5).
4. **Latency.** Every noise clip still costs a Groq call (often two with the low-confidence retry); Groq `stt_ms`
   1.7–3.7 s on 7 segments raised `first_token`.

## Goal
- The Whisper prompt can no longer pull a confident decode toward unrelated bank words; the decision is backed by an
  eval on synthetic data, and every Groq decode logs a prompt fingerprint (numbers only).
- No grey partial is shown for a segment until it looks like speech, and never a sound tag.
- Short quiet noise is dropped before the cloud call; quiet real questions (≈ −50 dBFS, ≥ 2.4 s) stay.

## Non-goals
- New dependencies, new settings, cloud providers other than Groq Whisper.
- Groq latency itself (network); only fewer calls on noise.
