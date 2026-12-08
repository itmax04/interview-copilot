# COPILOT-33: Handoff

ID: COPILOT-33-handoff · Branch: `feat/copilot-33-hint-latency` (from `main` `7bfe82d`, COPILOT-32 merged via PR #13) ·
Status: **H-01 approved (2026-12-08, all defaults); P-01 in progress**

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

## Next
**H-01 approved** by the owner on 2026-12-08 («да, утверждаю spec и plan», relayed by the parent session) with all defaults. Next: P-01a (failing tests), P-01b. No push.
