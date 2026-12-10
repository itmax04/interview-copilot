# COPILOT-39: Intent — garbled words must reach the hint restored

Status: follow-up of COPILOT-38 R-07, which failed live on 2026-12-10 (requested by the session that delivered
COPILOT-38, from the owner's live smokes).

## Problem
COPILOT-38 R-07 says broken or garbled words are restored to real words and the hint never explains a non-existent
term. Live, `INTERVIEWCOPILOT_SMOKE_ONLY="COPILOT-38" --smoke-memory 3` on the hint model `groq/openai/gpt-oss-120b`
failed 6/6 for R-07 (synthetic phrases from the 2026-12-09 checklist):

- «Чим відрізняється процес відпотоку?» (said: «процес від потоку») — the heading keeps «відпотоку» as a term, no «(?)».
- «Ще таки, індексу бази даних і новіші потреби» (said: «Що таке індекси бази даних і навіщо вони потрібні») — the
  heading keeps «новіші потреби».

The hint prompt rule `PromptBuilder.phoneticReconstructionRule` alone did not fix it. Most `--smoke-question-check`
cases (`tail-*`, `mis-uk-2…4`, most `vague-*`) were cut off by the Groq rate limit, so the question check's own
restoration is unverified.

## What the code shows (start of the investigation)
- In the app the hint does not get the raw transcript when the question check answers `question`:
  `QuestionGate.deliver` stores the check's `clean` in `Turn.cleanQuestion`, and `AnswerController.handle` sets
  `turn.text = checkedTurn.question` (`cleanQuestion ?? text`) before the prompt, the bank search and the heading.
- The hint gets the raw text on the other paths: the check fails open (`rate_limited`, `timeout`, `http`, `parse` —
  frequent on the free tier), `auto_after_wait` after `incomplete` / `not_question`, a near-match reuse of a partial
  precheck (R-23 keeps the final's own words by design, COPILOT-33 R-10), manual and forced turns, and no Groq key.
- `--smoke-memory` feeds the scenario text straight to the hint. So the failed R-07 smoke measured only those fallback
  paths; the main path (check → `clean` → hint) was not modelled by any smoke.
- The 2 hint failures share one trait: the misheard words are real words («новіші потреби») or a real word with a
  glued preposition («відпотоку»). The rule's trigger is «a word that is still no real term», so the model sees no reason
  to re-read them. The rule sits in the middle of a long system prompt, far from `<question>`.

## Goal
1. The main path restores the words: the check writes the restored question in `clean`, and the smoke checks that path
   end to end (check, then hint on `clean`), as the app does.
2. The fallback paths improve too: the hint itself re-reads a question that makes no sense by sound, even when the
   words are real, and never explains the misheard words as a term.
3. Fresh-quota evidence for the COPILOT-38 question-check cases (`tail-*`, `mis-uk-2…4`, `vague-*`).

## Constraints
Project rules (CLAUDE.md / AGENTS.md): synthetic test data only, no utterance text in logs, commits or the PR; no
TCC / Keychain changes (live runs need the owner's Keychain approval); typical hint prompt within the Groq TPM budget
(budget tests); no force-push / reset / merge into `main`.
