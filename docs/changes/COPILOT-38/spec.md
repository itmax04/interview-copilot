# COPILOT-38: Spec

Status: approved by the owner's request (2026-12-09). Evidence per AC in `handoff.md`.

| R | Requirement | AC |
|---|---|---|
| R-01 | A vague lead-in (a statement of interest or request that names only a generic object — experience, work, projects — and no topic) is `incomplete`, not a question | prompt rule unit test; `evals/question-check` cases `vague-*` (live) |
| R-02 | A fragment that starts mid-sentence but says what is asked, and text that adds a topic or detail to the answered question, are `question` with the merged clean text | prompt rule unit test; cases `tail-*` (live) |
| R-03 | Only an answer to a `question` verdict closes the glue to a continuation; after `auto_after_wait` / fail-open the continuation glues and rebuilds the same hint | `QuestionContinuationTests` replay |
| R-04 | Substantive pending text is never silently dropped: ≥ 8 unanswered words arm the auto-answer even when the new phrase is short or the chain already had one | `QuestionContinuationTests` |
| R-05 | The auto-answer never repeats an answered text: pending words all contained in the last answered question → no auto-answer | `QuestionContinuationTests` |
| R-06 | The hint heading names only what the current utterance asks; a statement with a generic object does not take its topic from `<active_topic>` or history | prompt rule unit test; smoke scenario (live) |
| R-07 | Broken or garbled words are restored to real established words (check `clean`, hint); the hint never invents a term; a guessed heading ends with «(?)» | prompt rule unit test; cases `mis-*`, smoke scenario (live) |
| R-08 | The wizard key step shows one «Проверить» | UI snapshot / code |
| R-09 | A review cut off by quitting the app (status `running` saved on disk) continues by itself at the next launch, from where it stopped; only reviews updated within 24 h (older ones keep «Повторить») | `ReviewTests.interruptedReviewsAreResumedAtLaunch`; log `review_resume` (live) |

## Out of scope
- `checkOnPartial`: off by default (COPILOT-33) and off in the owner's settings, so no `precheck_start` is by design.
- End-of-phrase thresholds, STT engines, a local word filter (COPILOT-22 R-02 rejected it).

## Risks
- R-01 delays a real «Мені цікавить ваш досвід.» by the 4 s wait (it is still answered).
- R-04 can answer a pile of ≥ 8 words of small talk; the threshold is above the observed small talk.
- R-01/R-02/R-06/R-07 are model behaviour: unit tests prove the rule text only; live runs are the evidence.
