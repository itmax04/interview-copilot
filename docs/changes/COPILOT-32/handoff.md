# COPILOT-32: Handoff

ID: COPILOT-32-handoff · Branch: `feat/copilot-32-non-speech-filter` · Status: **P-01 in progress (see «P-01 progress»)**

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

## Spec and plan (2026-12-08)
- `spec.md`: R-01…R-09 question check (verdicts question+clean / incomplete / not_question; pending text 90 s / 600
  chars; fail-open on error/429/timeout; 1.2 s budget; Groq small model `groqCheck`, candidates `llama-3.1-8b-instant`,
  `openai/gpt-oss-20b`; pill «Проверяю…» → «Вопрос» / «Жду продолжения» / «Не вопрос»; clean heading; manual turns
  bypass), R-10/R-11 leak, R-12/R-13 bench, R-14/R-15 window-trimming classifier, R-16 Parakeet agreement; AC-01…AC-08.
- `plan.md`: P-01 (a–e) question check → P-02 leak → P-03 bench (H-02 before downloads) → P-04 classifier →
  P-05 Parakeet → P-06 checks + owner retest (H-03).
- Executor decisions: fail-open (answer on raw text) on any check failure, because a lost question is worse; manual
  turns skip the check; draft adopted only after a `question` verdict; pending window and budget numbers are defaults
  for H-01.
- Term bank added before H-01 (owner: «Да, добавить», relayed by the parent session): R-17…R-20, AC-09, AC-10.
  No owner-curated term list existed (only auto keywords from cards/materials/profile in `RecognitionVocabulary`,
  `TermDictionary`, wizard subject), so the bank extends those sources: `terms.md` in the profile folder + a session
  field; used by the question check (subject + terms, corrects misheard terms in `clean`); Whisper prompt unchanged
  until the P-03 measurement shows no intrusion growth; answer generation untouched. Built in P-01b.
- Checks: documents only — `swift build`/`swift test` NOT RUN (no code changed).

## Next
**H-01 approved** by the owner on 2026-12-08 with all defaults (verdicts and pill strings, fail-open, 1.2 s, 90 s /
600 chars, manual bypass, `terms.md` + session field, 80 terms / 1200 chars, Whisper prompt unchanged until P-03).
Next: P-01a (failing tests,
standard tier). Owner action meanwhile: enable «Сохранять аудио вопросов на этом Mac» on the next calls. No push.

## P-01 progress (2026-12-08)

| Step | Done | Commit | Checks | Next |
|---|---|---|---|---|
| P-01a | Failing tests `Tests/CopilotCoreTests/QuestionCheckTests.swift` (parse, prompt rules, term cap, draft rule, pending window, checker with `MockTransport`: request body/subject/terms/cap, http/parse/no-key/timeout/429 window fail-open; `QuestionGate`: fragment + continuation → one answer with clean heading, not_question, answered-continuation context, manual/forced bypass, fail-open, no checker, reset) and `TermBankTests.swift` (`terms.md` load, `ProfileDocument.terms`, parse/head/variants, merge order + de-dup, `keywords(ownerTerms:)`, Whisper prompt unchanged, `TermDictionary.forProfile`, `SessionConfig.terms`, `LiveSessionVocabulary` terms, example profile) | see git log «P-01a» | `swift test --filter QuestionCheckTests` / `--filter TermBankTests`: **FAIL** (compile errors: missing `QuestionGate`, `QuestionChecker`, `Profile.terms`, `SessionConfig.terms`, …) — expected red | P-01b |
| P-01b | Term bank: `TermBank` (parse / head / variants, `Sources/CopilotCore/Bank/TermBank.swift`); `Profile.terms` from `terms.md` (`ProfileStore`); `ProfileDocument.terms` (new profiles get an empty `terms.md`, profile window tab «Термины» with the document editor); `RecognitionVocabulary.mergedTerms` (profile → session → auto, de-dup by head, case-insensitive) and `keywords(ownerTerms:)` (owner heads first; `prompt` unchanged — R-20); `TermDictionary.forProfile` (owner terms + variants) used by `App.updateFilterTerms`; `SessionConfig.terms` (decoded with default, kept for the next session) → `LiveSessionVocabulary.reset(subject:terms:)`; wizard field «Термины на эту сессию»; `profile.example/terms.md` (synthetic); en.lproj strings | see git log «P-01b» | `swift build` PASS; `swift test --filter TermBankTests` **PASS 11/11** (run with `QuestionCheckTests.swift` moved aside, since it cannot compile before P-01c); `scripts/check-localization.sh` PASS (0 missing); full `swift test` NOT RUN (test target blocked by the red P-01a file until P-01c) | P-01c |
| P-01c | `Sources/CopilotCore/Turns/QuestionCheck.swift`: `QuestionCheck` (system prompt with the bias rule, term-correction rule, topic = question, fragment about a bank topic = incomplete; user message with subject, ≤ 80 terms / 1200 chars, answered context, pending, new text; JSON body `temperature 0`, `response_format json_object`, `max_tokens 200`, gpt-oss: `reasoning_effort low`, 512 tokens; parser; `draftAdoptable`), `QuestionChecker` (Groq `chat/completions`, first Groq key, 1.2 s race that does not wait for a hung transport, 429 → skip for `RetryHint` seconds, fail-open `timeout / rate_limited / http / parse / no_key`), `PendingQuestionText` (90 s / 600 chars), `QuestionGate` (bypass for manual/forced, pending accumulation, answered-continuation context, unanswered continuation → new question, `question_check` log); `Turn.cleanQuestion` + `Turn.question`; `ModelIDs.groqCheck = "llama-3.1-8b-instant"` (decoded with default) | see git log «P-01c» | `swift build` PASS; `swift test --filter "QuestionCheck|PendingQuestion|QuestionGate|TermBank"` **PASS 35/35**; full `swift test` **PASS 874 tests / 134 suites** | P-01d |
| P-01d | Wiring: `App.turnCompleted` → manual/forced turns answered at once (pending text reset); automatic turns → `QuestionGate.submit` (checker built from `modelIDs.groqCheck` + Groq Keychain slots, nil without a Groq key → answered as today, logged `reason=no_key`); `answerTurn` (memory/session/history pass/`AnswerController.handle`) uses `turn.question`; context = session subject + `mergedTerms(profile, session, auto keywords)` capped (auto keywords recomputed in `updateRecognitionPrompt`); `onNoAnswer` cancels the draft; gate reset on Clear, pause, session start and end. `AnswerController.handle`: draft adopted only when `QuestionCheck.draftAdoptable` (raw or clean text of the turn), then `turn.text = turn.question` for glue/begin/follow-up/unclear/match/prompt. `PanelModel.questionCheck` + status fade token (2 s for «Вопрос»/«Не вопрос»). Timeout test made load-robust (mock 2 s, assert < 1.5 s; it was 0.83 s vs 0.8 s under the parallel run) | see git log «P-01d» | `swift build` PASS; full `swift test` **PASS 874 / 134 suites** | P-01e |
| P-01e | Status pill in the overlay (`PanelView.StatusAndAutoBar`): `PanelModel.questionCheck` wins over the old detection pill (after `answerNotice`): «Проверяю…» (amber), «Вопрос» (green), «Жду продолжения» (accent), «Не вопрос» (neutral); `L(…)` strings + en.lproj («Жду продолжения», «Не вопрос» new; «Проверяю…», «Вопрос» existed); opacity fade, no animation with Reduce Motion. `UISnapshots`: `panel-check-*` dark, `-light`, `-narrow`, `-en`; profile tab `profile-terms` (example `terms.md`). Selected PNGs in `docs/design/copilot-32/` | see git log «P-01e» | `swift build` PASS; `scripts/check-localization.sh` PASS (1015 keys, 0 missing); `.build/debug/InterviewCopilot --ui-snapshots` 164/164 PNG (scratch `INTERVIEWCOPILOT_HOME`); full `swift test` PASS 874 (run 1 had the known wall-clock flake in `TurnRedecodeTests` «A pass over the budget…», PASS alone and on rerun) | P-01f |
| P-01f | `evals/question-check/cases.jsonl` (41 synthetic ru/uk/en cases: questions, short, quiet-style, exam topics, misheard terms incl. «свадочинство» → «судочинство», lead-in + continuation, answered continuation, fragments, junk, sound words, subtitle credits, small talk, monologue); `QuestionCheckEval` (load, summary: question rate, junk rejected, terms kept, fail-open, p50/p90; pass ≥ 98 %) + tests; `copilot-eval question-check [--model] [--verbose] [--cases]` (key from `GROQ_API_KEY` only, never printed); `evals/README.md` section | see git log «P-01f» | `swift build` PASS; `swift test` PASS 876 / 135 suites; `swift run copilot-eval question-check` → **NOT RUN** «set GROQ_API_KEY» (no Groq key in this environment; the unsigned CLI does not read the Keychain) — per-model numbers NOT RUN for `llama-3.1-8b-instant` and `openai/gpt-oss-20b` | P-02 (after AC-02 live run by the owner) |

### P-01 acceptance evidence
- **AC-01 (check logic): PASS** — `QuestionCheckTests.swift` (suites `QuestionCheckParseTests`, `PendingQuestionTextTests`, `QuestionCheckerTests`, `QuestionGateTests`): parsing; fail-open on HTTP 500 / 429 (+ skip for the retry window) / timeout (returns within budget with a hung transport) / garbage / no key; pending 90 s / 600 chars / clear; fragment + continuation → exactly one answer with `clean` as heading; manual + forced bypass; draft adoptable only for raw or clean text of the turn and only on the delivered (question / fail-open) path. Red before (P-01a, compile failure), green after (P-01c).
- **AC-02 (live eval): NOT RUN** — no Groq key available to the CLI. Owner command (uses free quota, ~41 requests per model):
  `GROQ_API_KEY=… swift run -c release copilot-eval question-check --model llama-3.1-8b-instant` and `… --model openai/gpt-oss-20b`.
  Model choice stays the default `llama-3.1-8b-instant` (`ModelIDs.groqCheck`) until the numbers exist.
- **AC-03 (UI): PASS** — `UISnapshots` `panel-check-{checking,question,incomplete,not-question}` dark overlay, `-light` (overlay on a light background), `-narrow`, `-en`; `profile-terms`, `wizard-1` (session terms field); copies in `docs/design/copilot-32/`; `scripts/check-localization.sh` PASS.
- **AC-09 (term bank): PASS (unit) / NOT RUN (live)** — `TermBankTests` (terms.md load, session terms after profile terms, de-dup with auto keywords, owner terms in `TermDictionary`, Whisper prompt unchanged) + `QuestionCheckerTests.returnsTheVerdictAndSendsSubjectAndTerms` / `requestRespectsTheTermCap` (subject and terms in the request, 80-term cap). Live case `mis-uk-1` is in the eval — NOT RUN with AC-02.

### Executor decisions (P-01)
- The check calls Groq `chat/completions` directly (non-streaming, JSON mode) with the existing Groq endpoint, auth and Keychain key slots instead of the SSE `ProviderChain`: one short JSON answer, a hard 1.2 s race and a per-checker 429 window are simpler and testable this way; no new provider or dependency (R-05).
- Only the first Groq key is used; a 429 skips the check for the `RetryHint` window (default 10 s if none) instead of rotating keys inside the 1.2 s budget.
- An unanswered continuation (TurnDetector glued onto a fragment that got `incomplete`/`not_question`) is delivered as a new question (`isContinuation = false`, raw text = the whole glued text), so the glue-regeneration path is not taken (R-03 «one answer»).
- On fail-open the raw text of the turn is answered (R-04), the pending text is cleared, no verdict pill.
- A manual/forced turn also clears the pending text (the owner asked for an answer of what was said).
- `incomplete` / `not_question` cancel a started speculative draft (it can never be adopted by a later turn with different text anyway).
- Owner terms go first in `RecognitionVocabulary.keywords` (Deepgram keyterms / Speechmatics vocab, R-18); the Whisper `prompt` is untouched (R-20, P-03).
- The pill lives in the overlay only (there is no answer status in the main window); «light window» evidence = the overlay rendered on a light background, as the COPILOT-26 snapshots do. The narrow overlay truncates the pill text («Жд…») — the same pre-existing behaviour as «Автоответ…», not changed here.
- Gpt-oss models get `reasoning_effort: low`, `include_reasoning: false` and 512 output tokens (reasoning counts against the limit); llama gets 200.

### Next
P-02 (leak diagnosis, standard). Owner action for AC-02: run the two eval commands above with a Groq key (or say to skip); then pick the model.
Classifier draft still uncommitted and untouched. No push.

## P-02 — owner-sound leak in «Звонок» (2026-12-08)

### Diagnosis (R-10)
**Cause (proven reachable from code; the exact symptom call is not in the retained log):** the «Всё сразу» route added in
`a45f63b` (2026-11-22, no spec). In a call session the owner channel (`ownerTranscriber`, mic) checks every final with
the voice print (`setVoiceGate { check(…, ignoringActive: true, allowRouting: false) }`). A cough, sniff or laugh with
≥ 0.5 s of frames above −45 dBFS gets a CAM++ embedding unlike the owner's voice → `StreamingTranscriber` logs
`filtered reason=voice` and emits `.foreignVoice` with Whisper's text for the cough. `ListeningController.handleOwner`
then calls `routeForeignMicQuestion` when the call channel has been silent > 2 s — which is exactly when the owner
coughs during a pause. That function appends a normal transcript line and sends `.speechStarted` + `.final(utterance: 0)`
to `TurnController` → the cough text becomes the interviewer's question and gets an answer.

Evidence:
- Log (`/usr/bin/log show --last 7d --info`, subsystem `com.itmax04.interviewcopilot`, app processes only): 13 app runs.
  Only PID 91017 (2026-12-07 23:14) had the owner channel on in a call session (3 `owner_final … redecoded=true` lines,
  the call-mode form); its owner finals were `voice_ok similarity=0.66 / 0.67` → the owner **has a voice print and
  CAM++ loaded**, so the voice check runs on the owner channel. All other `owner_final` lines are `mode=self-test`
  («Микрофон», not the call channel). There are **0** `filtered reason=voice` lines in the 7 days → the call with the
  symptom is older than the retained log or was not a session of these 7 days; the log cannot show it.
- Info-level lines (`capture started`, `filter apps`, `owner channel on/off`) are not persisted, and `transcript_final`
  has no channel marker → the source of each past session is not visible from the log.
- The route is the **only** place where mic audio reaches `onTranscript` in a call session: owner finals that pass the
  voice check go to `OwnerAnswerAssembler` → `onOwnerSaid` (interview memory), never to the turn detector.

Other hypotheses from the intent, checked in code:
- *TurnDetector glues owner-mic finals into the interviewer turn* — no: owner-channel finals never enter
  `onTranscript`; the owner channel feeds `TurnController` only `ownerSpeaking` (it suppresses/ends turns, adds no text).
- *Capture not limited to the call app* — the `.app` filter includes only the app and its helper bundle IDs
  (`AudioSourceResolver.belongsTo`) and ScreenCaptureKit app audio is the app's output, never mic input. Auto with no
  call app running falls back to «Весь системный звук» (still output only). Not a mic path.
- *Call app returns the owner's audio* — cannot be excluded from the log; it would appear as a call-channel
  `transcript_final` at the moment of the cough **without** a `mic_foreign` line (new log line below).

### Fix (R-11)
- `Sources/CopilotCore/Audio/ForeignMicRoute.swift`: `decide(mode:callSpeaking:msSinceCallSpeech:)` — a foreign mic
  voice is a question only in «Весь Mac» (`QuickAudioMode.allSystem`) and only after > 2 s of call silence; in «Звонок»
  (Auto included, `QuickAudioMode.from(.auto) == .call`) it is dropped (`call_mode`). Committed `0efa428`.
- Wiring in `ListeningController.handleOwner` (`.foreignVoice` branch) + diagnostic line
  `mic_foreign utt= decision=question|drop_call_mode|drop_call_active mode= call_silent_ms= similarity= words=`
  (numbers only). Committed as its own hunk (`P-02c`, see git log); the draft line in the same file stays uncommitted.
- Interviewer speech is not lost: in «Звонок» the interviewer is heard through the call app, which the call channel
  captures unchanged. Executor decision: a room/phone interviewer while «Звонок» is selected is no longer picked up from
  the mic; that case has its own mode «Микрофон / Громкая связь» (COPILOT-27 R-06), and «Весь Mac» keeps the old route.
  Residual risk: in «Весь Mac» a cough in a pause can still become a question (outside R-11; P-04 classifier).

### Checks
- `swift build`: PASS (working tree, includes the uncommitted wiring and the draft).
- `swift test`: 881 tests, 1 issue — the known wall-clock flake `TurnRedecodeTests` «A pass over the budget…»
  (1.106 s vs 1.0 s under the parallel run); `--filter "QuestionRedecoder|TurnRedecode|ForeignMicRoute"` PASS 14/14.
- `swift test --filter ForeignMicRouteTests`: PASS 5/5 (red before: the type did not exist).
- Committed tree `0efa428` without the draft and without the wiring (detached worktree): `swift build` PASS, `swift test` **PASS 880 tests / 135 suites**.
- Committed tree `3b17b41` (with the wiring, without the draft; detached worktree): `swift build` PASS, `swift test` **PASS 880 tests / 135 suites**.
- Live check (cough in a pause of a «Звонок» call → no question): **NOT RUN** — needs the owner's call.

### What the owner records on the next call
In «Звонок», cough and sniff during the interviewer's pauses, then (numbers only):
`/usr/bin/log show --last 1h --info --predicate 'subsystem == "com.itmax04.interviewcopilot"' | grep -E "mic_foreign|filtered reason=voice|turn_end|transcript_final"`.
Expected: `mic_foreign … decision=drop_call_mode` at each cough, no `turn_end` right after it. A call-channel
`transcript_final` at a cough with no `mic_foreign` line would point to the call app returning the owner's audio.

### Executor decisions (P-02)
- Wiring commit (decision relayed by the parent session, option A): only the `.foreignVoice` / `mic_foreign` hunk of
  `ListeningController.swift` was staged with `git apply --cached`; the draft line `config.filterVocalNoise = true`
  stays uncommitted in the working tree. Checked before commit: the staged diff holds only that hunk, `git diff` still
  shows the draft line, the hunk references no draft symbols.
- In «Звонок» (Auto included) a foreign mic voice is dropped, not shown as a grey line: it is logged as `mic_foreign`.

### Next
P-03 (bench + term-prompt measurement, standard),
which needs **H-02** (downloads/recordings approval) first. No push.
