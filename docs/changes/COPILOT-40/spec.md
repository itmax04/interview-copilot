# COPILOT-40: Spec

Status: from the task brief (2026-12-10). Evidence per AC in `handoff.md`. Design choice: `handoff.md` «Executor decisions».

| R | Requirement | AC |
|---|---|---|
| R-01 | The check restores misheard words as an explicit first step: the JSON answer starts with `"misheard": [{"heard": …, "meant": …}]` (empty when nothing is misheard), and the verdict and `clean` are decided on the restored text | unit test (prompt: key order, «decide on the restored text», no escape hatch that keeps nonsense words) |
| R-02 | `QuestionCheck.parse` applies each `heard → meant` pair to a `question`'s `clean` when the model left the heard words there; malformed or missing `misheard` changes nothing (old answers parse as before) | unit tests |
| R-03 | The prompt's examples of misheard words are not taken from the smoke phrases (`процес відпотоку`, `індексу бази даних`, `Ще таки`, `новіші потреби`) | unit test |
| R-04 | `--smoke-memory` and `--smoke-question-check` accept `INTERVIEWCOPILOT_CHECK_MODEL` to measure another check model without changing settings (smoke only; the app keeps `groqCheck`) | unit test of the model choice |
| R-05 | Live: via-check smoke 6/6 PASS with 0 NOT MEASURED; `mis-uk` terms restored; `tail-`, `vague-` and the full question-check set without regressions; check latency p50 within the 1.2 s budget | live smokes in `handoff.md` |

## Out of scope
- The hint-only path (COPILOT-39 note, 7/12 live): not changed.
- A code override of `incomplete` (it would break the vague lead-in cases); speculative drafts; R-23 near-match reuse.
- A word dictionary or local phonetic matching: no Ukrainian lexicon in the project.

## Risks
- Model behaviour is probabilistic: live smokes are the evidence, unit tests prove only the text and the parsing.
- Over-restoration: a rare real term or a vague lead-in «re-read» into something else. Guarded by the full
  question-check set (`junk_rejected`, `tail-`, `vague-`) and «never write a word that was not said by sound».
- A few more output tokens per check (an empty `"misheard": []` on most turns).
