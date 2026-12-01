# COPILOT-23: Plan

ID: COPILOT-23-plan · Status: **draft** · Date: 2026-12-01
Links: [intent.md](intent.md) · [spec.md](spec.md) · [handoff.md](handoff.md)

Branch: `feat/copilot-23-manual-question-v2` (from `main` at 91b96f3). Commit after every step; no push. After every step update
`handoff.md` (what was done, commit, checks PASS/FAIL/NOT RUN, next step). Quick check: `swift build && swift test`. A command that
does not exist yet, or lacks a model, key or signed app, is written **NOT RUN** with the reason.

## Checks
| Name | Command | Available |
|---|---|---|
| Quick | `swift build && swift test` | now |
| New Core suites | `swift test --filter VoiceQuestionTests` · `--filter PhraseSplitterTests` | **NOT RUN until P-02** (suites do not exist yet) |
| Eval run (unchanged suites) | `scripts/run-evals.sh` (turn, turn-glue, bank, filter-text, exam-followup, memory, materials) | now |
| UI snapshots | `dist/InterviewCopilot.app/Contents/MacOS/InterviewCopilot --ui-snapshots <dir>` | now; recording state and phrase rows **NOT RUN until P-04 / P-05** |
| Re-decode timing of 60 s | log line `redecode … audio_ms=…` / `voice_question stop … decode_ms=…` from a signed-app run (`/usr/bin/log show …`) | **NOT RUN until P-03** (needs signed app, Parakeet, a call) |
| Localization, secrets | `scripts/check-localization.sh` · `scripts/secret-scan.sh` | now |
| Full | `swift test && scripts/run-evals.sh && scripts/secret-scan.sh && scripts/check-localization.sh && scripts/build-app.sh` | now |

There is no offline eval of the voice flow (it needs a live call): its logic is covered by Core tests with injected time and by H-1.
No prompt changes, so no new `PromptScenarios` and no `--smoke-memory` run is planned; if a step touches a prompt, stop and add them.

## Steps
| Step | What | Requirements | Check |
|---|---|---|---|
| P-01 | Baseline on the branch start: quick check; eval run; record test count and the `turn` / `turn-glue` numbers for AC-12 | — | Quick, Eval run |
| P-02 | **Core logic, no UI.** `VoiceQuestionCollector` (pure state machine with injected time: idle → recording, start at the sounding phrase or the next one, collects accepted phrase numbers, ignores ids ≤ 0, awaits ended-but-not-final phrases ≤ 1500 ms, 60 s timeout, cancel, result = phrase numbers + joined fallback text); availability function (R-01); `PhraseSplitter`; `HotkeyAction.voiceQuestion` (last) + default ⌃⌥V + title with `L10n.t`; per-call budget parameter of `QuestionRedecoder.run` / `StreamingTranscriber.redecodeQuestion` (default unchanged = 2 s). Suites `VoiceQuestionTests`, `PhraseSplitterTests`; extend hotkey and re-decode tests | R-01, R-02, R-03, R-04 (logic), R-06, R-08 (budget), R-13 (splitter) | Quick; New Core suites; Eval run (equal to P-01) |
| P-03 | **Recording engine (app target).** `TurnController`: start/stop/cancel recording, event routing (detector fed nothing while recording, draft cancelled and off), tail wait, `reset()` at the end, 60 s timer, `answerManual` use of `answerFiltered`; `ListeningController`: pass the budget, `replaceQuestionLines` for the collected phrases; `App.swift`: hotkey handling, availability, lifecycle ending (pause, Clear, session end, chat close, ⌃⌥↩ ignored, «Уточнить» disarmed), log lines. Measure the decode time of ≈ 60 s of call audio on a test call and write it in the handoff | R-03…R-12, R-16 (logs) | Quick; New Core suites; Re-decode timing; review of the app-target diff against R-03…R-11 |
| P-04 | **Chat field UI.** Mic button, recording state (level strip, time, ■, ↑), keys (Return, Esc), notice for an empty result, `PanelModel` fields and callbacks, Reduce Motion, VoiceOver labels, strings + English lines; new states in `UISnapshots` (recording, empty-result notice, disabled button; light/dark overlay, English) | R-05, R-06, R-07, R-16 (strings) | Quick; Localization, secrets; UI snapshots (viewed) |
| P-05 | **Phrase answer.** `AnswerController.answerPhrase` (version of the shown entry, forced turn with the entry's `turnID`, fallback to a new question), `PanelModel.onAnswerPhrase`, phrase rows in the expanded strip (button, hover, tooltip, VoiceOver), wiring in `App.swift` (blocked in a test call), strings; Core test for the version operation if `AnswerHistory` gains a helper | R-13, R-14, R-15, R-16 | Quick; Localization, secrets; UI snapshots (viewed); review of `answerPhrase` against the cancellation rules of `handle` |
| P-06 | **Docs.** `docs/ARCHITECTURE.md` (data flow note, hotkey row, task row COPILOT-23), `AGENTS.md` (glossary «Voice question», log events), `CLAUDE.md` latest task | R-16 | Quick; Localization |
| P-07 | Independent review of the whole diff (fresh subagent, brief per `relay-review`; focus: cancellation when pause/Clear/session end meet a running decode or tail wait, stale detector flags, duplicate records, stale generation in `answerPhrase`); fix findings; full check | R-01…R-16, AC-01…AC-14 | Full |
| **H-1** | **Owner live check** (below) | AC-04, AC-05, AC-07, AC-08, AC-10, AC-11, AC-15 | owner's answer; numbers from the log in the handoff |
| P-08 | Apply H-1 findings; full check; AC evidence table in the handoff; unverified items listed | all | Full |
| **H-2** | Owner acceptance. Push only if the owner allows it | — | owner's answer |

Order: P-01 → P-02 → P-03 → P-04 → P-05 → P-06 → P-07 → H-1 → P-08 → H-2. P-05 depends only on P-02 (`PhraseSplitter`) and can be done
before P-03/P-04 if the owner wants the click tool first.
Tiers (relay): P-01 light; P-02, P-04, P-05, P-06, P-08 standard; **P-03 strong** (reason: concurrency — a running re-decode, the tail
wait, the 60 s timer and the lifecycle endings must cancel each other without late writes into the field or a turn made from a
cancelled recording); P-07 review standard (raise to strong only if P-03's diff turns out larger than expected).

**H-0 — owner review of spec and plan** (before P-01). The owner reads the spec and plan and answers only what should change. The
points where the executor chose a default that the intent did not fix: (1) hotkey ⌃⌥V without a ⌘ variant (R-02); (2) a phrase is
clickable only in the expanded strip and the unit is a sentence (R-13); (3) the 60 s recording re-decodes with an 8 s budget (R-08);
(4) the memory exchange keeps its question on a phrase answer (R-14); (5) Esc cancels the recording, Return = ↑ (R-07).

## H-1 — owner live check
On a real or test call (second device in Meet), call audio from the interviewer's side, signed app:
1. Press ⌃⌥V while the interviewer is mid-sentence → the chat field opens in the recording state; the level strip moves with the call.
2. Press ■ after the question → the recognised text is in the field; edit one word; Return → one new hint for the edited text; history shows one new question.
3. Same, but press ↑ → the hint starts at once; the text matches what was said. Record `decode_ms` from the log.
4. During recording the interviewer speaks two sentences with a 2 s pause → no automatic hint appears; after ↑ one hint for the whole text.
5. Stay silent for 60 s → recording stops by itself, text in the field.
6. Esc, Пауза, Clear and End session during recording → nothing is sent; afterwards a new interviewer question makes an automatic hint again.
7. «Микрофон Mac» source, a test call and an AI interview → no mic button, hotkey does nothing.
8. After an automatic hint answered the wrong thing: expand the transcript, click the sentence that was the question → a new version of the same question labelled «Фраза: …» (arrows); history shows it; the old version stays.
9. The click works also while the first hint is still streaming (the stream is replaced, no mixed text).
10. Reduce Motion on: the level strip does not animate.

The owner reports each item as pass / fail with a short note.
