# COPILOT-34: Plan — separate questions must not be glued

ID: COPILOT-34-plan · Status: **approved** (H-01, owner, 2026-12-09, all defaults) · Spec: `spec.md`

Tiers: standard. Commit after every step; update `handoff.md` after every step. No push.

| Step | What | Checks | Tier |
|---|---|---|---|
| **H-01** | Owner approves spec + thresholds — **approved 2026-12-09, all defaults** | — | owner |
| P-01a | Red tests: `TurnGlueTests` (R-01, R-02, R-05), `QuestionGateTests` (R-04), flag-off == old; synthetic cases in `evals/turn/glue.jsonl` | `swift build --build-tests` / eval red (expected) | standard |
| P-01b | `TurnDetector`: new-question rule, tail rule, fragment cap, `turn_unglued` / `turn_glued reason`; `AppSettings.separateQuestions` wiring | `swift build && swift test --no-parallel`, `scripts/run-evals.sh turn turn-glue turn-manual` | standard |
| P-02 | `QuestionGate.armAutoAnswer` limits (R-04); `copilot-eval latency` counts new lines | `swift test --no-parallel` | standard |
| P-03 | (only if H-01 asks) R-03 check arbitration | tests + `copilot-eval question-check` if key | standard |
| P-04 | Full checks, independent review (relay-review, standard), Desktop copy + codesign | full pipeline, EXIT=0 | standard |
| **H-02** | Owner call on the build → audit by numbers (AC-05) | log audit | owner |

Commands (`CLAUDE.md`): quick `swift build && swift test`; full
`swift test && scripts/run-evals.sh && scripts/secret-scan.sh && scripts/check-localization.sh && scripts/build-app.sh`.
