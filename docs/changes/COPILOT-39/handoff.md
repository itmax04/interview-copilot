# COPILOT-39: Handoff

ID: COPILOT-39-handoff · Branch: `feat/copilot-39-garbled-terms` (from `feat/copilot-38-question-continuation` `2ae4d60`).

## Done
- P-01 documents: `intent.md`, `spec.md`, `plan.md`, this file.

## Executor decisions
- Cause (from the code): in the app a `question` verdict gives the hint the check's `clean` (`QuestionGate.deliver` →
  `Turn.cleanQuestion` → `AnswerController.handle`: `turn.text = checkedTurn.question`). The raw text reaches the hint
  only on fail-open, `auto_after_wait`, R-23 near-match reuse, manual / forced turns and no key. `--smoke-memory` fed the
  raw text to the hint, so the COPILOT-38 R-07 failure measured only those fallback paths.

## Checks
- NOT RUN yet.

## Next
- P-02 red unit tests.
