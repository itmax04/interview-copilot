# COPILOT-23: Handoff

Branch: `feat/copilot-23-manual-question-v2` (from `main` at 91b96f3, after COPILOT-22 PR 4) · Links: [intent.md](intent.md), [spec.md](spec.md), [plan.md](plan.md)
The first attempt `feat/copilot-23-manual-question` (intent only, cut before COPILOT-22) is left untouched.

## Status
Intent (2026-11-30) copied unchanged from the old branch. Spec and plan written against current `main` (2026-12-01), status draft.
No code changed. Not pushed. H-0 accepted by the owner on 2026-12-01 («Принимаю дефолты, делай P-01»): the five spec defaults stand as written. P-01 DONE. P-02 DONE (Core only). P-03 DONE except the 60 s decode measurement (NOT RUN). P-04 DONE. Next: P-05 (phrase answer).

## Steps
| Step | What | Commit | Checks |
|---|---|---|---|
| Intent | `intent.md`, first handoff, copied from the old branch unchanged | see `git log` | Docs only: build/tests NOT RUN |
| Spec | `spec.md`: facts F-1…F-13 checked in the code, R-01…R-16, AC-01…AC-15 | see `git log` | Docs only: build, tests, evals NOT RUN |
| Plan | `plan.md`: checks, P-01…P-08, H-0, H-1, H-2 | see `git log` | Docs only: none of the plan's commands was run |
| P-01 | Baseline on the branch start (tree = c10e1b3), no code change | this commit | `swift build` PASS; `swift test` PASS (619 tests, 104 suites); `scripts/run-evals.sh` PASS, no suite skipped (numbers below) |
| P-02 | Core: `VoiceQuestionAvailability`, `VoiceQuestionCollector`, `PhraseSplitter` (new `Turns/` files); `HotkeyAction.voiceQuestion` (last) + default ⌃⌥V + English title; per-call `budget` of `QuestionRedecoder.run` / `StreamingTranscriber.redecodeQuestion` (default unchanged); tests `VoiceQuestionTests`, `PhraseSplitterTests`, `perCallBudget`; two hotkey-order asserts updated; `App.handle` got a placeholder case (log only) because its switch is exhaustive | this commit | `swift build` PASS; `swift test` PASS (631 tests, 106 suites; +12); `scripts/run-evals.sh` PASS, `turn` and `turn-glue` equal to P-01 (premature 0, missed 0/26 and 0/42, 791 ms), bank/filter/exam/memory/materials equal; localization PASS (0 missing, 0 mismatches), secret scan PASS (0 findings) |
| P-03 | App target, no UI: `TurnController` extension (`startVoiceQuestion`, `stopVoiceQuestion(send:auto:)`, `cancelVoiceQuestion(reason:)`, event routing to `VoiceQuestionCollector`, 60 s tick, tail-wait poll, `detector.reset()` at start and end, generation guard on the decode task, `forceTurn`/`answerFiltered` ignored while recording; `stop()`/`clearPending()` cancel); `ListeningController.redecodeVoiceQuestion` (budget 8 s, `turn: -1`, release) and `voiceQuestionAvailability`; `PanelModel` voice fields and callbacks (no views); `App.swift`: hotkey, `toggleVoiceQuestion` (disarms «Уточнить», opens the chat in mode «Вопрос»), `voiceOutcome` (↑ → `answerFiltered`, ■ → `chatText`, empty → notice), chat close cancels; `VoiceQuestionAvailability.evaluate` now takes `ResolvedAudioSource`; English line for the empty-result notice | this commit | `swift build` PASS; `swift test` PASS (631 tests; first run had one timing failure in `OwnerAnswerRedecodeTests` «a speculative draft does not wait for Whisper» — 0.95 s vs < 0.7 s under load; two reruns PASS, unrelated to this step); `scripts/run-evals.sh` PASS, equal to P-01; localization PASS (859 translations, 0 missing); secret scan not rerun (no strings with data; run at P-07); **60 s decode time NOT RUN**: needs the signed app, Parakeet and a live or test call |
| P-04 | Chat field UI (`PanelView`): mic button next to send (hidden when unavailable, grey with tooltip when disabled, tooltip «Голосовой ввод (⌃⌥V)»); recording state `VoiceRecordingBar` (red dot, call level strip, `m:ss` via `TimelineView`, ■, ↑, red field border, mode picker hidden); «Распознаю…» while decoding; notice line for an empty result (cleared on typing); Return = ↑ (`onKeyPress` on the focusable bar), Esc = `onExitCommand` → chat close → cancel; focus returns to the field after ■; `LevelWave` respects Reduce Motion; VoiceOver labels; 9 English lines; 4 new UI snapshots (`voice-idle`, `voice-recording`, `voice-empty-result`, `voice-disabled`) | this commit | `swift build` PASS; `swift test` PASS (631); `scripts/check-localization.sh` PASS (867 translations, 0 missing); secret scan PASS (0 findings); `scripts/build-app.sh` PASS; `--ui-snapshots` 99/99 PNG, the four voice states viewed (recording, idle, empty result, disabled) and look as specified; keys Return/Esc and the focus hand-over **not exercised live** (need the app on a call: H-1) |
| Pointer | `CLAUDE.md` names COPILOT-23 as the latest task | see `git log` | Docs only |

## P-01 baseline (reference for AC-12)
`turn` (36 cases, T = 1000 ms): premature **0**, missed **0/26**, mean latency **791 ms**; drafts: hits **23**, mean start 500 ms, wasted **3**.
`turn-glue` (42 cases): premature 0, missed 0/42. `bank` 51 cases top1 94.9 %, top3 100 %, false 0/12; `filter-text` 236/236;
`exam-followup` 48/48; `memory` 8/8, 0/2; `materials` 23/24, 2/8. All PASS. Test count for later steps: 619.

## Executor decisions
- Owner order (COPILOT-22 D4, COPILOT-23 D8): 22 → 23 → 21. COPILOT-22 is merged into `main`; this branch is cut from `main`, not from the
  old task chain, because the old branch predates 22 and has intent documents only.
- **Q1 hotkey:** ⌃⌥V, no ⌘ variant. The ⌃⌥ keys already used are ↩ S H P C A N Space ⌫ ← → M U (`HotkeyBinding.defaults`); V is free.
  ⌘-scheme letters collide with browser shortcuts (⌘⇧D bookmark all tabs, ⌘⇧V paste and match style). Kept the intent's default.
- **Q2 recognition:** kept the default (the `QuestionRedecoder` whole-segment pass). The code gives one reason to change a detail:
  the pass has a 2 s budget (`QuestionRedecoder.Config.budget`) that fits a phrase, not up to 60 s, so the voice question passes a larger
  per-call budget (8 s) and falls back to joined phrase texts. Turns keep 2 s. The 60 s decode time is measured in P-03.
- **Q3:** kept (button hidden in a mock interview and test call). D2 adds a case found in the code: in the «Микрофон Mac» source the call
  channel *is* the microphone, so the feature is hidden there too (R-01).
- **Where the button lives (D1):** inside the chat field next to ↑, and the hotkey opens the field. No new button in the overlay's bottom
  row and no menu-bar item (the row already has «Микрофон» and «Уточнить»; a third mic-like button would be confusing).
- **Clickable unit (D7):** after a turn is delivered the transcript holds one merged line with the whole question (`replaceQuestionLines`,
  COPILOT-15), so a "phrase" must be smaller than a line. Chosen: sentences, split by a pure function; clickable in the expanded strip only
  (the collapsed strip keeps its two-line text). To be confirmed by the owner at H-0.
- **Phrase answer memory (D7):** follows voice clarification (a new version of the shown entry, the exchange keeps its question, its hint is
  replaced). No `InterviewMemory` change.
- **Esc and Return while recording:** Esc cancels, Return = ↑ (chat-field conventions: Esc closes, Return sends).
- **No Whisper pass and no question-audio saving for voice questions:** the text may be edited before sending, so stored audio or a later
  Whisper correction would not match it.
- **P-02 details:** `VoiceQuestionCollector` is a pure state machine (idle → recording → stopping): `start(at:soundingUtterance:)`, `speechStarted/Ended`, `final`, `discarded`, `timedOut`, `requestStop`, `finish(at:)` (nil = keep waiting ≤ 1500 ms for ended-but-not-final phrases), `cancel`. Phrases before the first collected number and numbers ≤ 0 are ignored. `PhraseSplitter` does not split after a short list of abbreviations («т.е.», «etc.») — found by the test, an addition to R-13's text. `App.handle` placeholder is removed in P-03.
- **P-03 details:** an event-driven design: the controller keeps `soundingUtterance` from `.speechStarted/.speechEnded` (ids > 0) even outside recording; recording routes every call event to the collector and the detector sees none. `detector.reset()` runs at start (drops pending, per R-03) and when recording ends (R-04); speech after the stop is a normal turn even while the owner edits the text. Stale results: `voiceGeneration` is bumped by start and every cancel, so a decode that finishes after Esc, pause, Clear, session end or a new recording writes nothing. ■ and ↑ share one path, differing by `send`.
- **Self-review of the app-target diff against R-03…R-11 (not independent; P-07 does the independent review):** R-03, R-04, R-06, R-07 (Esc/chat-close, Return in P-04), R-08, R-10, R-11a/c/d/g checked by reading. Not verified: R-11f (whether utterance numbers survive a capture restart — if the transcriber restarts its counter, collected numbers could collide; to check in P-07 and H-1), and the real 60 s decode time.
- **P-04 details:** the hint line reads «↩ ответить · Esc отменить» (the ⎋ glyph rendered as a different symbol in the overlay font; «Esc» matches the existing «Esc закрыть»). The overlay is always dark, so there is no light variant; snapshots exist for the overlay in Russian only (the English `en-*` snapshots are a fixed set; the new strings are covered by `check-localization.sh`). The recording state's elapsed time uses `TimelineView(.periodic 1 s)`, so it does not animate with Reduce Motion on.
- **Gemini screenshots:** not stored in the repository; the intent describes the behaviour in words.
- **Model note:** the spec and plan were written in a session on Sonnet 5.5 medium. The design has open trade-offs (clickable unit, hold of
  automatic hints); the owner may switch to Opus 5.5 high by hand for the review at H-0 or for P-03.

## Next step
P-05 — phrase answer (standard): `AnswerController.answerPhrase`, phrase rows in the expanded strip, wiring, strings. Open items from P-03/P-04: 60 s decode time NOT RUN; R-11f (utterance numbers after a capture restart); Return/Esc keys live.
Next stage — baseline and Core logic, standard → Sonnet 5.5 medium, in a new session. Prompt: «Execute COPILOT-23 plan P-01 and P-02 from docs/changes/COPILOT-23/plan.md on branch feat/copilot-23-manual-question-v2».
