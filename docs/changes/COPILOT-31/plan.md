# COPILOT-31: Plan — prompt bias, grey partials of noise, noise before Groq

ID: COPILOT-31-plan · Status: **in progress** · Date: 2026-12-08 · Spec: [spec.md](spec.md)

No owner checkpoints inside the plan; the live retest (AC-05) is the owner's.

## Steps
1. **P-01 — Branch and docs:** `feat/copilot-31-prompt-bias-partials` from `feat/copilot-30-sound-tag-filter` (`ac6e8b0`); intent, spec, plan, handoff. Check: none.
2. **P-02 — Failing tests (AC-01):** `Tests/CopilotCoreTests/PromptBiasPartialTests.swift`. Check: `swift test --filter PromptBiasPartialTests` FAILS.
3. **P-03 — Prompt eval and policy (R-01…R-03):** `PromptFingerprint`, `groq_prompt` log, `copilot-eval stt-prompt`, `scripts/make-prompt-fixtures.sh`, `evals/stt-prompt/`; run the eval, choose the policy, implement it. Check: `swift run -c release copilot-eval stt-prompt`.
4. **P-04 — Partials and noise before Groq (R-04…R-06):** `SpeechLevel`, `StreamingTranscriber`, `SpeechGate.swift`, `ListeningController.swift`. Check: `swift build && swift test`.
5. **P-05 — Full checks, review, app (AC-04):** `swift test && scripts/run-evals.sh && scripts/secret-scan.sh && scripts/check-localization.sh && scripts/build-app.sh`; independent review; Desktop copy with `ditto --noextattr --noqtn` + `codesign --verify --deep --strict`.
