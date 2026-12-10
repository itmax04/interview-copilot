# COPILOT-42: Plan

- P-01 Task documents (intent, spec, plan, handoff).
- P-02 Red unit tests: prompt rules (R-01), novel-term guard (R-02), lead-in repair (R-03), log line + gate check-input
  repair (R-04), lexicon (R-05). `swift test --filter "QuestionCheckGuard|LeadIn|GluedWords"` → FAIL as intended.
- P-03 Implementation: prompt, guard in `QuestionChecker.check` + gate log, lead-in step in `GluedWords.repair`
  (+ language from the app), `stage=` log, `commonStems` from the probe. `swift build && swift test`.
- P-04 Evals: `question-check` cases `inv-` / `lead-` with `must_not_contain` (eval + smoke report it); catalog kinds
  `leadin` / `leadin-clean` (`scripts/gen-gluing-catalog.py --check`, `copilot-eval gluing`).
- P-05 Whisper IT terms (R-06): `RecognitionVocabulary.prompt(itTerms:)`, `evals/stt-prompt/it-cases.json`, fixtures by
  `scripts/make-prompt-fixtures.py --cases …`, `copilot-eval stt-prompt --cases …` with policy `it`; adopt in the app
  only on the R-20 rule.
- P-06 Full checks: `swift test && scripts/run-evals.sh && scripts/secret-scan.sh && scripts/check-localization.sh &&
  scripts/build-app.sh`; independent review (relay-review); fixes; push + PR (owner's standing permission).
- H-01 Owner: live smokes on Groq quota (R-07) — never on a day of a manual test.
