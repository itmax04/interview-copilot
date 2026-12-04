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

## Next step
P-03 done (Core and app monitor; spike NOT RUN — no signed build, default key undecided). Next: **P-04** (standard tier:
claude-sonnet-5-5, medium effort): default `autoGenerate` false with coding key `autoAnswer`, the four F-7 places, `AppSettings` key choice,
`ManualDefaultTests`. Spike is needed before P-05 (owner runs it on the signed app). Handoff: docs/changes/COPILOT-26/handoff.md.

## Previous state
H-0 done. P-01 (light) in progress; once its baseline section is here, P-02 (standard), then P-03, P-04 (standard), P-05 in its own new
session (strong: concurrency), P-06…P-08, P-09 review, H-1.
