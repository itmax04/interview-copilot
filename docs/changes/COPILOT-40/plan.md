# COPILOT-40: Plan

- P-01 Task documents (intent, spec, plan, handoff) with the option comparison.
- P-02 Red unit tests: R-01 prompt shape, R-02 parse applies pairs, R-03 no smoke phrases, R-04 smoke model override.
- P-03 Implementation: check prompt (misheard step first, examples not from smokes), `parse`, smoke override.
  `swift build && swift test`.
- P-04 Full checks: `swift test && scripts/run-evals.sh && scripts/secret-scan.sh && scripts/check-localization.sh &&
  scripts/build-app.sh`.
- H-01 Owner (approved for COPILOT-39 live smokes, 2026-12-10; told before each launch): Keychain prompts.
  - `INTERVIEWCOPILOT_SMOKE_ONLY="термин" dist/InterviewCopilot.app/Contents/MacOS/InterviewCopilot --smoke-memory 3`
  - `INTERVIEWCOPILOT_SMOKE_ONLY=<prefix> dist/InterviewCopilot.app/Contents/MacOS/InterviewCopilot --smoke-question-check`
    for `mis-uk`, `tail-`, `vague-`, then the full set.
- P-05 Live results in `handoff.md`; if the via-check target is missed, measure the fallback option (another check model
  through `INTERVIEWCOPILOT_CHECK_MODEL`) and record the decision.
- P-06 Independent review (relay-review), fixes, push, PR to `main` (never merged by Claude).
