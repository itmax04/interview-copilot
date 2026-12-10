# COPILOT-39: Handoff

ID: COPILOT-39-handoff · Branch: `feat/copilot-39-garbled-terms` (from `feat/copilot-38-question-continuation` `2ae4d60`).

## Done
- `21816d7` P-01 documents: `intent.md`, `spec.md`, `plan.md`, this file.
- P-02 red tests: `GarbledTermsTests` (R-01 note next to `<question>`, R-02 check rule, R-03 `checkedQuestion` and
  via-check scenarios), scenario count 113 → 115; API stubs (`misheardQuestionNote = ""`, `checkedQuestion` returns raw,
  `Scenario.viaCheck`, `request(_:question:)`). Red: 5 tests, 25 issues. `gateDeliversClean` green — regression guard:
  a turn with `cleanQuestion` already puts the clean text in `<question>`.

- P-03 implementation:
  - R-01 `PromptBuilder.misheardQuestionNote` appended to the task block after `<question>` (hint, strong, refine via the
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
  raw text to the hint, so the COPILOT-38 R-07 failure measured only those raw-text paths (its unforced variant:
  fail-open and `auto_after_wait` are forced in the app).
- Both fixes, not one: the via-check scenarios model the main path; the note covers the raw-text paths (fail-open is
  frequent on the free Groq tier). The note uses no example from the smoke phrases, so the smoke still measures
  generalisation. «a preposition glued to the next word» was cut from the note to fit the budget.
- Known gaps, not changed (spec «Out of scope»): a speculative draft built on the raw text can be adopted for a checked
  turn (drafts off by default); R-23 near-match reuse keeps the final's words.

## Checks
- P-03: `swift test` 1167 tests in 176 suites: PASS except one timing flake
  (`OwnerAnswerRedecodeTests` «stalled Whisper», 1.514 s vs < 1.5 s under parallel load; unrelated) — 3/3 PASS alone.
- P-02: `swift test --filter "GarbledTermsTests|InterviewMemoryTests|PromptBuilderTests"` → FAIL as expected (5 tests, 25 issues).

## Full checks and review (session 2)
- Full checks on `17b983a`: PASS (exit 0: 1167 tests, evals, secret-scan, localization 0 missing, signed build 37.616).
- Independent review (`sdlc:reviewer`, Sonnet medium, `2ae4d60..8f4d6ca`): approve with notes, no P1. Fixed: F-1 (a via-check
  run without a `question` verdict is NOT MEASURED), F-2 (wording: hint-only runs are the unforced variant), F-3 (test
  renamed; the gate delivering `clean` is covered by `QuestionGatePrecheckTests` / `QuestionGateLatencyTests`), F-4 (note
  exactly once, never in system; follow-up and refine asserted), F-5 (wording). F-6 recorded in spec «Risks».
- After the fixes: `swift test` 1167 tests PASS.
- H-01: the owner said «Да, запускай» (2026-12-10) to the live smokes from the signed app, and approves Keychain prompts by
  hand.

## Live smokes (session 2, signed build 37.616 on `26d3d0a`, 2026-12-10, no rate limit)
`--smoke-memory 3`, `INTERVIEWCOPILOT_SMOKE_ONLY="термин"`: **0/9 PASS, 3 NOT MEASURED — R-01 and R-03 FAIL live.**

| Scenario | Check verdict (`gpt-oss-20b`) | Hint (`gpt-oss-120b`) |
|---|---|---|
| COPILOT-38 hint-only «процес відпотоку» ×3 | — | FAIL 3/3: «відпотік» kept as a term (also vs «відтік»), no «(?)» |
| COPILOT-38 hint-only «індексу бази даних» ×3 | — | FAIL 3/3: «новіші потреби» kept as a meaning |
| COPILOT-39 via-check «процес відпотоку» ×3 | `question` 3/3, `clean` = raw words unchanged | FAIL 3/3 (same as hint-only) |
| COPILOT-39 via-check «індексу бази даних» ×3 | `incomplete` 3/3 | NOT MEASURED 3/3 (no `clean`) |

Before (COPILOT-38): hint-only 6/6 FAIL. After: hint-only 6/6 FAIL, via-check 3/3 FAIL + 3 not measured.

`--smoke-question-check`:
- `mis-uk`: FAIL — questions 3/4, terms kept 0/4. `mis-uk-1`, `-2`, `-4` → `question` with the misheard words left in
  `clean`; `mis-uk-3` → `incomplete`. **R-02 FAIL live**: the new rule does not make the check restore real words.
- `tail-`: PASS — 3/3 `question`, terms kept 3/3.
- `vague-`: PASS — junk rejected 4/4 (all as `incomplete`), controls 2/2 `question`.

Reading: the prompt-only fix does not move either model. The check sees the phrase as a valid question and copies it;
the hint model reads the note but still treats the real-word phrase as a topic. The unit-tested parts (note placement,
rule text, NOT MEASURED accounting, budgets) hold; the behaviour the spec asks for does not.

## Next
1. New task (strong tier: the bug survived a real attempt): restore real-word misheard phrases. Options to weigh — a
   stronger check model for the rewrite, a few-shot pair in the check prompt (not from the smoke phrases), a dedicated
   rewrite call when the check's `clean` equals the raw text, or acting on `incomplete` for mid-sentence fragments.
   Measure with the same smokes; keep this branch's NOT MEASURED accounting.
2. Owner decision on PR for this branch: it carries the via-check smoke, the stricter accounting and tests, but no
   live improvement.
