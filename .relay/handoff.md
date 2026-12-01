# Handoff pointer

- Latest: `docs/changes/COPILOT-19/handoff.md` (branch `feat/copilot-19-stt-bakeoff`): STT bake-off. P-01…P-06 DONE
  (2ef1952…d09801c, 573 tests, self-test 29/29, large-v3 SHA256 verified, synthetic run done). Waiting on the owner at H-1
  (scripted reading through Meet with question-audio saving on). Next after H-1: `scripts/stt-bakeoff.py collect`, owner verifies
  `references.tsv`, then P-07 live run and the R-09 decision. No push.
- New: `docs/changes/COPILOT-21/handoff.md` (branch `feat/copilot-21-pause-all`): overlay «Пауза» that silences all sound and
  blocks every model path. Intent drafted (D1–D9, Q1–Q3 defaults); next: owner reviews intent, then spec + plan. No push.
- Newest: `docs/changes/COPILOT-22/handoff.md` (branch `feat/copilot-22-question-bounds`): answer the actual question, glue cut-off
  questions. P-01, P-02 done. `nonQuestionGate` committed: «другой участник» 17/17 live (was ~50 %), trap 9/9, 582 tests, evals equal P-01,
  full smoke 31/37 (misses rerun 3/3 except «преамбула uk» and the pre-existing «стиль: только пункты»). P-03 DONE (Core glue logic, `turn-glue` 42/42, `turn` = P-01, 600 tests); P-04 DONE (rebuild decision + memory extend in Core, app wiring; 613 tests, `turn` = P-01, `turn-glue` 42/42, l10n/secrets PASS); P-05 DONE (per-part Whisper pass + audio part names + docs, 618 tests, evals equal); P-06 DONE (independent review, 2 fixes in 79020c8, 619 tests, evals equal P-01, full check PASS, live 26/27 and 36/37 with only the known misses); H-1 = owner «все работает» (no detail); P-07 DONE (full check PASS, evals = P-01, AC table in handoff); next H-2 owner acceptance. Open: «границы: преамбула uk»
  ~60 % (< 2/3 bar; same-day control on old sources 4/9). Then P-03 (P-04 is strong tier). Order: 22, 23, 21. No push.
- Idea backlog from the owner chat (not tasks yet, unverified): hint as talking points that follow the owner's voice; hint robust to
  ASR errors (both engine texts + profile vocabulary to the LLM); bank cards drafted from each call's review.
