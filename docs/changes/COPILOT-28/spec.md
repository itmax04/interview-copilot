# COPILOT-28: Spec — Slurred & fast speech accuracy

ID: COPILOT-28-spec · Status: **approved** · Date: 2026-12-07 · Links: [intent.md](intent.md), [plan.md](plan.md), [handoff.md](handoff.md)

## Requirements

### Audio Clarity & Cloud STT Pipeline
- **R-01 (Speech clarity preprocessing & wider utterance boundaries):** Add `SpeechClarityProcessor` inside `PCM16WAVEncoder` (first-order 80 Hz high-pass rumble filter at 16 kHz + 95th-percentile amplitude gain normalization with smooth `tanh` soft-knee peak limiting) so transient breath/plosive spikes do not attenuate quiet consonants. Widen live question-channel `preRollMs` (`420 ms`) and `hangoverMs` (`480 ms`) so leading consonants and trailing word endings are not clipped.
- **R-02 (32-layer `whisper-large-v3` default with turbo fallback & 850-char prompt):** Switch `GroqWhisperRecognizer.defaultModel` to `"whisper-large-v3"` with automatic per-key fallback to `"whisper-large-v3-turbo"` on HTTP `429`/`503` before rotating to the next key or local STT, and expand the multipart `prompt` field limit from `400` to `850` characters.
- **R-03 (Skip redundant single-utterance redecode & local 5-bit history overwrite):** Track utterance IDs decoded by Cloud STT (`GroqWhisperRecognizer` as well as `CloudStreamingSession`) in `ListeningController`:
  1. When `utterances.count == 1` and that utterance was already decoded by Cloud STT, `redecodeQuestion` returns immediately (`0 ms`) instead of sending a duplicate HTTP audio request. Multi-utterance (`count >= 2`) turns still run one combined Cloud redecode over the joined slice.
  2. `submitHistoryPass` skips cloud-decoded utterance IDs so local quantized `ggml-large-v3-turbo-q5_0.bin` never overwrites cloud transcripts in `InterviewMemory` / `SessionStore`.

### Full-Bank Vocabulary, Session Subject & Live Adaptation
- **R-04 (Full-bank vocabulary prompt + session subject + live topics):**
  1. Add optional `subject: String` to `SessionConfig` (persisted via `defaultsForNext()`) and expose a compact optional subject/topic input on the no-session start view and session wizard.
  2. Upgrade `RecognitionVocabulary.prompt` (`limit = 800` default) so it packs `sessionSubject`, recent reconstructed session topics (`recentTopics`), stripped domain noun phrases across **all** cards (not stopping after the first 4 full question sentences), and top terms from all materials.

### Exam Follow-Up Boundary Detection
- **R-05 (No sticky topic on standalone named tickets):** In `FollowUpDetector.isExamFollowUp`, remove the `words <= 8` catch-all that misclassified standalone 2–8 word nominal exam ticket titles as follow-ups to the previous question. Classify an exam turn as a follow-up only when it matches `isFollowUp(question)` (explicit follow-up starters or anaphoric references) or short 1–2 word aspect/attribute prompts without a new multi-word independent subject, preserving 100% pass rate on `evals/turn/exam-followup.jsonl`.

### Phonetic Domain Reconstruction, Compound Tickets, Auto-Retitle & Cyrillic Token Budget
- **R-06 (Aggressive phonetic ASR reconstruction & no give-up fallback):** Across `exam`, `interview`, and `regular` system prompts in `PromptBuilder`, instruct the model to act as a phonetic/domain corrector over live ASR output: map phonetically distorted words or broken word boundaries to real, established terminology in the discipline implied by `<session_subject>`, `<cards>`, `<materials>`, and domain canon; strictly forbid inventing non-existent terms to match literal STT typos; and remove the `⚠️ Не розчув точно` give-up instruction and `<stt_warning>` tag.
- **R-07 (Compound multi-part tickets & auto-retitle from reconstructed heading):**
  1. Require the model to reconstruct and answer **all** sub-topics in compound multi-part tickets/questions (reflecting every sub-topic in the `**Bold Heading**` and covering each in the bullets).
  2. Extract the clean first-line `**Heading**` (`ReconstructedHeading.extract`) once complete on primary hints and automatically update `AnswerHistory` entry title, `ActiveTopic` root question/title (on root turns), and `ListeningController`'s live `recentTopics` STT vocabulary.
- **R-08 (RAG relevance gating & Cyrillic token budget):** In `PromptBuilder.user`, gate non-basis `<cards>` to `score >= 0.62` (max 2, clipped to 280 chars) and `<materials>` to `score >= 0.52` (max 2–3 tight chunks, clipped to 300 chars), and compact `<transcript>` / `<interview_history>` on non-follow-up root turns so Cyrillic prompts stay around ~1 900–2 200 input tokens.

## Acceptance Criteria
- **AC-01:** `SpeechClarityProcessor` attenuates < 80 Hz rumble while boosting quiet speech in the presence of a loud transient peak without clipping; unit tests pass.
- **AC-02:** `GroqWhisperRecognizer` defaults to `whisper-large-v3`, sends up to 850-char prompts, falls back to `whisper-large-v3-turbo` on 429/503, and `ListeningController` skips single-utterance redecode and local `whisper_history` for cloud-decoded utterances.
- **AC-03:** `RecognitionVocabulary.prompt` includes terms from late cards (e.g. card #85 of 90), `sessionSubject`, and `recentTopics` within 800 chars; `SessionConfig.subject` persists across `defaultsForNext()` and appears in the start UI.
- **AC-04:** `FollowUpDetector.isExamFollowUp` returns `false` for standalone 2–7 word nominal exam tickets and passes 100% of `evals/turn/exam-followup.jsonl`.
- **AC-05:** `PromptBuilder` includes phonetic ASR reconstruction + compound ticket coverage rules, omits `⚠️ Не розчув точно` / `<stt_warning>`, gates low-score RAG hits, and keeps Cyrillic prompts compact; `ReconstructedHeading.extract` updates card title and `ActiveTopic`.
- **AC-06:** Full verification passes: `swift test && scripts/run-evals.sh && scripts/secret-scan.sh && scripts/check-localization.sh && scripts/build-app.sh`.
