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

## Review fixes and R-09 (session 2, 2026-12-09)
- `61ec047` F-4: `Copilot38PromptBaseline` pins literal copies of `titleSourceRule`, `shortStatementNote` and the new
  `phoneticReconstructionRule`; golden suites PASS.
- `bc4468f` F-1: `Turn.noCheck` (set only by `QuestionGate` when `checker == nil`, i.e. no Groq key / no check model);
  `closesGlue = noCheck || checkOutcome == nil || "question"`. F-3: `twoSubstantiveTailsOneAnswerEach`; F-1 test
  `noCheckClosesGlue` (no checker closes, `.failOpen(.timeout)` keeps open). Targeted gate/glue/timing suites: PASS (133).
- `c555626` R-09 (spec row added): item 3 cause, from the log and the session JSON (status fields only): End at 22:16:39
  set the review to `running(done 0, total 0)` (no reviewable answers → summary step), the owner quit the app at
  22:16:57 (AppKit `terminate:` → `replyToApplicationShouldTerminate:YES`), the in-flight summary request died, the
  record kept `running`, and the next launch shows «Разбор прерван» (`reviewStatus(running: false)`). Nothing resumed it.
  Fix: `SessionRecord.interruptedReviews` (status `running`, `canBeReviewed`, updated ≤ 24 h) resumed in
  `applicationDidFinishLaunching` via `reviews.start` (log `review_resume reason=interrupted`). Test
  `ReviewTests.interruptedReviewsAreResumedAtLaunch`: PASS.
- Executor decisions: resume at launch instead of holding quit (`applicationShouldTerminate` → `.terminateLater`): no
  blocked quit, and «Повторить» already continues from the saved step. 24 h window: no surprise LLM calls for old
  sessions. F-2 (`lastAnswered` never expires) not done: clearing it on `pending_dropped` would break the R-05 case where
  the repeat comes as a new turn id; left open. Unknown: why the summary did not finish within 18 s (no `llm` line).
- Flaky test seen once (pre-existing, unrelated): `QuestionGatePrecheckTests.resetDropsThePrecheck` — recorded 1 call
  instead of 2 when the cancelled precheck task never started; passed 3/3 on rerun.

## Checks (session 2)
- Full checks were started on `bc4468f` in the background while R-09 was edited — result not used; **NOT RUN on
  `c555626`**. Run: `swift test && scripts/run-evals.sh && scripts/secret-scan.sh && scripts/check-localization.sh && scripts/build-app.sh`.
- Re-review of `d63f246..c555626` (relay-review standard, Sonnet medium, fresh, 5 calls): **approve**, no P0/P1.
  P3 test strength (F-3 test did not pin `auto_after_wait` / distinct texts) — fixed in the next commit. P3 note, accepted:
  the R-09 resume runs at launch before onboarding, so with no keys the resumed review turns to «failed» with Retry, and a
  crash loop could repeat review calls within 24 h. Unchecked by it: `pendingBatches`, `SessionStore.list()` cost,
  Keychain behaviour at launch.
- Live smokes and the R-09 live check (quit during a review, relaunch, look for `review_resume`): NOT RUN (Keychain prompt, owner).

## Checks (session 3, HEAD `c46d584`)
- `swift test`: **PASS**, 1162 tests in 175 suites (the known `resetDropsThePrecheck` flake did not occur).
- `scripts/run-evals.sh`: **PASS** — turn 36/49/21 cases, premature 0, missed 0; bank top1 94.9 %, top3 100 %, false 0/12;
  filter-text 254/254; exam-followup 58/58; memory 8/8, 0/2; materials found_in_top4 23/24, unrelated 2/8.
- `scripts/secret-scan.sh`: **PASS**, 0 findings.
- `scripts/check-localization.sh`: **PASS**, 1055 keys, 0 missing, 0 format mismatches.
- `scripts/build-app.sh`: **PASS**, build 37.607 (`c46d5843387c`), signed «InterviewCopilot».
- No code changed in this session, so no new review.
- Live smokes and the R-09 live check: **NOT RUN** (Keychain prompt, owner; commands above).

## Next
1. Branch pushed, PR to `main` opened (owner's standing permission); never merged by Claude.
2. Owner: live smokes after allowing Keychain access, review and merge decision.

## Live smokes (2026-12-09/10, owner allowed Keychain; app build 37.607 `c46d584`, same code as `main` `08e97c8`)
- `--smoke-question-check` run 1: **FAIL** — cases 62, questions 34/42, junk_rejected 17/20, terms_kept 14/24,
  fail_open 10 (all `rate_limited`), p50 323 ms, p90 451 ms. COPILOT-38 cases: `vague-uk-1`, `vague-uk-2` → `incomplete`
  (R-01 PASS); `mis-uk-1` → `question` (PASS); `vague-ru-1`, `vague-en-1`, `vague-ctl-uk*`, `tail-uk-1…3`, `mis-uk-2…4`
  → `fail_open:rate_limited` (**not checked**). `small-uk-2` (small talk) → `question` (model error, not a COPILOT-38 case).
- `--smoke-question-check` run 2 (2 min after the memory smoke): **FAIL**, fail_open 38/62 (`rate_limited`, 2 `timeout`) —
  Groq limit, likely daily; no new evidence. Rerun on a fresh Groq quota.
- `INTERVIEWCOPILOT_SMOKE_ONLY="COPILOT-38" --smoke-memory 3` (hint model groq/openai/gpt-oss-120b): **FAIL**.
  R-06 «заголовок общего вопроса не из прошлой темы» 3/3 PASS. **R-07 6/6 FAIL**: «процес відпотоку» — the heading keeps
  the garbled word as a term («відмінності процесу відпотоку»), no «(?)»; «індексу бази даних і новіші потреби» — heading
  keeps «новіші потреби». The hint prompt rule alone does not restore word boundaries. In the app the question check
  `clean` runs first (`mis-uk-2…4` cover it) — not verified live (rate limit).
- R-09 live check (quit during a review, relaunch, `review_resume` in the log): NOT RUN (owner, by hand).

## Next (after the live smokes)
1. New task (R-07 follow-up): make the hint restore garbled words live — e.g. pass the check's `clean` text as the hint
   question when it differs, and/or a stronger hint rule with the two failing examples; red = `--smoke-memory` R-07
   scenarios. Rerun `--smoke-question-check` on a fresh Groq quota for `tail-*`, `mis-uk-2…4`, `vague-*`.
