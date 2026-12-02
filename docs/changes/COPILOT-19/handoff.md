# COPILOT-19: Handoff

Branch `feat/copilot-19-stt-bakeoff-v2` (continues `feat/copilot-19-stt-bakeoff`, which was cut from `feat/copilot-18-mic-toggle`, 0a7b504). No push. Spec: [spec.md](spec.md), plan: [plan.md](plan.md).

## Status
| Step | State | Commit | Checks |
|---|---|---|---|
| Intent / spec / plan | DONE (draft, owner decisions D1–D4 of 2026-11-24) | see git log | — |
| P-01 baseline | DONE | see git log | `swift build` PASS; `swift test` PASS 564 tests / 98 suites; `stt-dense` PASS (below) |
| P-02 script | DONE | see git log | JSON loads: 45 items, unique ids, 15 per language, 8–30 words, terms present in text, 9/15 per language with ≥2 terms (checked by generator asserts) |
| P-03 core | DONE | see git log | `swift build` PASS; `swift test` PASS 573 tests / 100 suites (564 + 9 new: 5 VocabularyPrompt, 4 StoreDirectory) |
| P-04 bake-off script | DONE | see git log | `scripts/stt-bakeoff.py self-test` PASS (29 checks, below) |
| P-05 large-v3 model | DONE | see git log | SHA256 verified (below) |
| P-06 synthetic run | DONE | see git log | `run --synthetic-only` exit 0, 7 candidates ok; two clips cross-checked (below) |
| H-1 owner scripted reading | **NOT DONE** — owner did not read the script (clarified 2026-12-02); live decision deferred by owner | — | `collect` NOT RUN (`question-audio/` does not exist) |
| P-07 live run, decision | NOT RUN — no live clips, H-1 not done; R-09 decision not taken | see git log | NOT RUN |
| P-08 apply win (if any) | DONE: no change — R-09 needs ≥15 verified live clips per language, there are 0 | see git log | no app code touched |
| P-09 docs, review, full check | DONE (diff is docs-only) | see git log | below |
| H-2 owner decision / live check | N/A now — nothing to decide; deferred with H-1 | — | — |
| P-10 final handoff | DONE (this section) | see git log | — |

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

### P-06 synthetic run (AC-04) — `python3 -I scripts/stt-bakeoff.py run --synthetic-only --date 2026-11-24`
Report (gitignored): `evals/results/stt-bakeoff-2026-11-24.md`; per-clip texts: `stt-bakeoff/results/run-2026-11-24.json` (private, outside the repo). 14 synthetic clips (6 `evals/audio` + 8 `stt-dense` full questions): uk 6, ru 4, en 4. All 7 candidates ran (`whisper-large-v3+vocab` was picked as "best Whisper + vocab" because large-v3 had the lowest WER; vocabulary from `profile.example`). Synthetic numbers do not decide anything (D1); no R-09 decision was made (0 live clips).

## synthetic clips

| Candidate | Lang | Clips | Ref words | WER | WER with terms | WER no terms | Term recall | Median ms | p90 ms | RTF | Peak MB |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| parakeet | uk | 6 | 99 | 5.1% | – | 5.1% | – | 138 | 228 | 0.03 | 30 |
| parakeet | ru | 4 | 57 | 1.8% | – | 1.8% | – | 101 | 117 | 0.03 | 25 |
| parakeet | en | 4 | 72 | 2.8% | – | 2.8% | – | 131 | 164 | 0.03 | 28 |
| whisper-small | uk | 6 | 99 | 13.1% | – | 13.1% | – | 758 | 920 | 0.13 | 438 |
| whisper-small | ru | 4 | 57 | 1.8% | – | 1.8% | – | 618 | 651 | 0.16 | 439 |
| whisper-small | en | 4 | 72 | 2.8% | – | 2.8% | – | 576 | 604 | 0.13 | 442 |
| whisper-medium | uk | 6 | 99 | 9.1% | – | 9.1% | – | 1928 | 2087 | 0.33 | 1017 |
| whisper-medium | ru | 4 | 57 | 0.0% | – | 0.0% | – | 1647 | 1780 | 0.42 | 1021 |
| whisper-medium | en | 4 | 72 | 0.0% | – | 0.0% | – | 1530 | 1580 | 0.35 | 1020 |
| whisper-turbo | uk | 6 | 99 | 5.1% | – | 5.1% | – | 2420 | 2458 | 0.42 | 749 |
| whisper-turbo | ru | 4 | 57 | 0.0% | – | 0.0% | – | 2300 | 2422 | 0.59 | 748 |
| whisper-turbo | en | 4 | 72 | 0.0% | – | 0.0% | – | 2226 | 2311 | 0.52 | 754 |
| whisper-large-v3 | uk | 6 | 99 | 4.0% | – | 4.0% | – | 3628 | 4168 | 0.64 | 1798 |
| whisper-large-v3 | ru | 4 | 57 | 0.0% | – | 0.0% | – | 3114 | 3448 | 0.80 | 1794 |
| whisper-large-v3 | en | 4 | 72 | 0.0% | – | 0.0% | – | 2986 | 3161 | 0.70 | 1795 |
| whisper-turbo+vocab | uk | 6 | 99 | 4.0% | – | 4.0% | – | 2385 | 2572 | 0.43 | 767 |
| whisper-turbo+vocab | ru | 4 | 57 | 0.0% | – | 0.0% | – | 2217 | 2304 | 0.57 | 762 |
| whisper-turbo+vocab | en | 4 | 72 | 0.0% | – | 0.0% | – | 2266 | 2308 | 0.52 | 768 |
| whisper-large-v3+vocab | uk | 6 | 99 | 3.0% | – | 3.0% | – | 3738 | 4084 | 0.65 | 1809 |
| whisper-large-v3+vocab | ru | 4 | 57 | 0.0% | – | 0.0% | – | 4118 | 5004 | 1.10 | 1811 |
| whisper-large-v3+vocab | en | 4 | 72 | 0.0% | – | 0.0% | – | 3554 | 4040 | 0.83 | 1818 |

Reading: Parakeet decodes in ~0.1–0.2 s with ~30 MB peak; turbo ~2.3–2.5 s / ~750 MB; medium 1.5–2.1 s / ~1020 MB; **large-v3 3.0–4.2 s p90 and ~1.8 GB peak — it will fail R-09 (c) (P ≤ 3000 ms) and (d) (≤ 1200 MB) unless live numbers differ**. Peak MB is `peak_mem_mb` of `copilot-eval` (model + decode, whole process footprint).

Cross-check with direct `copilot-eval` calls (clip `dense/uk1`, turbo, `--lang uk --full-context`; clip `dense/ru1`, Parakeet `--lang ru`; each file passed twice, as the script does):
- `dense/uk1` turbo: direct 2390 / 2355 ms, text identical to the run's text (3 errors / 19 words in the run); run value 2448 ms — within 4 %.
- `dense/ru1` Parakeet: direct 183 / 121 ms, text identical to the run's text (1 error / 18 words); run value 111 ms. The first direct call includes warm-up, which the script drops. PASS. This also covers R-05 for `stt-parakeet --lang xx` (the language hint is passed and the text matches).
- The word that Parakeet and turbo got wrong on uk1 is the term "Kubernetes" (heard as «Тюборніц» / «Q-Bornits»): the term problem the bake-off targets.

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

## Next (superseded by «Final state» below)
P-01…P-06 done (tip: P-06 commit). Waiting for H-1: the owner reads `evals/stt-bakeoff/script.json` through Meet (question audio on, retention 90, mic off with ⇧⌘M), then the executor runs `scripts/stt-bakeoff.py collect`, the owner verifies `references.tsv`. After that P-07: `python3 -I scripts/stt-bakeoff.py run --profile <owner profile dir>` and the R-09 decision per language. Expect large-v3 to fail the latency/memory conditions. No push.

## Continuation v2 (2026-12-02)
Work continued on `feat/copilot-19-stt-bakeoff-v2`, cut from `main` at f3c3c1e (P-01…P-06 are already in `main`). The first message said H-1 was done; the owner later clarified that they did NOT read the script and no recordings will come now.

### collect check (numbers only)
- `python3 -I scripts/stt-bakeoff.py collect` → `collect: NOT RUN — question-audio/ does not exist (nothing saved yet)`.
- `~/Library/Application Support/InterviewCopilot/` has no `question-audio/` and no `stt-bakeoff/`; 0 WAV files in `sessions/` or anywhere in the home folder outside synthetic repo/app-bundle test sets (the 15-file `test-call/audio` sets are synthetic, not live). The newest session file is dated 2026-11-30 12:36, i.e. before the reading.
- Live clips: 0 of 45 expected (0/15 for ru, uk, en). P-07 NOT RUN; no R-09 decision. No audio was generated or substituted.
- Likely causes (not verified): the setting «Сохранять аудио вопросов на этом Mac» was off or the build that ran was not one that saves; no call session was running while reading; the owner's voice was treated as echo (spec risk 1); or the session was not ended/saved.

### Next step
Owner: confirm the setting is on (retention 90), start a call session, read 3 questions from a second device, and check that `question_audio_saved` appears in the log / that `question-audio/` gets files. Then executor runs `collect`, owner verifies `references.tsv` (`verified=yes`), then P-07 `run`.

## Final state (2026-12-02): H-1 not done, live decision deferred by owner
- **P-07 NOT RUN** — no live clips (0/45; 0 per language), H-1 not done. No R-09 decision was taken. The only numbers are the synthetic P-06 run; per D1 they decide nothing.
- **P-08 no change** — defaults stay (`ggml-large-v3-turbo-q5_0.bin`; Parakeet for slot F) because R-09 requires ≥15 verified live clips per language. `VocabularyPrompt` and large-v3 q5_0 stay available (`copilot-eval stt --vocab-profile`, opt-in model file) but are not enabled by default. No app code changed in v2 (diff `main..HEAD` is documents only).
- **P-09** — docs R-12: `evals/README.md` bake-off section, ADR-0001 amendment and `docs/ARCHITECTURE.md` §4 / §9 / §10 and `AGENTS.md` §6 data-on-disk entry. Deliberate deviation: `CLAUDE.md` is not changed (its «latest task» stays COPILOT-20 — the highest number; COPILOT-19 is not the latest).
- Review: `sdlc:reviewer` (fresh subagent, Sonnet, documents mode because the diff has no code): approve-with-notes, no code findings; notes F1–F4 (stale status rows, §9 row missing the branch cell, stale «Next» section, CLAUDE.md deviation) fixed here; F5 is a filesystem claim the reviewer could not verify (it was told not to read app data) — verified by the executor via `ls`/`find`.
- Full check (this branch): `swift test` PASS 709 tests / 111 suites (first run, no flake); `scripts/run-evals.sh` exit 0; `scripts/secret-scan.sh` 0 findings; `scripts/check-localization.sh` PASS (955 keys, 0 missing); `scripts/build-app.sh` PASS (`dist/InterviewCopilot.app` built and signed).

### AC evidence
| AC | Status | Evidence |
|---|---|---|
| AC-01 self-test | PASS | P-04: 29 checks, `self-test: PASS` (code unchanged since) |
| AC-02 VocabularyPrompt tests | PASS | `swift test` 709 passed incl. `VocabularyPromptTests` |
| AC-03 permissions, deleteAll | PASS | `StoreDirectoryTests` in the same run |
| AC-04 synthetic run | PASS | P-06 (report gitignored) |
| AC-05 large-v3 SHA256 | PASS | P-05, oid match |
| AC-06 live run, R-09 per language | NOT RUN | 0 live clips |
| AC-07 default change / H-2 | PARTIAL | "no change" stated with the reason; owner live check not applicable; footprint with large-v3 NOT RUN |
| AC-08 privacy | PARTIAL | secret-scan 0 findings; diff is docs with no clip text; the 5-reference spot check against `references.tsv` NOT RUN (file does not exist) |
| AC-09 full check | PASS | swift test 709, run-evals exit 0, secret-scan 0, check-localization 955 keys 0 missing, build-app OK (dist/InterviewCopilot.app) |

### Unverified
- STT quality of every candidate on the owner's live voice (incl. Whisper vs Parakeet in ru/en, large-v3 and vocabulary prompt gains).
- large-v3 `peak_mem_mb` / app footprint on live clips; `collect` on real files (never ran on real data).
- Later: owner enables «Сохранять аудио вопросов на этом Mac» (retention 90), reads the script or has real calls → `collect` → set `verified=yes` → `run` → R-09 (same command, no new task).
