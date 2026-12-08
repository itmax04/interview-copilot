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

## Reference: ParakeetAI screen recording (owner video, 2026-12-08, 147 s, numbers and UI states only)
Analysed frame by frame (1 frame / 1–3 s) with the audio classified per second (Apple SoundAnalysis: sneeze at 0 s,
cough 38–43 s, breathing/sniff 87, 105, 141 s).
- ParakeetAI's ticker also shows junk finals: a one-word final after the sneeze and another after the coughs. Its STT
  is not cleaner than ours.
- After a pause the overlay shows a status pill «Checking…» → «Question detected» or «No question». The junk final
  and an incomplete lead-in phrase («…tell me, please, tell me.») both got «No question»: the previous answer stayed,
  no new answer started.
- When the continuation arrived, the accumulated phrases got «Question detected», and the answer's heading was a
  **rewritten clean question** merged from several phrases, without junk. «Checking…» → answer ≈ 1–2 s.
- Owner's reading: ParakeetAI first recognises the whole question, then answers; ours recognises and answers at the
  same time, so a fragment or junk starts an answer and the glued continuation regenerates it.
- Ours today: `TurnDetector` fires after a 1000 ms pause (600 ms after «?»), `TurnController.emit` redecodes and
  delivers, `AnswerController` streams the answer on the raw text; «not a question» is decided by the answer model
  itself (`PromptBuilder.isNoAnswer`, `not_a_question`) — late and costly; a continuation regenerates a new version.

## Owner decisions on the reference (2026-12-08)
- A **question check** step goes **first** in COPILOT-32, before the sound classifier and the bench.
- UI: a status pill like ParakeetAI («checking» → «question» / «not a question»); the previous answer stays.
- Model: a fast small model (Groq), chosen and measured by the executor.
- Answer heading: the **clean question** produced by the check, not the raw transcript.

## Goal
- **Question check (first):** after a turn closes, a fast LLM call over the text accumulated since the last answered
  question returns one of: question + clean question text / incomplete (wait for the next phrase, keep the text) /
  not a question (junk, small talk). Only «question» starts an answer, and the answer uses the clean text. Junk and
  fragments never start an answer; a fragment followed by its continuation produces one answer, not two.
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
