# COPILOT-30: Intent — no transcripts from sniffs, coughs and laughter tags

ID: COPILOT-30-intent · Status: **approved** (task from the COPILOT-29 live-test audit, 2026-12-08) · Date: 2026-12-08 · Previous: COPILOT-29

## Problem
The owner's live test of COPILOT-29 (system log, PID 16060, 08:17:41–08:24:45, exam session, 15 hint turns) shows
better recognition but false transcripts from non-speech sounds (the owner has a cold and sniffs):

1. Whisper (Groq `whisper-large-v3`) returns a bare sound-event word (laughter) for ~1.0–1.1 s non-speech clips:
   utt 3, 16, 32, 40 on the question channel and utt 43, 53, 59 while the owner answered. Every one is a
   low-confidence clip (`avg_logprob` −0.83…−0.88, `compression` 0.50, `no_speech` 0.03–0.24). Three of them were glued
   into a question (turn 1 at 08:18:20, turn 12 at 08:21:55) or shown in the transcript.
2. Interjection transcripts of breath / cough / shush sounds (1 word, 1.0–1.2 s, `avg_logprob` −0.72…−1.33) reached the
   owner-answer channel (utt 25, 28, 42, 51, 52).
3. The Ukrainian «subtitles by …» credit — a known Whisper training artifact — was transcribed twice (utt 19, 1.47 s,
   glued into turn 10; utt 60, 2.77 s, owner channel).

Causes: `WhisperEngine.clean` strips only `[…]`/`(…)`; `HallucinationFilter` knows only video endings («Дякую»,
«Спасибо за просмотр»), not sound-event words, interjections or the uk subtitle credit; the cloud result always
reports `noSpeechProbability = 0`; COPILOT-29 keeps every cloud segment ≥ 600 ms ≥ −60 dBFS without looking at Silero,
and the log has no Silero numbers to tell how speech-like those clips were.

## Goal
Non-speech sounds never become a transcript, a glued question part or an owner answer, while quiet real speech that
COPILOT-29 started keeping stays kept.

## Non-goals
- Fixing word-level misrecognitions of real questions (turn 4, turn 7, turn 15 in the same log): reported to the owner
  with proposals, not changed here.
- New dependencies, new cloud processors, new settings.
