# COPILOT-40: Handoff

ID: COPILOT-40-handoff · Branch: `feat/copilot-40-real-word-restore` (from `feat/copilot-39-garbled-terms` `d27d5d4`,
draft PR itmax04/interview-copilot#19, not merged).

## Done
- P-01 documents: `intent.md`, `spec.md`, `plan.md`, this file.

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
_(filled per step)_

## Next
_(filled at the end)_
