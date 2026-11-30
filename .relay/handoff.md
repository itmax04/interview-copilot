# Handoff pointer

- Latest: `docs/changes/COPILOT-19/handoff.md` (branch `feat/copilot-19-stt-bakeoff`): STT bake-off. P-01…P-06 DONE
  (2ef1952…d09801c, 573 tests, self-test 29/29, large-v3 SHA256 verified, synthetic run done). Waiting on the owner at H-1
  (scripted reading through Meet with question-audio saving on). Next after H-1: `scripts/stt-bakeoff.py collect`, owner verifies
  `references.tsv`, then P-07 live run and the R-09 decision. No push.
- New intents (2026-11-30, docs only, no push), owner order 22 → 23 → 21; branches chained 21 → 22 → 23:
  - COPILOT-22 `feat/copilot-22-question-bounds`: hint answers the actual question («❓» line picks it out), glue cut-off questions.
  - COPILOT-23 `feat/copilot-23-manual-question`: Gemini-style voice input of the interviewer (■ to field, ↑ answer), click a phrase.
  - COPILOT-21 `feat/copilot-21-pause-all`: overlay «Пауза» that silences all sound and blocks every model path.
  Next: COPILOT-22 spec + plan (owner accepts Q1–Q3 defaults first or at spec review).
- Idea backlog from the owner chat (not tasks yet, unverified): hint as talking points that follow the owner's voice; hint robust to
  ASR errors (both engine texts + profile vocabulary to the LLM); bank cards drafted from each call's review.
