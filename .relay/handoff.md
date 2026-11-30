# Handoff pointer

- Latest: `docs/changes/COPILOT-19/handoff.md` (branch `feat/copilot-19-stt-bakeoff`): STT bake-off. P-01…P-06 DONE
  (2ef1952…d09801c, 573 tests, self-test 29/29, large-v3 SHA256 verified, synthetic run done). Waiting on the owner at H-1
  (scripted reading through Meet with question-audio saving on). Next after H-1: `scripts/stt-bakeoff.py collect`, owner verifies
  `references.tsv`, then P-07 live run and the R-09 decision. No push.
- New: `docs/changes/COPILOT-21/handoff.md` (branch `feat/copilot-21-pause-all`): overlay «Пауза» that silences all sound and
  blocks every model path. Intent drafted (D1–D9, Q1–Q3 defaults); next: owner reviews intent, then spec + plan. No push.
- Newest: `docs/changes/COPILOT-22/handoff.md` (branch `feat/copilot-22-question-bounds`): answer the actual question, glue cut-off
  questions. P-01, P-02 done; Kafka trap regression fixed in 7524e74 (trap 9/9, 581 tests, evals equal P-01). Open: «границы: small
  talk — другой участник» ~50 % (same on f8459d7), below the ≥ 2/3 bar; an untested fix (`nonQuestionGate`) is uncommitted in the working tree — test it first (see Next step). Then P-03 (P-04 is strong tier). Order: 22, 23, 21. No push.
- Idea backlog from the owner chat (not tasks yet, unverified): hint as talking points that follow the owner's voice; hint robust to
  ASR errors (both engine texts + profile vocabulary to the LLM); bank cards drafted from each call's review.
