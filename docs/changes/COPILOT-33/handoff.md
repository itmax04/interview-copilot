# COPILOT-33: Handoff

ID: COPILOT-33-handoff · Branch: `feat/copilot-33-hint-latency` (from `main` `7bfe82d`, COPILOT-32 merged via PR #13) ·
Status: **P-01 code committed; full `swift test` crashes (signal 6, origin under check) — P-01 not closed**

## Identity
- Base: `main` `7bfe82d`. Intent + handoff commit: see `git log`.
- Tree clean at the start; no draft code.

## Goal and scope
`intent.md`. Owner picked «Задержка подсказки» on 2026-12-08 out of four candidates (hint latency, UI redesign,
AC-02 eval alone, bank cards from the call review). Key constraints:
- Measure per stage first, then cut waits; every change judged by p50/p90 numbers from the unified log.
- No quality loss: question-check verdicts, COPILOT-32 auto-answer, recognition accuracy unchanged.
- TPM headroom on `openai/gpt-oss-120b` (429 seen in call PID 14337); spare model `groqBackup` already exists.
- AC-02/AC-12 Groq eval of COPILOT-32 folded in, run when the owner provides `GROQ_API_KEY`.

## Done
- Candidates offered to the owner; owner chose hint latency.
- Branch created; `intent.md` and this handoff written; `CLAUDE.md` and `.relay/handoff.md` point at COPILOT-33.

## Verified
- Documents only — `swift build` / `swift test` NOT RUN (no code changed).

## Open
- The ~1.4 s Whisper wait before every hint is a backlog note, not measured on current `main`.
- Whether `groqBackup` took over on the 429s of PID 14337 and what each 429 cost in ms.
- Unmerged `claude/copilot-32-local-gate-bench-cc1b57` may hold local-check latency numbers.

## Executor decisions
- Branch name `feat/copilot-33-hint-latency`.
- AC-02/AC-12 eval kept as a side item, not a separate task (it needs only the owner's key and one command).

## Spec and plan (2026-12-08)
- `spec.md`: current path read from code (turn_end → Whisper redecode, budget 2 s / 6 s precise → Groq check →
  hint; redecode and check never overlap). R-01…R-03 measurement (`hint_timing` line, `copilot-eval latency`,
  baseline on PIDs 14337/22089), R-04 parallel check on provisional text, R-05 early hint on `question`, R-06 redecode
  skip (riskiest, bench-gated), R-07 429 → `groqBackup` without wait + short glue keeps the hint, R-08/R-09 quality
  guard + AC-02/AC-12 eval; AC-01…AC-06.
- `plan.md`: H-01 → P-01 timing + report → P-02 baseline → H-02 (owner picks cuts from numbers) → P-03 R-04/R-05 →
  P-04 R-07 → P-05 R-06 (optional) → P-06 checks + review → H-03 owner call.
- Defaults for H-01: target −400 ms median speech end → first token; re-check if > 2 words differ; short glue ≤ 2
  words; no new UI.
- Checks: documents only — NOT RUN.

## P-01 — stage timing (R-01, R-02; AC-01, AC-02)

| Step | Done | Commit | Checks | Next |
|---|---|---|---|---|
| P-01a | Failing tests `Tests/CopilotCoreTests/HintTimingTests.swift` (stage sum, clamping, paths, log line, hint-only; report on `evals/latency/fixture.log`, legacy logs; gate stamps) + synthetic fixture | `3986055` | `swift build --build-tests` **FAIL** (compile: no `HintTiming`, `LatencyReport`, `Turn.checkedAt`) — expected red | P-01b |
| P-01b | `CopilotCore/Turns/HintTiming.swift` (`HintTiming`, `LatencyReport`); `Turn.redecodedAt/checkedAt/checkOutcome`; `QuestionGate.stamp` + `deliver(outcome:)` (`question`/`fail_open`/`auto_after_wait`, nil for manual/forced); `TurnController.emit` stamps `redecodedAt`; `AnswerController.makeConsumer(requestedAt:)` logs `hint_timing` at first token for `.hint` (draft: `requestedAt = d.startedAt`); `copilot-eval latency [--log]` | see git log «P-01b» | `swift build` PASS; `swift test --filter "HintTiming|LatencyReport|QuestionGateTiming"` **PASS 14/14**; `copilot-eval latency` on fixture prints expected table. Full `swift test --no-parallel` **FAIL ×3**: process crash `freed pointer was not the last allocation` (signal 6) at a different test each run, also with the new suites skipped. Same run on clean `main` started in worktree `/private/tmp/claude-501/s/292963061413/scratchpad/main-wt`, output `…/scratchpad/test-main.txt` (last line `EXIT=<n>`) — result unknown at handoff | decide crash origin |

### Executor decisions (P-01)
- Stage points are rounded first and clamped to be non-decreasing, so stages always sum to `total_ms` (draft requests start before the turn → `queue_ms` 0).
- Output-guard retries log another `hint_timing` for the same turn (rare; report counts lines).
- Report rate limits: hint-provider 429 lines only (`(429)`, `HTTP 429`, `лимит запросов`, `rate limit`), question-check lines excluded.

## Next
1. Read `…/scratchpad/test-main.txt`: if `main` crashes too → pre-existing (Swift runtime/toolchain), record it, rerun until a clean pass or isolate the suite; if `main` passes → the crash comes from P-01b (suspect: larger `Turn` captured in async frames / `QuestionGate.stamp`), bisect by reverting hunks. Then `git worktree remove` the scratch worktree.
1a. Spec updated 2026-12-08 (relayed by the parent session): AC-07 quality guard (every cut behind a flag, on only
   with eval/bench evidence) and R-07 backup-model check — `llama-3.3-70b-versatile` reportedly retired 2026-08-16;
   verify in P-04 (or earlier if cheap), migrate if retired, log the backup HTTP status.
2. When `swift test` passes: P-02 baseline (export unified log of PIDs 14337/22089 if retained, `copilot-eval latency --log`), then H-02. No push.
