# COPILOT-33: Handoff

ID: COPILOT-33-handoff · Branch: `feat/copilot-33-hint-latency` (from `main` `7bfe82d`, COPILOT-32 merged via PR #13) ·
Status: **intent approved; spec + plan next (H-01)**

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

## Next
Spec + plan (standard tier): stage-timing log line and a report script (P-01, measure on the owner's saved logs /
next call), then candidate cuts chosen from the numbers, then full checks and an owner call. Stop at H-01 for the
owner's approval of spec + plan. No push.
