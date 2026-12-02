# COPILOT-21: Handoff

Branch: `feat/copilot-21-pause-all-v2` (from `main` at 0dfced1, after COPILOT-22 and COPILOT-23) · Links: [intent.md](intent.md), [spec.md](spec.md), [plan.md](plan.md)
The first attempt `feat/copilot-21-pause-all` (intent only, cut before 22 and 23) is left untouched.

## Status
Intent (2026-11-30) copied unchanged. Spec and plan written against current `main` (2026-12-02), status draft. No code changed. Not pushed. H-0 accepted by the owner on 2026-12-02 («Принимаю»): the five defaults stand. P-01 DONE. P-02 DONE (Core only). P-03 DONE (app wiring). P-04 DONE (mock interviewer). P-05 DONE (UI). P-06 DONE (docs). P-07 DONE (review, fixes, full check). **P-08 DONE** (2026-12-02): H-1 skipped by the owner (no H-1 findings, nothing to fix), full check PASS, AC table and Unverified below.

## Steps
| Step | What | Commit | Checks |
|---|---|---|---|
| Intent | `intent.md` copied from the old branch unchanged | see `git log` | Docs only |
| Spec + plan | `spec.md` (F-1…F-8, R-01…R-10, AC-01…AC-11), `plan.md` (P-01…P-08, H-0, H-1, H-2) | see `git log` | Docs only: build, tests, evals NOT RUN |
| P-01 | Baseline on `main` 0dfced1, no code change | this commit | `swift build` PASS; `swift test`: first run 2 failures (timing: `QuestionRedecoder` suite, «a speculative draft does not wait for Whisper» — the known load-sensitive tests), rerun PASS (631 tests, 106 suites); `run-evals.sh` PASS, numbers below |
| P-02 | Core: `PauseGate` (`Action`, `allows`, `action(for: HotkeyAction)`), `PausedInterval`, `SessionRecord.pausedIntervals` (old files load), `TimelineEntry.Speaker.paused` + review line «the app was paused until …», `PauseTests` (+8). `VoiceQuestionAvailability` already gives `.disabled` when not listening (paused) — covered by a test, no code change. `App` and history window not touched (P-03/P-05) | this commit | `swift build` PASS; `swift test` PASS (639 = 631 + 8; first run had the known load-timing failure of «a speculative draft does not wait for Whisper», 0.79 s vs < 0.7 s, rerun PASS); `run-evals.sh` PASS, equal to P-01; localization PASS (0 missing) |
| P-03 | App wiring: `pauseAllows` guard (logs `pause_blocked action=…`, no text) in `handle(HotkeyAction)` (via `PauseGate.action(for:)`), `handle(MenuAction)` (answerNow, screenshot, ownerAnswer), `chatSubmit` (question/refine blocked, chat stays open; session note allowed), phrase click, `onAnswerFiltered`, `onAnswerNow`, quick refine chips, retry, and inside `toggleVoiceQuestion/Clarify/OwnerAnswering/takeScreenshot` (covers buttons). Pause: `answers.cancel`, `turns.stop` (cancels voice recording/decode, resets detector), screenshot task cancelled (also re-checked after each await), voice clarify disarmed (Q1). `SessionController.pauseChanged` opens/closes `PausedInterval`; `finish()` closes it. Resume: `turns.start()` on reset detector, `callSpeaking` false (existing); mic-off untouched | this commit | `swift build` PASS; `swift test` PASS (639, first run); `run-evals.sh` PASS (all lines PASS, same as P-01); localization PASS (0 missing). Not unit-tested: App-target guards (app target has no test hooks) — review in P-07, live check H-1 |
| P-04 | Mock interviewer. Core `InterviewerPause` (`audioPlays`, `resumeAction`, `Flags`), `AnswerCapture.restartSilence`. `InterviewerController.pauseChanged()` (called from `App.togglePause`): `state.paused`, `current.audio` false while paused, generation/TTS task cancelled (`generationInterrupted`), `nextQuestion` does not start on pause; tick frozen while paused (no trial timeout, no answer auto-finish, no 90 s close from silence of the page is kept first); POST `start/replay/ended/answered/retry` → 409 while paused. Resume: interrupted request is re-sent, speaking question gets a fresh `TestCallTrial` (re-asked from its start), answering restarts the silence timer. Page: `paused` → audio paused and rewound, `played` reset so it replays on resume, phase «Пауза», buttons disabled. `en.json` + `Localizable.strings` lines added | this commit | `swift build` PASS; `swift test` PASS (643 = 639 + 4; no flake this time); `run-evals.sh` PASS (0 FAIL, same as P-01); localization PASS (0 missing). Page JS not run in a browser; controller not unit-tested (app target): review P-07, live check H-1 step 5 |
| P-05 | UI. `PanelModel`: `pauseAvailable` (live session, not in a test call — set in `App.refreshUI`), `onTogglePause` (wired to `App.togglePause`), `paused`, `allows(_:)`/`help(_:_:)` over `PauseGate`. Overlay: button «Пауза» ↔ «Продолжить» (pause.fill ↔ play.fill, amber `IC.amber` via new `ICOverlayButton.amber`) right before «Микрофон»; tooltip with the hotkey; VoiceOver label + hint + selected trait; status pill «Пауза» row under the header while paused; collapsed row gets an amber play/pause icon. Disabled with tooltip «На паузе» (and 40 % opacity): Ответ, Скриншот, Уточнить, «Я отвечаю», «Добавить снимок», quick refine chips, «↑ модель», Повторить, filtered-phrase and phrase rows, chat send in «Вопрос»/«Уточнить ответ» (mode «На всю сессию» still sends), voice-question mic (help «На паузе»). `ICOverlayButton` gets an icon-only last fallback in its `ViewThatFits` (six buttons did not fit at 420 pt). History window: `.paused` label «Пауза · 0:20–0:50 — звук не слушался» (amber, shown regardless of speaker filter, hidden by search). English lines in `Localizable.strings`; no page/`en.json` change. Snapshots `panel-pause-button`, `panel-pause-active`, `panel-pause-collapsed` | this commit | `swift build` PASS; `swift test` PASS (643; first run had the known «speculative draft» timing flake, rerun PASS); `--ui-snapshots` 104/104, new PNGs viewed (no overflow; at narrowest width some buttons show icon only); localization PASS (0 missing, 0 format mismatches); `secret-scan` PASS (0 findings); `build-app.sh` PASS; `run-evals.sh` 0 FAIL. Not done: history-window `.paused` label has no snapshot (needs a session fixture with `pausedIntervals`); tooltips and VoiceOver not exercised live → H-1 |
| P-06 | Docs: `ARCHITECTURE.md` (pause paragraph, COPILOT-21 task row), `AGENTS.md` (glossary «Pause», `pause_blocked` log event), `CLAUDE.md` latest task → COPILOT-21 | this commit (9ae6146) | Docs only; `swift build` not needed; `scripts/check-localization.sh` PASS (877 keys, 0 missing, 0 format mismatches) |
| P-08 | Full check on HEAD of P-07 (no code change): AC table, Unverified, status | this commit | `swift test` PASS (644 tests, 108 suites, first run, flake «a speculative draft does not wait for Whisper» did not occur); `run-evals.sh` PASS, every line equal to P-01 baseline (turn 36: premature 0, missed 0/26, 791 ms, drafts 23/3; turn-glue 42/42; bank top1 94.9 %, top3 100 %, false 0/12; filter-text 236/236; exam-followup 48/48; memory 8/8, 0/2; materials 23/24, 2/8); `secret-scan` PASS (0 findings); `check-localization` PASS (877 keys, 0 missing, 0 format mismatches); `build-app.sh` PASS (signed `dist/InterviewCopilot.app`) |
| P-07 | Independent review (fresh `sdlc:reviewer`, Sonnet 5.5 medium; reason for standard tier: no security/data-loss, concurrency bounded to pause paths; 11 calls) of `main..2712112`, then re-review of the fix diff (4 calls). See «P-07 review» below | this commit and 6874498 | `swift test` PASS (644 = 643 + 2 new Core tests − 1 merged assertion count; no flake this run); `run-evals.sh` PASS, every line equal to P-01; `secret-scan` PASS (0 findings); `check-localization` PASS (877 keys, 0 missing, 0 format mismatches); `build-app.sh` PASS (signed app built) |

## P-01 baseline (reference for AC-09)
`turn` (36 cases, T = 1000 ms): premature 0, missed 0/26, mean latency 791 ms; drafts hits 23, wasted 3. `turn-glue` (42): premature 0, missed 0/42. `bank` 51 cases top1 94.9 %, top3 100 %, false 0/12; `filter-text` 236/236; `exam-followup` 48/48; `memory` 8/8, 0/2; `materials` 23/24, 2/8. All PASS. Test count: 631.

## Executor decisions
- Cut from `main`, not from the old COPILOT-20 chain (same reasoning as COPILOT-23 v2).
- Q1–Q3 intent defaults kept; extra defaults for H-0: resume re-asks the interrupted mock question; chat mode «Сессия» stays allowed.
- P-02: `ownerAnswer` (⌃⌥A) added to the gate list and to spec R-02: it starts the owner-mic exchange, which is a model path. `SessionHistoryWindow` shows `.micOff` specially; `.paused` needs its own label in P-05 (it falls through to the generic row until then).
- Paused intervals follow the `MicMutedInterval` pattern (F-6); mock interviewer is silenced through its `state` poll, since the app does not control Chrome's playback (F-5).

- P-04: the 90 s page-contact timeout still runs while paused (the page keeps polling, so it does not fire). Resume in `answering` restarts the silence timer instead of finishing the answer at once. Status text on the page stays the existing «Слушание на паузе…» message; the button wording is P-05.
- P-03: blocked chat submit keeps the chat open (text not lost). Retry of a failed answer is treated as a model path (blocked on pause). `pauseAllows` reads `listening.phase == .paused` as the single source of truth.

## P-07 review
First pass verdict: changes-required. Re-review verdict: approve-with-notes (no P0/P1 left).
| ID | Sev | Finding | Status |
|---|---|---|---|
| 1 | P0 | `App.togglePause` read `listening.phase == .paused` right after `togglePause()`; on resume the phase stays `.paused` until async capture starts, so `sessions.pauseChanged` never closed the `PausedInterval` and the mock interviewer never resumed (R-04, R-05). Confirmed by reading the code | Fixed 6874498: `ListeningController.isPaused` (`phase == .paused && !resuming`), `resuming` set synchronously in `togglePause`, cleared in `setPhase`; re-pause inside the resume window handled; App computes `pausing` before toggling and ignores toggles in other phases; gate, interviewer, phrase-click use `isPaused` |
| 2 | P1 | `AnswerController.askStrongModel()` untracked `Task` awaited chain build and memory lookup, then called the model; pause between press and request let it out (R-02, R-09) | Fixed 6874498: `activeGenerationID` captured and re-checked after each await (`answers.cancel()` bumps it) |
| 3 | P2 | Mock interviewer paused in `finishing`: resume did nothing, 15 s wait counted paused time | Fixed 6874498: `finishing` → `restartAnswerSilence`, `AnswerCapture.restartSilence` also moves `finishRequestedAt`; 2 tests |
| 4 | P2 | `pausedBeforeTest = phase == .paused` (test call started inside the resume window would restore paused) | Fixed (this commit): `isPaused`; also `App` test-call end and `TestCallController` status text |
| 5 | P3 | Panel state and status text map the raw phase, so «Пауза»/«Продолжить» shows for a few ms while resuming | Left as is (cosmetic) |
| 6 | P3 | A strong-model press dropped by a generation bump gives no feedback | Left as is (same cancel semantics as other paths) |

Checked without findings: hotkeys, menu, chat submit (question/refine gated, session allowed), phrase click, voice question/clarify, owner answer, quick refine, retry, screenshot (cancelled + re-checks), prefetch/draft, voice-question recording race (`turns.stop` → `cancelVoiceQuestion`, `voiceGeneration` drops a stale decode), mic-off untouched, `callSpeaking`/detector reset, `finish()` closes the interval, mock endpoints 409 on pause.

## Not verified
- `isPaused`/`resuming` and the generation guard live in app-target `@MainActor` classes with real capture; no unit test (reviewer suggested extracting a pure state struct to Core — not done, optional for P-08). Covered by H-1 steps 1, 4, 5, 7.
- Reviewer did not read `SessionReview`/`SessionStore` migration, Panel UI, localization (covered by tests, snapshots, scripts in P-02/P-05).
- Mock-interviewer page JS not run in a browser; history-window `.paused` label has no snapshot.

## AC evidence (P-08)
Evidence = checks run on this branch HEAD at P-08 plus the earlier step records above. **NOT RUN** = needs the live call of H-1, which the owner skipped on 2026-12-02 (no H-1 findings).
| AC | Status | Evidence |
|---|---|---|
| AC-01 | PARTIAL | Snapshots `panel-pause-button`, `panel-pause-active`, `panel-pause-collapsed` viewed (P-05, `--ui-snapshots` 104/104); order, icon, amber state, hidden without session/test call by review (P-05, P-07). Tooltip and live click **NOT RUN** |
| AC-02 | PASS | `PauseTests` (`PauseGate` blocks exactly the listed actions when paused, none when not; `action(for: HotkeyAction)`), `swift test` PASS (644) |
| AC-03 | PARTIAL | `PauseTests` gate level PASS; app-target guards (`pauseAllows` in hotkeys, menu, chat, phrase, voice, owner answer, retry, strong model) checked by review P-07 (finding 2 fixed in 6874498, re-review approve-with-notes). App target has no unit tests; no live request count **NOT RUN** |
| AC-04 | PARTIAL | `answers.cancel`, `turns.stop`, screenshot cancel and clarify disarm checked by review (P-07, no findings left). Live stream stop (H-1 item 3) **NOT RUN** |
| AC-05 | PARTIAL | Core `InterviewerPause` and `AnswerCapture.restartSilence` tests PASS (643→644, `PauseTests`); controller `state.paused/audio=false` and 409 on POST by review. Page JS not run in a browser; H-1 item 5 **NOT RUN** |
| AC-06 | PASS (review text on screen NOT RUN) | `PauseTests` `PausedInterval` apply/close/contains, record round-trip, old record loads, review line; history `.paused` label has no snapshot |
| AC-07 | PARTIAL | resume reset (detector, `callSpeaking`), unpaused start, `finish()` closes interval, mic-off untouched: review P-07 (P0 `isPaused` fixed). Live part (H-1 items 4, 6, 7) **NOT RUN** |
| AC-08 | PASS (Reduce Motion, VoiceOver by review only) | `check-localization.sh` 877 keys, 0 missing, 0 format mismatches; `secret-scan.sh` 0 findings; VoiceOver label/hint in code by review; no animation added |
| AC-09 | PASS | `run-evals.sh` at P-08 equal to the P-01 baseline on every line; prompt files untouched |
| AC-10 | PASS | full command at P-08: `swift test` (644/108 suites), `run-evals.sh`, `secret-scan.sh`, `check-localization.sh`, `build-app.sh` all PASS |
| AC-11 | NOT RUN | owner live check H-1 skipped by the owner |

## Unverified
- H-1 items 1–7 (live call with the signed app): button and ⌃⌥P, blocked actions with nothing sent, stream stop, clean resume, mock interview voice stop and re-ask, mic-off kept, review «Пауза» line. AC-04, AC-05 and AC-07 live parts, AC-11.
- Tooltips («На паузе», hotkey) and VoiceOver labels not exercised live.
- Mock interviewer page JS (pause/resume of audio, phase «Пауза») not run in a browser.
- App target has no unit tests: `isPaused`/`resuming`, `pauseAllows` guards, generation-id guard, `InterviewerController.pauseChanged` covered only by review and Core tests (optional follow-up: extract a pure state struct to Core).
- History-window `.paused` label has no snapshot.
- P-07 approve-with-notes: finding 5 (P3, «Пауза»/«Продолжить» shows a few ms while resuming) and finding 6 (P3, no feedback for a strong-model press dropped by a generation bump) left as is; reviewer did not read `SessionReview`/`SessionStore` migration, Panel UI, localization (covered by tests, snapshots, scripts).
- Test flake to know: `QuestionRedecoder` «a speculative draft does not wait for Whisper» is load-sensitive; it failed on some earlier runs (P-01, P-02, P-05) and passed on rerun; it did not fail in the P-08 run.

## Next step
**P-08 DONE; H-1 skipped by the owner (2026-12-02).** Next: H-2 — owner acceptance with the NOT RUN items above listed as accepted risk. Not pushed; push only with the owner's permission, no merge into `main` without the owner's separate decision. H-1 can still be run later with `dist/InterviewCopilot.app` (plan.md items 1–7).
