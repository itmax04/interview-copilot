# COPILOT-30: Handoff

ID: COPILOT-30-handoff · Branch: `feat/copilot-30-sound-tag-filter` (from COPILOT-29 `c7d17b3`) · Status: **ready_for_review** (owner live retest pending)

## Goal
Spec R-01…R-06, AC-01…AC-04: Whisper sound tags («laughter», «cough», «Кхм», «Шшш»), subtitle credits and clips
without any trace of speech never become a transcript, a glued question part or an owner answer; quiet real speech
that COPILOT-29 started keeping stays kept.

## Audit of the COPILOT-29 live test (numbers only)
Source: unified log, `InterviewCopilot` PID 16060, 2026-12-08 08:17:41–08:24:45, exam session, Groq Whisper
`whisper-large-v3` (turbo 3× after 429), hints `openai/gpt-oss-120b` on Groq for all 15 questions (17 turn records incl. 2 «detail» refinements). The session file
was read locally only to match utterance IDs; no text is copied here.

| utt | time | audio_ms | avg_logprob | compression | no_speech | outcome |
|---|---|---|---|---|---|---|
| 3 | 08:18:20 | 1110 | −0.86 | 0.50 | 0.24 | sound-event word, glued into turn 1 |
| 16 | 08:19:59 | 1110 | −0.83 | 0.50 | 0.10 | sound-event word in the transcript |
| 19 | 08:20:27 | 1470 | −0.83 | 0.50 | 0.08 | subtitle credit, opened turn 10 (`not_a_question`), then glued into it (`rebuild=new`) |
| 32 | 08:21:55 | 1110 | −0.83 | 0.50 | 0.13 | sound-event word, glued into turn 12 |
| 40 | 08:22:43 | 1030 | −0.88 | 0.50 | 0.06 | sound-event word in the transcript |
| 43, 53, 59 | 08:22:49, 08:23:25, 08:24:03 | 1090, 1070, 1130 | −0.85, −0.86, −0.88 | 0.50 | 0.24, 0.15, 0.03 | sound-event word as an owner answer |
| 25, 28, 42, 51, 52 | 08:20:56 … 08:23:22 | 1010–1170 | −0.72 … −1.33 | 0.43–0.62 | 0.07–0.17 | interjection as an owner answer |
| 60 | 08:24:08 | 2770 | — | — | — | subtitle credit as an owner answer |

- 28 other clips (0.91–2.05 s) were dropped as `filtered reason=hallucination` by the old phrase list.
  `filtered reason=vad`: **0** in the whole session — with cloud STT the Silero gate dropped nothing.
- Path: ~1 s sniff/breath ≥ −60 dBFS → COPILOT-29 cloud keep rule (≥ 600 ms) skips Silero → Groq → bare word
  (brackets, if any, already stripped by `clean`) → `HallucinationFilter` did not know it → cloud `noSpeechProbability`
  was hard-coded 0 → `transcript_final`. Silero numbers were not logged, so how speech-like these clips were is unknown.
- `no_speech_prob` of these clips was low (0.03–0.24): R-04 is a safety net, not the fix for this log; the text rule
  (R-02, R-03) is.
- Misrecognised real questions (not changed here): turn 4 (08:19:01, utt 8, 3190 ms, confident — no retry; garbled
  ordinal, the answer followed the previous topic), turn 7 (08:19:53, utt 15, 4090 ms, confident; one sound turned
  the question into its negation, the answer followed the negation; the owner repeated both). Also turn 15
  (08:24:17, 4870 ms) — a court-instance term misheard, answer built on the misheard term.
- Latency: `first_token ms_from_speech_end` 1554–2571 ms on 11 turns; 3376 (turn 8, `hint_wait_whisper` 1367 ms),
  4566 (turn 11, `stt_ms` 2163), 4831 (turn 12, glued, `hint_wait_whisper` 1102). Groq LLM 429 (TPM 8000) on key 1
  four times; the hint still came from Groq.

## Completed steps
- **P-01 (`77cc3c8`):** branch, intent / spec / plan.
- **P-02 (`3d74562`):** `Tests/CopilotCoreTests/SoundTagFilterTests.swift` (6 tests) + stubs with the old behavior:
  `swift test --filter SoundTagFilterTests` — **FAIL** as intended, 5 of 6 tests, 28 issues.
- **P-03 (`c9f08c0`):** `WhisperEngine.clean` (R-01), `HallucinationFilter` sound events / interjections / credits (R-02, R-03),
  `WhisperResult.noSpeechForGuard` → `Transcription.noSpeechProbability` (R-04), `cloudKeepMinProbability = 0.10`
  (R-05), `speech_gate` log (R-06). `swift test --filter "SoundTagFilterTests|SpeechFilterTests|WhisperEngineTests|PerfectSTTClarityTests"`:
  **PASS** 50/50.

- **P-03 review fixes (`9da7664`):** plain nouns («Музика», «Тиша», «Music», «Silence») removed from sound tags;
  `*…*` stripped only as a whole word-like span (math «2 * x + 3 * y», «a*b and c*d», «**bold**» untouched);
  credit prefix «субтитрував» removed («Субтитрування…» is a question); Latin «mm»/«ts» not interjections;
  `filtered reason=no_speech utt audio_ms no_speech` log when the 0.8 guard drops non-empty text.

## Independent review
Standard tier (Sonnet, medium), one pass over `c7d17b3..HEAD` code, 4 tool calls: no blocking findings. Fixed: 1 (plain
nouns), 2 (asterisk regex), 3 (drop log), 4 (credit prefix), 5 (Latin mm/ts). Not changed: `CloudStreamingSTT.swift:429`
(Deepgram/Speechmatics streaming path) still passes a constant 1.2 s to `HallucinationFilter` — pre-existing, only listed
tag-only texts are affected; 6 (Silero now runs on every cloud segment — accepted, the safe direction on model error).

## Executor decisions
- Sound-tag rule matches only when *every* word of the clip is a sound tag or interjection («Що таке сміх?» is kept);
  common short answers («Так», «Ага», «Ні», «Хто?») are not in the lists.
- Subtitle credits by prefix (no names in code), ≤ 8 words, up to 6 s (the live one was 2.77 s, over the 2.5 s limit).
- Silero floor 0.10 for the cloud keep rule is a conservative guess (COPILOT-29 kept real speech at max 0.2); the new
  `speech_gate` line gives the numbers to tune it after the next live test. Silero now runs on every cloud segment
  (before, ≥ 600 ms segments skipped it): a few ms on the Neural Engine per clip.
- `*…*` is stripped only when it starts with a letter («2*3» stays).

## Checks
- `swift test --filter SoundTagFilterTests` before the fix (P-02): **FAIL** 5/6 tests, 28 issues (intended).
- Targeted `SoundTagFilterTests|SpeechFilterTests|WhisperEngineTests|PerfectSTTClarityTests` after P-03 and after the
  review fixes: **PASS** 50/50.
- Full pipeline on the P-03 commit: **PASS** (exit 0), `swift test` 811/811.
- Full pipeline on `9da7664`, run 1: **FAIL** at `swift test` — 1 issue, the known flaky wall-clock test
  `OwnerAnswerRedecodeTests` «…speculative draft does not wait for Whisper…» (0.94 s vs < 0.7 s; listed in COPILOT-29).
  Rerun alone: **PASS** 8/8. Run 2: **PASS** (exit 0) — `swift test` 811/811; evals turn 36/42/21 premature 0 missed 0,
  bank top1 94.9 % top3 100 % false 0/12, filter-text 236/236, exam-followup 58/58, memory 8/8 0/2, materials 23/24 2/8;
  secret-scan PASS; l10n 1008 keys 0 missing 0 mismatches; build-app «OK: …/dist/InterviewCopilot.app».
- Desktop copy (`rm -rf` + `ditto --noextattr --noqtn` + `codesign --verify --deep --strict`): **PASS** right after the copy;
  `dist/InterviewCopilot.app` verify PASS. (iCloud may add FinderInfo later — see COPILOT-29 handoff; recopy if it fails.)
- Audio evals `scripts/run-evals.sh filter voice` — NOT RUN (need local models; Silero floor change).
- Owner live retest (AC-04) — NOT RUN (owner's).

## Next
1. Owner: live retest — sniff/cough/breathe near the mic; check `filtered reason=hallucination` and `speech_gate … keep=`.
