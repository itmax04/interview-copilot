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


- Implementation: separate Gemini STT slots and models probe, insert Gemini ahead of legacy custom orders,
  keep explicit new orders. Use the existing cloud opt-in, key rotation and Groq/local fallback.
- Use session terms then profile term heads, subject, and language-ranked card phrases (cap 100).
  Respect the recognition vocabulary toggle. Auto omits the language hint.
- Stream 100 ms JSON PCM frames after setup, send the local VAD end marker, merge authoritative finals.
  Request rollover at 570 s or on goAway. Hold the next onset while the old turn finishes and buffer in order
  through setup. Ignore callbacks from retired sockets. Cap handshake time at 10 s.
- Log fixed diagnostic close categories, numerical codes and counts; a server can echo private data in a raw reason.
- [Keys UI](settings-keys.png) captured and inspected using the synthetic UI snapshot mode (in-memory credentials).
- Checks on implementation: mock socket tests passed for goAway and a simulated 585 s jump.
  Parallel full suite: two pre-existing timing-sensitive QuestionGatePrecheckTests failures; serial rerun in progress.
  Localization: 0 missing and 0 format mismatches.

## Verification of 8e72307
- PASS: `swift test --no-parallel`, 1248/1248 across 190 suites. Parallel run: 2 timing failures above.
- PASS: `scripts/run-evals.sh`, 9 default suites. This excludes the keyed cloud comparison.
- PASS: `scripts/secret-scan.sh`, working tree, index and Git history, 0 findings.
- PASS: `scripts/check-localization.sh`, 1057 keys, 0 missing and 0 format mismatches.
- PASS: `scripts/build-app.sh`, signed build 37.673, InterviewCopilot identity, deep/strict verification.
- PASS: synthetic UI snapshot mode completed 165/165. The Keys image is linked above.
- NOT RUN: authenticated models probe, real Gemini frames, latency, uk/ru accuracy against Deepgram or Groq,
  live fallback and a call over ten minutes. Owner waived R-05/H-01/H-02; quality is unmeasured.

## Independent review and fixes
- Standard pass (13 shell calls) found three issues: missing hypotheses could retire a socket without a failure,
  eval receive errors counted as successes, raw close reasons could enter reports. Strong concurrency pass
  (5 inspection calls) found two boundary races: closely spaced questions could merge without turnComplete,
  and a goAway during the next onset could freeze VAD and strand PCM.
- Freeze input at each local VAD end, splitting a packet at the boundary. Publish the old final and rotate if due
  before replaying the held onset; a missing result times out through health/fallback. A late standalone
  completion after the final grace period cannot discard the next interim. Tests cover no interim, no turnComplete,
  a late goAway, and age-triggered rollover.
- Eval receive errors now carry a failure code, except for the expected Deepgram normal close after sending end.
  Shared close-reason categories and numeric Gemini API errors keep diagnostic text out of reports.
- PASS: synthetic invalid credential, one synthetic Gemini eval clip: ws_1007, reason category credentials,
  no usable baseline. This did not authenticate or produce transcript frames.

- Re-review: standard (2 calls) closed all three findings. Strong (2 calls) closed the two P1 races and
  found a P2 case when the old standalone completion follows a final segment of the *next* question.
  Once any turn has needed the grace timer, only a completion paired with a final in the same frame can
  finish immediately on that socket. The regression fixture now puts an interim and a final segment
  before the delayed completion, followed by a cumulative final.

- Final targeted strong re-review (1 call) confirmed the last regression closed. Both reviewers returned PASS.

## Verification after fixes (6580f6e)
- PASS: `swift test` (repeat), `swift test --no-parallel`, each 1250/1250 tests in 190 suites.
  The first parallel run on this revision hit the 0.7 s timing bound in OwnerAnswerRedecodeTests (1.37 s).
- PASS: `scripts/run-evals.sh`, 9/9 suites. PASS: `scripts/check-localization.sh`, 0 missing/format mismatches.
- PASS: `scripts/secret-scan.sh`, 0 findings. Full history checked again during review fixes.
- PASS: `scripts/build-app.sh`, build 37.676 from 6580f6e0eecb, authority InterviewCopilot, strict deep verification.
- Authenticated checks remain NOT RUN as listed above. Owner acceptance remains H-03.

## Delivery
- [PR #57](https://github.com/itmax04/interview-copilot/pull/57) open against main. Branch pushed, no merge.
- PASS: post-PR `scripts/build-app.sh` built 37.677 from published commit `a6a8d1eea0da`.
- Default `scripts/install-app.sh` initially passed. A later deep/strict check at the Desktop path failed with
  “resource fork, Finder information, or similar detritus not allowed”. The Desktop file provider had reattached
  FinderInfo to the bundle and its frameworks.
- PASS: `scripts/install-app.sh /Applications/InterviewCopilot.app` updated the existing installation. Replaced the
  just-created Desktop copy with a symlink to it. Repeated `codesign --verify --deep --strict` at both paths passed.
  Bundle ID com.itmax04.interviewcopilot; signing authority InterviewCopilot; installed ICGitCommit a6a8d1eea0da.
  The delivery receipt is a documentation-only commit after the installed revision.

## Next
H-03 (owner): save a paid key in Settings → Model keys → Gemini Transcribe Live (STT).
Check the active badge, partials and one final per question, uk/ru terms and latency. Speak adjacent questions
near the ten-minute boundary and continue for at least twelve minutes. Authenticated checks remain NOT RUN.
