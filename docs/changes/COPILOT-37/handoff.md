# COPILOT-37: Handoff

ID: COPILOT-37-handoff · Branch: `feat/copilot-37-review-fixes` (from `main` `1a707df`, COPILOT-36 merged) ·
Status: **P-01…P-03 done (R-01…R-17, R-19…R-21 implemented with tests); P-04 (R-18), P-05 (R-23), H-01 (R-22),
P-06 full checks + review + PR open.** Not pushed.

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
- R-20: `CFBundleVersion` stays numeric (`37.<commit count>`), SHA in custom key `ICGitCommit`.

## Open
- R-18 filter 8/16 foreign fragments (needs ≥ 90 %) — not started.
- R-23 first-token latency (p95 11 s) — not started; start from question-check and end-of-phrase wait stages.
- R-22 two files `evals/results/p08-owner-clips.jsonl` / `p08-owner-clips-stt.txt` contain owner speech: NOT read, NOT
  deleted — owner decision needed (H-01): delete, or keep with a retention rule.
- Risk: `build-app.sh` now fails if the `dist/` copy does not pass strict verification (intended, R-16).

## Next
P-06 first part — run the full checks on the branch tip: `swift test` in a clean clone, `scripts/run-evals.sh`,
`scripts/secret-scan.sh`, `scripts/check-localization.sh`, `scripts/build-app.sh` (verify the new Info.plist keys and no
`.DS_Store`), then an independent review of `1a707df..HEAD` (relay-review, strong: privacy/data-loss/concurrency).
Then P-04/P-05 and ask the owner H-01 (R-22). Push + PR after checks (owner's standing permission for itmax04/*).
