# COPILOT-39: Handoff

ID: COPILOT-39-handoff · Branch: `feat/copilot-39-garbled-terms` (from `feat/copilot-38-question-continuation` `2ae4d60`).

## Done
- `21816d7` P-01 documents: `intent.md`, `spec.md`, `plan.md`, this file.
- P-02 red tests: `GarbledTermsTests` (R-01 note next to `<question>`, R-02 check rule, R-03 `checkedQuestion` and
  via-check scenarios), scenario count 113 → 115; API stubs (`misheardQuestionNote = ""`, `checkedQuestion` returns raw,
  `Scenario.viaCheck`, `request(_:question:)`). Red: 5 tests, 25 issues. `gateDeliversClean` green — regression guard:
  a turn with `cleanQuestion` already puts the clean text in `<question>`.

- P-03 implementation:
  - R-01 `PromptBuilder.misheardQuestionNote` appended to the task right after `</question>` (hint, strong, refine via the
    hint request; every session type), ~280 chars.
  - R-02 check prompt: «real words that make no sense together» are re-read by sound too.
  - R-03 `Scenario.viaCheck`, `PromptScenarios.checkedQuestion`, `request(_:question:)`, 2 scenarios «COPILOT-39: термин …
    через проверку»; `--smoke-memory` runs `QuestionChecker` (`groqCheck`, app budget 1.2 s, one retry with 5 s after
    `rate_limited` / `timeout` like `--smoke-question-check`) and prints the verdict and the checked question (synthetic).
  - R-04 budgets: typical interview hint 9 932 chars (limit 9 700 → 10 000); full exam request 8 954 (limit 8 900 → 9 200).
    Golden prompt tests: `Copilot38PromptBaseline.undo` also removes a literal copy of the note.

## Executor decisions
- Cause (from the code): in the app a `question` verdict gives the hint the check's `clean` (`QuestionGate.deliver` →
  `Turn.cleanQuestion` → `AnswerController.handle`: `turn.text = checkedTurn.question`). The raw text reaches the hint
  only on fail-open, `auto_after_wait`, R-23 near-match reuse, manual / forced turns and no key. `--smoke-memory` fed the
  raw text to the hint, so the COPILOT-38 R-07 failure measured only those fallback paths.
- Both fixes, not one: the via-check scenarios model the main path; the note covers the fallback paths (fail-open is
  frequent on the free Groq tier). The note uses no example from the smoke phrases, so the smoke still measures
  generalisation. «a preposition glued to the next word» was cut from the note to fit the budget.
- Known gaps, not changed (spec «Out of scope»): a speculative draft built on the raw text can be adopted for a checked
  turn (drafts off by default); R-23 near-match reuse keeps the final's words.

## Checks
- P-03: `swift test` 1167 tests in 176 suites: PASS except one timing flake
  (`OwnerAnswerRedecodeTests` «stalled Whisper», 1.514 s vs < 1.5 s under parallel load; unrelated) — 3/3 PASS alone.
- P-02: `swift test --filter "GarbledTermsTests|InterviewMemoryTests|PromptBuilderTests"` → FAIL as expected (5 tests, 25 issues).

## Next
- Full checks in the background; H-01 owner Keychain approval for the live smokes.
