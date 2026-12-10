# COPILOT-40: Handoff

ID: COPILOT-40-handoff · Branch: `feat/copilot-40-real-word-restore` (from `feat/copilot-39-garbled-terms` `d27d5d4`,
draft PR itmax04/interview-copilot#19, not merged).

## Done
- `d90b857` P-01 documents: `intent.md`, `spec.md`, `plan.md`, this file.
- `91163a7` P-02 red tests `RealWordRestoreTests` (8 tests): red 5 tests / 5 issues (prompt shape, no smoke phrases,
  pairs applied, whole words only, smoke model); 3 regression guards green (already restored, malformed pairs, non-question).
- `cd6d930` P-03 implementation:
  - R-01 check prompt: the JSON starts with `"misheard": [{"heard", "meant"}]`; «first restore the text … then decide
    `verdict` and write `clean` on the restored text»; the old last paragraph with the escape hatch is gone; «keep a word as
    heard only when it makes sense in the question or no sound-alike reading exists».
  - R-02 `QuestionCheck.parse` → `restore(_:misheard:)`: each valid pair replaces the heard words in a `question`'s
    `clean` (whole words, any case; malformed, empty or identical pairs skipped; other verdicts keep `clean` empty).
  - R-03 examples: «на слідування» → «наслідування», «мокрые объекты» → «мок-объекты», "cash in validation" →
    "cache invalidation" (none in any smoke). The COPILOT-32 term-list example «свадочинство» → «судочинство» stays (it
    belongs to the term rule; `mis-uk-1` uses that term list, so its result is not a generalisation measure).
  - R-04 `QuestionCheck.smokeModel` + `SmokeTest`: `INTERVIEWCOPILOT_CHECK_MODEL` for `--smoke-memory` and
    `--smoke-question-check`.

## Executor decisions
Options from the COPILOT-39 handoff «Next», weighed against the check budget (1.2 s, `QuestionCheck.budget`) and the Groq
free tier (per model on one key: ~30 RPM, ~8K TPM, 1000 RPD for `gpt-oss-120b` per `AppSettings`):

| Option | Effect on restoration | Latency | Free-tier cost | Decision |
|---|---|---|---|---|
| Stronger check model (`gpt-oss-120b`) for every check | likely better (the 120b hint re-reads the phrases about half the time with the note) | slower than 20b, closer to the 1.2 s cap → more `timeout` fail-opens | the check prompt (~1.2K tokens) would share the 120b TPM/RPD with the hint (~3K tokens): about +40 % TPM per turn on the hint model | not the default; measured live as the fallback through `INTERVIEWCOPILOT_CHECK_MODEL` if the chosen fix misses the target |
| Few-shot examples not from the smoke phrases | helps a small model see the operation | none | ~+250 tokens per check | taken (inside the prompt, with the step below) |
| Dedicated rewrite call when `clean` equals the raw text | strong | `clean` = raw is the normal case for every well-heard question, so a second sequential call on most turns: check + rewrite > 1.2 s | doubles check requests | rejected |
| Act on `incomplete` for mid-sentence fragments | fixes the «індексу …» verdict only | none | none | not as a code override (it would answer the vague lead-ins `vague-*` that must stay `incomplete`); instead the verdict is decided on the restored text |
| **Explicit restore step first** (`"misheard": [{heard, meant}]` before `verdict` / `clean`; verdict on the restored text; `parse` applies the pairs to `clean` when the model forgot) | targets both failures: the copy (the model must list what makes no sense) and `incomplete` (the verdict sees the restored question) | a few output tokens (`[]` on most turns) | none | **taken** |

- The escape hatch «when you cannot tell what was meant, keep the words as heard» is narrowed: keep words only when they
  make sense or no sound-alike reading exists; «(no translation, no new facts)» stays.
- The check prompt's old examples «Ще таки» → «Що таке» come from a smoke phrase; replaced by examples that are not in
  any smoke (R-03), so the smoke measures generalisation.
- **Check model stays `gpt-oss-20b` (P-05 decision).** `gpt-oss-120b` through `INTERVIEWCOPILOT_CHECK_MODEL` does not reach
  the target either: via-check 1/3 + 3 NOT MEASURED (vs 0/3 + 3 on 20b; the one PASS came from the hint re-reading the
  phrase, the check's `clean` still had «відпотоку» 3/3), `incomplete` 3/3 for the index phrase, `mis-uk` the same as 20b
  (terms 2/4), a `tail-uk-3` 5 s timeout (fail-open) and a higher p90 (1068 ms vs 751 ms on `tail-`). Switching would
  also put every check (~1.3K tokens) on the 120b TPM/RPD the hint uses. A restore-only path on 120b is not worth a second
  sequential call for no measured gain. So no code change to `groqCheck`.
- Review (relay-review, standard tier — prompt and parsing, no security / data-loss / concurrency reason): one pass,
  `sdlc:reviewer` on Sonnet medium, 2 tool calls, **approve-with-notes**. F1 (chained pairs) and F2 (whitespace) fixed in
  `035ab5c`. F3 accepted: a common one-word `heard` («на») would be replaced everywhere in `clean`; the model lists only
  phrases that make no sense, and a minimum length would drop real cases («кот» → «код»). F4 accepted: the follow-up rule
  is scoped to «ends with a question mark», the `incomplete` lead-in example ends with «...». F5 needs no change.

## Checks
- P-02: `swift test --filter RealWordRestoreTests` → FAIL as expected (5 tests, 5 issues).
- P-03: `swift test --filter "RealWordRestoreTests|QuestionCheck|SplitQuestionPromptTests|GarbledTermsTests"` 57 tests PASS;
  `swift test` 1175 tests in 177 suites PASS.
- P-04 full checks on `cd6d930`: PASS — `swift test` exit 0; evals PASS (filter-text 254/254, exam-followup 58/58,
  memory 8/8 + 0/2, materials found_in_top4 23/24); secret-scan 0 findings; localization 0 missing; signed build 37.622
  (`dist/InterviewCopilot.app`).
- `48cefb5`: full checks PASS (`swift test` 1176 tests; evals, secret-scan, localization as above).
- `035ab5c`: related suites 60 tests PASS; full checks — `swift test` 1178 tests: run 1 FAIL (1–2 issues), rerun FAIL
  (2 issues), rerun PASS. Each failing run hit different `QuestionGateLatencyTests` cases
  (`twoChangedWordsAreCheckedAgain`, `differentFinalIsCheckedAgainAndUsesTheFinalVerdict`, `resetDropsThePrecheck`); the
  suite alone passes 3/3. They test the gate's precheck with a scripted checker and do not call `QuestionCheck.parse`:
  a load-dependent flake that predates this change, not a regression (follow-up). Evals PASS (exam-followup 58/58, memory
  8/8 + 0/2, materials 23/24), secret-scan 0 findings, localization 0 missing, signed build **37.626**.

## Live smokes (signed build 37.622 on `cd6d930`)
- H-01: approved for COPILOT-39 (owner «Да, запускай», 2026-12-10); owner told before the launch; Keychain prompts by hand.
- Run 1 (2026-12-10, `INTERVIEWCOPILOT_SMOKE_ONLY="термин" … --smoke-memory 3`, check `gpt-oss-20b`): **3/9 PASS,
  3 NOT MEASURED — R-05 FAIL live, no change on the via-check path.**
  | Scenario | Check verdict | Hint |
  |---|---|---|
  | COPILOT-38 hint-only «процес відпотоку» ×3 | — | FAIL 3/3 |
  | COPILOT-38 hint-only «індексу бази даних» ×3 | — | PASS 3/3 |
  | COPILOT-39 via-check «процес відпотоку» ×3 | `question` 3/3, `clean` = raw words (ms 460/207/420) | FAIL 3/3 |
  | COPILOT-39 via-check «індексу бази даних» ×3 | `incomplete` 3/3 (ms 860/565/465) | NOT MEASURED 3/3 |
  Reading: the misheard step and examples do not move `gpt-oss-20b` (same result as COPILOT-39). Latency stays under 1.2 s.
- Run 2 (`термин`, `INTERVIEWCOPILOT_CHECK_MODEL=openai/gpt-oss-120b`, build 37.622): **3/9 PASS, 3 NOT MEASURED.**
  | Scenario | Check verdict (120b) | Hint |
  |---|---|---|
  | COPILOT-38 hint-only «процес відпотоку» ×3 | — | FAIL 3/3 |
  | COPILOT-38 hint-only «індексу бази даних» ×3 | — | PASS 2/3 |
  | COPILOT-39 via-check «процес відпотоку» ×3 | `question` 3/3, `clean` = raw words (ms 694/358/500) | PASS 1/3 |
  | COPILOT-39 via-check «індексу бази даних» ×3 | `incomplete` 3/3 (ms 567/685/1637, two first tries fail-open, retried) | NOT MEASURED 3/3 |
- `--smoke-question-check` by prefix (build 37.622), 20b vs 120b:
  | Prefix | gpt-oss-20b | gpt-oss-120b |
  |---|---|---|
  | `mis-uk` | FAIL: questions 3/4, terms 2/4 (COPILOT-39: 0/4); `-1`, `-4` restored, `-2` keeps «відпотоку», `-3` `incomplete`; p50 477 / p90 541 ms | FAIL: same 3/4, terms 2/4 (`-2` → «відтоку»); p50 525 / p90 600 ms |
  | `tail-` | PASS 3/3; p50 431 / p90 751 ms | FAIL 2/3: `tail-uk-3` fail-open timeout 5004 ms; p50 484 / p90 1068 ms |
  | `vague-` | PASS: questions 2/2, junk 4/4; p50 392 / p90 584 ms | PASS: same; p50 511 / p90 962 ms |
- Full set, 20b, build 37.622: **FAIL** — cases 62, questions 40/42, junk_rejected 19/20, terms_kept 20/24, fail_open 0,
  p50 230 / p90 471 ms (COPILOT-38 run 1 was 34/42, 17/20, 14/24 with 10 rate-limited). Misses: `q-uk-2` (`incomplete`,
  3/3 incl. two reruns), `mis-ru-1`/`-2` terms, `small-uk-2`, `mis-uk-2`/`-3`.
  Baseline build 37.619 (COPILOT-39 prompt, `d27d5d4`, temporary worktree, removed): `q-uk-2` `question` 2/2,
  `mis-ru-1`/`-2` the same term misses, `small-uk-2` the same → only `q-uk-2` is a regression (fixed in `48cefb5`);
  the baseline full run was invalid (57/62 rate-limited).
- After `48cefb5` (build 37.625): `q-uk-2` → `question` 1/1 (515 ms). Full set rerun: **NOT MEASURED** — stopped at
  57/62 cases, 53 `rate_limited` (Groq free quota for 20b used up by today's runs); measured: `q-ru-1`, `q-ru-5`,
  `polite-en-2` PASS, `small-uk-2` timeout.
- **R-05: FAIL** — via-check 0/3 + 3 NOT MEASURED on 20b, 1/3 + 3 on 120b; `mis-uk` terms 2/4 (better than 0/4, not all);
  `tail-`/`vague-` PASS on 20b; full set without regression NOT MEASURED after the fix (quota).

## Next
1. Owner: on a fresh Groq quota, rerun on the signed build from `035ab5c` (or newer):
   `dist/InterviewCopilot.app/Contents/MacOS/InterviewCopilot --smoke-question-check` (full set; expect `q-uk-2` PASS and
   no new misses vs the 20b run above), then `INTERVIEWCOPILOT_SMOKE_ONLY="термин" … --smoke-memory 3`.
2. The via-check target is not reached by prompting either model. Remaining options (new task, strong tier — open design
   trade-off): (a) pass the hint the raw words and the check's `misheard` list together so the 120b hint decides;
   (b) ASR-side fix — vocabulary boosting (FluidAudio 0.18.x `CustomVocabularyContext`, batch only) or Deepgram keyterms
   from the term list, so «потоку» is heard right; (c) n-best / a second ASR hypothesis for low-confidence words.
   (b) attacks the cause; (a) is cheapest.
3. PR (base `main`, built on unmerged `feat/copilot-39-garbled-terms`, PR #19): owner review and merge decision.
