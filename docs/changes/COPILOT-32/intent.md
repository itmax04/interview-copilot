# COPILOT-32: Intent — non-speech vocal sounds and background voices

ID: COPILOT-32-intent · Status: **approved** (owner brainstorm, 2026-12-08) · Date: 2026-12-08 · Previous: COPILOT-31

## Problem
After COPILOT-29…31 (merged), the owner still sees text produced from coughs, wheezing, sniffing, laughter and other
people's voices (post-merge report, `docs/changes/COPILOT-31/handoff.md` «Post-merge noise report»). Why five
retests did not fix it:

1. **Whisper is generative.** It turns any sound into plausible text («кхм-кхм», outro phrases, «attention on
   screen»). COPILOT-30/31 filters judge that text after the fact, one phrase per retest; the set is open-ended.
2. **The gate was opened on purpose.** COPILOT-29 softened VAD/Silero to keep quiet questions; with cloud STT almost
   every segment ≥ 600 ms with speech energy is kept. Silero scores coughs as voice (0.96 and 1.00 on clips 11–12 of
   PID 80254) — it answers «is a voice sounding», not «are there words».
3. **No measurement.** Each fix was tuned to one live retest; the cost in lost quiet questions was never measured.
4. **Background voices are real speech.** A speech/non-speech filter cannot remove them.

## Owner answers (brainstorm, 2026-12-08)
- Sources: all of them — call audio, the owner's room (microphone mode), «Весь Mac»; also the owner's own wheezing,
  coughing and sniffing.
- **In «Звонок» mode the owner's own cough or sniff appears as the interviewer's question.** The call channel
  captures only the call app's output, so this is a leak to be explained first.
- Harm: junk words inside a question and the grey live partial. False hints are secondary.
- Background voices: people next to the interviewer, TV/video, people in the owner's room.
- Trade-off: **losing a question is worse than an occasional junk line.** No loudness threshold may be raised;
  filtering must be by sound type.
- Cloud STT: the owner will buy Deepgram/Speechmatics only if the bench shows it is much cleaner than Whisper.
- Recordings: the owner allows local recordings of their calls for the bench (never committed).
- First step: bench + classifier.

## Goal
- **Leak:** explain and fix how the owner's own sounds reach the question channel in «Звонок» mode.
- **Bench:** a labeled replay set (synthetic: open noise sets, TTS questions mixed with noise; local: the owner's
  recordings, outside the repository) and two metrics reported together — noise that became text (partial, final,
  glued into a question; cloud calls spent) and quiet/short questions lost or damaged.
- **Classifier:** finish the Apple SoundAnalysis draft (uncommitted on `feat/copilot-32-non-speech-filter`) so that
  nonverbal windows are cut out of a segment rather than deciding for the whole segment; a cough next to a question
  must not keep the cough, and must not drop the question.
- **Agreement check (candidate):** local Parakeet hears almost nothing while Whisper returns a phrase → hallucination;
  adopted only if the bench shows no loss of quiet ru/uk questions.
- Grey partials and finals use the same decision.

## Non-goals (this task)
- Raising loudness thresholds or shortening VAD (conflicts with «a lost question is worse»).
- Buying or adding a cloud STT provider; a bake-off only if the bench shows Whisper is still the main junk source.
- Background voices of a single nearby talker (voiceprint of the interviewer, relative level): designed after the
  bench shows how often they occur; TV/crowd may be covered by the classifier's `babble`/`chatter`/`crowd` classes.
- New dependencies beyond system frameworks.

## Notes
- Apple `SNClassifySoundRequest(.version1)` (checked 2026-12-08): 303 classes, among them cough, laughter, giggling,
  belly_laugh, chuckle_chortle, snicker, sneeze, breathing, gasp, sigh, hiccup, snoring, babble, chatter, crowd,
  whispering, speech; no wheeze or throat-clearing class; window 0.5…15 s.
- `saveQuestionAudio` saves only question turns; discarded noise segments are not saved — the bench needs a local
  option that also keeps discarded segments (numbers-only sidecar, same retention rules).
