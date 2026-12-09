# COPILOT-37: Handoff

ID: COPILOT-37-handoff · Branch: `feat/copilot-37-review-fixes` (from `main` `1a707df`, COPILOT-36 merged) ·
Status: **R-01…R-23 done; H-01 decided (R-22 files deleted); PR https://github.com/itmax04/interview-copilot/pull/17
open, awaiting owner review/merge.**

## Identity
- Base `main` `1a707df`. Commits: `f0ebfae` (P-01), `cb1ed03` (P-02), `e68ab13` + `dccf2e8` (P-03), then this docs commit.
- Source of findings: `~/Desktop/InterviewCopilot-review.md` (outside the repo; owner's file).

## Done (by requirement, see `spec.md`)
- R-01/R-04 `CopilotCore/Session/QuickStartPlan.swift`; `App.quickStartSession` + `askMicrophoneInsteadOfCall` alert.
- R-05 `CopilotCore/Capture/ScreenshotRunner.swift` (epoch; cancelled at session start/End/pause); `App.takeScreenshot`.
- R-02/R-03 `CopilotCore/Settings/SpeechPrivacyNotice.swift`; `WorkspaceWindow` home line, `OnboardingWindow`,
  `PermissionsView`, `SessionWizard` «Куда идут данные» card, `AppModel.speechCloudPossible`; `Resources/Info.plist`
  `NSMicrophoneUsageDescription`, new `Resources/ru.lproj/InfoPlist.strings`.
- R-06 `OwnerQuestionDetector.Decision.logName`.
- R-07/R-12 `ProfileLibrary.migrateLegacy` (throwing listing, remove only when empty, `secureTree`); `BankController.start`.
- R-08 `QuestionAudioPolicy.mayStore` (no audio in microphone mode) + Privacy text.
- R-09/R-10/R-11 `StoreDirectory.deleteAll` throws when data remains, `hasContents`; `QuestionAudioStore.delete(sessionStart:)`,
  `SessionStore.hasFiles`, `purge(keeping:)`; `SessionController` (`PartialDeletion`, `hasStoredData`, `retentionDays`,
  `listApplyingRetention`); history window and dialogs; retention at launch; `listening.sessionStartedAt` = record start.
- R-13 `SessionRecord.profileDisabled` (+ `allowsProfileInReview`), `SessionController.profileUseChanged`,
  `ReviewController`, `CarryoverController`.
- R-14 `FollowUpContext.promptTopic`; `AnswerController.gatesPassed(question:isFollowUp:…)`.
- R-15 `scripts/secret-scan.sh` (gsk_/csk-, masking emails/phones), `scripts/check-secret-scan.sh`.
- R-16/R-21 `scripts/build-app.sh` (strict deep verify of `dist/` copy, `.DS_Store` removed + asserted),
  `scripts/install-app.sh` (copy elsewhere + strict deep verify).
- R-17 `.gitignore` exception, `evals/latency/fixture.log` tracked (read: synthetic numbers only).
- R-19 event-based checks / wide margins in `LLMTests`, `FastProvidersTests`, `ChainResilienceTests`,
  `QuestionCheckTests` (`Flag`), `TurnRedecodeTests`.
- R-20 `CopilotCore/Settings/AppBuildInfo.swift`; `build-app.sh` sets `CFBundleVersion <base>.<commits>` + `ICGitCommit`;
  `app_start` log line; Settings → General «Версия».
- New tests: `QuickStartPlanTests`, `ScreenshotRunnerTests`, `HistoryCleanupTests` (+ `ReviewProfileDecisionTests`),
  `StrictTopicWarningTests`, `AppBuildInfoTests`, additions in `ProfileLibraryTests`, `OwnerQuestionDetectorTests`.

## Verified
- Targeted suites PASS on the working tree before each commit (ScreenshotRunner, ProfileLibrary, OwnerQuestionDetector,
  QuickStartPlan, HistoryCleanup + storage suites 40 tests, StrictTopicWarning, LLM/FastProviders/ChainResilience/
  QuestionCheck/TurnRedecode 121 tests, AppBuildInfo).
- Full `swift test` (parallel) under 8 busy-loop CPU stress, `INTERVIEWCOPILOT_HOME` = scratch dir, models dir = installed
  models, on `e68ab13` + R-19 test edits: 1126 tests, 4 issues in 3 tests (`firstTextWinsAndLoserTextIsHidden`,
  `slowButStartedStreamIsNotTimedOut`, `stepFloorKeepsAMarginallySlowModelInTheFirstPass`) → margins widened in `dccf2e8`,
  those suites re-run PASS. Full re-run after `dccf2e8`: NOT RUN.
- `scripts/check-secret-scan.sh` PASS (7 formats found and masked). `scripts/check-localization.sh` PASS
  (1055 keys, 0 missing, 0 mismatches) on `dccf2e8` tree.
- NOT RUN: clean-clone `swift test`, `scripts/run-evals.sh`, `scripts/secret-scan.sh` (full history), `scripts/build-app.sh`
  (new PlistBuddy/strict-verify/.DS_Store steps unexecuted!), `scripts/install-app.sh`, UI snapshots, independent review.

## Executor decisions
- R-04: alert with Cancel as default button; «Открыть настройки» opens Screen Capture settings and does not start.
- R-08: microphone mode stores no audio at all (incl. discarded noise) rather than rewording Privacy.
- R-09: an empty undeletable folder is not «data left»; only remaining files make deletion partial.
- R-10: audio file names may be 1 s earlier than the record start → both seconds match; new sessions use the record start.
- R-13: «Без профиля» once during a call sticks for the session (conservative); records before 37 follow the current menu.
- R-16: Desktop copies go through `scripts/install-app.sh`; if iCloud re-adds FinderInfo later, strict check reports it.
- F1: session audio is deleted before the record; if the JSON is unreadable the start time comes from the file name
  (`SessionStore.startDate(fromFileName:)`, now public); an audio delete error keeps the record and is shown.
- N2: `QuestionAudioGate` per session in `ListeningController`; deleting the current session or «Удалить всё» during a
  call closes it (`SessionController.onStopAudioSaving` → `stopSavingAudio()`, which waits for in-flight writes) before
  any file is deleted; queued writes check the gate when they run. The next session gets a new gate.
- F2: legacy profile is assembled in hidden `profiles/.migrating-<uuid>` and renamed to its id in one step; a failure
  moves files back and removes the staging folder; a staging folder left by a crash is moved back into `profile/` at the
  next launch (a same-name file in `profile/` wins, the staged copy then stays hidden, never deleted). `list()` skips
  dot folders.
- F5 (owner-visible): «Слушать микрофон» in the no-Screen-Capture alert is for this call only — `MicrophoneFallback`
  restores the previous source at End, at quit mid-call, or if the session did not start; an explicit source change by
  the owner during the call (panel picker, menu bar) keeps the owner's choice. Alert text says so (ru + en).
- F3 accepted: audio delete also matches start−1 s (R-10); two sessions started in the same or adjacent second share
  audio name prefixes — practically impossible (a session lasts ≥ seconds), not fixed.
- R-20: `CFBundleVersion` stays numeric (`37.<commit count>`), SHA in custom key `ICGitCommit`.
- R-23 (a): the 4 s auto-answer wait (P-07/P-08, owner 2026-12-08) now means «4 s of interviewer silence counted from
  the end of speech», not «4 s after the verdict»: the end-of-phrase pause and the check already count
  (`QuestionGate.silenceMs` ← `TurnController.interviewerSilenceMs()`). If the interviewer speaks at that time the gate
  looks again every 0.5 s (a new turn cancels the wait as before); total wait capped at 12 s, then it answers as before.
  Review fix: no silence reading at the verdict (speaking, or no speech end known) → the old fixed 4 s, never longer.
  The owner's rule (answer after 4 s without a new turn) is kept; only the double counting of the pause is removed.
- R-23 (b): a streaming-partial check is reused when the final differs in exactly one word (same length, ≥ 4 words) —
  only a `question` verdict, and the heading is then the final's text (R-10 invariant: never the partial's wording);
  any other verdict on such a final is checked again. Logged as `precheck … reused=2`, report shows `near=`.
- R-23 not changed: end-of-phrase thresholds (1000 ms, +1300 ms after an unfinished phrase) — the pause p90 ≈ 3 s comes
  from that extra wait; it is tuned by the `turn` eval (premature ≤ 10 %) and needs a live-call comparison, left for later.

## Open
- R-23 first-token latency (p95 11 s) — not started; start from question-check and end-of-phrase wait stages.
- R-22 two files `evals/results/p08-owner-clips.jsonl` / `p08-owner-clips-stt.txt` contain owner speech: NOT read, NOT
  deleted — owner decision needed (H-01): delete, or keep with a retention rule.
- Risk: `build-app.sh` now fails if the `dist/` copy does not pass strict verification (intended, R-16).

## P-06 checks on `19bf5ab` (clean clone, 2026-12-09)
- `swift test` in a clean `git clone` (`INTERVIEWCOPILOT_HOME` scratch dir + installed models dir): Swift Testing 1127 tests
  in 170 suites PASS, 0 failures.
- `scripts/run-evals.sh` (default set): turn 36/36 (premature 0 %, missed 0 %), turn-glue 49/49, turn-manual 21/21,
  bank top1 94.9 % / top3 100 % / false 0/12, filter-text 236/236, exam-followup 58/58, memory 8/8 + 0/2,
  materials found 23/24, unrelated 2/8 — all PASS = baseline.
- `scripts/check-localization.sh` PASS (1055 keys, 0 missing, 0 mismatches). `scripts/check-secret-scan.sh` PASS.
- `scripts/build-app.sh` EXIT 0: `CFBundleVersion` = `37.580` (580 = `git rev-list --count HEAD`), `ICGitCommit` = `19bf5abb6e45`,
  0 `.DS_Store`, `codesign --verify --deep --strict` «valid on disk / satisfies its Designated Requirement».
- `scripts/secret-scan.sh` (full history) on `19bf5ab`: **1012 findings, all one false positive**: the synthetic literal
  `gsk_ABCDEFGHIJKLMNOPQRST` in `ProviderErrorTests` (since `f8b1d15`) now matches the R-15 pattern in every commit of
  history. History cannot be rewritten → `KEY_ALLOW` in `scripts/secret-scan.sh` allows that exact literal (lines containing
  it are not reported; any other `gsk_…` still is). `--no-history` after the change: 0 findings. Full-history re-run after
  the change: result in the next entry (if absent — NOT RUN).

## P-04 R-18 (commit `6499254`)
- Reproduced: `copilot-eval filter` 8/16 foreign. The 8 passes were `...` transcripts; the 8 fails were Parakeet «numeric
  noise» for German/French TV speech under the uk/ru hint (`80%, 60-1.`, `Der 20-80-20.`, `200, 12, 12, 4.`, `1-2-20--`):
  no words → `LanguageGate` returned `.keep` («language not obvious»).
- Fix: `LanguageGate.isNumericNoise` — no Cyrillic word, ≥ 3 number runs, fewer letter words than number runs, letter words
  not all dictionary terms → `.drop(language: "?")`. Speech/noise thresholds unchanged.
- Result: `copilot-eval filter` AC-01 **16/16 (100 %)**, wanted lost 0/20, terms kept 8/8, noise 0/20 PASS;
  `filter-text` 254/254 (18 new `numeric-noise` cases incl. keeps: `Python 3.11 and Java 17`, Cyrillic phrases with numbers);
  `NumericNoiseTests` + `LanguageGateTests` + `SessionLanguageLockTests` PASS. Fixtures: `scripts/make-filter-fixtures.py`
  (audio not in Git). Full `swift test` after this change: NOT RUN.
- Decision: drop language label `?` (existing convention for undetermined), not a new code, so no new UI string.

## Independent review of `1a707df..HEAD` (relay-review, strong: privacy / data loss / concurrency)
- Pass 1 (Sonnet medium, fresh): approve-with-notes, no high findings. Notes: **F1 medium** `SessionController.delete(_:)`
  deletes the record first; if `store.load(id)` is nil (corrupt JSON) audio is never deleted but success is reported, and if
  the audio delete throws after the record is gone the audio is orphaned; **F2** (uncertain) `ProfileLibrary.migrateLegacy`
  creates the profile first, then moves files one by one — a mid-way failure could leave a half-filled profile and a second
  one on next launch; F3 low `QuestionAudioStore.delete(sessionStart:)` also matches start−1 s; F4 (uncertain) `useProfile`
  written before `sessions.start` may mark the previous record `profileDisabled`; F5 (design) «Слушать микрофон» choice sticks
  in `quickAudioMode`; F6 cosmetic `ScreenshotRunner.isRunning`; F7 `fixture.log` exclusion scope.
- Pass 2 (Opus high, fresh, risky hunks + F1…F7, 20 calls): **request changes**. Verdicts:
  - **N1 P1** secret-scan fails on HEAD (`gsk_` pattern vs synthetic test literal) — FIXED in `6499254` (`KEY_ALLOW`); full-history
    re-run NOT confirmed yet.
  - **F1 P2 real** `SessionController.delete(_:)` (lines ~24-31): delete audio first, then the record; fallback
    `startedAt = store.load(id)?.startedAt ?? SessionStore.startDate(fromFileName: id)` (make that public; id uses the same
    `yyyy-MM-dd'T'HH-mm-ss` local format as the audio name). TO FIX + test.
  - **N2 P2 real** deleting the current session / «Удалить всё» mid-call: `ListeningController.saveQuestionAudio` /
    `saveDiscardedAudio` (~126-131) keep writing under the same prefix, undoing the deletion. Fix: a flag in
    ListeningController (set when the current session or everything is deleted) that stops audio saving for that session,
    then delete. TO FIX + test.
  - **F2 P2 real** (data split, no loss) `ProfileLibrary.migrateLegacy` (~235-247): build in a staging dir
    (`root/.migrating-<uuid>`) and rename to the final id after all moves succeed, or on failure move back + `delete(info.id)`.
    TO FIX + test (`legacyReadErrorKeepsSource` neighbours).
  - **F5 P2 real (UX)** `App.quickStartSession` (~833-836): «Слушать микрофон» persists `audioSource = .microphone` and later quick
    starts skip the alert. Fix: per-session source without persisting (or restore at End); at minimum say in the alert that the
    panel source becomes «Микрофон» (needs ru+en strings). Owner-visible decision → record under Executor decisions.
  - F3 P3 accept + document (start−1 s match; same-second ids share a prefix); F4 refuted; F6 refuted; F7 refuted.
  - N3 P3: spec R-13 AC names non-existent `ReviewProfileDecisionTests` → use `HistoryCleanupTests.recordDecisionOutranksCurrentMenu`
    and `turningProfileOffOnceSticks`. N4 P3 pre-existing: ⌃⌥S hotkey active outside a session — owner decision, not fixed.
  - After fixes: rerun full `swift test` (clean clone), l10n, then re-review ONLY the fix diff (standard tier is enough).

## Review fixes (pass 2)
- `82c65f0` F1, N2, F2 + tests `SessionDeletionOrderTests` (6), `ProfileLibraryTests.legacyMidwayFailureRollsBack`,
  `.legacyStaleStagingIsRestored` — PASS (targeted).
- Next commit: F5 (`MicrophoneFallback` + `QuickStartPlanTests` 2 tests, alert string ru+en), N3 (spec R-13 AC names the
  real tests). `check-localization.sh` PASS (1055 keys, 0 missing, 0 mismatches).

- `1dc3a8c` F5 + N3 (above). Re-review of `a2ae753..1dc3a8c` (relay-review, standard: Sonnet medium, fresh, 5 calls):
  **approve**; F1, N2, F2, F5, N3 confirmed closed, no deadlock/strict-concurrency issue in `stopSavingAudio()`. Notes:
  (1) low: after the staging rename, if `profile/` gets a new file or its removal fails, the next launch migrates again
  into `<id>-2` (no loss) — accepted, documented; (2) low: «Удалить всё» right after End could race a write queued before
  End — FIXED in the next commit (`deleteAll` always calls `onStopAudioSaving`, test `deleteAllAfterEndStopsAudioSaving`);
  (3) uncertain: an explicit «Микрофон» chosen in Settings/wizard mid-call (not panel/menu) is reverted at End by
  `MicrophoneFallback` — accepted (rare; any other source is kept), documented; (4) nit trailing blank line — fixed.
- Full `swift test` in a clean clone of `1dc3a8c` (scratch `INTERVIEWCOPILOT_HOME`, installed models): **PASS**,
  1137 tests in 172 suites, exit 0. `fa07a8c` (delete-all gate) checked by targeted suites only (13 tests PASS).

## R-23 baseline (P-05, not started beyond measurement)
`copilot-eval latency` on the owner's real metrics lines of 2026-12-09 (numbers only, `log show` category `metrics`,
kept in scratch, not committed): turns=89; pause p50 1341 / p90 3066 ms; check p50 436 / p90 4502 ms; queue p50 192;
first_token p50 502 / p90 879 ms; total p50 2660 / p90 7209 / max 14231 ms; paths auto 65, auto_after_wait 11,
forced 8, glued 5; precheck reused 39 %. Model first token is not the problem: check p90 (≈4.5 s, the
`auto_after_wait` path) and end-of-phrase pause p90 (≈3 s) dominate. Next: compare check/pause on the same utterances
(auto vs auto_after_wait turns), then reduce the check wait / raise precheck reuse.

## R-23 (P-05) — comparison and change
Same utterances (89 real turns of 2026-12-09, joined per turn by `question_check` / `precheck` / `turn_end` /
`hint_timing`, numbers only, scratch, not committed):
- `auto` (65): pause p50 ≈ 1.2 s, model check 0.1–0.8 s → total p50 ≈ 2.4 s.
- `auto_after_wait` (11): pause 1.2–2.2 s (same as `auto`), model check only 157–540 ms (verdict `not_question` 8,
  `incomplete` 3), then the fixed 4000 ms wait **after** the verdict → check stage 4.3–4.9 s, total 6.0–8.9 s. The
  model is not slow; the wait double-counts the silence already spent in the pause and the check.
- Pause ≥ 2.5 s (8 turns): the +1300 ms «unfinished phrase» wait; no precheck reached the final on those turns.
- Precheck: 67 finals met a partial check, 8 reused (12 %); 31 had the same word count but were not reused (word fixes
  by the cloud final or a changed pending text — the log has no text to tell which).
Change: R-23 (a), (b) in Executor decisions. Estimate on the same 89 turns (wait = 4 s − silence at the verdict):
`auto_after_wait` total p50 6898 → 4674 ms, p90 7513 → 5199 ms; all turns total p90 7209 → 5530 ms, p50 unchanged
(2660). Near-reuse gain is not estimable from the log (no texts); it shows up as `near=` in the next real report.
`copilot-eval latency` after the change: fixture — PASS (same report: 4 turns, total p50 3130 / p90 8840); owner's log —
same 89 turns as the baseline, **no new `hint_timing` lines since the change** (the app was not rebuilt/used), so a
measured after-report is NOT RUN; next real call gives it (`reused=2`, `auto_after_wait` `ms=` = the actual wait).
Tests: `QuestionGateLatencyTests` (12, synthetic) + targeted `QuestionGate|QuestionCheck|HintTiming|Precheck` 94 PASS.

## R-23 checks and review
- Clean clone of `be3d07f` (scratch `INTERVIEWCOPILOT_HOME`, installed models): full `swift test` **PASS**, 1150 tests in
  173 suites, exit 0. `check-localization.sh` PASS (1055 keys, 0 missing, 0 mismatches).
- Review of `6faa636..be3d07f` (relay-review, standard: Sonnet medium, fresh, 3 calls): **approve with fixes**. Fixed in
  the next commit: (1) unknown silence at the verdict polled up to 12 s → now the old fixed 4 s; (6) test for near reuse
  with pending text. Accepted: (2) a one-word fix can flip meaning — only a `question` verdict is kept, the heading is
  the final's raw text (fillers not cleaned) — trade-off for ≈ 0.4 s; (3) a superseded near turn logs `reused=0`;
  (4) `auto_after_wait ms=` is now the actual wait (≤ 4000), not always 4000; (5) after the 12 s cap it answers even
  mid-speech (as the old 4 s did). Targeted suites after the fix: 95 PASS.
- `scripts/run-evals.sh`, `scripts/build-app.sh`: NOT RUN in this session.

## Secret scan (full history, 2026-12-09)
- `scripts/secret-scan.sh` (working tree + index + full Git history) on `29e1ea6`: **PASS**, 0 findings, exit 0.

## Next
Secret-scan done (above); push + PR #17 done.
H-01 (owner decision 2026-12-09): «удали файлы p08-owner-clips» → R-22 done: `evals/results/p08-owner-clips.jsonl` and
`p08-owner-clips-stt.txt` (git-ignored, never in git history — `git log --all` empty) moved to the macOS Trash unread;
emptying the Trash is the owner's step. Remaining: owner review/merge of PR #17; a real call to measure R-23.
Remaining order: (1) R-23 (P-05) — done; (2) clean-clone checks and R-23 review — done (above);
(3) full-history `secret-scan.sh` — started, result NOT RECORDED, rerun; then push + PR listing R-01…R-23 and H-01;
(3) full-history `secret-scan.sh`; (4) H-01 question to the owner (R-22, do not read the p08 files); (5) push + PR.
Old plan:
P-06 first part — run the full checks on the branch tip: `swift test` in a clean clone, `scripts/run-evals.sh`,
`scripts/secret-scan.sh`, `scripts/check-localization.sh`, `scripts/build-app.sh` (verify the new Info.plist keys and no
`.DS_Store`), then an independent review of `1a707df..HEAD` (relay-review, strong: privacy/data-loss/concurrency).
Then P-04/P-05 and ask the owner H-01 (R-22). Push + PR after checks (owner's standing permission for itmax04/*).

## After merge (2026-12-09, recorded by COPILOT-38)
PR #17 is merged into `main` (`ac91744`), the branch `feat/copilot-37-review-fixes` is deleted. `scripts/run-evals.sh`
on `main`: PASS (turn 36/36, turn-glue 49/49, turn-manual 21/21; bank top1 94.9 %; filter-text 254/254; exam-followup
58/58; memory 8/8; materials 23/24). Live call: total p50 2.4 s, p90 4.6 s, `auto_after_wait` 4.5–5.3 s (was 6.0–8.9).
