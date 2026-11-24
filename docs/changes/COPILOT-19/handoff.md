# COPILOT-19: Handoff

Branch `feat/copilot-19-stt-bakeoff` (from `feat/copilot-18-mic-toggle`, 0a7b504). No push. Spec: [spec.md](spec.md), plan: [plan.md](plan.md).

## Status
| Step | State | Commit | Checks |
|---|---|---|---|
| Intent / spec / plan | DONE (draft, owner decisions D1–D4 of 2026-11-24) | see git log | — |
| P-01 baseline | TODO | — | — |
| P-02 script | TODO | — | — |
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

## Facts found while writing the spec (2026-11-24)
- `~/Library/Application Support/InterviewCopilot/question-audio/` does not exist: no question audio has been saved yet.
- Local models: Parakeet v3, Whisper small q5_1, medium q5_0, large-v3-turbo q5_0 (default `whisperModel`); no `large-v3`.
- `WhisperEngine` supports `initial_prompt`, but every caller passes `prompt: nil`.
- `scripts/eval-local-stt.py` (ADR-0001 era) computes WER over a manifest with hard-coded profiles; kept, not extended.

## Executor decisions
- (none yet)

## Next
P-01 baseline, then P-02…P-06 (standard tier) up to H-1. No push.
