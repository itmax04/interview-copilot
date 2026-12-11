# COPILOT-44: Handoff

ID: COPILOT-44-handoff · Branch: `feat/copilot-44-gemini-live-stt` (from `feat/copilot-43-review-repaired-text`
`c48c903`). Documents: `intent.md`, `spec.md`, `plan.md`.

## State
- P-01 done: intent, spec (stage A measure R-01…R-05, stage B integrate R-06…R-10), plan with tiers and owner
  checkpoints H-01…H-03. No code changed.
- Checks: none needed for documents only (NOT RUN: `swift build`, `swift test`).

- P-02 done: red tests `cbbc33b` (compile failure: types missing), green `b64260d` — `GeminiLiveProtocol`
  (`Sources/CopilotCore/STT/GeminiLiveProtocol.swift`) and `CloudSTTBench` (statistics, R-05 rule, baseline choice).
  `swift test --filter "GeminiLiveProtocolTests|CloudSTTBenchTests"` → 16/16 PASS.
- P-03 done: `copilot-eval stt-cloud` (`Sources/copilot-eval/CloudSTTEval.swift`), README section. 142 synthetic clips,
  ≈ 24 min of wall time for a full run with both vocab modes (estimate, not measured).
  - No keys: each candidate `NOT RUN`, then `NOT RUN — no key in the environment`, exit 2. PASS.
  - `--list`: audio 6, noisy 50, nb-speech 10, noise 6, prompt 70 (35 × clean / noisy). PASS.
  - Invalid synthetic keys, 1 clip: Deepgram `http_401`, Groq `http_401`, Gemini `ws_1007` with close reason
    «API key not valid. Please pass a valid API key.» — the endpoint and the `x-goog-api-key` header reach the Live API.
    The report prints «NOT DECIDED — no working baseline». PASS.
  - Real Gemini frames: NOT RUN (no key) — first real run records field names in «Gemini frames seen».
- Checks on the working tree (before the P-03 commit): `swift build` PASS; `swift test --no-parallel` 1243/1243 PASS;
  `swift test` (parallel) 3 FAIL in `QuestionGatePrecheckTests` / `QuestionGateLatencyTests` (timing; untouched code;
  the same suites pass alone and serially); `scripts/secret-scan.sh --no-history` 0 findings (full history scan: NOT RUN,
  stopped after 10 min — run before push); `scripts/check-localization.sh` PASS; `scripts/run-evals.sh`,
  `scripts/build-app.sh`: NOT RUN (app code unchanged; P-04).

## Executor decisions
- Measure first, integrate only on a decision rule fixed before the run (R-05), mirroring the COPILOT-19 bake-off
  thresholds (15 % relative WER, latency budget).
- The eval uses synthetic audio only, so a free Gemini key is acceptable for H-01; the live app needs a paid key
  (free-tier data is used by Google) — this goes into the privacy notice in stage B.
- Deepgram's failure is diagnosed by the same run (handshake status), not as a separate task: the baseline must work.
- Keys for the eval come from environment variables; the owner runs the keyed command (H-01).

- Session vocabulary for Gemini / Deepgram = the set's synthetic owner terms + subject (not the case's own `terms`:
  that would hand over the answer). Groq gets more context (cards, previous question) because that is what the app sends
  it — the comparison leans towards the baseline, so an «ADOPT» is conservative.
- Gemini key in the `x-goog-api-key` header, not `?key=` as in the docs' quickstart: keeps the key out of URLs; the
  invalid-key run shows the Live API reads it.
- Added set `noisy` (COPILOT-05 fixtures, German «TV» speech at 10 dB) — the owner's background-speech case — with the
  report slice «uk+ru foreign speech». It is not part of the R-05 conditions (written before), only reported.
- en has 15 + 6 + 2 clips; the en condition of R-05 is coarse.
- Gemini finals are merged with `CloudSTTBench.mergeFinal` (segments joined, a cumulative final replaces the buffer)
  because the docs describe a cumulative mode; a turn end counts only after the end of the audio.

- Owner decision 2026-12-11: integrate now; the R-05 / H-01 / H-02 gate is waived (quality unmeasured). The brief for the
  implementing agent is the GitHub issue of this task; the eval stays available for a later comparison.

## Stage B
- Starting branch tip: `316a836`. Owner authorized implementation, push, PR and signed installation.
- Added synthetic integration contracts for chain migration, separate STT credentials, the models request,
  prioritized Cyrillic vocabulary and fake-clock rotation. Existing parser fixtures cover multi-event frames.
- RED: `swift test --filter GeminiLiveIntegrationTests` fails to compile against the previous provider set
  (missing Gemini ID, vocabulary builder and rotation policy), as expected.

## Next
Implement the streaming adapter and app wiring, then run all local checks and independent review.
