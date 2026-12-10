# COPILOT-41: Intent — a deterministic detector for glued and split words

Status: owner direction of 2026-12-10 (relay handoff), after COPILOT-39/40 live smokes failed on the via-check path.
Branch `feat/copilot-41-gluing-detector` from `feat/copilot-40-real-word-restore` `2ca2def`.

## Problem
Live speech recognition glues a preposition or particle to the next word («відпотоку»), splits a word in two real words
(«на слідування»), shifts a word boundary («стекомі купою») or swaps a word for a sound-alike. COPILOT-39 (hint note)
and COPILOT-40 (check restores `misheard` first) asked the LLMs to re-read such text; neither `gpt-oss-20b` nor
`gpt-oss-120b` reached the target, and the smokes measured only a handful of phrases that were close to the prompt
examples. The owner wants all such traps handled, measured on a systematic synthetic catalog, without an LLM call.

## Idea
A local, deterministic pass over the recognized text before the question check and the hint:
- check each Cyrillic word with the macOS system spell checker (`NSSpellChecker`, uk + ru; AppKit, no new dependency);
- an unknown word that is a preposition / particle + a known word is split («відпотоку» → «від потоку»);
- session and profile terms are always known;
- other unknown words are marked « (?)» in the hint's `<question>`, and the hint never explains a marked word as a term.

## Constraints
Synthetic data only (catalog generated from lists, none equal to prompt examples); no utterance text in logs, commits
or the PR; no TCC / Keychain changes; no force-push / reset / merge into `main`. Live smokes run only after the Groq
daily token limit resets (it is shared with the owner's manual tests).
