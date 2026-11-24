# COPILOT-19: Handoff

Branch `feat/copilot-19-stt-bakeoff` (from `feat/copilot-18-mic-toggle`, 0a7b504). No push. Spec: [spec.md](spec.md), plan: [plan.md](plan.md).

## Status
| Step | State | Commit | Checks |
|---|---|---|---|
| Intent / spec / plan | DONE (draft, owner decisions D1–D4 of 2026-11-24) | see git log | — |
| P-01 baseline | DONE | see git log | `swift build` PASS; `swift test` PASS 564 tests / 98 suites; `stt-dense` PASS (below) |
| P-02 script | DONE | see git log | JSON loads: 45 items, unique ids, 15 per language, 8–30 words, terms present in text, 9/15 per language with ≥2 terms (checked by generator asserts) |
| P-03 core | TODO | — | — |
| P-04 bake-off script | TODO | — | — |
| P-05 large-v3 model | TODO | — | — |
| P-06 synthetic run | TODO | — | — |
| H-1 owner scripted reading | TODO | — | — |
| P-07 live run, decision | TODO | — | — |
| P-08 apply win (if any) | TODO | — | — |
| P-09 docs, review, full check | TODO | — | — |
| H-2 owner decision / live check | TODO | — | — |
| P-10 final handoff | TODO | — | — |

## Evidence
### P-01 baseline (branch tip ce75d99)
- `swift build` — Build complete; `swift test` — "Test run with 564 tests in 98 suites passed".
- `scripts/run-evals.sh stt-dense` first answered "NOT RUN — no fixtures"; fixtures (not in Git) were generated with `scripts/make-dense-fixtures.py`, then:
  - chunks WER 26.9% (42/156) [uk 26.3 / ru 16.7 / en 36.4], decode_ms_per_question=330
  - whole WER 4.5% (7/156) [uk 5.3 / ru 2.8 / en 4.5], decode_ms_per_question=115
  - joined WER 7.1% (11/156) [uk 9.2 / ru 2.8 / en 6.8], 117 ms
  - thresholds whole ≤ 8%, joined ≤ 12%, whole ≤ chunks/2 → PASS. (Differs slightly from README 2026-11-20: en chunks 36.4 vs 40.9, `say` output/timing.)

## Facts found while writing the spec (2026-11-24)
- `~/Library/Application Support/InterviewCopilot/question-audio/` does not exist: no question audio has been saved yet.
- Local models: Parakeet v3, Whisper small q5_1, medium q5_0, large-v3-turbo q5_0 (default `whisperModel`); no `large-v3`.
- `WhisperEngine` supports `initial_prompt`, but every caller passes `prompt: nil`.
- `scripts/eval-local-stt.py` (ADR-0001 era) computes WER over a manifest with hard-coded profiles; kept, not extended.

## Executor decisions
- (none yet)

## Next
P-01 baseline, then P-02…P-06 (standard tier) up to H-1. No push.
