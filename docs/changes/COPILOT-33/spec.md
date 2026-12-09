# COPILOT-33: Spec — hint latency

ID: COPILOT-33-spec · Status: **approved** (H-01, owner, 2026-12-08, all defaults) · Date: 2026-12-08 · Intent: `intent.md`

## Current path (read from code on `main` `7bfe82d`)
Sequential, per automatic turn:
1. `TurnDetector` closes the turn after the pause → `turn_end` (`speech_end_ms`, `fired_ms`).
2. `TurnController.emit` → `redecode` (`StreamingTranscriber.redecodeQuestion` → `QuestionRedecoder`; budget 2 s, or
   6 s when `PreciseQuestionMode` makes the hint wait for Whisper) → log `redecode … decode_ms` / `redecode_failed`.
3. `deliver` → `QuestionGate` → Groq check (1.2 s race) → log `question_check … ms`.
4. `AnswerController` builds the prompt (bank match) and streams the hint → log `first_token … ms_from_speech_end`.
Steps 2 and 3 never overlap; the hint request cannot start before both are done.

## Requirements

### Measurement (first)
- **R-01** One numbers-only log line per answered turn, `hint_timing turn=… pause_ms redecode_ms check_ms queue_ms
  first_token_ms total_ms verdict path=auto|forced|auto_after_wait|glued provider model retries_429`, where the
  stages add up to `total_ms` = speech end → first token (± 5 ms rounding). No transcript text.
- **R-02** `copilot-eval latency --log <file>` (or `scripts/latency-report.sh`) reads a unified-log export and prints
  per-stage p50/p90/max and counts (turns, 429s, backup-model hints). Works on the existing lines (`turn_end`,
  `redecode`, `question_check`, `first_token`) for old logs; uses `hint_timing` when present.
- **R-03** Baseline: the report run on the owner's last two calls (PID 14337, 22089) if the unified log still holds
  them; otherwise on the owner's next call. Numbers go to the handoff; the logs themselves stay out of the repo.

### Cuts (candidates; the measurement decides which ship — each needs its own before/after numbers)
- **R-04 Parallel check.** Start the question check on the provisional (streaming) text at `turn_end`, in parallel
  with the redecode. When the redecode finishes: same words (normalised) → reuse the verdict; different → re-check
  on the final text only if the verdict could change (provisional verdict `not_question`/`incomplete`, or the words
  differ by more than a threshold, default 2 words). Fail-open and auto-answer rules of COPILOT-32 unchanged.
- **R-05 Early hint on `question`.** On a provisional `question` verdict, start the hint request with the clean
  question immediately; if the redecode then changes the clean question materially (re-check needed), cancel and
  restart. Cancelled requests are logged (`hint_restart`) and counted in the report (they spend TPM).
- **R-06 Redecode skip.** When the streaming final is from the cloud engine with confidence/agreement already high
  (rule chosen from the measurement), skip the Whisper redecode for the hint and keep it only for the transcript
  line. Adopted only if the bench (`evals/`) shows no recognition loss.
- **R-07 TPM path.** On a 429 from `openai/gpt-oss-120b` the hint goes to `groqBackup` (`llama-3.3-70b-versatile`)
  without waiting for the retry window; the report shows how many hints took the backup and their first-token time.
  A glued continuation that only appends ≤ 2 words does not regenerate the hint (reuse the running one).
  **Backup model check (relayed 2026-12-08, not yet verified here):** Groq's deprecations page reportedly lists
  `llama-3.3-70b-versatile` (current `ModelIDs.groqBackup` default) and `llama-3.1-8b-instant` as shut down on
  2026-08-16; suggested replacements `openai/gpt-oss-120b` (= the primary, same TPM bucket — useless as backup) or
  `qwen/qwen3.6-27b`. Before R-07: confirm with Groq's model list/deprecations page; if retired, migrate the default
  and stored settings (as COPILOT-32 did for `groqCheck`), and log the backup's HTTP status
  (`hint_backup status=… model=…`) so a dead backup is visible in the report.

- **R-10 Check on the streaming partial (added at H-02, 2026-12-09).** Baseline shows ≈ 0.4 s of the pause stage is the
  cloud STT final (`cloud_stt stt_ms` p50 416–487). Start the question check on the last streaming partial of the
  closing turn while the cloud final is still pending; when the final arrives: same normalised words → reuse the
  verdict; differs by more than 2 words → re-check on the final. Verdict / `clean` heading used for the answer must be
  the one on the final text whenever they differ (never answer from a stale partial verdict). Flag off by default.
- **R-06 dropped at H-02:** redecode happens once per call (baseline), nothing to win.

### Quality guard
- **R-08** Question-check verdicts, COPILOT-32 auto-answer (4 s), manual/forced bypass and fail-open stay as they are;
  all existing tests and evals pass.
- **R-09** AC-02 / AC-12 Groq eval of COPILOT-32 run when the owner provides `GROQ_API_KEY`; the check's latency from
  it goes into the baseline.

## Acceptance criteria
- **AC-01** Unit tests: `hint_timing` stages sum to the total with a mocked clock; one line per answered turn,
  none for dropped/`not_question` turns. Red before, green after.
- **AC-02** Report: on a synthetic log fixture (in `evals/`), the script prints the expected p50/p90 per stage.
- **AC-03** Baseline numbers (R-03) recorded in the handoff with the log source.
- **AC-04** For every adopted cut (R-04…R-07): unit tests for its edge cases (provisional ≠ final, cancel/restart,
  429 → backup, short glue) and before/after p50/p90 of `total_ms` on the same input.
- **AC-05** Owner call on the final build: median `total_ms` (speech end → first token) lower than the baseline by
  ≥ 400 ms (default target, owner may change at H-01), 0 extra forced key presses vs PID 22089, no complaint about
  wrong hints. Numbers in the handoff.
- **AC-07 Quality guard (owner question «will this hurt quality?», 2026-12-08).** Every speed cut ships **off behind a
  flag** and is switched on only with evidence of no quality loss on the existing evals/bench:
  R-06 (redecode skip) — recognition (WER / question words) on `evals/` STT sets and the noise bench not worse than
  with the redecode; R-04/R-05 (check / hint on provisional text) — verdicts and clean headings from provisional text
  vs final text on the same cases (question-check eval, turn evals, owner clips locally) not worse. No evidence or a
  regression → the flag stays off and the handoff records why.
- **AC-08** R-10: unit tests (partial = final reuse, partial ≠ final re-check on final text, cancel on new speech,
  fail-open unchanged); before/after on the question-check eval and the turn evals with the flag on vs off — verdicts
  and clean headings on final text not worse; stage report shows the check overlapping the STT final.
- **AC-09** Every flag (R-04/R-05, R-07 path, R-10) exists in settings, defaults to off, and has a test that off ==
  current behaviour; turning on is the owner's decision after the evidence in the handoff.
- **AC-06** Full checks PASS: `swift test && scripts/run-evals.sh && scripts/secret-scan.sh &&
  scripts/check-localization.sh && scripts/build-app.sh`; signed app on the Desktop (codesign PASS).

## Defaults for H-01 (owner may change)
- Target: −400 ms median speech end → first token.
- R-04 re-check threshold: > 2 different words.
- R-06 is the riskiest cut (recognition): measured last, adopted only on bench evidence.
- R-07 short glue: ≤ 2 appended words keep the running hint.
- No new UI and no new strings; if a cut needs a UI state, it becomes an owner question at H-02.
