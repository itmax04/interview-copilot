# COPILOT-19: Plan

ID: COPILOT-19-plan · Status: **draft** · Date: 2026-11-24
Links: [intent.md](intent.md) · [spec.md](spec.md) · [handoff.md](handoff.md)

Branch: `feat/copilot-19-stt-bakeoff` (from `feat/copilot-18-mic-toggle`, 0a7b504). Commit after every step; no push. After every step
update `handoff.md`. Quick check: `swift build && swift test`. A command that does not exist is written NOT RUN.

| Step | What | Requirements | Check |
|---|---|---|---|
| P-01 | Baseline: `swift build && swift test` on the branch start (564 tests expected); `scripts/run-evals.sh stt-dense` numbers for the record | — | handoff |
| P-02 | Script `evals/stt-bakeoff/script.json` (45 synthetic questions, terms) + reading instructions in `evals/README.md` | R-01, R-11 | review of the texts (no personal data), JSON loads |
| P-03 | Core: `VocabularyPrompt.build(profile:)`; `StoreDirectory` helper (700/600/backup exclusion) shared by `QuestionAudioStore` and the bake-off folder; `AppPaths.sttBakeoff`; `deleteAll` wipes it; `copilot-eval stt --vocab-profile` | R-02, R-04, R-05 | `swift test` (AC-02, AC-03) |
| P-04 | `scripts/stt-bakeoff.py` `collect`, `run`, `self-test` (stdlib only; WER mirrors `WordErrorRate.swift`; bootstrap with a fixed seed; decision rule R-09 as a pure function) | R-06, R-08, R-09 | `self-test` (AC-01) |
| P-05 | Model `ggml-large-v3-q5_0.bin`: download from the official whisper.cpp model repository, SHA256 check, `models.sha256`, ADR-0001 amendment | R-07 | AC-05 |
| P-06 | Synthetic run on `evals/audio` + `stt-dense` with all candidates; compare two clips with direct `copilot-eval` calls; first report | R-08 | AC-04 |
| H-1 | **Owner: scripted reading.** (1) Settings → Privacy: «Сохранять аудио вопросов на этом Mac» on, retention 90. (2) Start a call session (source «app» or «all system»), press ⇧⌘M (mic off). (3) From a second device in the same Meet, read 3 questions of `script.json`, pause ≥ 3 s each; tell the executor — it checks `question_audio_saved` in the log; if nothing is saved, see the risk in spec.md. (4) Read the rest (45 questions, ~10 min; skip a language you do not speak — that language is then report-only). (5) Executor runs `collect`; owner opens `~/Library/Application Support/InterviewCopilot/stt-bakeoff/references.tsv`, checks the matched script lines, sets `verified=yes` (drop rows that are not one whole question) | R-01, R-02, R-06 | clip counts per language in the handoff (numbers only) |
| P-07 | Live run on verified clips; report; R-09 decision per language with the numbers of each condition | R-08, R-09 | AC-06 |
| P-08 | Only if P-07 changes a default: R-10 (default model + migration, or `whisperVocabularyPrompt` setting + Settings row + strings), tests, `--ui-snapshots` for a new row, footprint with `scripts/footprint-monitor.sh`. Otherwise: record "no change" and why | R-10 | AC-07 |
| P-09 | Documents (R-12); independent review of the diff (fresh subagent, standard tier, relay-review brief); fix findings; full check; `scripts/build-app.sh` | R-11, R-12 | AC-08, AC-09 |
| H-2 | **Owner: decision and live check.** Read the report; for an R-09 hold (Whisper vs Parakeet in ru/en) decide yes/no; if a default changed: install the build, one call or self-test in each changed language — the precise text and «Точный вопрос» latency look right, no memory warning | AC-07 | owner's answer; log numbers in the handoff |
| P-10 | Apply H-2 findings; final handoff with the AC evidence table; ask for acceptance. Later real calls: `collect` → verify → `run`, same rule (no new task needed unless the decision changes) | all | owner acceptance |

Order: P-01 → P-02 → P-03 → P-04 → P-05 → P-06 → H-1 → P-07 → P-08 → P-09 → H-2 → P-10. P-02 and P-05 are independent of P-03/P-04.

Tiers (relay): P-01…P-06 standard (implementation from the spec; P-02 and P-05 could be light, kept in the same session to avoid a
switch). P-07 standard (run and read numbers; the rule is fixed). P-08 standard. P-09 documents light, review standard. No strong
stage: the open trade-offs (audio source, references, candidates, rule) are decided in D1–D4 and R-09.
