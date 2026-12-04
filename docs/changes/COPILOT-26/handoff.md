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


## Next step
P-09 done. Next: **H-1 — owner live check** (plan.md H-1, items 1–10) on a signed build with Input Monitoring enabled by hand (or an F-key chosen),
a new session from the wizard without touching «Автоответ». The owner also runs the **Input Monitoring spike** (does a lone right ⌥ reach the
global monitor with the permission, and what macOS shows without it) and answers R3, R5 and R9 above. Then P-10 (apply H-1 findings, AC evidence
table). No push without the owner's permission.
Open items: Input Monitoring spike NOT RUN; busy F-key visible only during a session; denied-state onboarding row not rendered; R7b unverified.
