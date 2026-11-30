# COPILOT-22: Handoff

Branch: `feat/copilot-22-question-bounds` (from `feat/copilot-21-pause-all` at 4226ae5) · Links: [intent.md](intent.md), [spec.md](spec.md), [plan.md](plan.md)

## Status
Spec and plan drafted (2026-11-30): R-01…R-15, AC-01…AC-17, steps P-01…P-07, checkpoints H-1 (owner live check) and H-2
(acceptance). No code changed. Not pushed. No independent review of the documents.

## Steps
| Step | What | Commit | Checks |
|---|---|---|---|
| Intent | `intent.md` written | 341cfd0 | Docs only: build/tests NOT RUN |
| Spec | `spec.md`, then one correction to R-11 (session records) | 8695ead, 7435560 | Docs only: build, tests, evals NOT RUN |
| Plan | `plan.md` | 4908b0d | Docs only: none of the plan's commands was run |
| P-01 | Baseline before any code change (tree = 3c534a9) | this commit | `swift build` PASS; `swift test` PASS (573 tests, 100 suites); `scripts/run-evals.sh` PASS, no suite skipped (numbers below) |

## P-01 baseline (reference for AC-09 and AC-16)
`turn` (36 cases, T = 1000 ms): premature **0** (0.0 %), missed **0/26**, mean latency **791 ms**; drafts: hits **23**, mean start 500 ms,
wasted requests **3** (`question_ms` = 600, starters off). PASS.

Other default suites: `bank` 51 cases top1 94.9 %, top3 100 %, false 0/12; `filter-text` 236/236; `exam-followup` 48/48;
`memory` returns found 8/8, new topics with extra old 0/2; `materials` found_in_top4 23/24, unrelated_with_fragments 2/8. All PASS.

## Executor decisions
- Branched from COPILOT-21 (intent only) per the branch rule, although the owner put COPILOT-22 first (D4); COPILOT-21 has no code
  yet, so nothing of it is carried in.
- The owner's "manual" ideas were split off into COPILOT-23 (owner decision).
- **Q1–Q3 keep the intent's defaults**; the code gave no reason to change them. Details added by the spec:
  - Q1: the 4000 ms run from the moment the previous turn **fired** to the moment the interviewer **starts** the next phrase (not to
    its final text). "The owner started answering" is the existing post-echo-filter `setOwnerSpeaking` signal; without it (mic off,
    «Микрофон Mac») only time and a 150-word cap bound gluing. An interviewer backchannel inside the window is dropped.
  - Q2: "still generating" is judged when the glued turn is **delivered**, not when speech starts, so noise never cancels a hint.
    A rebuild that returns «—» on top of an earlier version restores that version.
  - Q3: unchanged (whole joined text for the bank and materials).
- R-04 added from the code (F-1): ⌃⌥↩ after «Не вопрос» could answer «—» again, or answer only the last phrase. D2 relies on the
  manual answer working, so a forced request may not return «—» and repeats the whole turn.
- R-11, R-12 added from the code (F-3…F-6): draft memory would contain the turn's own first half; saved question audio and the
  Whisper pass bookkeeping are keyed by turn id; history context cuts the end of a long question.
- Only the new part of a glued turn is re-decoded (the first part's audio is released after its turn; the cut is at a pause).
- 150-word cap, the R-13 list of actions that end gluing, and no setting for the window are executor choices.
- H-checkpoints: the plan has no checkpoint before the build; the open choices are the intent's own defaults.

## Found, out of scope (not fixed)
- A refinement, strong-model or retry version that returns «—» stays "waiting" (F-2). R-09 fixes it only for the glued rebuild;
  check the other paths when `makeConsumer` is edited in P-04, otherwise record as a follow-up.
- `evals/README.md` says the `turn` set has 34 cases; `evals/turn/cases.jsonl` has 36 lines (correct it in P-03).

## Next step
P-01 (baseline), then P-02 (prompt, D1–D2). The owner may read `spec.md` and `plan.md` first.
