# COPILOT-32: Handoff

ID: COPILOT-32-handoff · Branch: `feat/copilot-32-non-speech-filter` · Status: **intent approved, spec/plan not written**

## Identity
- HEAD before this handoff: `159d46e` (COPILOT-31 post-merge notes). Intent + handoff commit: see `git log`.
- **Uncommitted draft code (unverified, not built or tested in this session):**
  `Sources/CopilotCore/Filter/VocalSoundClassifier.swift` (Apple SoundAnalysis, whole-segment decision),
  `Sources/CopilotCore/STT/StreamingTranscriber.swift` (`Config.filterVocalNoise`, classify before partial and before
  cloud decode), `Sources/InterviewCopilot/ListeningController.swift` (`filterVocalNoise = true`),
  `Tests/CopilotCoreTests/VocalNoiseReplayTests.swift`, `scripts/replay-vocal-noise.sh` (downloads 6 ESC-50 clips from
  GitHub at a pinned commit — ask the owner before the first run).

## Goal and scope
`intent.md` — owner answers of 2026-12-08 are recorded there verbatim in meaning. Key constraints:
- «Losing a question is worse than an occasional junk line» → no loudness threshold raised; filter by sound type.
- In «Звонок» mode the owner's own cough/sniff appears **as the interviewer's question** — explain first.
- Harm to fix: junk words inside a question, grey live partial.
- Cloud STT bought only if the bench shows it much cleaner than Whisper.
- Owner allows local call recordings for the bench (never committed).

## Done
- Brainstorm with the owner; `docs/changes/COPILOT-32/intent.md` written.
- Checked Apple classifier labels (303 classes; list in intent «Notes»).
- Analysed the owner's ParakeetAI recording (intent «Reference»); owner chose a question-check step first (status pill,
  fast small Groq model, clean question as the answer heading). Video stays in the owner's Downloads, not in the repo.

## Verified
- Nothing built or tested — NOT RUN (`swift build`, `swift test`, replay script).

## Open
- Leak hypotheses (unverified): owner-mic finals glued into the question turn by `TurnDetector`/ticker; capture source
  not limited to the call app; owner audio returned by the call app. Start from the unified log of the owner's next call
  (`filtered reason=…`, `owner_final`, `turn_end`) and `ListeningController` call-channel wiring.
- Draft classifier decides for the whole segment: one speech window ≥ 0.70 keeps a cough in the same segment.
- `saveQuestionAudio` saves only question turns — discarded noise is not saved; the bench needs that.
- Parakeet agreement check: untested idea; risk of losing quiet uk questions.

## Next
Stage «spec + plan» (standard): write `spec.md` (R-…, AC-…) and `plan.md` in this order — P-01 question check
(`TurnController.emit` → check → `AnswerController`; states question / incomplete / not a question; clean question as
heading; status pill strings via `L(…)` + en.lproj; turn eval cases for junk, fragment + continuation, real question;
latency budget measured), P-02 leak diagnosis (owner's cough as the interviewer's question in «Звонок» mode),
P-03 bench with local recordings of discarded segments, P-04 window-trimming classifier, P-05 Parakeet agreement on
the bench, P-06 owner retest. H-checkpoint for the owner on spec/plan. Owner action meanwhile: enable «Сохранять аудио
вопросов на этом Mac» on the next calls. No push.
