# COPILOT-19: Handoff

Branch `feat/copilot-19-stt-bakeoff` (from `feat/copilot-18-mic-toggle`, 0a7b504). No push. Spec: [spec.md](spec.md), plan: [plan.md](plan.md).

## Status
| Step | State | Commit | Checks |
|---|---|---|---|
| Intent / spec / plan | DONE (draft, owner decisions D1–D4 of 2026-11-24) | see git log | — |
| P-01 baseline | DONE | see git log | `swift build` PASS; `swift test` PASS 564 tests / 98 suites; `stt-dense` PASS (below) |
| P-02 script | DONE | see git log | JSON loads: 45 items, unique ids, 15 per language, 8–30 words, terms present in text, 9/15 per language with ≥2 terms (checked by generator asserts) |
| P-03 core | DONE | see git log | `swift build` PASS; `swift test` PASS 573 tests / 100 suites (564 + 9 new: 5 VocabularyPrompt, 4 StoreDirectory) |
| P-04 bake-off script | DONE | see git log | `scripts/stt-bakeoff.py self-test` PASS (29 checks, below) |
| P-05 large-v3 model | DONE | see git log | SHA256 verified (below) |
| P-06 synthetic run | TODO | — | — |
| H-1 owner scripted reading | TODO | — | — |
| P-07 live run, decision | TODO | — | — |
| P-08 apply win (if any) | TODO | — | — |
| P-09 docs, review, full check | TODO | — | — |
| H-2 owner decision / live check | TODO | — | — |
| P-10 final handoff | TODO | — | — |

## Evidence
### P-01 baseline (branch tip ce75d99)
- `swift build` — Build complete; `swift test` — "Test run with 564 tests in 98 suites passed".
- `scripts/run-evals.sh stt-dense` first answered "NOT RUN — no fixtures"; fixtures (not in Git) were generated with `scripts/make-dense-fixtures.py`, then:
  - chunks WER 26.9% (42/156) [uk 26.3 / ru 16.7 / en 36.4], decode_ms_per_question=330
  - whole WER 4.5% (7/156) [uk 5.3 / ru 2.8 / en 4.5], decode_ms_per_question=115
  - joined WER 7.1% (11/156) [uk 9.2 / ru 2.8 / en 6.8], 117 ms
  - thresholds whole ≤ 8%, joined ≤ 12%, whole ≤ chunks/2 → PASS. (Differs slightly from README 2026-11-20: en chunks 36.4 vs 40.9, `say` output/timing.)

### P-03 core
- `swift test`: first run 1 failure in `OwnerAnswerRedecodeTests` (timing assertion 0.976 s < 0.7 s, unrelated, ran while the machine was busy); the immediate re-run: "Test run with 573 tests in 100 suites passed", suites `VocabularyPromptTests` and `StoreDirectoryTests` passed (AC-02, AC-03).
- R-05 `stt-parakeet --lang xx`: already passes `language` to `transcribeFinal` (`Sources/copilot-eval/main.swift`, same code path as `stt`); numbers check in P-06.

### P-04 `scripts/stt-bakeoff.py` self-test (AC-01)
`python3 -I scripts/stt-bakeoff.py self-test` → 29 lines `PASS …` (WER of known pairs incl. empty/ё/apostrophe, aggregate WER, term match, p90; bootstrap clear win ≥ 0.95, tie < 0.95, noise < 0.95, deterministic; rule: win, <15 clips, only 10 % better, bootstrap 0.90, p90 over budget, slot-F budget 500, memory 1300, lowest WER among passing, exactly 15 %; cross: Whisper beats Parakeet in ru/en held, uk never held, too few clips, not better) and the last line `self-test: PASS`.
`collect` and `run` need real clips / models: `run` is exercised in P-06; `collect` NOT RUN until H-1 (no question audio exists).

### P-05 `ggml-large-v3-q5_0.bin` (AC-05)
- Exists at the official source: `https://huggingface.co/api/models/ggerganov/whisper.cpp/tree/main` lists `ggml-large-v3-q5_0.bin`, size 1081140203, LFS oid `d75795ecff3f83b5faa89d1900604ad8c780abd5739fae406de19f23ecd98ad1` (the same listing gives the turbo oid `3942…a7e2`, equal to the one already in `models.sha256`).
- Downloaded into an empty scratch dir, `shasum -a 256` → `d75795ec…cd98ad1` — **equal** to the oid; then moved to `~/Library/Application Support/InterviewCopilot/models/`. Size on disk 1081140203.
- `models.sha256`: commented opt-in line (so `fetch-models.sh` does not fetch it). ADR-0001: dated amendment 2026-11-24. PASS.

## Facts found while writing the spec (2026-11-24)
- `~/Library/Application Support/InterviewCopilot/question-audio/` does not exist: no question audio has been saved yet.
- Local models: Parakeet v3, Whisper small q5_1, medium q5_0, large-v3-turbo q5_0 (default `whisperModel`); no `large-v3`.
- `WhisperEngine` supports `initial_prompt`, but every caller passes `prompt: nil`.
- `scripts/eval-local-stt.py` (ADR-0001 era) computes WER over a manifest with hard-coded profiles; kept, not extended.

## Executor decisions
- `VocabularyPrompt.build(profile:cards:)` takes the bank cards as a second parameter because `Profile` does not hold `questions.yaml`; `build(directory:)` reads `job.md` + `questions.yaml` of a profile folder (used by `copilot-eval --vocab-profile`). Terms: known product names, tokens with an inner capital / digit, and Latin capitalized words inside Cyrillic lines; small English stop-word list so question phrasings ("Tell me about yourself") do not leak in. Resume and stories are not used (spec: bank and job text).
- `references.tsv` gets a sixth column `script_id` (scripted clips only; used for term recall and nothing else) in addition to the five of R-06.
- `run`: each candidate × language is one `copilot-eval` call over all clips of that language (live + synthetic); the first clip is decoded twice and the first result dropped, so latency is model-loaded. `<best Whisper>+vocab` = best plain Whisper by WER on live clips (all clips if there are none live); if it is `whisper-turbo`, it is the same run as `whisper-turbo+vocab`. Vocabulary profile: `--profile DIR`, default `profile.example`; the owner passes their own profile folder at P-07.
- Reports go to `evals/results/` (gitignored), so aggregate numbers are copied into this handoff.
- `copilot-eval stt --vocab-profile` prints only `vocab_prompt_chars=N`, never the prompt.
- `SessionController.deleteAll` calls `StoreDirectory.deleteAll(AppPaths.sttBakeoff)`; the separate «Удалить сохранённое аудио» button keeps wiping only `question-audio/`.

## Next
P-01 baseline, then P-02…P-06 (standard tier) up to H-1. No push.
