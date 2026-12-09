# COPILOT-38: Handoff

ID: COPILOT-38-handoff · Branch: `feat/copilot-38-question-continuation` (from `main` `ac91744`).

## Done
- `4f73255` COPILOT-37 handoff: PR #17 merged, evals on `main`, live-call latency.
- `e8a7054` P-01 documents. The log reconstruction of the 2026-12-09 call (numbers only) is in `intent.md`.
- `04d7d46` P-01 red tests: `QuestionContinuationTests` (gate + detector replay of the call, synthetic text),
  `SplitQuestionPromptTests`; eval cases `vague-*`, `tail-*`, `mis-uk-2…4` in `evals/question-check/cases.jsonl`.
  Red on that commit: 7 tests (26 issues); `repeatThenContinuation` and `glueAfterAutoAnswer(question)` were green
  (regression guards).
- `9bc9fa7` P-02 R-03/R-04/R-05 (`QuestionGate`, `Turn.closesGlue`, `App` → `markAnswered(turn.closesGlue)`).
- `07b05f7` P-03 R-01/R-02/R-07 question-check prompt, R-06/R-07 hint prompt, R-08 onboarding, `--smoke-question-check`,
  3 `--smoke-memory` scenarios «COPILOT-38: …».

## Executor decisions
- Root cause of the lost question (from the log, not from the owner's summary): not the «once per chain» rule. The
  continuation of the `auto_after_wait` answer was unglued as «answered» (every answer closed the glue, COPILOT-34 R-02
  says only a `question` verdict), and the long-`not_question` safety net looked at the last 3-word phrase instead of the
  25 pending words. Both fixed (R-03, R-04); «once per chain» stays for pending < 8 words.
- R-04 threshold 8 words (`QuestionGate.substantivePendingWords`): above the observed small talk, below the lost question.
- R-05 repeat = every normalized word of the pending text is in the last answered question; the repeat stays pending so
  its continuation is checked with it (`auto_answer_skipped reason=repeat` log, numbers only).
- R-06 title rule only in the interview prompt: regular / exam prompts are at the Groq TPM budget and a vague lead-in
  is rare there. Typical interview hint prompt +~340 chars (budget test 9 500 → 9 700).
- Prompt goldens (`CitationRulePromptTests`, `AdherencePromptTests`) keep their hashes: `Copilot38PromptBaseline.undo`
  removes exactly the COPILOT-38 additions first, so any other prompt change still fails them.
- Item 3 `precheck_start`: `checkOnPartial` is off by default since COPILOT-33 (owner's settings: off) — by design, not
  a wiring bug (`App.applySettings` sets `turns.precheckEnabled` and `questionGate.checkOnPartial` from it).
- Item 2, term dictionary: the session term list already reaches the check (`QuestionCheckInput.terms`, owner terms
  first). It helps only for terms in it (bank, materials, owner list); «відпотоку» and «Ще таки…» are word-boundary and
  sound errors of common words, which a dictionary does not fix. The check (`clean` → hint question and heading) and the
  hint's phonetic rule are the right place: both now restore word boundaries, never write a non-existent term, and the
  hint marks a guessed heading with «(?)». A larger dictionary was not added.

## Checks
- Targeted suites after P-02 (QuestionGate/QuestionCheck/TurnGlue/SeparateQuestions/HintTiming/Precheck): PASS.
- `swift test` on the P-03 tree before commit: PASS, 1159 tests in 175 suites.
- `scripts/build-app.sh` on `07b05f7`: EXIT 0, signed.
- Live `--smoke-question-check` / `--smoke-memory`: **NOT RUN** — the rebuilt app waited on the Keychain (no output in
  90 s, killed). Owner, from the repo root after allowing Keychain access:
  `dist/InterviewCopilot.app/Contents/MacOS/InterviewCopilot --smoke-question-check` and
  `INTERVIEWCOPILOT_SMOKE_ONLY="COPILOT-38" dist/InterviewCopilot.app/Contents/MacOS/InterviewCopilot --smoke-memory 3`.
- Evidence of the model behaviour before the fix: the call log itself (lead-in `question`, mid-sentence tail
  `incomplete` / `not_question`); the eval cases reproduce those inputs.

## Next (handoff 2026-12-09, context limit)
1. Review of `ac91744..07b05f7` (relay-review, standard: Sonnet medium, fresh, 5 calls): **approve with fixes**, no P0/P1.
   To fix: **F-1 P2** `closesGlue` is false for every `fail_open`, so with no Groq key (`reason=no_key`) the glue never
   closes and a new statement in the window rebuilds the old hint — treat no-key / no-check as closed (a separate signal
   from the gate), keep only `auto_after_wait` and checker-failure `fail_open` open; test. **F-3 P3** add a test: two
   ≥ 8-word incomplete tails in one answered chain give exactly one answer each. **F-4 P3** `Copilot38PromptBaseline`
   undoes the current constants — pin literal copies of the added strings. Optional: **F-2 P3** `lastAnswered` never
   expires (clear it with `pending_dropped` / reset); **F-5 P3** confirm live that real terms do not get «(?)».
   Not reviewed: onboarding diff, eval cases, test bodies, AnswerController glue path.
   Full checks result of the previous session is unknown: rerun
   `swift test && scripts/run-evals.sh && scripts/secret-scan.sh && scripts/check-localization.sh && scripts/build-app.sh`
   after the fixes; re-review only the fix diff.
2. Owner addition (via the parent session): the session of 2026-12-09 22:12 («Microphone», 4 min) shows «Review not
   finished / Review interrupted» with Retry (`reviewAfterEnd: true`). Diagnose from the log (numbers only) and
   `ReviewController` / `SessionController`; if it is a bug, add R-09 to `spec.md`, a red test, the fix.
3. Owner confirmed items 1–2 (item 2 high priority); live confirmation needs the owner's Keychain approval (Checks).
4. Push + PR to `main` when the checks pass (owner's standing permission for itmax04/*).
