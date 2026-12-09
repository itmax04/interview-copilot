# COPILOT-34: Intent — separate questions must not be glued

ID: COPILOT-34-intent · Status: **approved** (H-01, owner, 2026-12-09, all defaults) · Date: 2026-12-09 · Previous: COPILOT-33

## Problem
Owner run PID 62089 (2026-12-09 07:46, evidence in `docs/changes/COPILOT-33/handoff.md` «Owner run PID 62089»;
the session speech text is personal data and is not copied here — turns are referred to by number, metrics only):
1. **Separate complete questions were glued.** Three questions asked ~3.5 s apart (`turn_glued gap_ms=3637` and
   `3485`) became one turn. The hint was rebuilt three times and the final hint answered only the last question.
2. **Fragments were glued and auto-answered twice.** Turn 3: four short fragments were glued; the question check said
   `incomplete` twice; the 4 s `auto_after_wait` fired twice on a mash of fragments.

## Cause (read from code, `feat/copilot-33-hint-latency` `9086213`)
- `TurnDetector.phraseFinal` decides gluing **before any check**: the first phrase after a turn is a continuation
  candidate if it starts within `glueWindowMs` (4000 ms) of the previous fire and the owner did not speak
  (`inWindow`). Only a backchannel («ага», «дякую») is excluded. The text of the new phrase is not looked at: a new
  complete question and a real tail («…в продакшене?») are treated the same.
- The window is long enough for a normal pause between two separate questions (3.5 s < 4 s).
- `endGlue()` is called by the controller/answers only on manual events, a pause or Clear — not when the previous turn
  was answered by a `question` verdict.
- `QuestionGate`: `incomplete` (and `not_question` ≥ 5 words) arms a 4 s `auto_after_wait` on every turn; a glued
  continuation of an answered turn re-enters the check and can arm it again — no per-chain limit and no minimum on the
  words of the fragment.

## Goal
- A new complete question starts a **new turn with its own hint** instead of being glued onto an answered one.
- A real continuation of an unfinished question (lead-in, tail of one or two words, dangling «який/що/and…») still glues.
- Short fragments do not trigger repeated auto-answers.

## Non-goals
- STT errors on legal terms, hint-model facts, screenshot prompt (the other three causes from the owner run; later tasks).
- Changing the pause thresholds or the 4 s `auto_after_wait` timer itself.
- `checkOnPartial` rework (COPILOT-33, stays off).

## Quality guard
No loss on `scripts/run-evals.sh` (turn, turn-glue, turn-manual) and `swift test --no-parallel`; every behaviour
change ships with red tests first and synthetic eval cases in `evals/turn/glue.jsonl`.
