# COPILOT-39: Spec

Status: from the task brief (2026-12-10). Evidence per AC in `handoff.md`.

| R | Requirement | AC |
|---|---|---|
| R-01 | The hint gets a short misheard-question note in the task block after `<question>` (all session types): a word or phrase that makes no sense there was misheard, even when the words are real — read it by sound (glued or split words, sound-alike words), title and answer what was most likely asked, never explain the misheard words as a term, «(?)» when still unsure | unit test (note in the user message of hint and strong requests, every session type); `--smoke-memory` R-07 hint-only scenarios (live: raw text, unforced) |
| R-02 | The question check restores real words that make no sense together, not only non-words, and writes the restored question in `clean` | unit test (rule text); `--smoke-question-check` `mis-uk-2…4` (live) |
| R-03 | `--smoke-memory` models the app path: R-07 «via check» scenarios run the question check first (model `groqCheck`) and give the hint the check's `clean` on a `question` verdict, the raw text otherwise — as `QuestionGate.deliver` + `AnswerController.handle`. A run without a `question` verdict is NOT MEASURED, not a pass | unit tests (`PromptScenarios.checkedQuestion`, request carries `clean`); `--smoke-memory` R-07 via-check scenarios (live) |
| R-04 | The typical hint prompt stays within the Groq TPM budget | `PromptBuilderTests` budget test (limit raised only by the note) |
| R-05 | The COPILOT-38 question-check cases are measured on a fresh Groq quota | `--smoke-question-check` results for `tail-*`, `mis-uk-2…4`, `vague-*` in `handoff.md` |

Live pass criteria (model behaviour, probabilistic):
- R-03 via-check scenarios: 6/6 (2 scenarios × 3 runs). This is the path a checked question takes in the app.
- R-01 hint-only scenarios: target 6/6; fewer is recorded as the residual risk of the raw-text paths, not hidden.
  These runs are unforced (as with no Groq key or R-23 reuse). Fail-open and `auto_after_wait` send the request forced
  (`mustAnswer`): the note is the same (unit test), but the model behaviour on that variant is not measured live.
- R-02: `mis-uk-2…4` → `question` with the restored words.

## Out of scope
- Speculative drafts built on the raw text may be adopted for a checked turn (`QuestionCheck.draftAdoptable`); drafts are
  off by default since COPILOT-27 (schema 8 migration). Recorded as a known gap, not changed.
- R-23 near-match reuse keeps the final's own words (COPILOT-33 R-10 decision): not changed.
- A word dictionary or a local word-splitting heuristic: no Ukrainian lexicon in the project; prompt-level restoration only.

## Risks
- Prompt rules are probabilistic: the live smokes are the evidence, unit tests prove only the text.
- The note adds ~300 characters to every hint and strong prompt (TPM).
- A real but rare term could be «re-read» into something else; the note asks for «(?)» when unsure.
- Typed chat questions (`answerFiltered`) get the same note although they are not ASR (the system rule already assumes
  ASR for them): a rare typed product name could be re-read. Accepted, not changed.
- The via-check smoke gives the check empty `pending`, `subject` and `terms`; the app passes real ones, which may help
  the check restore a term. The smoke measures the harder case.
