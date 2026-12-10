# COPILOT-41: Plan

- P-01 Probe the system dictionaries (R-01); task documents.
- P-02 Catalog generator + catalog (R-02). `python3 scripts/gen-gluing-catalog.py --check`.
- P-03 Red unit tests `GluedWordsTests` (R-03, R-04, R-05 prompt/gate, R-02 prompt phrases). `swift test --filter GluedWords` → FAIL.
- P-04 Implementation: `GluedWords`, `SystemSpellLexicon`, IT stems, gate + turn + hint prompt, app wiring, `copilot-eval gluing`,
  `run-evals.sh gluing`. `swift build && swift test`.
- P-05 Measure on the catalog (R-06), tune lists on evidence, record numbers.
- P-06 Full checks: `swift test && scripts/run-evals.sh && scripts/secret-scan.sh && scripts/check-localization.sh && scripts/build-app.sh`;
  independent review (relay-review).
- H-01 Owner, after the Groq daily limit resets: Keychain prompts for the live smokes (R-07).
