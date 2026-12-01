# COPILOT-23: Handoff

Branch: `feat/copilot-23-manual-question-v2` (from `main` at 91b96f3, after COPILOT-22 PR 4) · Links: [intent.md](intent.md), [spec.md](spec.md), [plan.md](plan.md)
The first attempt `feat/copilot-23-manual-question` (intent only, cut before COPILOT-22) is left untouched.

## Status
Intent (2026-11-30) copied unchanged from the old branch. Spec and plan written against current `main` (2026-12-01), status draft.
No code changed. Not pushed. H-0 accepted by the owner on 2026-12-01 («Принимаю дефолты, делай P-01»): the five spec defaults stand as written. P-01 DONE. P-02 DONE (Core only). P-03 DONE except the 60 s decode measurement (NOT RUN). P-04 DONE. P-05 DONE. P-06 DONE. P-07 DONE: review changes-required → F1–F6 fixed (35030f3) → re-review approve-with-notes; N1 fixed, N2 accepted. H-1 NOT RUN: the owner chose to go on without the live check (2026-12-01), so no pass/fail for items 1–10 and no `decode_ms` exist. P-08 DONE without H-1 findings (nothing to apply). Next: H-2.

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
| P-05 | Phrase answer: `AnswerController.answerPhrase(_:) -> Bool` (target = shown entry, taken before `cancelUnfinished`; `onEndGlue`, `bumpGeneration`, `cancelDraft`, then `beginVersion` labelled «Фраза: …», forced turn with the entry's `turnID` (negative owner id if none), phrase as search query; `false` when no entry is shown — `App` then falls back to `turns.answerFiltered`); `PanelModel.onAnswerPhrase`, `phraseClickEnabled`; `PanelView` `PhraseRow` (sentences via `PhraseSplitter`, hover, tooltip, VoiceOver) in the expanded strip, including the newest line; `AnswerCardView` shows «Версия N (Фраза: …)»; `App.swift` wiring, blocked in a test call, with no live session or when paused; 3 English lines; 2 UI snapshots (`phrase-rows`, `phrase-version`) | this commit | `swift build` PASS; `swift test` PASS (631; no new Core test — `AnswerHistory` gained no helper); localization PASS (870 translations, 0 missing); secret scan PASS (0 findings); `run-evals.sh` PASS, equal to P-01 (turn 0/0-26, 791 ms; turn-glue 0/0-42); `build-app.sh` PASS; `--ui-snapshots` 101/101, the two new states viewed and look as specified; click behaviour **not exercised live** (H-1 items 8, 9) |
| P-06 | Docs: `ARCHITECTURE.md` (data-flow paragraph, task row), `AGENTS.md` (log events, glossary «Voice question», «Phrase answer»); `CLAUDE.md` already names COPILOT-23 | this commit | docs only; localization checked below |
| P-07 | Independent review (fresh sdlc:reviewer, Sonnet 5.5 medium, standard; focus concurrency) on `c10e1b3..dd67740`: verdict **changes-required**. F1 (P1, confirmed, my P-05 slip) fixed: `phraseClickEnabled` line had split `ownerMicAvailable` from its `&& listening.ownerMicSwitchAvailable` continuation in `App.refreshUI`; restored (commit after this one; the first attempt in ed514d6 had not applied the edit). F2–F6 open (below). Full check after fixes NOT RUN | see `git log` (F1 fix) | `swift build` PASS, `swift test`: first run 1 failing test (not identified; likely the known load-timing flake of `OwnerAnswerRedecodeTests`), rerun PASS (631) |
| P-08 | No H-1 findings to apply (live check skipped by the owner's choice). Full check; AC table below | this commit | `swift test` PASS (631 tests, 106 suites); `scripts/run-evals.sh` PASS, `turn` 0/0-26 791 ms and `turn-glue` 0/0-42, equal to P-01, other suites equal; secret scan PASS (0 findings); localization PASS (869 keys, 870 translations, 0 missing, 0 mismatches); `scripts/build-app.sh` PASS (signed) |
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
- **P-05 details:** the phrase turn uses label `generated` (the card says «ответ модели», not «с вашего голоса»). The version tab shows «Версия N (Фраза: …)» only for a hint version whose instruction starts with «Фраза: »; other hint versions are unchanged. The unfinished hint is cancelled (like voice clarification), the entry title and memory question stay. The phrase click is ignored (no fallback) in a test call, without a live session or while paused. Branch name in the task text (`claude/copilot-23-manual-question-v2-9552a5`) does not exist; the work was done on `feat/copilot-23-manual-question-v2` (HEAD 33f620f) in the worktree `copilot-23-manual-question-v2-9552a5`.
- **Gemini screenshots:** not stored in the repository; the intent describes the behaviour in words.
- **Model note:** the spec and plan were written in a session on Sonnet 5.5 medium. The design has open trade-offs (clickable unit, hold of
  automatic hints); the owner may switch to Opus 5.5 high by hand for the review at H-0 or for P-03.

## Review findings (P-07)
First review (c10e1b3..dd67740): changes-required. F1 (ownerMicAvailable condition) fixed in bcb2bb5. F2 (late events of recorded phrases reach the detector: `voiceSeen`/`voiceLateCutoff` in `TurnController`), F3 (new transcriber restarts utterance numbers: `ListeningController.onTranscriberReplaced` → `TurnController.transcriberReplaced` cancels the recording), F4 (cancel cancels the decode Task and releases audio via `voiceRelease`; a new recording is refused while decoding), F5 (phrase click blocked while recording/decoding), F6 (doc comment) fixed in 35030f3. No new Core tests: the logic is in the app target (`TurnController`), not unit-testable without a refactor — covered by review and H-1.
Checks on 35030f3: `swift build` PASS; `swift test` PASS (631); `run-evals.sh` PASS, equal to P-01 (turn 0/26, turn-glue 0/42); secret scan PASS (0); localization PASS (0 missing); `build-app.sh` PASS.
Re-review of `dd67740..35030f3` (fresh sdlc:reviewer, Sonnet 5.5 medium, standard): **approve-with-notes**, F1–F6 closed, no P0/P1. N1 (P3: `toggleVoiceQuestion` while decoding reset «Уточнить» and opened the chat) fixed: returns early with log `voice_question_ignored reason=decoding`. N2 (P3: events already queued from the old transcriber can arrive after the cutoff reset in `transcriberReplaced`; narrow window) accepted, not fixed. Reviewer did not check: idempotence of `questionRanges.release`, `VoiceQuestionCollector` with stale numbers after the cutoff reset, the `answerPhrase` body. Not checked by anyone: Return/Esc and phrase click live, 60 s decode time, Reduce Motion.

## AC evidence (P-08)
Evidence = checks run on this branch HEAD at P-08 plus the earlier step records above. **NOT RUN** = needs the live call of H-1, which the owner skipped.
| AC | Status | Evidence |
|---|---|---|
| AC-01 | PASS | `HotkeyTests` / `CarbonHotkeyTests` in the 631-test run (P-02 asserts updated); Settings list shows the action (full `swift test` PASS) |
| AC-02 | PASS | `VoiceQuestionTests` availability cases, `swift test` PASS |
| AC-03 | PASS | `VoiceQuestionTests` collector start cases, `swift test` PASS |
| AC-04 | PARTIAL | Core: collector and timeout with injected time PASS; app-target routing checked by review (P-07, F2–F4 fixed). Live item 4–6 **NOT RUN** |
| AC-05 | PARTIAL | Core stop logic PASS; recording-state snapshots viewed (P-04). Return/Esc, focus hand-over and ■/↑ **NOT RUN live** |
| AC-06 | PASS (decode time NOT RUN) | per-call budget tests (`perCallBudget`), turn budget stays 2 s; the real 60 s `decode_ms` was never measured |
| AC-07 | PARTIAL | forced-turn path and memory by review/tests; one history entry, one exchange, session record **NOT RUN live** |
| AC-08 | PARTIAL | lifecycle cancel by review against R-11 (P-07 approve-with-notes; N2 accepted); live Esc/Pause/Clear/End **NOT RUN** |
| AC-09 | PASS | `PhraseSplitterTests`, `swift test` PASS |
| AC-10 | PARTIAL | `answerPhrase` implemented (P-05), F1/F5 fixed; no Core test (no `AnswerHistory` helper); click while streaming **NOT RUN live**; `answerPhrase` body not covered by the re-review |
| AC-11 | PARTIAL | snapshots `phrase-rows`, `phrase-version` viewed (P-05); hover/tooltip/VoiceOver **NOT RUN live** |
| AC-12 | PASS | `run-evals.sh` equal to P-01 baseline; prompt files untouched |
| AC-13 | PASS (Reduce Motion by review only) | secret scan 0 findings, localization 0 missing; `LevelWave` and `TimelineView` respect Reduce Motion by reading, **NOT RUN live** |
| AC-14 | PASS | full command run at P-08: `swift test`, `run-evals.sh`, `secret-scan.sh`, `check-localization.sh`, `build-app.sh` all PASS |
| AC-15 | NOT RUN | owner live check H-1 skipped by the owner |

**Unverified:** H-1 items 1–10; `decode_ms` of a ≈ 60 s recording; R-11f live; idempotence of `questionRanges.release` and the `answerPhrase` body (not covered by either review); N2 accepted risk. Test flake to know: `OwnerAnswerRedecodeTests` «a speculative draft does not wait for Whisper» is load-sensitive (passed in the P-08 run).

## Next step
H-2 DONE: the owner accepted the result on 2026-12-01 («Принимаю») with the NOT RUN items from the AC table (H-1 skipped, `decode_ms` not measured). Not pushed; no push or merge into `main` without the owner's separate decision. H-1 can still be run later on a call (plan.md items 1–10).
