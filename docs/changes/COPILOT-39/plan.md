# COPILOT-39: Plan

- P-01 Task documents (intent, spec, plan, handoff).
- P-02 Red unit tests: R-01 note in hint / strong user messages, R-02 check rule, R-03 `PromptScenarios.checkedQuestion`
  and via-check scenarios, R-04 budget. Red before P-03.
- P-03 Implementation: R-01 note (`PromptBuilder.misheardQuestionNote`), R-02 check prompt, R-03 via-check scenarios +
  `--smoke-memory` check step; golden baseline undoes the COPILOT-39 note. Targeted suites + `swift test`.
- H-01 Owner: allow Keychain access for the live runs (`scripts/build-app.sh` first). Commands:
  - `INTERVIEWCOPILOT_SMOKE_ONLY="термин" dist/InterviewCopilot.app/Contents/MacOS/InterviewCopilot --smoke-memory 3`
  - `INTERVIEWCOPILOT_SMOKE_ONLY="mis-uk" dist/InterviewCopilot.app/Contents/MacOS/InterviewCopilot --smoke-question-check`
    (`термин` = the 2 COPILOT-38 hint-only scenarios + the 2 COPILOT-39 via-check scenarios)
  - the same with `tail-` and `vague-` (fresh Groq quota; one prefix per run keeps the TPM low).
- P-04 Live smokes, results in `handoff.md` (red before = COPILOT-38 live run, 6/6 FAIL hint-only).
- P-05 Full checks (`swift test && scripts/run-evals.sh && scripts/secret-scan.sh && scripts/check-localization.sh &&
  scripts/build-app.sh`), independent review (relay-review), push, PR to `main` (never merged by Claude).
