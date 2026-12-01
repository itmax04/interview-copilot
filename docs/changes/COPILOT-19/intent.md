# COPILOT-19: Intent — STT bake-off on live-call audio, and a measured default

ID: COPILOT-19-intent · Status: **draft** (owner decisions D1–D4 of 2026-11-24) · Version: 1 · Date: 2026-11-24 · Owner: itmax04
Links: [spec.md](spec.md), [plan.md](plan.md), [handoff.md](handoff.md)

## Problem
Recognition errors are the main source of wrong hints (`docs/ARCHITECTURE.md` §10, `AGENTS.md` §12). COPILOT-17 fixed the
language drift but not misheard words: on live audio both Parakeet and Whisper turbo misheard one key word, and nobody knows why
(codec, echo, the owner's voice in both streams, pronunciation). Every STT choice so far was measured on **synthetic** audio only
(`say` voices: `evals/audio`, `stt-dense`, `noisy`; ADR-0001 item 5 and the 2026-10-08 amendment). Synthetic voices do not
sound like a Meet call, so these numbers do not predict live quality.

COPILOT-17 R-09 added opt-in local saving of question audio for exactly this bake-off, but on 2026-11-24 nothing is saved yet:
`~/Library/Application Support/InterviewCopilot/question-audio/` does not exist (the setting is off by default and no call has
run with it on). There are no reference transcripts either.

What exists: `copilot-eval stt | stt-parakeet | stt-hybrid` (decode one file, print text and timing), `copilot-eval stt-dense`,
`scripts/eval-local-stt.py` (WER over a manifest, from the ADR-0001 time), `WordErrorRate.swift`, Whisper `initial_prompt` support
in `WhisperEngine` (never used by the app: every caller passes `prompt: nil`). Local models: Parakeet v3, Whisper small q5_1,
medium q5_0, large-v3-turbo q5_0 (the current Whisper default).

## Desired outcome
- A repeatable bake-off: one command runs every candidate on the same clip set and prints WER, decode latency (median, p90) and
  peak memory per engine and language, plus a decision per language by a rule fixed **before** the run.
- The clip set comes from live-call audio: first a scripted reading through Meet (known text), later real calls added to the same
  set and re-run with the same command.
- Reference texts: for the scripted set — the script; for real calls — a draft from the strongest engine, corrected by the owner.
  Texts and audio stay on the Mac, outside the repository; the repository gets numbers only.
- If a candidate beats the current default by the rule and fits the latency and memory budget, it becomes the default.

## Owner decisions (2026-11-24)
| # | Question | Decision |
|---|---|---|
| D1 | Which audio | **Scripted reading now + real calls later.** Synthetic sets are reported too, but do not decide |
| D2 | Reference texts | **Draft + owner correction.** Scripted clips use the script text; real clips get a draft from the strongest engine, the owner corrects it |
| D3 | Candidates | **Current engines and variants, no new dependency:** Parakeet v3, Whisper small / medium / large-v3-turbo, Whisper large-v3 (a new model file from the same official source), Whisper with a vocabulary prompt built from the profile's bank and job text |
| D4 | Result | **Report + default change** when a candidate passes the pre-set rule (quality, latency, memory) |

Earlier decisions that still hold: no cloud STT (COPILOT-17 D3, ADR-0001 amendment 2026-10-08); no texts or audio of real calls in the
repository, logs or commits (CLAUDE.md).

## Out of scope
- New STT engines or packages (anything outside Parakeet via FluidAudio and whisper.cpp). If the bake-off shows that none of the
  candidates is good enough, that is a separate task with an ADR entry.
- Echo cancellation (the owner's voice in both streams) — measured as a factor only if the clips show it, not fixed here.
- Turn detection, bank matching, hint prompts, the provider chain, the UI design.
- No push, no merge into `main` without the owner's decision.

## Later (separate tasks)
- New open-source engines (needs ADR) if no candidate here is good enough.
- Echo: the owner's voice in the mic and Chrome streams.
