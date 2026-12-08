# COPILOT-33: Plan — hint latency

ID: COPILOT-33-plan · Status: **draft, waiting for H-01** · Spec: `spec.md`

Tiers: standard unless noted. Commit after every step; update `handoff.md` after every step. No push.

| Step | What | Checks | Tier |
|---|---|---|---|
| **H-01** | Owner approves spec + plan (target −400 ms, thresholds, order of cuts) | — | owner |
| P-01a | Failing tests: `HintTimingTests` (stage sum, one line per answered turn, none for dropped), report parser on a synthetic log fixture | `swift build --build-tests` red (expected) | standard |
| P-01b | `hint_timing` line (R-01): timestamps carried on `Turn` through redecode → check → request → first token; `copilot-eval latency` (R-02) | `swift build && swift test` | standard |
| P-02 | Baseline (R-03): export unified log for PIDs 14337 / 22089 if still retained (`log show --predicate …`, numbers only, git-ignored); run the report; AC-02/AC-12 Groq eval if the owner gives the key (R-09). Write the stage table to the handoff | report output; eval NOT RUN without key | standard |
| **H-02** | Owner sees the baseline table; confirms which cuts to build (default: R-04 + R-05 + R-07, R-06 only if redecode dominates) | — | owner |
| P-03 | R-04 parallel check + R-05 early hint: red tests (provisional = final reuse, provisional ≠ final re-check, cancel/restart, fail-open, auto-answer unchanged), then implementation | `swift test --no-parallel` | standard |
| P-04 | R-07 TPM path: red tests (429 → `groqBackup` without wait, short glue keeps hint), then implementation | `swift test --no-parallel` | standard |
| P-05 | R-06 redecode skip — only if H-02 keeps it: bench on `evals/` before/after, adopt only with no recognition loss | `scripts/run-evals.sh` before/after | standard |
| P-06 | Full checks (AC-06), independent review (relay-review, standard), Desktop copy + codesign | full pipeline, EXIT=0 | standard |
| **H-03** | Owner call on the final build → audit by numbers (AC-05) | report on the call log | owner |

Commands (from `CLAUDE.md`): quick `swift build && swift test`; full
`swift test && scripts/run-evals.sh && scripts/secret-scan.sh && scripts/check-localization.sh && scripts/build-app.sh`.
`copilot-eval latency` does not exist yet — NOT RUN until P-01b.
