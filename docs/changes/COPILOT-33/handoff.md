# COPILOT-33: Handoff

ID: COPILOT-33-handoff · Branch: `feat/copilot-33-hint-latency` (from `main` `7bfe82d`, COPILOT-32 merged via PR #13) ·
Status: **P-02 baseline done (H-02 table ready); P-01b crash open — full `swift test` crashes on the branch, clean `main` passes**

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

## P-02 — baseline (R-03, AC-03)
Source: unified log, `/usr/bin/log show --info --predicate 'subsystem == "com.itmax04.interviewcopilot" AND category ==
"metrics" AND processID == <pid>'`, exported to git-ignored `evals/results/latency-pid14337.log` /
`latency-pid22089.log` (numbers only, not committed); `copilot-eval latency --log …` (legacy mode — calls predate
`hint_timing`) + per-line extraction. Nearest rank; ms.

| Stage | PID 14337 (21:31) p50 / p90 | PID 22089 (22:03) p50 / p90 | Note |
|---|---|---|---|
| Speech end → turn end (pause + waiting for the cloud STT final) | 1419 / 10676 | 1401 / 1618 | detector 1000 ms + Groq Whisper final; 14337 p90 = forced turns |
| Cloud STT per segment (`cloud_stt stt_ms`, `whisper-large-v3`) | 416 / 713 (n=20) | 487 / 723 (n=17) | runs before `turn_end`, inside the pause stage |
| Redecode before the hint (`redecode`) | **1 per call** (547) | **1 per call** (461) | the backlog's «~1.4 s Whisper wait before every hint» is **not** per turn on current `main` |
| Question check (`question_check ms`) | 499 / 544 (n=11) | 499 / 546 (n=13) | sequential before the hint |
| Turn end → first token (check + prompt + LLM) | 1049 / 1658 (n=12) | 1258 / 5038 (n=12) | 22089 p90 = the 2 `auto_after_wait` (4 s by design) |
| **Speech end → first token (`first_token ms_from_speech_end`, hint)** | **2886 / 11644** | **2612 / 6656** | owner-felt total |
| Hint 429 (`gpt-oss-120b` TPM 8000) | 2 (not in `metrics` category — report misses them; fix in P-04) | 0 | |

Reading: of ~2.6–2.9 s median, ≈ 1.0 s is the detector pause, ≈ 0.4 s the cloud STT final, ≈ 0.5 s the question
check, ≈ 0.5–0.7 s the hint LLM to first token. R-06 (redecode skip) has almost nothing to win — recommend dropping it.
Biggest candidates: R-04/R-05 (check overlapped with STT/LLM: up to ~0.5 s), R-07 (429 tail), plus a new candidate
the spec lacks: start the check on the streaming partial before the cloud final (overlaps the ~0.4 s STT).
AC-02/AC-12 Groq eval: NOT RUN (no `GROQ_API_KEY` in this session).

## Next
1. **Crash — bisect done 2026-12-08 (blocks P-01 close).** `swift test --no-parallel`, same `.build`, logs in the old
   session scratchpad (gone after cleanup):
   - `main` sources in the branch's build dir: **PASS 939** → not a stale build, the code triggers it.
   - Branch minus app changes (`AnswerController`, `TurnController` = main): crash. Minus `HintTimingTests.swift`: crash.
     Minus `QuestionCheck.swift` changes: crash.
   - **Only `TurnDetector.swift` from the branch (3 optional fields on `Turn`), everything else = main: crash.**
   - Boxing the 3 fields into one `final class TurnStamps` reference (Turn grows 8 bytes): still crash (2/2).
   → Any change to `Turn`'s layout exposes a latent bug (Swift task-allocator corruption, `freed pointer was not the
   last allocation`) somewhere `Turn` lives in an async frame; crash point is random, so the faulty code is not the
   test that dies. Next: (a) keep `Turn` unchanged — carry stamps outside it (e.g. `HintTiming.Stamps` passed alongside
   the turn: `TurnController.onTurn` → `QuestionGate.submit` → `AnswerController`), tests adapted; or (b) hunt the root
   cause: run the crashing build under `swift test --no-parallel` with `MallocStackLogging`/`lldb` on the helper, look
   for `async let`/`withTaskGroup` holding `Turn`, `withUnsafe…Continuation` resumed twice, or a non-`Sendable`
   capture in `TurnController`/`QuestionGate`. (a) unblocks P-01; (b) is worth a note in the handoff as a latent bug.
2. **H-02 (owner):** baseline table above. Recommended cuts: R-04/R-05 (overlap the 0.5 s check), R-07 (429 + retired
   backup model check, 429 lines into the report), new candidate «check on the streaming partial before the cloud
   final»; drop R-06 (redecode happens once per call). All behind flags per AC-07. No push.
