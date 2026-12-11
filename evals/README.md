# Evals — Interview Copilot

Status: **accepted** (2026-10-06) · Date: 2026-10-06 · Links: [spec.md](../docs/changes/COPILOT-01/spec.md) (R-05, R-07, AC-01…AC-04, AC-10)
Datasets are created in plan steps P-05, P-06 and P-12. All data is synthetic: real résumés and transcripts never go here.
Test phrases are intentionally in Ukrainian, Russian and English — the languages the app recognizes.

## Why
Bank search and end-of-question detection are non-deterministic: they depend on the embedding model, thresholds and
transcription quality. Unit tests do not cover them, so datasets with thresholds and baselines are needed.
A run is mandatory when the embedding model, the Whisper model, thresholds or the bank format change.

## `bank` set (AC-04)
- File: `evals/bank/cases.jsonl`. Uses `profile.example/questions.yaml`.
- Line: `{"q": "Пару слов о вашем опыте?", "lang": "ru", "expected": "about-me"}`;
  for a question outside the bank — `"expected": null`.
- Content: ≥ 30 paraphrases of bank cards (≥ 8 per language uk/ru/en; wording does not match the cards' `questions`
  verbatim) and ≥ 10 questions outside the bank.
- Metrics: top-1 accuracy on bank questions, false-match rate on out-of-bank questions, top-3 accuracy.
- Thresholds: top-1 ≥ 85%, false matches ≤ 10%. The score threshold is tuned on this set and recorded here.
- Run: `scripts/run-evals.sh bank` → `evals/results/bank-<date>.txt` (not in Git) and a summary on stdout.
  By default the app configuration is used (model and threshold from settings); `copilot-eval bank --tune --sweep --model …` tunes.
- `--bank <questions.yaml>` (COPILOT-20 R-17): cards from another file instead of `profile.example/questions.yaml` (default unchanged).
  "Bank bloat" check: append `evals/bank/carryover-cards.yaml` (12 invented cards, as the carry-over of a mock interview would add
  them) to a copy of `profile.example/questions.yaml` and run `copilot-eval bank --bank <merged.yaml> [cases.jsonl]`; top-1, top-3 and the
  false-match rate must not be worse than without the extra cards.
- Content (P-06): 39 paraphrases (13 uk, 13 ru, 13 en) and 12 out-of-bank questions; no verbatim matches with the cards.
  Holdout set `evals/bank/holdout.jsonl` (12 + 4) — to check that the threshold is not fitted to the main set.
- **Threshold: 0.74** (bge-m3 Q8_0). A match counts only if the best card is above the threshold and is the right one.

## `turn` set (R-05)
- File: `evals/turn/cases.jsonl` — sequences of transcript segments with pauses.
  Example line: `{"segments":[["Расскажите",0],["о проекте,",300],["который",900]], "expected_turn_at": null}`.
- Cases:
  - a finished question;
  - a pause in the middle of a phrase ("который… сделали в прошлом году");
  - short interjections ("угу", "так");
  - the owner started speaking;
  - a forced turn.
- Metrics: premature turns ≤ 10%, missed turns ≤ 5%, trigger latency = T.
- Line format (P-05): `{"id", "segments": [[text, start_ms, end_ms], …], "expected_turn_at": ms | null,
  "owner": [[from, to], …], "force_at": ms}`; a pair `[text, t]` means start = end = t. The final phrase text arrives
  500 ms after speech ends (as with recognition, P-04). `expected_turn_at` is the end of the question's last phrase.
  A premature turn fires earlier than `expected_turn_at`, without the question's last phrase, or where no turn should
  happen (`null`).
- Content (36): finished questions, mid-phrase pauses (on a function word and on a "thinking" pause of 550–650 ms),
  short interjections, the owner speaking, speaker echo in the microphone, a forced turn; uk / ru / en.
- Run: `scripts/run-evals.sh turn` (or `copilot-eval turn --threshold-ms N --verbose`).
- `turn-glue` set (COPILOT-22 R-15a): `evals/turn/glue.jsonl` (42 synthetic cases, uk / ru / en), run by the same `copilot-eval turn`
  (`scripts/run-evals.sh turn-glue`). Adds `"expected_turns": [{"at": ms, "text": "…", "glued": bool}, …]`: **every** turn the
  detector must fire — the earliest time, the exact text, and whether it continues the previous turn. A missing, extra, early,
  late, differently worded or wrongly glued turn fails the case, and **every case must pass** (no rates). The eval treats the
  re-decoded text as equal to the turn text. Groups: cut-off questions (finished-looking first part after a 1.5–3 s pause, after
  «?» with 1 s, unfinished phrase waits longer instead), long preambles, preamble + 2 s pause + question, a chain of three parts,
  the 4000 ms window edges, owner answered in between, speaker echo during the continuation, backchannel with silence and
  before a continuation, short (1–2 word) continuation, ⌃⌥↩ then a continuation, joined text over 150 words.
  `reset`, `endGlue()`, filtered lines and discarded phrases are covered by `TurnGlueTests`.
- Choosing T (P-05): 400 and 500 ms — 3 premature turns of 34 (8.8%), 600 ms — 1 (2.9%), **700 ms — 0**, 1000 ms — 0.
  The default was 700 ms (R-05): the smallest threshold without premature turns on the set. COPILOT-15 R-09 raises the defaults to
  T = 1000 ms and question pause 600 ms (whole-question re-decode needs the full audio): 0 premature, 0 missed, mean latency 791 ms.

## `turn-manual` set (COPILOT-26 R-14)
- File: `evals/turn/manual.jsonl` — 17 synthetic cases (uk / ru / en), run by `copilot-eval turn` in manual mode
  (`scripts/run-evals.sh turn-manual`). Each line has `segments` as in `turn`, `presses` (ms of the key presses), `"manual": true`
  and `expected_turns` (time, exact text, `glued: false` for every manual turn).
- Covers: presses after a question and at silence, a press mid-phrase (waits for the phrase end), a second press while waiting,
  small talk, a press with nothing new (no repeat), the «?» safety net in uk / ru / en, no safety net while the owner speaks,
  no turn for a question that is too short or has no «?», the 150-word cap (newest words kept), and the 15 s maximum wait.
- Every case must pass (no rates), as for `turn-glue`. Latest result (P-05, unchanged in P-06/P-07): **17/17 PASS**, premature 0,
  missed 0/17. The automatic sets `turn` (missed 0/26, 791 ms) and `turn-glue` (42/42) were unchanged by the same steps.
- Not measured here: real key presses and Input Monitoring (see the COPILOT-26 handoff, spike NOT RUN).

## Audio fixtures (P-04)
- `evals/audio/*.wav` — phrases generated with `say` (uk / ru / en), 16 kHz mono. Used for Whisper measurements and
  `WhisperEngineTests`.
- Synthetic voices only.

## Live script (AC-01…AC-03, AC-10)
- `evals/live-script.md` — 15 questions (5 uk, 5 ru, 5 en) for the H-4 call: some paraphrase cards, some are outside the
  bank, one long question with a pause in the middle.
- Metrics from logs: `scripts/metrics.py` (median and p90 of `phrase_end → transcript_final`, `turn_end → card_shown`,
  `turn_end → first_token`).

## Baseline
Filled in by the executor in P-06 and P-12: date, commit, models, thresholds, results.

| Date | Commit | Embedding model / Whisper | Threshold | bank top-1 | False | turn premature / missed |
|---|---|---|---|---|---|---|
| 2026-10-06 | P-05 (after `e836139`) | — / whisper small q5_1 | T = 700 ms | NOT RUN (P-06) | NOT RUN (P-06) | 0% / 0% (34 cases) |
| 2026-10-06 | P-06 (after `61bfd6d`) | bge-m3 Q8_0 / whisper small q5_1 | 0.74; T = 700 ms | 94.9% (holdout 91.7%) | 0% (holdout 0%) | 0% / 0% |
| 2026-12-02 | COPILOT-20 P-06 | bge-m3 Q8_0 / — | 0.74 | 94.9% (holdout 91.7%); with 12 carry-over cards (32 cards): 94.9% (holdout 91.7%) | 0% (holdout 0%) in both | not run |

## `exam-followup` set (COPILOT-17, R-03/R-04)
`evals/exam-followup/cases.jsonl` (48 synthetic phrases uk/ru/en, in Git): 24 question openers that must start a new ticket
(`opener-new`) and 24 clarifications that must stay in the ticket (`followup`). Run: `scripts/run-evals.sh exam-followup`
(no models). Threshold: all cases correct.

## `filter` set (COPILOT-05, R-02, R-05; AC-01, AC-02, AC-04)
- **Text** — `evals/filter/text-cases.jsonl` (214 cases, in Git): phrase, menu language, channel, expected keep/drop.
  Run: `scripts/run-evals.sh filter-text` (part of the default run, no models needed). Threshold: all cases correct.
- **Audio** — `scripts/make-filter-fixtures.py` generates 56 files in `evals/audio/filter/` (not in Git): uk/ru/en questions
  with technical terms (voices Milena, Lesya, Samantha) and the same over music; "TV" in de/fr/en (Anna, Thomas, Daniel,
  Fred, Karen) quieter than the question; noise without speech (white, "street", keyboard, 50 Hz hum, music). Manifest —
  `evals/filter/audio-cases.json`. Run: `scripts/run-evals.sh filter` (needs Parakeet and Silero). One file = one
  utterance: Silero → Parakeet → language filter.
- Thresholds: foreign language dropped ≥ 90%; wanted phrases lost ≤ 5%; questions with terms never dropped; noise without
  speech — ≤ 1 utterance.
- **Silero threshold: 0.5** (maximum speech probability over 256 ms chunks). On the set: speech 1.00, noise and silence below 0.5.

| Date | Configuration | Foreign language | Wanted lost | Terms kept | Noise → utterances |
|---|---|---:|---:|---:|---:|
| 2026-10-23 | no filters (0.1.11) | 0/16 | 0/20 | 8/8 | 0/20 |
| 2026-10-23 | Silero + language filter (0.2.0) | **16/16** | 1/20 (uk question over music recognized as Polish) | 8/8 | 0/20 |

## `voice` set (COPILOT-05 R-03, AC-03)
- `scripts/make-voice-fixtures.py`: "owner" samples Milena (ru), Lesya (uk), Samantha (en) and 4 phrases each from 8 macOS
  voices, plus the owner's voice in another language (Milena in English, Lesya and Samantha in Russian). Audio —
  `evals/audio/voice/` (not in Git), manifest — `evals/filter/voice-cases.json`. Run: `scripts/run-evals.sh voice` (needs CAM++).
- The threshold is personal: `VoicePrint.recommendedThreshold` = spread of the sample chunks − 0.08, within 0.55…0.85.
  0.85 is the highest threshold at which the own synthetic voice is accepted 100%: other voices rejected 92–93%.

| Date | Threshold | Own voice | Own voice, other language | Other voices | Own accepted | Others rejected | CAM++ per utterance |
|---|---|---|---|---|---:|---:|---:|
| 2026-10-23 | auto (0.85) | 0.89–0.97 | 0.88–0.95 | 0.33–0.90 (median 0.67) | 18/18 | 89/96 (93%) | ~0.2 s |

Apple's synthetic voices are similar to each other (Milena↔Lesya up to 0.89); live voices differ more, but the owner's
live voice also varies more — so the threshold is personal and checked on the live voice (H-2).

## `stt-dense` set (COPILOT-15 P-02, AC-01)
- Why: phrase-by-phrase recognition of dense speech loses words at the chunk cuts; one pass over the whole question does not.
- `scripts/make-dense-fixtures.py`: 8 questions (6 uk/ru from the experiment + 2 English), texts and cut points in
  `evals/stt-dense/texts.json`. Audio — `evals/audio/stt-dense/` (not in Git).
- Run: `scripts/run-evals.sh stt-dense` or `copilot-eval stt-dense [parakeet-dir] [fixtures-dir] [--verbose]` (needs the
  Parakeet model; exit 2 = NOT RUN when fixtures or model are missing).
- Modes: `chunks` (each phrase decoded separately), `whole` (one pass over the question), `joined` (phrases joined with gaps).
  Thresholds: whole ≤ 8%, joined ≤ 12%, whole ≤ chunks / 2.

| Date | chunks WER | whole WER | joined WER | Decode per question (as printed by the eval) |
|---|---:|---:|---:|---|
| 2026-11-20 | 28.2% (uk 26.3 / ru 16.7 / en 40.9) | 4.5% (uk 5.3 / ru 2.8 / en 4.5) | 7.1% | 1557 / 266 / 171 ms |

### Replay of a dense call (COPILOT-15 P-12, AC-02/AC-03) — live only
Play the `stt-dense` audio (or `evals/audio/test-call`) through the app as a call, then `scripts/metrics.py --last 15m`:
`redecode_ms` (median ≤ 2000, AC-05 budget) and `turn_end → first_token` (≤ 2500, includes the re-decode). NOT RUN without a live session.

## `stt-bakeoff` set (COPILOT-19 R-01, R-06) — live-call STT comparison
- Script: `evals/stt-bakeoff/script.json` — 45 synthetic questions (15 uk / 15 ru / 15 en), 8–30 words, `{id, language, text, terms[]}`;
  9 of 15 per language carry two or more technical terms. No personal data. Recordings, references and results stay in
  `~/Library/Application Support/InterviewCopilot/stt-bakeoff/` (outside Git, mode 700/600, excluded from backup).
- How to read it (scripted reading through Meet):
  1. Settings → Privacy: «Сохранять аудио вопросов на этом Mac» on, retention 90 days.
  2. Start a call session (source «app» or «all system»), press ⇧⌘M so the microphone is off and only the call channel is heard.
  3. From a second device in the same Meet read the questions of `script.json` aloud, **one question per turn, pause ≥ 3 s** after each.
     Read the text as written; the Latin terms are pronounced as an interviewer would say them.
  4. After the call: `scripts/stt-bakeoff.py collect` copies new clips to `stt-bakeoff/clips/` and writes `references.tsv`
     (`file, language, source, verified, reference`) with the best matching script line as a draft.
  5. Open `references.tsv`, check each reference against what was actually said, set `verified=yes`; delete rows that are not one whole question.
- Run: `scripts/stt-bakeoff.py run` (verified clips + synthetic sets, every candidate whose model file exists) →
  per-clip texts in `stt-bakeoff/results/` (private), numbers-only report in `evals/results/stt-bakeoff-<date>.md`.
  `scripts/stt-bakeoff.py self-test` checks WER, bootstrap and the decision rule without models.
- Real calls: save question audio (same setting), `collect`, correct the draft references, `run` again — same rule (spec R-09).

## `stt-prompt` set (COPILOT-31 R-02) — Whisper prompt bias
- Cases: `evals/stt-prompt/cases.json` — 19 synthetic exam questions (uk/ru): 13 «decoy» (the bank holds a near-sounding
  rare phrase), 6 «term» (the bank holds the spoken rare term), each with a previous question and a subject.
- Audio: `python3 -I scripts/make-prompt-fixtures.py` (macOS `say` → `evals/audio/stt-prompt/`, not in Git).
- Run: `swift run -c release copilot-eval stt-prompt [model.bin] [--verbose]` — local `ggml-large-v3-q5_0.bin` (same
  model family as Groq `whisper-large-v3`), clean + white noise at SNR 6 dB, ≈ 114 decodes; not part of `run-evals.sh`.
- Policies: `none` (no prompt), `bank` (production prompt: previous question + subject + card phrases), `context`
  (previous question + subject), `guarded` (bank, falls back to `none` when a bank-only word is not confirmed by it).
- Output per policy: `stt-prompt: <policy> WER … bank_intrusions=… decoy_words=… term_hits=…/…`. A bank intrusion is a
  distinct normalized word present in both the source cards and the bank part of the sent prompt, and absent from the reference and context. Term hits require the complete normalized reference term.
- Rule (R-03): the production prompt may not add more bank intrusions than `none`. Original five-character-prefix scoring (2026-12-08): none 10.7% / 0 /
  46 of 54, bank 8.3% / 0 / 49, context 12.7% / 0 / 48, guarded 9.9% / 0 / 47 (guard retries on 24 of 38 decodes).

With complete-word scoring on the same fixtures, all four policies yielded zero bank intrusions and zero decoy words. Term hits (out of 54) were 40 for `none`, 44 for `bank`, 40 for `context`, and 41 for `guarded`. WER was unchanged. The guard would retry 26 of 38 clips.

- COPILOT-32 R-20: `ownerTerms` (synthetic owner term bank per language) adds the policies `terms` (bank prompt + owner
  terms, `RecognitionVocabulary.prompt(ownerTerms:)`) and `terms-guarded`; every policy also reports `owner_intrusions`
  (decoded owner-term words found in neither the reference nor the context). Terms enter the live prompt only if
  `terms` has no more intrusions than `bank` and the noise bench shows no more noise → text.
- COPILOT-42 R-06: policy `it` (bank prompt + `RecognitionVocabulary.cyrillicITTerms`) and `it_intrusions` (decoded
  IT-list words in neither the reference nor the context) on every set; `--cases evals/stt-prompt/it-cases.json` is a
  synthetic IT set (16 cases: 12 `term`, 4 `decoy`), audio by `scripts/make-prompt-fixtures.py --cases …`. The live
  prompt gets the IT terms only if `it` has more term hits than `bank` and no more intrusions or decoy words.

## `noise-bench` set (COPILOT-32 R-13, AC-05, AC-10) — noise → text and lost questions together
- Cases: `evals/noise-bench/cases.json` — 38 synthetic cases: 12 noise-only (6 ESC-50 clips: cough, laughter, breathing;
  native level and −12 dB), 18 `say` questions ru/uk/en (normal −26 dBFS; ru/uk also quiet −40 dBFS, incl. one-word
  «Почему?», «А чому?»), 8 mixes (noise before / after / under a question, two of them quiet). Synthetic bank per
  language (subject, card questions, owner terms) for the Whisper prompt.
- Audio: `scripts/replay-vocal-noise.sh --fixtures` — ESC-50 clips from GitHub at a pinned commit, each checked against
  the SHA256 in the manifest (downloaded to a fresh temporary folder first), and macOS `say` questions → 
  `evals/audio/noise-bench/` (not in Git). ESC-50 is CC BY-NC; the clips are used locally only.
- Run: `swift run -c release copilot-eval noise-bench [--policy current|terms|none] [--verbose] [--only <id part>]
  [--local <dir> [--local-lang uk]]`. Path: `StreamingTranscriber` with the live call-channel VAD (pre-roll 0.45 s,
  hangover 460 ms), Silero in cloud mode with a known session level (−27 dBFS), partials on Parakeet, finals through
  `GroqWhisperRecognizer` whose HTTP transport decodes the posted WAV with local `ggml-large-v3-q5_0.bin` using the same
  prompt and language (no key, no network). Real-time feed (20 ms frames), ~6 min per policy. The P-04 classifier is
  off (fresh `StreamingTranscriber.Config`, not the app's).
- Output: `noise→text` — noise-only cases with a partial / a final, glued words in mixes, cloud calls on noise;
  `questions` — lost (< 50 % of reference words) / damaged (extra or missing words). `--local` reads the owner's
  recordings outside the repository (R-12 `*-d<n>.wav` = noise, other WAV = question audio, lost = no final); without
  it the local part prints NOT RUN.

## `question-check` set (COPILOT-32 AC-02) — live Groq question check

`evals/question-check/cases.jsonl`: 41 synthetic ru/uk/en cases — real questions (incl. short, quiet-style, with fillers or a
cough word), exam topics, misheard terms with a term list (`must_contain` = the term that must be in `clean`), lead-in +
continuation (`pending`), continuation of an answered question (`answered`), fragments, junk/sound words/subtitle credits,
small talk and monologue. `expect`: `question` or `not_answer` (`incomplete` / `not_question`).
COPILOT-42: kinds `invented` (a term heard as an English phrase, the right Cyrillic term in the pending text, the term
list or nowhere), `leadin` (a sound-alike of «Що таке» / «Что такое» + a term) and `repeated` (the same question heard
differently); `must_not_contain` = parts of words `clean` must not have (an invented term, a misheard lead-in). The
summary adds `no_invented=<ok>/<cases>` and `guarded=<n>` (cases where the novel-term guard sent the raw text).

```bash
GROQ_API_KEY=… swift run -c release copilot-eval question-check --model openai/gpt-oss-20b [--verbose]
GROQ_API_KEY=… swift run -c release copilot-eval question-check --model openai/gpt-oss-20b
```

Reports per model: real questions classified `question` (target 100 %, pass ≥ 98 %), junk rejected, `clean` keeping the terms,
fail-open count, p50/p90 latency (target ≤ 400 / ≤ 800 ms). The key is read from the environment only and never printed;
without it the command prints `NOT RUN` and exits 2. Uses free Groq quota (one request per case; a 429 waits 12 s once).

## `gluing` set (COPILOT-41 R-06) — glued / split words, no network

`evals/gluing/catalog.jsonl`: synthetic uk + ru sentences generated by `scripts/gen-gluing-catalog.py` (`--check` verifies
the file is up to date). Kinds: `glued` (preposition / particle glued to the next word), `tailglued` (conjunction glued to
the previous word), `split` (a term split in two words), `shift` (a boundary moved by one letter), `soundalike` (a term heard
as a non-word or another real word), `clean` (correct sentences, IT words the macOS dictionaries miss, prefix compounds),
`heldout` (IT words never used to tune `GluedWords.itStems`, report only). No case contains a prompt example phrase.
COPILOT-42 R-03: `leadin` (a sound-alike of «Що таке» / «Что такое» + 1–3 words → the question; threshold ≥ 90 %) and
`leadin-clean` (real remarks starting with the same words; 0 changed). The case language stands in for the session
language.

```bash
swift run -c release copilot-eval gluing [--verbose] [--no-it-stems] [--keep-other-forms]
```

Thresholds per language: `glued` exact ≥ 90 %, `clean` changed ≤ 2 % (exit 1 otherwise). Needs the system `uk` and `ru`
spell-checker dictionaries (exit 2 without them). Results depend on the macOS dictionary version.

## `stt-cloud` set (COPILOT-44 R-02…R-05) — Gemini Transcribe Live 1 vs Deepgram vs Groq, network

The same synthetic clips through `gemini-live` (Gemini Live API WebSocket, `GeminiLiveProtocol`), `deepgram` (Nova-3
WebSocket, `DeepgramProtocol`) and `groq` (`whisper-large-v3`, HTTP). Streaming candidates get 100 ms PCM16 chunks at
real time + 300 ms of silence, then end-of-stream (`audioStreamEnd` / `CloseStream`); Groq gets the WAV afterwards.
Latency = end of sent audio → last final text. Vocabulary modes: `none`; `session` = the set's synthetic owner terms +
subject as `customVocabulary` / `keyterm`, and `RecognitionVocabulary.prompt` (cards, subject, previous question, owner
terms) for Groq. Sets: `audio` (6), `noisy` (50: clean, street, music, keyboard, German «TV» speech), `nb-speech` (10),
`prompt` (`stt-prompt` cases + `it-cases`, clean and white noise 6 dB), `noise` (6 noise-only clips: any text is
noise→text). Fixtures: `scripts/make-audio-fixtures.sh`, `python3 -I scripts/make-noisy-fixtures.py`,
`scripts/replay-vocal-noise.sh`, `python3 -I scripts/make-prompt-fixtures.py` (+ `--cases evals/stt-prompt/it-cases.json`).

```bash
swift run copilot-eval stt-cloud --list
GEMINI_API_KEY=… DEEPGRAM_API_KEY=… GROQ_API_KEY=… swift run -c release copilot-eval stt-cloud --report
```

Keys only from the environment (never printed); a candidate without a key is `NOT RUN`. `--candidates`, `--sets`,
`--vocab`, `--limit N` (per set), `--speed` (pacing factor), `--verbose` (texts of synthetic clips). The report
`evals/results/stt-cloud-<date>.md` holds numbers, failure codes, fixed close-reason categories, Gemini frame field names and the
R-05 verdict (`ADOPT` / `REJECT` + failed conditions, baseline Deepgram if it works, else Groq).

## `enhance` set (COPILOT-05 R-04)
- `scripts/make-noisy-fixtures.py`: 10 questions (Milena ru, Lesya uk, Samantha en), clean and over a background —
  "street" (pink noise, SNR 5 dB), music 5 dB, keyboard 5 dB, German "TV" speech 10 dB. Audio — `evals/audio/noisy/`
  (not in Git), manifest — `evals/filter/noisy-cases.json`. Run: `copilot-eval enhance` (needs Parakeet and LocalVQE).

| Date | Background | Parakeet | Parakeet + LocalVQE v1.3 |
|---|---|---:|---:|
| 2026-10-23 | clean | 1.5% | 1.5% |
| 2026-10-23 | street 5 dB | 0.0% | 4.5% |
| 2026-10-23 | music 5 dB | 1.5% | 1.5% |
| 2026-10-23 | keyboard 5 dB | 1.5% | 3.0% |
| 2026-10-23 | "TV" speech 10 dB | 14.9% | 20.9% |
| 2026-10-23 | **total** | **3.9%** | **6.3%** |

Conclusion: noise suppression before Parakeet worsens recognition — off by default (setting marked "experimental").
LocalVQE ~48 ms per 1 s of audio (M1, CPU).

## `materials` set (COPILOT-08 R-06, AC-05)
- `evals/materials/docs/` — synthetic notes: Swift concurrency (uk), system design (ru), company and role (en);
  `evals/materials/cases.jsonl` — 24 questions about the materials in three languages (the expected chunk is a substring)
  and 8 unrelated ones.
- Run: `copilot-eval materials [--threshold 0.xx] [--sweep] [--verbose]` (needs bge-m3). PASS: the right chunk in the
  top 4 for ≥ 90% of questions, chunks attached to unrelated questions — no more than 3 of 8.

| Date | Chunking | Chunks | Threshold | Found in top 4 | Unrelated with a chunk |
|---|---|---:|---:|---:|---:|
| 2026-10-24 | paragraphs merged up to 800 | 8 | 0.45 | 22/24 | 3/8 |
| 2026-10-24 | paragraph = chunk (short ones merged up to 200) | 16 | 0.45 | 24/24 | 4/8 |
| 2026-10-24 | same | 16 | **0.47** | **23/24** | **2/8** |
| 2026-10-24 | same | 16 | 0.50 | 21/24 | 2/8 |

The miss at 0.47 is "реентерабельность" (ru) vs "реентрантність" (uk) in the notes: a rare term in different languages.

### `materials --set law|tech` (COPILOT-35 R-06, report-only)
- `evals/materials-law/` — invented labour-law, civil-procedure and limitation notes (uk, ru; 18 chunks, article numbers
  inside the text); `evals/materials-tech/` — invented security / standards, auth protocols, engineering process, API and
  data-protection notes (uk, ru, en; 17 chunks, ISO / RFC / CVE numbers inside). `cases.jsonl` as for `it`, plus optional
  `"stt": true` (garbled variant) and `"number"` (expected citation number); `"unrelated": true` is informative only.
- Run: `copilot-eval materials --set it|law|tech [--verbose]` or `scripts/run-evals.sh materials-law materials-tech`.
  `it` is the default and keeps its PASS/FAIL line; `law` and `tech` print `REPORT-ONLY` and never fail the run.
  Each set also prints two `materials-gate` lines: at the search threshold 0.47 and at the hint gate 0.52
  (`PromptBuilder`, `compactBudget`): clean / garbled found in top 4, unrelated with a fragment, and `number_kept` — the
  expected number is still in the fragment text after the 280-character clip (a copy of `PromptBuilder.clipped` in the eval).

| Date | Set | Threshold | Clean | Garbled | Unrelated with a chunk | number_kept |
|---|---|---:|---:|---:|---:|---:|
| 2026-12-09 | it (24 / 8) | 0.47 | 23/24 | – | 2/8 | – |
| 2026-12-09 | it | 0.52 (hint gate) | 21/24 | – | **2/8** (0.52, 0.55) | – |
| 2026-12-09 | law (18 + 7 / 8) | 0.47 | 18/18 | 7/7 | 2/8 (0.51, 0.47) | 18/18 |
| 2026-12-09 | law | 0.52 (hint gate) | 18/18 | 7/7 | 0/8 | 18/18 |
| 2026-12-09 | tech (16 + 7 / 8) | 0.47 | 16/16 | 7/7 | 1/8 (0.48) | **11/14** |
| 2026-12-09 | tech | 0.52 (hint gate) | 15/16 | 7/7 | 0/8 | **10/13** (1 not found) |

Thresholds set from this first measurement (not enforced by the script yet; P-05 decides after R-07): found in top 4 ≥ 90%
(clean + garbled together), unrelated with a chunk ≤ 3/8 at 0.47 and ≤ 2/8 at the hint gate (the `it` set sits exactly on
it), `number_kept` — regression floor = measured (law 18/18, tech 11/14), target ≥ 90% (tech misses it: three numbers deep
in a chunk — ISO A.8.28, RFC 9457, DP-POL-04 — are cut by the 280-character head clip). Garbled questions did not miss on
these sets; the sets are small and invented, so this is a floor for regressions, not a field accuracy estimate.

### `materials --level` (COPILOT-36 AC-03, report-only)
- Run: `copilot-eval materials --set it|law|tech --level free|standard|strict|materialsOnly [--verbose]` or
  `scripts/run-evals.sh materials-<set>-<level>` (e.g. `materials-tech-strict`; not in the default list, the default
  lines are unchanged). Adds one `materials-level` line: what reaches the hint prompt on that level — gate 0.52, then
  the R-06 budget from `PromptBuilder.materialBudget` (count = 3 if the top score ≥ 0.64 else 2, + 1 on strict levels;
  clip 280 / 450 / 600 chars). `in_prompt` — the expected chunk is among the excerpts sent; `number_kept` — its number
  survives the level's clip (denominator: found with the number at the gate, as in the gate line); `--verbose` prints
  `CUT_BY_COUNT` / `LEVEL_CLIPPED`.

| Date | Set | Level | Budget | in_prompt | Unrelated with a chunk | number_kept |
|---|---|---|---|---:|---:|---:|
| 2026-12-09 | it | free / standard | 2–3 × 280 | 21/24 | 2/8 | – |
| 2026-12-09 | it | strict / materialsOnly | 3–4 × 450 / 600 | 21/24 | 2/8 | – |
| 2026-12-09 | law | free / standard | 2–3 × 280 | 25/25 | 0/8 | 18/18 |
| 2026-12-09 | law | strict / materialsOnly | 3–4 × 450 / 600 | 25/25 | 0/8 | **18/18** |
| 2026-12-09 | tech | free / standard | 2–3 × 280 | 22/23 | 0/8 | 12/13 |
| 2026-12-09 | tech | strict / materialsOnly | 3–4 × 450 / 600 | 22/23 | 0/8 | **13/13** |

The extra excerpt on strict levels did not change `in_prompt` (the expected chunk was never fourth); the longer clip
keeps the one tech number the 280-character clip drops. The gate is unchanged, so unrelated questions get no more
fragments on any level. R-06 start values kept (no tuning needed on this evidence).

## `bank --first-only` (COPILOT-08 AC-04): why "Prepare" matters
Each card of the example keeps only its first phrasing — as the owner's question before preparation.

| Date | Phrasings | Threshold | top-1 | en / ru / uk | False |
|---|---|---:|---:|---|---:|
| 2026-10-24 | first only (ru) | 0.74 | 48.7% | 10/13 · 4/13 · 5/13 | 0/12 |
| 2026-10-24 | first only (ru) | 0.65 | 79.5% | 12/13 · 8/13 · 11/13 | 0/12 |
| 2026-10-24 | 2+ per language (as after "Prepare") | 0.74 | **94.9%** | 12/13 · 12/13 · 13/13 | 0/12 |
