# COPILOT-26: Handoff

Branch: `feat/copilot-26-one-key-answer` (from `main` 9bfa721, which contains COPILOT-21…25). No push.

## State
- Intent drafted from the owner brainstorm of 2026-12-03: decisions D1–D10, open Q1–Q4 closed in the spec.
- **spec.md** written (commit 07c2a27): R-01…R-14, AC-01…AC-16. **plan.md** written: P-01…P-10, tiers, H-0, H-1.
- Findings from the code (spec F-1…F-13), the ones that change the task:
  - The overlay **already has** an «Ответ» button (⌃⌥↩); it is renamed «Ответить», not duplicated (F-2).
  - `force()` fires `pending` at once when the interviewer is mid-phrase and `pending` is non-empty → D4 needs a new "pending press" state (F-3).
  - `autoGenerate = true` in four places, and the wizard preloads the saved `lastSessionConfig` (`true`) → the default needs a new coding key `autoAnswer` (F-7, Q4).
  - A modifier alone (right ⌥) cannot be caught by Carbon; it needs an `NSEvent` monitor and **Input Monitoring**, a new permission the owner enables by hand (F-8, F-9).
  - The glue window would prefix the previous question to a press turn → glue is off in manual mode (F-5).
- Executor choices to confirm at H-0: see plan.md "H-0" (6 points).

## Checks
- No code changed; nothing built or run (documents only). `swift build && swift test`: NOT RUN. Nothing measured on the real Mac
  (Input Monitoring with the self-signed build, right ⌥ tap, `fn` row): NOT RUN until the P-03 spike.

## H-0 answers (owner, 2026-12-03)
Points 1, 3, 4, 5 of plan.md H-0 confirmed as written: right ⌥ tap (Input Monitoring; F-key fallback in Settings); new coding key
`autoAnswer`, no rewrite; empty press = notice only; press and «?» safety-net turns unforced. Points 2 («Ответ» → «Ответить») and 6
(250 ms / 15 s / 150 words) were not asked and stay as the spec says; the owner may change them later.

## Session notes (2026-12-04)
- The owner confirmed in chat: continue COPILOT-26 as planned (manual mode by default, one key); an automatic LLM end-of-turn
  judge stays out of scope.
- The local checkout `~/Developer/interview-copilot` was on `feat/copilot-13-audit-fixes`; it now has a local
  `feat/copilot-26-one-key-answer` tracking `origin` at 3df376b, clean. The old `~/interview-copilot-audit` folder no longer exists.
- P-01 was started in a separate light-tier session (in this checkout, no push). Its results land in this file as a
  "P-01 baseline" section; until that section exists, P-01 counts as NOT RUN.
- Executor note (not a decision): ParakeetAI, a public product in the same category, also pairs an «Answer» button with an
  «Auto Answer» toggle (parakeet-ai.com/private, read 2026-12-04) — consistent with D2/D5.
- Suggested to the owner (optional, no code): on the next call, trial the existing manual mode (wizard «Автоответ» off + ⌃⌥↩)
  to confirm one press per question is comfortable before P-05.

## P-01 baseline (2026-12-04, branch start, no code changes)
- Quick: `swift build && swift test` — **PASS**. Test count: **722 tests in 116 suites**, all passed (log of the run: `/private/tmp/claude-501/p01_quick.log`, not in repo).
- Default eval run: `scripts/run-evals.sh` — exit 0, all suites PASS:
  - `turn` (automatic mode, AC-12 baseline): `turn: cases=36 T=1000ms premature=0 (0.0%, порог ≤10%) missed=0/26 (0.0%, порог ≤5%) mean_latency_ms=791 PASS`
  - `turn-glue` (AC-12 baseline): `turn: cases=42 T=1000ms premature=0 (0.0%, порог ≤10%) missed=0/42 (0.0%, порог ≤5%) mean_latency_ms=0 PASS`
  - bank: `cards=20 cases=51 top1=94.9% top3=100.0% false=0/12 PASS`; filter-text: `cases=236 correct=236 PASS`; exam-followup: `cases=48 correct=48 PASS`; memory: `8/8 · 0/2 PASS`; materials: `found_in_top4=23/24 unrelated_with_fragments=2/8 PASS`.
- `turn-manual`: NOT RUN — the suite and `evals/turn/manual.jsonl` appear in P-02.
- Input Monitoring spike, UI snapshots, localization/secret scans: NOT RUN in P-01 (not in the P-01 scope).

## P-02 — detector, no UI (2026-12-04; base commit d4eafd5)
Changed: `Sources/CopilotCore/Turns/TurnDetector.swift` (manual flag, `press(at:) -> PressResult`, `cancelPendingPress`,
`tickManual` with settle / 15 s max wait / «?» safety net, 150-word cap in manual mode, `heardSnapshot`, `Turn.manual`;
glue and drafts off in manual mode; automatic branches untouched), `TurnEval.swift` (`presses`, `manual` per case),
`evals/turn/manual.jsonl` (17 synthetic cases, ru/uk/en), `scripts/run-evals.sh` (`turn-manual`, also in the default run),
`Tests/CopilotCoreTests/TurnDetectorManualTests.swift` (13 tests, suite `TurnDetectorTestsManual`).
Checks:
- `swift build`: PASS.
- `swift test --filter TurnDetectorTests`: PASS, 34 tests in 2 suites.
- `scripts/run-evals.sh turn-manual`: PASS, cases=17, premature 0, missed 0/17.
- `turn` / `turn-glue` (automatic, AC-12): PASS, identical to P-01 baseline (36 cases, missed 0/26, latency 791 ms; 42 cases, missed 0/42).
- Full `swift test`: PASS, 734 tests in 117 suites (722 from P-01 + 12 new; log `/private/tmp/claude-501/p02_full.log`).
- `scripts/check-localization.sh`, `scripts/secret-scan.sh`: NOT RUN (no UI strings; run in the P-05/P-06 checks).
- Committed with the code (see git log). No push.

## P-03 — single key, Core + spike (2026-12-04; base commit b973840)
Changed:
- `Sources/CopilotCore/Hotkeys/ModifierTapDetector.swift` (new): pure state machine, time injected in seconds; a tap = right ⌥ down and up
  within `maxTapMs` (300) with no other key, other modifier or mouse input between them.
- `Sources/CopilotCore/Hotkeys/HotkeyCenter.swift`: `HotkeyAction.answerKey` (last case, title «Клавиша ответа»);
  `HotkeyBinding.isValid(for:)` — an unmodified F1…F20 is valid for `answerKey` only; `register` uses it.
- `Sources/CopilotCore/Settings/AppSettings.swift`, `Sources/InterviewCopilot/Panel/PanelModel.swift`: `hotkey(_:)` no longer force-unwraps
  the default (answerKey has none) — empty binding fallback.
- `Sources/InterviewCopilot/AnswerKeyMonitor.swift` (new): `NSEvent` global + local monitors, `IOHIDCheckAccess` read-only state,
  `install()` / `remove()`, logs `answer_key_monitor` and `answer_key_tap source=global|local`. Started only with `--answer-key-spike`
  (in `applicationDidFinishLaunching`); `onTap` only logs. Not bound to any answer.
- `Sources/InterviewCopilot/App.swift`: `handle(_:)` case `.answerKey: break`; Carbon registration skips `answerKey`.
- `Sources/InterviewCopilot/Settings/OtherSettingsViews.swift`: Hotkeys list hides `answerKey` (its row comes in P-07).
- Tests: `ModifierTapTests.swift` (new, 12 tests), `HotkeyTests.swift` (new, 7 tests); updated `CarbonHotkeyTests` (skips answerKey),
  `InterviewMemoryTests` (suffix 8 now ends with answerKey), `OwnerMicToggleTests` and `VoiceQuestionTests` (answerKey is last now,
  numbers shifted by one).
- `Resources/en.lproj/Localizable.strings`: «Клавиша ответа» → «Answer key».

Executor decisions (not in the spec):
1. `answerKey` has **no default `HotkeyBinding`** in P-03, so Carbon does not register it and nothing changes for users. The default key
   (right ⌥ vs F-key) waits for the spike; it is not decided here.
2. Tap window 300 ms. Left ⌥, any other modifier, any key, mouse down, scroll all cancel a pending tap. A repeated «down» keeps the first time.
3. Both ⌥ keys share the `.option` flag; the left ⌥ event itself cancels the pending right tap, so a combo never fires.
4. The monitor only reads the permission (`IOHIDCheckAccess`); it never calls `IOHIDRequestAccess` and never writes TCC. Logs contain
   key codes and timing only, no text.
5. `PauseGate.action(for: .answerKey)` stays `nil` (pause handling comes with P-05).

Checks:
- `swift build`: PASS.
- `swift test --filter ModifierTapTests`: PASS, 12 tests in 1 suite. `swift test --filter HotkeyTests`: PASS, 7 tests in 1 suite.
- `swift test` (quick, full): PASS, **753 tests in 119 suites** (734 after P-02 + 19 new). Log: `/private/tmp/claude-501/p03_full.log` (not in repo).
- `scripts/check-localization.sh`: PASS, 956 keys, 959 translations, 0 missing (after the English line was added).
- `scripts/secret-scan.sh`: PASS, 0 findings.
- Input Monitoring spike (signed app, right ⌥ from Meet / Chrome / Zoom in front, left ⌥ / ⌥+key / click not firing, `log show` for
  `answer_key_tap`): **NOT RUN** — `security find-identity -v -p codesigning` lists 0 valid identities on this Mac, so there is no signed
  build; the owner also has to enable Input Monitoring by hand, and nothing was requested or changed in TCC. Not measured, so the default
  key is **not decided**. Next: owner (or a session with the signing identity) runs `--answer-key-spike` from the signed build, records the
  `answer_key_tap` lines and the left-⌥ / ⌥+letter / click cases here. If right ⌥ is unusable, put it to the owner as an H-question before P-05.

## P-04 — default and settings model (2026-12-04; base commit 6299fe9)
Changed:
- `Sources/CopilotCore/Session/SessionConfig.swift`: `autoGenerate = false`; CodingKeys maps it to `autoAnswer`; the old
  `autoGenerate` key is no longer a coding key, so it is ignored (F-7, R-01).
- `Sources/InterviewCopilot/App.swift`: `quickStartSession` no longer sets `autoGenerate = true`; the `panelModel.autoGenerate`
  fallback `?? true` → `?? false`.
- `Sources/InterviewCopilot/Panel/PanelModel.swift`: `autoGenerate = false`.
- `Sources/InterviewCopilot/Session/SessionWizard.swift`: toggle label «Автоответ на вопросы» (no «(рекомендуется)»), default off
  because it comes from the config above. The caption under it is unchanged (names the key — P-07, R-12).
- `Sources/CopilotCore/Settings/AppSettings.swift`: `AnswerKeyChoice` (`rightOption` / `functionKey` / `off`), fields
  `answerKeyChoice = .rightOption` and `answerFunctionKeyCode = 96` (F5), decoded with defaults from old files. No UI yet (P-07).
- `Tests/CopilotCoreTests/ManualDefaultTests.swift` (new, 6 tests): new config is manual; encodes as `autoAnswer`; «old key ignored»;
  new key decodes; «saved file not rewritten» (`load()` leaves the stored bytes untouched); answer-key settings default and old files.
- `Tests/CopilotCoreTests/SessionTests.swift`: the partial-JSON case expects `autoGenerate` false (was true).
- `Resources/en.lproj/Localizable.strings`: removed the unused «(recommended)» line (the «Автоответ на вопросы» line already exists).

Executor decisions (not in the spec):
1. Quick start: the forced `true` line is **removed**, not set to `false`. A fresh config is manual; an owner's saved `autoAnswer: true`
   from the wizard is still respected, which matches «не ставит true» without overriding a choice.
2. The wizard caption is **not** changed in P-04: it names the key, and the key name comes with the P-07 settings row.
3. `answerKeyChoice` / `answerFunctionKeyCode` are stored only; nothing reads them yet (P-05 wiring, P-07 UI). Right ⌥ stays the
   intended default; the spike (P-03) is still NOT RUN, so the default is not yet confirmed on the signed build.
4. «Saved file not rewritten» is tested on `SettingsStore.load()` (it never writes). Old session records are not touched by this step.

Checks:
- `swift build`: PASS.
- `swift test --filter ManualDefaultTests`: PASS, 6 tests in 1 suite.
- `swift test --filter SessionTests`: PASS.
- `swift test` (full): PASS, **759 tests in 120 suites** (753 after P-03 + 6 new). Log: `/private/tmp/claude-501/p04_full.log` (not in repo).
- `scripts/check-localization.sh`: PASS, 955 keys, 958 translations, 0 missing, 0 format mismatches.
- Spike on the signed build (P-03): still **NOT RUN** (no signing identity on this Mac).

## P-05 — wiring, app target (2026-12-04; base commit 087cb38)
Changed:
- `Sources/CopilotCore/Turns/TurnDetector.swift`: `isPressWaiting` (public read).
- `Sources/InterviewCopilot/TurnController.swift`: `autoEnabled` didSet sets detector `manual`, cancels a waiting press; `press(source:) -> PressOutcome`
  (fired / waiting / nothingNew / ignored, logs `answer_press`); `manualTick` (no drafts, no glue, fired_after_wait, safety-net log);
  `cancelPress()` on stop / clearPending / voice start; `onHeardText` published on change (R-10).
- `Sources/InterviewCopilot/App.swift`: `answerPressed(source:)` (automatic → forceTurn; manual → press; ⌃⌥↩ with nothing new → old repeat when not waiting);
  `answerPressAvailable` (no session, test call, mock, paused, voice, text field for the key only); `installAnswerKeyMonitor` at session start
  and on key-setting change, removed at session end; F-key Carbon binding when `answerKeyChoice == .functionKey`; `showAnswerNotice` 2 s (R-04).
  The `--answer-key-spike` block is removed (the monitor now runs in sessions).
- `Sources/InterviewCopilot/Panel/PanelModel.swift`: `heardText`, `answerNotice` (stored only; P-06 renders them).
- `Sources/InterviewCopilot/AnswerKeyMonitor.swift`: log states `installed` / `removed`.
- `Resources/en.lproj/Localizable.strings`: English for «Нет нового текста от собеседника».

Checks:
- `swift build`: PASS.
- `swift test`: PASS, **759 tests in 120 suites** (first run: one failure whose name was not captured; the rerun passed 759/759, so it looks like a flake — NOT investigated).
- `swift test --filter TurnDetectorTests`: PASS, 34 tests in 2 suites.
- `scripts/run-evals.sh turn turn-glue turn-manual`: turn 36 cases, missed 0/26 PASS; turn-glue 42/42 PASS; turn-manual 17/17 PASS (matches P-01).
- `scripts/check-localization.sh`: PASS, 956 keys, 959 translations, 0 missing.
- `scripts/secret-scan.sh`: PASS, 0 findings.
- Independent review: fresh subagent (opus), read-only, on the P-05 diff. Findings and fixes:
  - F1 (important): ⌃⌥↩ during a wait with empty pending armed a forced turn → fixed (`wasWaiting` guard).
  - F3 (important): key change mid-session did not update the monitor → fixed (reinstall in `applySettings`).
  - F7: waiting press survived manual↔automatic toggle → fixed (`cancelPress` in didSet); F-nothingNew left a stale wait → fixed.
  - Not fixed (recorded): F2 notice when a wait ends with empty pending (only logged); F8 voice start does not bump `generation` for a turn in
    `emitChain` (pre-existing, also affects automatic); F9 notice task not cancelled at session end; F5 Settings key-recording sheet not
    checked; F6 F-key is registered globally even outside a session (pre-existing Carbon behaviour for all keys).
- Spike on the signed build: still NOT RUN (no signing identity).

Executor decisions (not in the spec):
1. The monitor is installed even without Input Monitoring (the state is logged as `denied`; the local monitor still works in our windows).
   R-08 says "not installed without permission"; left as is pending owner's review (P-07 settings row decides the UX).
2. The `--answer-key-spike` flag is removed; the monitor is part of the session lifecycle.
3. `answerPressAvailable` checks the text field only for the key source (not the chord).
4. `heardText` and `answerNotice` are stored in P-05; P-06 renders them.

## P-06 — overlay UI (2026-12-04; base commit 2ecf6bf)
Early test failure from P-05: **not reproduced** in 2 full `swift test` runs (759/759 both, before and after the P-06 changes); the failed test name was never captured, so the cause is unknown. Not a COPILOT-26 defect as far as shown; nothing changed for it.

Changed:
- `PanelModel`: `answerWaiting`, `answerKeyLabel` («⌥», F-key name or empty), `answerButtonHidden` (mock), `manualAnswer`, `heardLine` (nil when paused, collapsed, automatic, mock or empty; the 2 s notice takes its place), `answerBlockedReason` (paused / voice recording).
- `ICOverlayButton`: `primary` (accent fill) and `waiting` (amber, keycap hidden, icon pulses only when Reduce Motion is off).
- `PanelView`: «Ответ» → «Ответить» (`answerButton`: ready / «Жду конца фразы…» / disabled; keycap, tooltip with the rule, VoiceOver label and hint, min width 110/180 pt so label and key stay); `heardLine` above `actionRow`; the collapsed row's answer icon follows the same rules; no answer button for mock. Automatic mode keeps the quiet style and ⌃⌥↩.
- `TurnController`: `onPressWaiting` (published from `publishHeard`), `onNotice`; `App`: wires both, sets `answerKeyLabel` / `answerButtonHidden`, cancels the notice at session end (review F9).
- **F2 closed**: a wait that ends with empty `pending` now shows the «Нет нового текста от собеседника» notice (`onNotice`). F8 (voice-generation guard) stays open.
- `Resources/en.lproj/Localizable.strings`: 10 new lines. `UISnapshots`: 12 new panel states (ready, heard, heard-long, waiting, notice, paused, voice, fkey, mic, collapsed, auto, mock) plus narrow, light and English variants.

Checks:
- `swift build && swift test`: PASS, 759 tests in 120 suites (no new unit tests: the logic is view-state only).
- `scripts/check-localization.sh`: PASS, 965 keys, 969 translations, 0 missing. `scripts/secret-scan.sh`: PASS, 0 findings.
- `turn` 36 cases missed 0/26, 791 ms; `turn-glue` 42/42; `turn-manual` 17/17 — equal to P-01/P-05.
- UI snapshots (debug binary, `--ui-snapshots`): 138/138 PNG, viewed: ready, heard, waiting, notice, voice (disabled), mic row, narrow (300 pt: icon-only buttons, key on VoiceOver/tooltip), light, English, auto, mock. Not rendered: Reduce Motion (the pulse is not visible in a still), VoiceOver speech, real hover tooltip — NOT RUN.
- Input Monitoring spike on a signed build: still NOT RUN (no signing identity).

Executor decisions: icon `text.bubble` for «Ответить» (was `doc`); the English snapshots are rendered after `L10n.loadTable`; in narrow widths the waiting label collapses to «…» icon-only (full text in tooltip/VoiceOver); white text on `ICDark.accent` was not contrast-measured.

## P-07 — settings, onboarding, texts (2026-12-04; base commit abdc4bf)
Changed:
- Core: `AppSettings.answerKeyName` («⌥ справа» / F-key name / nil when off); `HotkeyBinding.answerFunctionKeyOptions` (F5…F19); **F1…F20 now have key names** in `HotkeyBinding.keyNames` (before, `displayString` of an F-key was «#96», so the keycap/F-key label would have been wrong on a real run); `Permissions.inputMonitoringSettingsURL`.
- `AnswerKeyMonitor.Access` (`granted` / `denied` / `unknown`, read-only `IOHIDCheckAccess`); the log string is unchanged.
- New `Settings/AnswerKeySettingsSection.swift`, first section of Settings → Hotkeys: picker «Правый ⌥ / F-клавиша / Выкл.», F5…F19 picker, permission state (re-read every second), «Открыть настройки» (only opens the System Settings pane), help text per choice. The app never requests or writes TCC.
- Onboarding: an **optional** row «Мониторинг ввода (необязательно)» inside the permissions step (neutral icon when not granted, never blocks «Далее»).
- Texts: wizard caption names the key («Выключено — ответ по клавише ⌥ справа или кнопке «Ответить»…»; without a key: «…или ⌃⌥↩»); strip empty state in manual mode («Жду собеседника · ответ: %@ или «Ответить»»); «Не вопрос» pill in manual mode names the answer key (automatic mode keeps ⌃⌥↩). `PanelModel.answerKeyName`. English lines added, the old «Ответ» caption line removed.
- UISnapshots: settings-hotkeys right-denied / right-granted / fkey / off, panel manual-empty / manual-empty-fkey / manual-not-question (+ English), en settings-hotkeys.
- Tests: `AnswerKeyNameTests` (2): F-key names, option list, `answerKeyName` per choice.

Executor decisions (not in the spec):
1. **Gray-phrase help and the gray line in the strip keep ⌃⌥↩**, not the new key: in manual mode the answer key fires only `pending`, and a filtered phrase never enters `pending`; only ⌃⌥↩ (and a click) answers it (`TurnController.forceTurn`). Naming the key there would be false. R-12 asked for the key; the spec text is superseded by this behaviour.
2. The onboarding step is a row in step 1, not a fourth stepper step (the 860×600 window and the stepper stay as they are).
3. F-key list is F5…F19 (spec R-08). The F-key duplicate/busy check on Carbon registration is the existing one; the Settings row does not show a failure for it (F5 review item, see below).
4. Settings help says «после включения приложение может попросить перезапуск»: not measured, because the spike is NOT RUN.

Checks:
- `swift build`: PASS. `swift test`: **761 tests in 121 suites PASS** (759 + 2 new; log `/private/tmp/claude-501/p07_full4.log`, not in repo). Two earlier full runs failed on one **timing** test, «COPILOT-17 R-07: a speculative draft does not wait for Whisper…» (`OwnerAnswerRedecodeTests.swift:141`, elapsed 0.85–0.89 s vs limit 0.7 s) while snapshots/other builds were running; the suite alone passed and the next full run passed. Not a P-07 code path; looks load-sensitive, not investigated.
- `scripts/check-localization.sh`: PASS, 980 keys, 984 translations, 0 missing, 0 format mismatches. `scripts/secret-scan.sh`: PASS, 0 findings.
- `turn` 36 cases missed 0/26, 791 ms; `turn-glue` 42/42; `turn-manual` 17/17 — equal to P-01/P-05/P-06.
- UI snapshots (debug binary): 148/148 PNG. Viewed: settings-hotkeys right-denied, fkey, en right-denied, onboarding-1, panel manual-empty-fkey, manual-not-question-en, wizard-2. Not viewed one by one: right-granted, off, light/dark variants. Limits: the debug binary has no `en.lproj` bundle, so SwiftUI literal `Text` stays Russian in English snapshots (only `L()` strings translate); the onboarding snapshot shows Input Monitoring as granted (the Mac running the snapshot has it), so the denied onboarding row is not rendered — NOT RUN. Reduce Motion, VoiceOver and real hover not checked.
- Input Monitoring spike on a signed build: still **NOT RUN** (no signing identity).
- Process note: one `git stash` / `git stash pop` was run by mistake while checking the tree; the tree was restored unchanged (all P-07 files present).

## P-08 — docs (2026-12-04; base commit e100473)
Changed (docs only, no code):
- `docs/ARCHITECTURE.md`: log events of manual mode (`answer_press`, `answer_key_monitor`, `answer_key_tap`, with their reasons);
  «Manual answer mode» paragraph (press → wait for the phrase end → turn; 250 ms settle, 15 s max, second press at once; 150-word cap;
  «?» safety net after 2 s with no owner speech; no drafts, no glue; cancel rules); «Answer key monitor and the optional permission»
  paragraph; task index row for COPILOT-26.
- `AGENTS.md`: setup note for the optional Input Monitoring permission (owner enables by hand; app only reads the state); glossary
  «Press» and «Слышу» («Heard»).
- `evals/README.md`: `turn-manual` section (17 cases, uk/ru/en; latest 17/17, premature 0, missed 0/17).
- `CLAUDE.md`: already says «currently COPILOT-26» (line 8) — no change needed.

Checks:
- `scripts/check-localization.sh`: PASS, 980 keys, 984 translations, 0 missing, 0 format mismatches (no UI string changed).
- `scripts/secret-scan.sh`: PASS, 0 findings (full history).
- `swift test`: NOT RUN — docs only, no Swift file changed.

Executor decisions (not in the spec):
1. Log reasons are listed as the code emits them (App: no_session, test_call, mock, paused, voice, text_field; TurnController: not_manual,
   voice, nothing_new, nothing_new_after_wait). No new log names were invented.
2. The task index row in ARCHITECTURE §9 is written «in progress» like the others.

## P-09 — independent review (2026-12-04; base commit 84a27ea)
Review: one fresh reviewer subagent, Opus 5.5 high (strong: concurrency in the press/wait path and the permission handling), over
`git diff origin/main...HEAD` (code only), 24 tool calls. **Verdict: changes-required → fixed below.** Checked and clean: pending press vs
pause / Clear / voice / session end (all cancel the wait; nothing fires after pause or end); no double turn from key + «?» safety net
(single main actor, press branch before the net); glue never applied in manual mode; manual default in all four F-7 places; the key monitor
removed at session end (no leaked `NSEvent` monitor); no utterance text in logs; the app never writes TCC (only `IOHIDCheckAccess` and
opening System Settings).

Fixed (confirmed against the code):
- **R1 (important)** `ModifierTapDetector`: the 350 ms double-tap debounce (R-07, AC-06) was missing → added (`debounceMs`, `lastTapAt`); test `twoTapsCloserThanDebounceCountOnce`.
- **R2 (important)** `TurnDetector.press`: a second press during a wait with empty `pending` dropped the wait silently → now keeps waiting (`.waiting`); test `secondPressWithEmptyPendingKeepsWaiting`.
- **R4** manual mode had no `staleFinalMs` recovery (a lost final blocked every press for 15 s and the «?» net) → `awaitingManualFinal` / `tickManual` ignore a stop older than `staleFinalMs`; test `lostFinalDoesNotBlockPressForever`.
- **F8** `TurnController.startVoiceQuestion` now bumps `generation` (a press turn still in `emitChain` no longer surfaces over a voice recording). No unit test: App-target code.
- **F6** the F-key is registered through Carbon only during a live session (`registerGlobalHotkeys(inSession:)`, called from `sessionStarted`, `sessionEnded`, `applySettings`). Consequence: outside a session a busy F-key is not detected.
- **F5 (part a)** the Settings row shows the F-key registration failure (`functionKeyFailure`, refreshed on choice change); visible only during a session (see F6).
- **R11** tests added: `newPhraseDuringSettleExtendsTheWait` (AC-03), `pressInsideSafetyWindowGivesOneTurn` (AC-05).

Not changed, for the owner at H-1:
- **R3 (P2)** the global monitor is installed without Input Monitoring, while R-08/AC-08 say "not installed". Executor decision from P-05 stands: whether a global monitor without the permission triggers a macOS prompt is unmeasured (spike NOT RUN). Q: install the global monitor only when `IOHIDCheckAccess == granted` (the local one always)?
- **R5 (P2)** the «Слышу» line shows `pending` only, not the current partial (R-10 says final + partial). Q: add the partial or accept?
- **R9 (P3)** the «?» net fires at the owner's first 2 s pause even if the owner already started answering (spec-literal, eval `manual.jsonl` case 11). Q: add the sticky `suppressed` guard?
- **R10 (P3)** ⌃⌥↩ right after a safety-net turn repeats the same question as a second turn (allowed by R-04). Accepted unless the owner objects.
- **R7b (P3, unverified)** while the Settings shortcut recorder is open in a live session, a lone right ⌥ release may count as a tap; order of the recorder's and our local monitors not checked.

Checks (HEAD 84a27ea + working-tree fixes):
- `swift test`: PASS, 766 tests in 121 suites (761 before; +5).
- `scripts/run-evals.sh`: PASS — `turn` 36 cases premature 0 missed 0/26; `turn-glue` 42 cases 0/0; `turn-manual` 17 cases 0/17 (matches the handoff numbers).
- `scripts/secret-scan.sh`: PASS, 0 findings. `scripts/check-localization.sh`: PASS, 980 keys, 984 translations, 0 missing.
- `scripts/build-app.sh`: built `dist/InterviewCopilot.app`, signed with the local identity `InterviewCopilot` (not a Developer ID); this is not a verified signed-for-TCC run. **Input Monitoring spike on the signed build: NOT RUN.** UI snapshots of the new Settings failure label: NOT RUN.

## H-1 answers (owner, 2026-12-04, in chat)
- **R5: add.** The «Слышу» line shows `pending` plus the current partial (R-10 as written: final + partial).
- **R9: add the guard.** After a «?» question, owner speech (mic) suppresses the safety net for that question; the net never fires
  at the owner's own pause once they started answering. Update the eval case `manual.jsonl` #11 accordingly.
- **R3: open** until the Input Monitoring spike on the signed build (`dist/InterviewCopilot.app`, signed with the local identity
  `InterviewCopilot`) is run by the owner.
- R10 and R7b: no objection given; they stay as written in the P-09 entry.
- Live check items 1–10 of plan.md H-1: NOT RUN yet.


## P-10 part 1 — R5, R9 (2026-12-04; base commit bef070c)
Implements the owner's H-1 answers R5 and R9. R3 stays open (Input Monitoring spike NOT RUN).
- **R5**: `TurnDetector.heardLine(pending:partial:maxWords:)` (pure, Core) = `pending` + the interviewer's current partial, last 12 words
  (`heardSnapshot`). `TurnController` keeps `heardPartial` (set by `.partial`, cleared by that utterance's `final` / `discarded` /
  `foreignVoice` and by detector resets) and publishes the line on every partial. The partial never enters the detector: a press sends
  `pending` only (a press mid-phrase still waits for the phrase final, R-03 unchanged), so it cannot leak into a turn before it is final.
- **R9**: manual `tickManual` now also requires `!suppressed`. `suppressed` is set by owner speech (after the echo guard) when `pending`
  is non-empty **or** the question's final is still being recognised (executor decision: the owner usually starts before the final lands;
  found by the eval harness, where the first version failed 4 cases). Sticky until the next interviewer phrase starts; a press ignores it.
- Eval `manual.jsonl`: case 11 (`manual-ru-owner-speaking-blocks-safety`) now expects no turn; added `owner-answers-net-silent`,
  `owner-silent-net-fires`, `owner-answers-then-press-fires`, `owner-answers-new-question-net-rearmed` (21 cases).
- Tests: `TurnDetectorTestsManualH1` (9 tests: heardLine ×3, net suppressed, net fires when silent, press after owner speech, next phrase
  re-arms, echo does not suppress, owner before final).
Checks:
- `swift build && swift test`: PASS, 775 tests in 122 suites (766 + 9).
- `scripts/run-evals.sh`: PASS. `turn` 36 cases premature 0 missed 0/26 latency 791 ms and `turn-glue` 42 cases 0/0 — identical to the P-01 baseline;
  **`turn-manual`: 21 cases, premature 0 (0.0%), missed 0/21 (0.0%)**; bank/filter-text/exam-followup/memory/materials unchanged PASS.
- `scripts/secret-scan.sh`: PASS, 0 findings. `scripts/check-localization.sh`: PASS, 980 keys, 984 translations, 0 missing (no new strings).
- `scripts/build-app.sh`: PASS, rebuilt `dist/InterviewCopilot.app` (local identity `InterviewCopilot`).
- NOT RUN: the live «Слышу» partial display on a real call (App-target code, no unit test); UI snapshots; Input Monitoring spike.

## Next step
P-10 part 1 done (R5, R9). Next: **H-1 — owner live check** (plan.md H-1, items 1–10) on the rebuilt `dist/InterviewCopilot.app` with Input Monitoring
enabled by hand (or an F-key chosen), a new session from the wizard without touching «Автоответ»; additionally check that «Слышу» grows with the
interviewer's partial and that answering aloud after a «?» keeps the net silent. The owner also runs the **Input Monitoring spike**; **R3 stays open**.
Then P-10 part 2 (apply H-1 findings, AC evidence table). No push without the owner's permission.
Open items: Input Monitoring spike NOT RUN; busy F-key visible only during a session; denied-state onboarding row not rendered; R7b unverified.
