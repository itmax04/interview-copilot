# COPILOT-40: Intent — the question check restores misheard real words

Status: follow-up of COPILOT-39 (branch `feat/copilot-39-garbled-terms`, draft PR itmax04/interview-copilot#19), whose
live smokes failed on the via-check path (2026-12-10).

## Problem
When speech recognition turns a question into real words that make no sense together (synthetic smoke phrases
«Чим відрізняється процес відпотоку?», «Ще таки, індексу бази даних і новіші потреби»), the question check
(`QuestionCheck`, model `groqCheck` = `openai/gpt-oss-20b`) either copies the words unchanged into `clean` (`question`
3/3) or answers `incomplete` (3/3). The hint then gets the misheard words (COPILOT-39 via-check smoke: 0/3 PASS,
3 NOT MEASURED), and `--smoke-question-check mis-uk` keeps the terms 0/4. The COPILOT-39 prompt rule («real words that
make no sense together … re-read by sound») did not move the check model.

## What the prompt shows
- The restoration rule is the last paragraph of a long classification prompt and ends with an escape hatch («when you
  cannot tell what was meant, keep the words as heard»); «terms kept as heard» earlier says the same. A small model told
  to classify and clean takes the cheap way and copies.
- The verdict is decided on the words as heard: «Ще таки, індексу …» reads as a lead-in fragment, so `incomplete`.
- The prompt's examples («Ще таки» → «Що таке») come from a smoke phrase, so the smoke does not measure generalisation.

## Goal
The check returns `question` with the restored words in `clean` for real-word misheard questions, so the hint gets the
restored question, within the check budget (1.2 s) and the Groq free-tier limits, with no regression on the rest of the
question-check set.

## Constraints
Project rules (CLAUDE.md / AGENTS.md): synthetic test data only, no utterance text in logs, commits or the PR; no
TCC / Keychain changes (live runs need the owner's Keychain approval); new dependencies only per ADR-0001; no
force-push / reset / merge into `main`.
