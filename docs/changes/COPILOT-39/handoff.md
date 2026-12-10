# COPILOT-39: Handoff

ID: COPILOT-39-handoff · Branch: `feat/copilot-39-garbled-terms` (from `feat/copilot-38-question-continuation` `2ae4d60`).

## Done
- `21816d7` P-01 documents: `intent.md`, `spec.md`, `plan.md`, this file.
- P-02 red tests: `GarbledTermsTests` (R-01 note next to `<question>`, R-02 check rule, R-03 `checkedQuestion` and
  via-check scenarios), scenario count 113 → 115; API stubs (`misheardQuestionNote = ""`, `checkedQuestion` returns raw,
  `Scenario.viaCheck`, `request(_:question:)`). Red: 5 tests, 25 issues. `gateDeliversClean` green — regression guard:
  a turn with `cleanQuestion` already puts the clean text in `<question>`.

## Executor decisions
- Cause (from the code): in the app a `question` verdict gives the hint the check's `clean` (`QuestionGate.deliver` →
  `Turn.cleanQuestion` → `AnswerController.handle`: `turn.text = checkedTurn.question`). The raw text reaches the hint
  only on fail-open, `auto_after_wait`, R-23 near-match reuse, manual / forced turns and no key. `--smoke-memory` fed the
  raw text to the hint, so the COPILOT-38 R-07 failure measured only those fallback paths.

## Checks
- P-02: `swift test --filter "GarbledTermsTests|InterviewMemoryTests|PromptBuilderTests"` → FAIL as expected (5 tests, 25 issues).

## Next
- P-03 implementation.
