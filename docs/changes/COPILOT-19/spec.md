# COPILOT-19: Spec

ID: COPILOT-19-spec · Status: **draft** · Version: 1 · Date: 2026-11-24
Links: [intent.md](intent.md), [plan.md](plan.md), [handoff.md](handoff.md)

## Starting point
Branch `feat/copilot-19-stt-bakeoff`, cut from `feat/copilot-18-mic-toggle` at 0a7b504 (same tree as `main` 5729160).
The app produces question text in two slots:
- **Slot F (fast)** — the turn text and the hint text without waiting: Parakeet v3 whole-question re-decode with the session language
  hint (`QuestionRedecoder`, COPILOT-15/17). Decode ≈ 0.2–0.3 s per question.
- **Slot P (precise)** — Whisper with a fixed language (`AppSettings.whisperModel`, default `ggml-large-v3-turbo-q5_0.bin`): the text
  the hint waits for with «Точный вопрос (+2 с)» (uk) and the background history pass (`HistoryPassScheduler`). ≈ 2.2 s per question.

Question audio can be saved (`QuestionAudioStore`, opt-in, `AppPaths.questionAudio`, 16 kHz mono WAV + numbers-only sidecar,
retention 1…90 days, default 14). No clip has been saved yet.

## Terms
- **Clip** — one question WAV, 16 kHz mono. **Source** of a clip: `scripted` (the owner's reading of `evals/stt-bakeoff/script.json`
  through a call), `real` (a real call), `synthetic` (`say` sets already in `evals/`).
- **Live clips** — `scripted` + `real`. Only live clips decide (D1).
- **Candidate** — an engine configuration (R-03). **Baseline** — the current default of a slot.
- **WER** — word error rate after the normalisation of `WordErrorRate.swift` (lower case, ё→е, apostrophes unified, punctuation
  dropped), summed over clips: total errors / total reference words.

## Requirements
| ID | Requirement |
|---|---|
| R-01 | **Script.** `evals/stt-bakeoff/script.json`: 15 synthetic interview / exam questions per language (uk, ru, en), 8–30 words each, at least 2 technical terms per question in half of them (e.g. Kubernetes, PostgreSQL, Kafka, Swift, REST), each item `{id, language, text, terms[]}`. Synthetic text only (no personal data). Reading instructions in `evals/README.md` (one question per turn, pause ≥ 3 s, mic toggled off with ⇧⌘M so only the call channel is heard) |
| R-02 | **Bake-off folder outside the repository.** `AppPaths.root/stt-bakeoff/` with `clips/` (WAV + sidecar copies) and `references.tsv`; directory mode 700, files 600, excluded from Time Machine backup (same as `question-audio/`). Not subject to the question-audio retention purge. `SessionController.deleteAll` («Удалить всю историю») also removes the whole folder. Nothing in it is ever printed to logs; the repository gets aggregate numbers only |
| R-03 | **Candidates** (D3). Slot F: `parakeet` (Parakeet v3 + language hint, whole clip). Slot P: `whisper-small` (q5_1), `whisper-medium` (q5_0), `whisper-turbo` (large-v3-turbo q5_0, baseline), `whisper-large-v3` (q5_0, new model file, R-07), each with the fixed language and full context; plus `whisper-turbo+vocab` and `<best Whisper by WER>+vocab` with the vocabulary prompt (R-04). A candidate whose model file is missing is reported `NOT RUN`, not skipped silently |
| R-04 | **Vocabulary prompt.** `VocabularyPrompt.build(profile:)` in CopilotCore: distinct technical terms (Latin-script words and known product names) from the profile's `questions.yaml` and `job.md`, most frequent first, joined with ", ", capped at 200 characters (well inside Whisper's 224-token prompt). Empty profile → empty prompt → no `initial_prompt`. Built at run time, never written to disk or logs. Unit tests on `profile.example/` |
| R-05 | **`copilot-eval` options.** `stt` accepts `--vocab-profile <dir>` (builds R-04 and passes it as `prompt`); output gains `peak_mem_mb` per run (already printed) and stays parseable by the current regex. `stt-parakeet --lang xx` passes the language hint (already does; covered by a test or an explicit check in the handoff) |
| R-06 | **Bake-off script** `scripts/stt-bakeoff.py` (Python 3 stdlib only, no new dependency), commands: `collect` — copy new WAV+sidecar pairs from `question-audio/` into `stt-bakeoff/clips/`, append rows to `references.tsv` (`file, language, source, verified, reference`) with a draft reference: for `scripted` the script line with the lowest WER against the `whisper-turbo` text if that WER ≤ 0.5, otherwise the `whisper-turbo` text itself; `verified=no` until the owner sets `yes`. `run` — decode every `verified=yes` clip (and the synthetic sets) with every candidate, compute R-08 and write per-clip results (with texts) into `stt-bakeoff/results/` and an aggregate report (numbers only) into `evals/results/stt-bakeoff-<date>.md`. `self-test` — WER, bootstrap and decision-rule checks on built-in toy data (no models needed) |
| R-07 | **New model file.** `ggml-large-v3-q5_0.bin` from the official `ggerganov/whisper.cpp` model repository (the same source as the existing Whisper files). SHA256 recorded in `models.sha256` and verified after download; not downloaded by the app or `fetch-models.sh` by default. ADR-0001 gets a dated amendment listing the file (no new package). If the file does not exist at the official source, `whisper-large-v3` is NOT RUN and the reason is recorded |
| R-08 | **Metrics per candidate × language × source:** clip count, reference words, WER, term recall (scripted clips: share of `terms` found in the hypothesis), decode time median and p90 (ms, `elapsed_ms` of `copilot-eval`, model already loaded, same Mac — the owner's M1 8 GB), real-time factor, `peak_mem_mb`. Paired bootstrap per language: 10 000 resamples of live clips, share of resamples where the candidate's WER < the baseline's |
| R-09 | **Decision rule (fixed before the run, D4).** For each language with **≥ 15 verified live clips**, within each slot, a candidate replaces the baseline when all hold: (a) live WER lower by **≥ 15 % relative**; (b) bootstrap share **≥ 0.95**; (c) decode p90 within the slot budget — F ≤ 500 ms, P ≤ 3000 ms; (d) `peak_mem_mb` of `copilot-eval` ≤ 1200 MB, and the built app's footprint with that model ≤ 1.5 GB (ADR-0001 AC-05, checked at H-2). Among several passing candidates the lowest WER wins. Languages with fewer clips: report only, no change. A Whisper win **against Parakeet** in ru/en (which would mean waiting +2 s for those languages too) is not applied automatically: it is reported and put to the owner at H-2 |
| R-10 | **Applying a win** (only when R-09 passes). Slot P model win → `AppSettings.defaultWhisperModel` changes; existing settings that still hold the old default migrate (the pattern at `AppSettings.swift:242-246`), an explicit owner choice of another model is kept; the model becomes part of the normal model download with its SHA256. Vocabulary prompt win → new setting `whisperVocabularyPrompt` (Bool, default = the result, decoded with `decodeIfPresent`), the prompt is built from the active profile at session start and passed to the slot P Whisper calls only; Settings → Audio row with a one-line explanation (Russian string + `en.lproj`). Slot F win → not expected (no other candidate fits 500 ms); if it happens, the change is planned with the owner at H-2. No win → no app code change beyond R-02 |
| R-11 | **Privacy.** No clip text, reference or vocabulary prompt in the repository, logs, commits, PR text or messages; the aggregate report has numbers and synthetic script ids only. The scripted recordings carry the owner's voice and stay in `stt-bakeoff/` too |
| R-12 | **Documents.** `evals/README.md` (bake-off section, how to read the script, how to verify references, how to re-run when real calls are added), `AGENTS.md` (§6 data on disk: `stt-bakeoff/`; recipe), `docs/ARCHITECTURE.md` (§4 data on disk, §9 row COPILOT-19, §10 result), `CLAUDE.md` (latest task → COPILOT-19), ADR-0001 amendment (R-07, and R-10 if the default changes) |

## Acceptance criteria
| ID | Criterion | Evidence |
|---|---|---|
| AC-01 | `scripts/stt-bakeoff.py self-test` passes: WER of known pairs, bootstrap share on a constructed clear win (≥ 0.95) and a tie (< 0.95), decision rule cases (win, too few clips, over latency budget, over memory, Whisper-vs-Parakeet in ru held for the owner) | command output in the handoff |
| AC-02 | `VocabularyPrompt` tests: terms from `profile.example/`, dedup, cap 200 characters, empty profile → empty prompt | `swift test` |
| AC-03 | `stt-bakeoff/` permissions 700/600 and backup exclusion; `deleteAll` removes the folder including unreadable files; question-audio purge does not touch it | `swift test` (store/wipe tests) |
| AC-04 | Synthetic run: `run` completes on `evals/audio`, `stt-dense` with every candidate whose model exists, report written, numbers match a direct `copilot-eval` call on two clips | report in `evals/results/`, handoff |
| AC-05 | `ggml-large-v3-q5_0.bin` SHA256 verified against the official source and recorded, or NOT RUN with the reason | handoff, `models.sha256` |
| AC-06 | Live run: ≥ 15 verified scripted clips per language the owner read; report with all R-08 metrics; R-09 decision per language stated with the numbers behind each condition | `evals/results/stt-bakeoff-<date>.md`, handoff |
| AC-07 | If R-09 changes a default: R-10 implemented, migration tests (old default → new, explicit choice kept), localisation check passes, app footprint ≤ 1.5 GB measured with `scripts/footprint-monitor.sh`, owner live check at H-2. If nothing changes: stated with the reason, no app change beyond R-02 | `swift test`, handoff, owner's answer |
| AC-08 | Privacy: `scripts/secret-scan.sh` 0 findings; `git grep` over the branch diff finds no clip text (spot check of 5 references from `references.tsv` against the diff) | handoff |
| AC-09 | Full check passes: `swift test && scripts/run-evals.sh && scripts/secret-scan.sh && scripts/check-localization.sh && scripts/build-app.sh` | handoff |

## Risks
| Risk | Mitigation |
|---|---|
| The owner's own voice on the call channel is treated as echo (voiceprint) and the question is not saved | H-1 starts with 3 test questions and a check of `question_audio_saved` in the log; if none — another reader, or the owner's voice through a second device without the mic toggle, recorded in the handoff |
| Turns split or merge questions, so a clip ≠ one script line | Pause ≥ 3 s; `collect` matches by WER ≤ 0.5 and marks the rest for the owner; unmatched clips may be dropped by the owner |
| 15 clips per language is a small sample | Bootstrap condition (b); the decision is re-run with the same command when real calls are added (D1) |
| large-v3 is too slow / too big for an 8 GB M1 | Conditions (c), (d) reject it; reported, not applied |
| A vocabulary prompt makes Whisper hallucinate the listed terms | WER on clips without those terms is part of the set; the report shows WER separately for clips with and without terms |
| Retention (14 days) deletes real-call audio before `collect` | `collect` after each call; the handoff suggests setting retention to 90 while collecting |

## Alternatives considered
| Alternative | Why not |
|---|---|
| Synthetic audio only | Does not reproduce the call path (codec, echo, live voices) — the actual problem (D1) |
| Wait for real calls before building anything | Blocks the task for an unknown time; the scripted set gives a first answer now and the same pipeline accepts real clips later |
| Extend `scripts/eval-local-stt.py` in place | It hard-codes profiles and has no collect/verify/decision; the new script may reuse its parsing, and the old one is kept for the ADR-0001 history |
| New engines now | Needs new dependencies and an ADR; out of scope (D3) |
