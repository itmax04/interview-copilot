# COPILOT-26: Plan

ID: COPILOT-26-plan · Status: **draft** · Date: 2026-12-03
Links: [intent.md](intent.md) · [spec.md](spec.md) · [handoff.md](handoff.md)

Branch: `feat/copilot-26-one-key-answer` (from `main` at 9bfa721). Commit after every step; no push. After every step update
`handoff.md` (what was done, commit, checks PASS/FAIL/NOT RUN, next step) and the pointer `.relay/handoff.md`. Quick check:
`swift build && swift test`. A command that does not exist yet, or lacks a model, key, permission or signed app, is written
**NOT RUN** with the reason.

## Checks
| Name | Command | Available |
|---|---|---|
| Quick | `swift build && swift test` | now |
| New Core suites | `swift test --filter ManualDefaultTests` · `--filter ModifierTapTests` · manual cases in `--filter TurnDetectorTests` | **NOT RUN until P-02 / P-03 / P-04** (suites do not exist yet) |
| Turn timelines, automatic mode (baseline, AC-12) | `scripts/run-evals.sh turn` · `scripts/run-evals.sh turn-glue` (verbose: `swift run -c release copilot-eval turn --verbose`) | now |
| Turn timelines, manual mode | `scripts/run-evals.sh turn-manual` (`copilot-eval turn evals/turn/manual.jsonl`) | **NOT RUN until P-02** (file and `presses` format do not exist yet) |
| Default eval run | `scripts/run-evals.sh` (turn, turn-glue, bank, filter-text, exam-followup, memory, materials; `turn-manual` added in P-02) | now |
| UI snapshots | `dist/InterviewCopilot.app/Contents/MacOS/InterviewCopilot --ui-snapshots <dir>` | now; the button, «Слышу» line and settings row **NOT RUN until P-06 / P-07** |
| Input Monitoring spike (key tap on the real Mac) | signed app, `/usr/bin/log show --predicate 'subsystem == "…"' --last 5m` for `answer_key_tap` / `answer_key_monitor` | **NOT RUN until P-03**; needs the signed app and the owner to enable Input Monitoring by hand |
| Localization, secrets | `scripts/check-localization.sh` · `scripts/secret-scan.sh` | now |
| Full | `swift test && scripts/run-evals.sh && scripts/secret-scan.sh && scripts/check-localization.sh && scripts/build-app.sh` | now |

There is no offline eval of what the model answers: extraction and small talk are probabilistic and are covered by the existing
COPILOT-22 scenarios (prompt untouched, so no new `PromptScenarios` and no `--smoke-memory` run) and by H-1. If a step touches a prompt,
stop and add them.

## Steps
| Step | What | Requirements | Check | Tier |
|---|---|---|---|---|
| P-01 | Baseline on the branch start: quick check; `scripts/run-evals.sh`; record the test count and the `turn` / `turn-glue` numbers in the handoff for AC-12 | — | Quick, Default eval run | light |
| P-02 | **Detector, no UI.** Read `TurnEval.swift` first. In `TurnDetector`: manual flag; `press(at:) -> .fired(Turn) / .waiting / .nothingNew`; pending press with `settleMs`, `pressMaxWaitMs`, second press fires at once; glue off in manual mode; `Turn.manual`; 150-word cap; safety net in `tick` (`manualQuestionSilenceMs`); `heardSnapshot` helper (last 12 words, pure). `TurnEval` gets `presses` and a `manual` switch; `evals/turn/manual.jsonl` (≈ 16 cases, synthetic, ru/uk/en: preamble + question, small talk then question, press mid-phrase, press at silence, two presses, «?» after 2 s, «?» too short, no «?» never fires, owner speaking, 150-word cap); `turn-manual` in `scripts/run-evals.sh`. Tests in `TurnDetectorTests` / `TurnGlueTests`. Automatic-mode code paths untouched | R-02, R-03, R-04, R-06, R-10 (helper), R-14 | Quick; New Core suites; `turn-manual`; `turn` and `turn-glue` equal P-01 | standard |
| P-03 | **Single key, Core + spike.** `ModifierTapDetector` (pure, injected time) + `ModifierTapTests`; `HotkeyAction.answerKey` (last), `isValidGlobal` for an unmodified F-key on this action only, `HotkeyTests` / `CarbonHotkeyTests` updates. In the app target: `AnswerKeyMonitor` (`NSEvent` global + local monitors, `IOHIDCheckAccess`, install/remove, logs) behind a **debug flag**, not yet wired to an answer. **Spike with the signed app**: does the self-signed build get Input Monitoring, does a tap of right ⌥ arrive from Meet/Chrome/Zoom in front, does left ⌥ / ⌥+key / a click not; write the measured result (or NOT RUN with the reason) in the handoff and decide: keep right ⌥ as default or switch the default to an F-key | R-07, R-08 (logic), AC-06, AC-07 | Quick; New Core suites; Input Monitoring spike (owner enables the permission) | standard |
| P-04 | **Default and settings model.** `SessionConfig.autoGenerate` → default `false`, coding key `autoAnswer`; the four places of F-7 (`quickStartSession`, `PanelModel`, App fallback, wizard caption/text); `AppSettings` field for the key choice (old files decode); `ManualDefaultTests` incl. "old key ignored", "saved file not rewritten"; update tests that assumed `true` | R-01, R-08 (storage), R-12 (wizard text), AC-01 | Quick; New Core suites; Localization | standard |
| P-05 | **Wiring (app target).** `TurnController`: manual flag from `autoEnabled`, `press(source:)` using `detector.press`, publish `heardText` through a callback, cancel the pending press on `stop()` / `clearPending()` / voice start, `tick` runs the manual branch (no drafts), generation guard so a press waiting on a re-decode never emits after pause/Clear; `App.swift`: route key / button / ⌃⌥↩ (manual mode → press, automatic → old `forceTurn`), availability (live, not paused, not mock, not test call, not voice recording), key monitor lifecycle (install at session start if permitted, remove at end), F-key Carbon registration, `answer_press` logs, notice for R-04. A press turn is passed to `AnswerController` as not `forced`; check `turnCompleted` / `isRepeat` | R-02…R-06, R-07 (wiring), R-11, R-13 | Quick; New Core suites; `turn-manual`; review of the app-target diff against R-03, R-05, R-11 | **strong** — reason: concurrency: a pending press, a running re-decode (`emitChain`), the `generation` counter, pause/Clear/voice recording and the key monitor must cancel each other without a late turn from a cancelled wait or a double turn from key + safety net |
| P-06 | **Overlay UI.** «Ответ» → «Ответить» (primary in manual mode, states ready / waiting / disabled, keycap, tooltip, VoiceOver, Reduce Motion); the «Слышу: …» line and the 2 s notice; `PanelModel` fields (`answerWaiting`, `heardText`, `answerKeyLabel`); hidden for mock; strings + English lines; new `UISnapshots` states (ready, waiting, disabled, «Слышу» with long text, notice; light/dark overlay, English, narrow width) | R-09, R-10, R-12, AC-09, AC-10 | Quick; Localization, secrets; UI snapshots (viewed) | standard |
| P-07 | **Settings and onboarding.** Settings → Hotkeys row «Клавиша ответа» (Правый ⌥ / F-key / Выкл., permission state, «Открыть настройки»); optional onboarding step for Input Monitoring; texts that name the key (gray-phrase help, strip empty state, «Не вопрос» pill); wizard caption | R-08, R-12, AC-08 | Quick; Localization; UI snapshots (viewed) | standard |
| P-08 | **Docs.** `docs/ARCHITECTURE.md` (turn flow in manual mode, key monitor, permission), `AGENTS.md` (glossary «Press», «Слышу», log events, the new optional permission), `CLAUDE.md` latest task (COPILOT-26), `evals/README.md` (`turn-manual`) | R-12, R-13 | Quick; Localization | light |
| P-09 | **Independent review** of the whole diff (fresh subagent, brief per `relay-review`, on the strong tier because P-05 is strong; focus: pending press vs pause/Clear/voice/session end, double turn from key + safety net, glue never applied in manual mode, default-in-four-places, monitor removed at session end, no text in logs, the permission never written by the app). Fix findings; full check | R-01…R-14, AC-01…AC-15 | Full | standard (reviewer: strong) |
| **H-1** | **Owner live check** (below) | AC-04, AC-05, AC-08, AC-09, AC-11, AC-16 | owner's answer; numbers from the log in the handoff | owner |
| P-10 | Apply H-1 findings; full check; AC evidence table in the handoff; unverified items listed | all | Full | standard |
| **H-2** | Owner acceptance. Push only if the owner allows it | — | owner's answer | owner |

Order: H-0 → P-01 → P-02 → P-03 → P-04 → P-05 → P-06 → P-07 → P-08 → P-09 → H-1 → P-10 → H-2. P-04 and P-03 are independent of each other
(both only need P-01); P-05 needs P-02, P-03 and P-04; P-06 and P-07 need P-05. If the P-03 spike shows right ⌥ unusable, stop and put the
result to the owner as an H-… question before P-05 (the default key changes, nothing else).

Stages and sessions (relay): P-01 light; P-02, P-03, P-04 standard (can share one session); **P-05 strong, its own new session** (reason above);
P-06, P-07, P-08 standard/light, one session after P-05; P-09 a fresh reviewer subagent run by that session before H-1.

**H-0 — owner review of spec and plan** (before P-01). The owner answers only what should change. The points where the executor chose a
default that the intent did not fix:
1. The single key is **right ⌥ tapped alone**, which needs the new **Input Monitoring** permission (enabled by hand); without it the button
   and ⌃⌥↩ work and Settings offers an F-key. Alternative: an F-key from the start (no permission, but `fn` on a MacBook) (spec Q1, R-07, R-08).
2. **«Ответ» becomes «Ответить»** — the overlay already had this button (F-2), so no second button is added next to «Пауза» (R-09).
3. The **default is stored under a new key** `autoAnswer`, so every existing owner's saved choice is ignored once and sessions start in manual
   mode; nothing is rewritten (Q4, R-01). Alternative: one-time rewrite of the saved config.
4. A press with **nothing new does nothing but a notice** (it does not repeat the last answer; ⌃⌥↩ still repeats) (R-04).
5. The safety net's turn is **unforced** (the model may answer «Не вопрос» to «как дела?»), and a press turn is unforced too (R-02, R-06).
6. Wait caps: 250 ms settle after the phrase, 15 s maximum, a second press fires at once; `pending` capped at 150 words (R-02, R-03).

## H-1 — owner live check
On a real or test call (second device in Meet), signed app, Input Monitoring enabled (or the F-key chosen), a new session started
from the wizard without touching «Автоответ»:
1. The overlay shows «Ответить» with the key and the switch is off. Tap right ⌥ with Meet in front → one hint; left ⌥, ⌥+letter and a click on the page do nothing.
2. The interviewer says a preamble about the company and then a question; no hint appears while it talks; tap after the question → one hint on the question only; the «Слышу» line showed the text before the tap and cleared after.
3. Tap while the interviewer is mid-question → the button says «Жду конца фразы…», the hint starts after the phrase ends and includes its end. Tap again while waiting → answers at once.
4. Small talk («ок, спасибо», a joke) then a tap → «Не вопрос», not an invented answer.
5. A question that ends with «?» and 2 s of silence, no tap → the hint appears by itself; a statement with a long pause → nothing.
6. Tap with no new speech → no second hint, the notice appears.
7. Пауза: key and button blocked, «Слышу» cleared; Продолжить: works again. «Микрофон выкл.» does not stop the key. Voice input recording blocks the key.
8. Exam session and the mock interview: exam answers on the key; the mock interview has no button and no change.
9. Overlay switch «Автоответ» on → the old automatic behaviour; off → manual again.
10. Without Input Monitoring: Settings shows the state, the button and ⌃⌥↩ still work.
11. Reduce Motion on: the waiting state does not pulse.

The owner reports each item as pass / fail with a short note; the log lines `answer_press … wait_ms=…` go to the handoff.
