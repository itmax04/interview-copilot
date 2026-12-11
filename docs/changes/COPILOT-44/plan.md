# COPILOT-44: Plan

Tiers (relay): P-01 strong (open trade-offs: decision rule, sets); P-02…P-04 standard; P-05 owner; stage B standard.

- P-01 Task documents (intent, spec, plan, handoff). Done in the first session.
- P-02 `GeminiLiveProtocol` (R-01): red tests on fixture JSON from the docs, then the builders / parser.
  `swift build && swift test --filter GeminiLive`.
- P-03 `copilot-eval stt-cloud` (R-02, R-03, R-04): candidates gemini-live / deepgram / groq, real-time pacing,
  vocab modes, numbers-only report writer; a dry run with no keys prints `NOT RUN` per candidate and exits 2.
  Regenerate fixtures if missing: `scripts/make-audio-fixtures.sh`, `python3 -I scripts/make-dense-fixtures.py`,
  `python3 -I scripts/make-prompt-fixtures.py` (+ `--cases evals/stt-prompt/it-cases.json`),
  `python3 -I scripts/make-noisy-fixtures.py` (check each script's own usage first).
  `swift build && swift test`.
- H-01 Owner: run the eval with keys in the environment (the executor never sees them), e.g.
  `GEMINI_API_KEY=… DEEPGRAM_API_KEY=… GROQ_API_KEY=… swift run -c release copilot-eval stt-cloud --report`
  in their own terminal; synthetic audio only, a free Gemini key is acceptable here.
- P-04 Read the report, apply the R-05 rule, write the decision and the Deepgram cause in `handoff.md`; full checks
  `swift test && scripts/run-evals.sh && scripts/secret-scan.sh && scripts/check-localization.sh && scripts/build-app.sh`;
  independent review (relay-review); push + PR (owner's standing permission).
- H-02 Owner accepts the decision (adopt → stage B; reject → close with the report).
- Stage B (only after adopt): P-06 provider in `CloudStreamingSession` (R-06, R-07); P-07 vocabulary + language
  (R-08); P-08 keys, chain, privacy notice, l10n (R-09); P-09 docs (R-10), full checks, review, PR.
- H-03 Owner: live call ≥ 12 min with a paid Gemini key (reconnect, terms, background speech).
