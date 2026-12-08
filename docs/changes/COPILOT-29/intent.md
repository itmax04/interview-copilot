# COPILOT-29: Intent — clean STT on quiet, slurred and glued speech without losing speed

ID: COPILOT-29-intent · Status: **approved** (owner brief 2026-12-08) · Date: 2026-12-08 · Previous: COPILOT-28

## Problem
The owner's last live test (after COPILOT-28 P-07) kept end-to-end answer latency at 1.56–1.93 s, but the
quality of speech-to-text on quiet, fast and slurred speech dropped. The system log of that run shows six causes:

1. `SpeechClarityProcessor` drove the 95th percentile to 0.56 and applied a per-sample `tanh` above 0.75. The
   instantaneous saturation clips vowel peaks and adds odd harmonics in the 1.5–3.5 kHz consonant band; Whisper
   hears phantom «ф/т/х» and returns random abbreviations.
2. Quiet speech fell to −41…−48 dBFS in a −70 dBFS room. The microphone VAD floor of −45 dBFS cut the phrase on
   quiet syllables, and `SileroSpeechGate` then dropped five real speech segments (`filtered reason=vad`, 0.78–1.78 s each).
3. `RecognitionVocabulary.prompt` was a comma list of single words. `whisper-large-v3` reads the prompt as the
   previous transcript and copies its style (commas, stray abbreviations). Short follow-ups («А друга?») had no
   context of the previous question at all.
4. A short word, 4.2 s of silence and the rest of the phrase were cut from the ring buffer as one 7.0 s clip;
   Whisper hallucinated on the silence and duplicated words.
5. «А друга?» was recognised glued («Адруга»): the turn detector ignored a 1-word phrase, the follow-up detector
   missed the conjunction, `activeTopic` was reset and the compact history (110 chars) made the model answer about
   the first article instead of the second. In exam mode a slurred subject fragment twice got «—» (`not_a_question`).

## Goal
ParakeetAI-grade transcripts on quiet, slurred and glued speech, keeping answer latency at ~1.7–2.2 s:
a strictly linear clarity filter, softer speech gates, a coherent Whisper prompt with the previous question,
a confidence-based cloud retry, no silent gaps inside question audio, glued follow-up handling, and an exam mode
that never answers «—» to subject matter.

## Non-goals
- New dependencies or SDKs outside ADR-0001.
- Sending call audio to a new cloud processor (Gemini) — see the executor decision in handoff.md.
- TCC / Keychain changes.
