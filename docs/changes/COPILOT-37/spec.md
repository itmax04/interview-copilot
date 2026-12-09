# COPILOT-37: Spec — review fixes

Status: approved (owner request 2026-12-09). R-NN = review finding № NN. Evidence per AC in `handoff.md`.

| R | Requirement | AC |
|---|---|---|
| R-01 | Quick start keeps the wizard's «Сохранять расшифровку» / «Разбор после End» | `QuickStartPlanTests.declinedTranscriptStaysDeclined` (both quick-start buttons call one function) |
| R-02 | Home, onboarding, session wizard state the real STT route (cloud possible = setting + Deepgram/Speechmatics/Groq key) | `SpeechPrivacyNotice` used on all three screens; wizard «Куда идут данные» card |
| R-03 | Mic permission text (Info.plist + ru InfoPlist.strings + onboarding) describes detection, local transcription, use as context and storage | texts match `SpeechPrivacyNotice.microphoneDetail` |
| R-04 | No silent switch to microphone without Screen Capture; capture stays off until the owner chooses | `QuickStartPlan.source` → `.needsMicrophoneConsent`; alert Отмена / Слушать микрофон / Открыть настройки |
| R-05 | Screenshot task bound to the session; nothing sent after End, also with an immediate new session | `ScreenshotRunnerTests` (delayed capture, fake provider: 0 requests from the old task) |
| R-06 | `owner_question_trigger` logs an event name only | `OwnerQuestionDetectorTests.logNameCarriesNoSpeech` |
| R-07 | Migration read error aborts and keeps the source | `ProfileLibraryTests.legacyReadErrorKeepsSource` |
| R-08 | No question/discarded audio stored in microphone mode; Privacy text says so | `HistoryCleanupTests.microphoneModeStoresNoAudio` |
| R-09 | Partial bulk delete is reported; «Удалить всё» enabled when only residual data exists | `partialBulkDeletionIsReported`, `residualDataWithoutReadableSessions` |
| R-10 | Deleting one session deletes its audio; dialog says so | `deletingOneSessionRemovesOnlyItsAudio` |
| R-11 | Retention applied at launch and when history opens | `retentionAppliesWhenHistoryOpens` |
| R-12 | Migrated folders 0700, files 0600 | `legacyNestedFoldersStayTraversable` |
| R-13 | «Без профиля» during a call is stored per session and honoured by late review / carry-over | `ReviewProfileDecisionTests.recordDecisionOutranksCurrentMenu`, `.turningProfileOffOnceSticks` (suite in `Tests/CopilotCoreTests/HistoryCleanupTests.swift`) |
| R-14 | Only the topic that reaches the prompt counts as a ⚠ source | `StrictTopicWarningTests` |
| R-15 | Secret scan: Groq `gsk_`, Cerebras `csk-`; values (keys, emails, phones) masked | `scripts/check-secret-scan.sh` PASS |
| R-16 | Strict deep codesign check on the copied path | `build-app.sh` checks `dist/` strictly; `scripts/install-app.sh` for other destinations |
| R-17 | Latency fixture tracked | 3 `LatencyReportTests` pass in a clean clone |
| R-18 | Language filter rejects ≥ 90 % foreign fragments (AC-01 of `evals/README.md`) without lowering speech/noise thresholds | `copilot-eval filter` |
| R-19 | Tests do not depend on wall-clock under load | full `swift test` under CPU stress |
| R-20 | Build distinguishable: `CFBundleVersion` `<base>.<commits>`, `ICGitCommit`, log + Settings row | `AppBuildInfoTests`, built Info.plist |
| R-21 | No `.DS_Store` in the bundle | `build-app.sh` deletes and asserts |
| R-22 | Diagnostic exports of owner speech have a defined place, retention and controlled deletion; permanent fixtures synthetic | owner decision H-01 |
| R-23 | Time to first token: compare question check / end-of-phrase wait on the same utterances, then reduce | latency report on comparable runs |
