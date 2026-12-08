# COPILOT-30: Plan — sound-tag filter

ID: COPILOT-30-plan · Status: **done** (P-01…P-04) · Date: 2026-12-08 · Spec: [spec.md](spec.md)

No owner checkpoints inside the plan; the live retest is the owner's.

## Steps
1. **P-01 — Branch and docs:** `feat/copilot-30-sound-tag-filter` from `feat/copilot-29-perfect-stt-clarity` (`c7d17b3`); intent, spec, plan, handoff. Check: none.
2. **P-02 — Failing tests (AC-01):** `Tests/CopilotCoreTests/SoundTagFilterTests.swift`. Check: `swift test --filter SoundTagFilterTests` FAILS.
3. **P-03 — Implementation (R-01…R-06):** `WhisperEngine.swift`, `HallucinationFilter.swift`, `CloudSTTProvider.swift`, `SpeechGate.swift`; evals `evals/filter/` unchanged. Check: `swift build && swift test`.
4. **P-04 — Full checks and app (AC-02, AC-03):** `swift test && scripts/run-evals.sh && scripts/secret-scan.sh && scripts/check-localization.sh && scripts/build-app.sh`; Desktop copy with `ditto --noextattr --noqtn` + `codesign --verify --deep --strict`.
