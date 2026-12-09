# COPILOT-33: Plan — hint latency

ID: COPILOT-33-plan · Status: **approved** (H-01, owner, 2026-12-08, all defaults) · Spec: `spec.md`

Tiers: standard unless noted. Commit after every step; update `handoff.md` after every step. No push.

| Step | What | Checks | Tier |
|---|---|---|---|
| **H-01** | Owner approves spec + plan (target −400 ms, thresholds, order of cuts) — **approved 2026-12-08, all defaults** | — | owner |
| P-01a | Failing tests: `HintTimingTests` (stage sum, one line per answered turn, none for dropped), report parser on a synthetic log fixture | `swift build --build-tests` red (expected) | standard |
| P-01b | `hint_timing` line (R-01): timestamps carried on `Turn` through redecode → check → request → first token; `copilot-eval latency` (R-02) | `swift build && swift test` | standard |
| P-02 | Baseline (R-03): export unified log for PIDs 14337 / 22089 if still retained (`log show --predicate …`, numbers only, git-ignored); run the report; AC-02/AC-12 Groq eval if the owner gives the key (R-09). Write the stage table to the handoff | report output; eval NOT RUN without key | standard |
| **H-02** | Owner sees the baseline table; confirms which cuts to build — **decided 2026-12-09 («По рекомендации»): R-04 + R-05 + R-07 + new R-10 (check on the streaming partial before the cloud final); R-06 dropped; detector pause 1 s untouched; every cut behind its own flag, off by default (AC-07)** | — | owner |
| P-03 | **(finding 2026-12-09: already exists as `speculativeAnswers` draft; re-scope to «measure the existing flag», **confirmed by the owner 2026-12-09; P-03 = no new code, measured at H-03**) R-04 parallel check + R-05 early hint: red tests (provisional = final reuse, provisional ≠ final re-check, cancel/restart, fail-open, auto-answer unchanged), then implementation | `swift test --no-parallel` | standard |
| P-04 | R-07 TPM path: red tests (429 → `groqBackup` without wait, short glue keeps hint), then implementation | `swift test --no-parallel` | standard |
| P-05 | R-10 check on the streaming partial: red tests (partial = final reuse, partial ≠ final re-check, cancel), implementation behind flag; quality evidence per AC-07 / AC-08. (R-06 dropped at H-02) | `swift test --no-parallel`, evals before/after | standard |
| P-06 | Full checks (AC-06), independent review (relay-review, standard), Desktop copy + codesign | full pipeline, EXIT=0 | standard |
| **H-03** | Owner call on the final build → audit by numbers (AC-05) | report on the call log | owner |

Commands (from `CLAUDE.md`): quick `swift build && swift test`; full
`swift test && scripts/run-evals.sh && scripts/secret-scan.sh && scripts/check-localization.sh && scripts/build-app.sh`.
`copilot-eval latency` does not exist yet — NOT RUN until P-01b.
