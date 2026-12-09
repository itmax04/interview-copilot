# COPILOT-37: Plan

- P-01 (done) Quick start, End, privacy wording, log, migration, storage — R-01…R-12, R-16, R-21.
- P-02 (done) Late review without profile, strict ⚠ — R-13, R-14.
- P-03 (done) Secret scan, fixture, timing tests, build id — R-15, R-17, R-19, R-20.
- P-04 Language filter quality — R-18 (`copilot-eval filter`, keep speech/noise thresholds). Tier strong: quality
  trade-off with open causes.
- P-05 Latency — R-23 (latency reports on comparable runs; question check and end-of-phrase wait first).
- H-01 Owner: what to do with the two diagnostic files in `evals/results/` (R-22) and their retention rule.
- P-06 Full checks (`swift test` in a clean clone, `scripts/run-evals.sh`, `scripts/secret-scan.sh`,
  `scripts/check-localization.sh`, `scripts/build-app.sh`), independent review (relay-review), push + PR.
