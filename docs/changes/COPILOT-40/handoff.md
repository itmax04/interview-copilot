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

## Checks
- P-02: `swift test --filter RealWordRestoreTests` → FAIL as expected (5 tests, 5 issues).
- P-03: `swift test --filter "RealWordRestoreTests|QuestionCheck|SplitQuestionPromptTests|GarbledTermsTests"` 57 tests PASS;
  `swift test` 1175 tests in 177 suites PASS.
- P-04 full checks on `cd6d930`: PASS — `swift test` exit 0; evals PASS (filter-text 254/254, exam-followup 58/58,
  memory 8/8 + 0/2, materials found_in_top4 23/24); secret-scan 0 findings; localization 0 missing; signed build 37.622
  (`dist/InterviewCopilot.app`).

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
- `--smoke-question-check` `mis-uk`, `tail-`, `vague-`, full set: NOT RUN.

## Next
1. Live smokes (P-05): `термин` via `--smoke-memory 3` (target via-check 6/6, 0 NOT MEASURED), then
   `--smoke-question-check` with `INTERVIEWCOPILOT_SMOKE_ONLY=mis-uk`, `tail-`, `vague-`, then the full set (no regressions;
   note p50/p90 ms vs the 1.2 s budget). Tell the owner before each launch.
2. Via-check missed (run 1 above), so: measure the fallback with `INTERVIEWCOPILOT_CHECK_MODEL=openai/gpt-oss-120b` on the same
   smokes, record latency, decide in «Executor decisions».
3. Independent review (relay-review, standard tier), fixes, push, PR to `main` (base: this branch was cut from
   `feat/copilot-39-garbled-terms`, PR #19 not merged — say so in the PR). Never merge.
