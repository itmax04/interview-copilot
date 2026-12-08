# COPILOT-32: Handoff

ID: COPILOT-32-handoff · Branch: `feat/copilot-32-non-speech-filter` · Status: **PR open: https://github.com/itmax04/interview-copilot/pull/13 — merge is the owner's decision** — P-08 (R-22, 4 s auto-answer) live call PID 22089 audited 2026-12-08: owner passed, 0 key presses; full checks PASS on `ecb8b16`, signed app on the Desktop. Earlier history below.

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

## P-03 — bench and term-prompt measurement (2026-12-08)

| Step | Done | Commit | Checks | Next |
|---|---|---|---|---|
| P-03a | R-12: opt-in «Сохранять и отброшенный шум (для настройки фильтра)» (`AppSettings.saveDiscardedAudio`, off by default, under «Сохранять аудио вопросов на этом Mac»). `StreamingTranscriber.setDiscardedAudioSink` gets `DiscardedAudio` (utterance, reason, samples) at `filtered reason=vad / hallucination / no_speech / empty / voice`; `reportJunkFinal` for finals dropped by the language filter (`reason=lang`). `ListeningController` saves via `QuestionAudioStore.saveDiscarded` → `<session start>-d<utt>.wav` + `DiscardedSidecar` (`kind, reason, durationSeconds, sampleRate, dBFS, sileroMax`, optional `classifierLabels` for P-04; no text) in the same folder (same retention, «Удалить сохранённое аудио», 600/700). `stt-bakeoff.py collect` skips `-d` clips | `58a3f70` | `swift build` PASS; `--filter "DiscardedAudioTests\|QuestionAudioStoreTests"` PASS 11/11; `check-localization.sh` PASS (1017 keys, 0 missing) | P-03b |
| P-03b | R-13: `copilot-eval noise-bench` (`Sources/copilot-eval/NoiseBenchRunner.swift`, core `NoiseBench` in `Sources/CopilotCore/STT/NoiseBench.swift`), manifest `evals/noise-bench/cases.json` (38 synthetic cases), fixtures by `scripts/replay-vocal-noise.sh --fixtures` into git-ignored `evals/audio/noise-bench/`. R-20: `RecognitionVocabulary.prompt(ownerTerms:)` (default empty → prompt unchanged; the app does not pass it), `stt-prompt` policies `terms` / `terms-guarded` + `owner_intrusions`, synthetic `ownerTerms` in `evals/stt-prompt/cases.json` | `ad77b7b` | `--filter "NoiseBenchTests\|OwnerTermPromptTests\|TermBankTests"` PASS 18/18; bench and stt-prompt runs below | P-03c |

### Bench method (R-13)
- Path: `StreamingTranscriber` with a fresh `Config` (classifier draft off — default `false`), call-channel VAD (pre-roll 0.45 s,
  hangover 460 ms), Silero `accepts(cloudSTT: true)` with session level −27 dBFS, partial check `isSpeech`; partials on
  Parakeet (local, as in the app); finals through `GroqWhisperRecognizer` whose HTTP transport decodes the posted WAV with
  local `ggml-large-v3-q5_0.bin` with the posted prompt and language and answers `verbose_json` (`avg_logprob` = ln of the
  average token probability, `no_speech_prob`). Real-time 20 ms frames. Language set per case (owner setting «Авто» not
  simulated); the language text filter and the turn detector are not in the path — a case's finals joined = the turn.
- Fixtures: ESC-50 `1-19111-A-24`, `1-19118-A-24` (coughing), `1-1791-A-26`, `1-30039-A-26` (laughing), `1-18631-A-23`,
  `1-30709-A-23` (breathing) from commit `33c8ce9…` (H-02); SHA256 pinned in the manifest on the first download
  (trust-on-first-use at a pinned commit), checked on every run, downloaded into a fresh temporary folder first. `say`
  questions: ru Milena, uk Lesya, en Samantha. ESC-50 is CC BY-NC — local use only, not in Git.
- Metrics: noise → text = noise-only cases with a partial / a final (+ counts), glued words in mixes (words not in the
  question), cloud calls on noise; questions lost (< 50 % reference words) / damaged (extra or missing words).

### AC-05 baseline (policy `current` = today's prompt: bank + subject), synthetic, 38 cases
`noise→text: partial 2/12 cases (2 partials), final 2/12 cases (2 finals), glued into a question 1/8 (1 words), cloud calls on noise 14 | questions: lost 0/26, damaged 1/26 | cloud calls total 40`
- Noise finals: both breathing clips at native level → «Звук виховування.» (2 cloud calls each: low-confidence retry).
  Coughs and laughter at both levels were discarded (each still cost 1 cloud call; −52 dBFS cough: 0).
- Damaged: `m-uk-q3-…-under` (laughter under «Розкажіть про принцип змагальності сторін.») → «змагайності» — a misheard
  term, counted as glued (1 word).
- Quiet questions (−40 dBFS, incl. «Почему?», «А чому?», «Що далі?»): all kept, 0 lost.
- Local part: **NOT RUN** — no owner recordings yet (R-12 recording just added; `--local <dir>`).

### AC-10 — owner terms in the Whisper prompt (R-20)
- `stt-prompt` (19 cases × clean/noisy, local large-v3):
  `bank` WER 8.3 % bank_intrusions 0 owner_intrusions 0 decoy_words 0 term_hits 44/54;
  `terms` WER 9.1 % bank_intrusions 0 **owner_intrusions 1 decoy_words 1** term_hits 42/54;
  `terms-guarded` WER 9.5 % 0 / 0 / 0, 41/54; `guarded` 9.9 % 0/0/0 41/54; `none` 10.7 % 40/54; `context` 12.7 % 40/54.
- Noise bench `terms`: `noise→text: partial 2/12, final 2/12 (2 finals), glued 0/8 (0 words), cloud calls on noise 14 | questions: lost 0/26, damaged 0/26 | cloud total 40` — no growth (the term fixed «змагальності»).
- **Decision: terms stay out of the Whisper prompt** (today's prompt kept): `terms` grew owner-term intrusions 0 → 1 and
  decoy words 0 → 1 against the current policy and had a higher WER with fewer term hits; R-20 adopts only with no
  growth. Owner terms keep working in the question check (P-01). No app code change: the app never passes `ownerTerms`.

### Executor decisions (P-03)
- Groq is simulated by local whisper-large-v3 (same model family as Groq `whisper-large-v3`, q5_0): no key and no network
  in this environment, and the prompt still reaches the decoder. Absolute numbers may differ from live Groq; the
  policy comparison uses the same decoder on both sides.
- Discarded segments keep the classifier labels field optional (`classifierLabels`), filled from P-04; the draft
  `reason=vocal_noise` discard does not record audio yet (draft code, P-04).
- «Junk finals» saved = finals dropped by the language filter (`reason=lang`); turns rejected by the question check
  (`not_question`) are not recorded (their audio is the turn's, owned by the question-audio path).
- `scripts/replay-vocal-noise.sh` now builds the bench fixtures; `--replay-test` still runs the P-04 draft
  `VocalNoiseReplayTests` (uncommitted) with the old `question.wav` / `followup.wav` at −28 dB (needs ffmpeg).

### Checks (P-03)
- Committed tree `ad77b7b` (without the classifier draft; detached worktree): `swift build` PASS, `swift test` **PASS 893 tests / 138 suites**.
- `scripts/check-localization.sh` PASS (1017 keys, 0 missing).
- `swift run -c release copilot-eval noise-bench` (`--policy current`, `--policy terms`): PASS, numbers above; local part NOT RUN.
- `swift run -c release copilot-eval stt-prompt`: PASS (exit 0), numbers above.
- Live call with the new setting: NOT RUN (owner).

### Next
P-04 — window-trimming classifier (R-14, R-15; AC-06), standard: compare against the AC-05 baseline above
(`copilot-eval noise-bench`, target: breathing finals 2/12 → lower, lost 0/26 stays 0). Owner action: turn on
«Сохранять и отброшенный шум (для настройки фильтра)» on the next calls, then `copilot-eval noise-bench --local
~/Library/Application\ Support/InterviewCopilot/question-audio` gives the local numbers. AC-02 live eval still the owner's. No push.

## P-04 — window-trimming classifier (2026-12-08)

| Step | Done | Commit | Checks | Next |
|---|---|---|---|---|
| P-04a | Tests: `VocalSoundTrimTests` (pure rule: labels, drop, edge cuts, cough inside / laughter under the question kept, `QuestionAudioRange.trim`) + `VocalSoundTranscriberTests` (injected classifier: all-nonverbal dropped before any decode with `reason=nonverbal` + labels; cough before a question cut from the final; off = no classifier call); draft `VocalNoiseReplayTests` kept (fixture-gated) | `59ef890` | written first; PASS after P-04c | P-04b |
| P-04b | `VocalSoundClassifier.swift` reworked from the whole-segment draft: `VocalSound.windows` (SoundAnalysis `version1`, 0.5 s windows, 0.25 s hop, padded last window) + pure `VocalSound.trim(_:windows:)` | `ebd4660` | `swift build` PASS | P-04c |
| P-04c | Wiring: `StreamingTranscriber` trims before the partial decode (all-nonverbal → no partial) and before the final (enhancer, Silero gate, cloud); `filtered reason=nonverbal … labels=` + discarded audio with `classifierLabels` (sidecar); `vocal_trim … removed_ms=` log; trimmed phrase stored in `QuestionAudioRange` so the turn redecode joins trimmed audio; `setVocalClassifier` for tests; `ListeningController` `config.filterVocalNoise = true`; `copilot-eval noise-bench --classifier off|on` | `713a5d4` | see Checks (P-04) | P-04d |

### Rule (R-14) and why it is narrower than the spec text
- Window label: `speech` if speech ≥ 0.5 and ≥ the strongest nonverbal class; `nonverbal` if a nonverbal class (cough, sneeze,
  sniff, breathing, gasp, sigh, hiccup, snoring, laughter family) ≥ 0.4 and > speech; else `other`.
- Drop the segment (`filtered reason=nonverbal`) when no window is `speech` and nonverbal windows ≥ other windows (or < 0.2 s
  left after cutting).
- Cut nonverbal windows only **outside the voiced span** (first … last window with speech ≥ 0.3); nothing inside it is
  cut. First bench run cut nonverbal windows anywhere not covered by a speech window: laughter under
  «Розкажіть про принцип змагальності сторін.» won windows whose speech score was 0.33–0.51, words were cut and the question
  was **lost** (recall 0.20; lost 1/26). R-15 forbids that, so mid-question cuts are dropped — a cough inside a question
  stays (as in the baseline). No loudness threshold was added or raised.
- Partials use the same `VocalSound.trim` on every partial window (no per-utterance cache).

### AC-06 — classifier on vs off (same build, synthetic, 38 cases, policy `current`)
| | noise→text partial | noise→text final | glued | cloud calls on noise | lost | damaged | cloud total |
|---|---|---|---|---|---|---|---|
| off (AC-05 baseline, re-run) | 2/12 (2) | 2/12 (2) | 1/8 (1 word) | 14 | 0/26 | 1/26 | 40 |
| on (R-14) | 1/12 (1) | **0/12** | 1/8 (1 word) | **3** | **0/26** | 1/26 | 29 |
- Breathing finals («Звук виховування.» on both breathing clips) gone: both segments dropped as nonverbal before the cloud.
- Cloud calls saved: 11 of 14 on noise (all 4 cough cases, all 4 breathing cases → 0; laughter 4 → 3 — three laughter
  segments still reach Groq and are discarded there as before). Question cases: 26 cloud calls in both runs.
- Left: one grey partial on `n-breathing-1-18631-A-23` (native level) — an early partial window labelled `other` before the
  breathing majority built up; the same damaged case as the baseline (`m-uk-q3-…-under`, «змагайності», 1 word).
- First (rejected) rule for the record: partial 1/12, final 1/12 (laughter −12 dB), cloud on noise 4, **lost 1/26**.
- Local part: NOT RUN (no owner recordings yet).

### Executor decisions (P-04)
- The draft's speech-gate bypass (`vocalSound == .speech` → no session level, no quiet-short check) removed: it relaxed
  existing gates, which R-14 does not ask for; the classifier only cuts or drops.
- Windows without a voice inside the voiced span are kept (R-15 over noise removal).
- Classifier runs on the call channel and the microphone channel alike (one `Config` in `ListeningController`).

### Checks (P-04)
- `swift build` PASS. `swift test --no-parallel` **PASS 908 tests / 141 suites**. Parallel `swift test`: 1–2 wall-clock
  failures in untouched suites (`TurnRedecodeTests` budget 1.14 s > 1.0 s; `QuestionCheckerTests`), PASS alone — known load flakes.
- `swift run -c release copilot-eval noise-bench --classifier on|off`: PASS (exit 0), numbers above.
- `scripts/replay-vocal-noise.sh --replay-test`: NOT RUN (needs ffmpeg, not installed here).
- Live call: NOT RUN (owner, H-03).

### Next
P-05 — Parakeet agreement (R-16), standard: candidate rule on the bench with `--classifier on`; adopt only with no loss of
quiet ru/uk questions. No push.

## P-05 — Parakeet agreement (R-16, 2026-12-08)

| Step | Done | Commit | Checks | Next |
|---|---|---|---|---|
| P-05a | `ParakeetAgreement` (pure rule: cloud final of ≥ 2 words while local hears 0 words or 1 word of ≤ 3 letters = hallucination; one-word cloud finals such as «Почему?» never checked) + `StreamingTranscriber.Config.parakeetAgreement` (default **false**): after the existing hallucination / no_speech guards, a cloud final of ≥ 2 words gets a local pass on the same (trimmed, enhanced) audio via `recognizer.transcribe(…, prompt: nil, reducedContext: true)` (= Parakeet, the partial path); disagreement → `filtered reason=disagree … local_words= cloud_words= local_ms=` + discarded audio `reason=disagree`; `agreement_ok` log otherwise; fail-open on a local error. Tests `ParakeetAgreementTests` (rule) + `ParakeetAgreementTranscriberTests` (drop, keep, off = no local pass, local final not checked, one-word final skips the pass) | `ede6a55` | `--filter ParakeetAgreement` PASS 8/8 | P-05b |
| P-05b | `copilot-eval noise-bench --agreement off\|on`; `Outcome.discardReasons`; drop count per kind; cost of one local pass per question case (wall ms, process CPU ms) | `0e297ef` | `swift build` PASS | P-05c |
| P-05c | Margin line: question/mix cases where local Parakeet on the case audio hears ≤ 2 words | `8202136` | bench runs below | P-05d |

### AC-06 — R-16 on the bench (same build, synthetic, 38 cases, policy `current`)
| | noise→text partial | noise→text final | glued | cloud calls on noise | lost | damaged | dropped by R-16 |
|---|---|---|---|---|---|---|---|
| classifier on, agreement off (P-04 numbers, re-run) | 1/12 (1) | 0/12 | 1/8 (1 word) | 3 | 0/26 | 1/26 | — |
| classifier on, agreement on | 1/12 (1) | 0/12 | 1/8 (1 word) | 3 | 0/26 | 1/26 | **0** |
| classifier off, agreement on (R-16 alone) | 2/12 (2) | **0/12** | 1/8 (1 word) | 14 | 0/26 | 1/26 | 2 (both breathing clips at native level, «Звук виховування.») |
- R-16 alone catches the two noise finals the classifier also catches; on top of the classifier it drops nothing (no noise
  final is left for it). It saves no cloud call: it runs after Groq.
- Lost/damaged do not go up in any configuration (damaged = the same `m-uk-q3-…-under` «змагайності» as the baseline).
- **Margin** (local Parakeet on the whole case audio; 0 words, or 1 word of ≤ 3 letters, against a cloud phrase = drop):
  `q-ru-q2=1` and `q-ru-q2-quiet=1` («Почему?», safe: one-word cloud finals are not checked), `q-en-q1=1` («Why?», same),
  `q-uk-q1=2`, `q-uk-q1-quiet=2` («А чому?»), `q-uk-q2=2`, `q-uk-q2-quiet=2` («Що далі?»),
  `m-uk-q1-…-19118-A-24-after=2`, `m-ru-q2-…-19118-A-24-after-quiet=1`, and **`m-uk-q1-1-30709-A-23-before-quiet=0`** —
  on quiet «А чому?» after breathing Parakeet hears **no word**. In the pipeline the question survived (its final segment
  differs from the whole mix), but one VAD join of the breathing and the question, or Whisper's «А чому?» against an
  empty Parakeet, would drop a real question.
- **Cost**: one local pass per cloud final of ≥ 2 words, serial after Groq: wall p50 70 ms, p90 81 ms, max 87 ms; process
  CPU p50 40 ms, p90 63 ms, ≈ 20 ms CPU per second of audio (26 phrases, 51.6 s audio; M-series Mac, bench otherwise idle;
  ANE time is not counted as CPU). Adds that much to phrase end → final.

### Decision (R-16): **not adopted — flag stays off in the app**
- The formal bar (lost/damaged not higher) is met, but on the bench R-16 removes **nothing** the classifier leaves
  (0 drops), adds ~70 ms to every multi-word cloud final, and its margin on quiet uk questions is zero (Parakeet hears 0
  words on `m-uk-q1-…-before-quiet`). Owner's trade-off: losing a question is worse than an occasional junk line —
  a rule with no measured gain and a zero margin on the weak case is not worth the risk.
- Kept in code behind `Config.parakeetAgreement = false` (no `ListeningController` change) and in the bench
  (`--agreement on`), so the owner's local recordings (`--local`) can re-measure it; revisit only if local noise finals
  remain after the classifier.

### Executor decisions (P-05)
- «Short word» = at most 3 letters; «phrase» = at least 2 words (letters/digits only; punctuation ignored). One-word
  cloud finals are never checked, which keeps «Почему?» / «Why?» safe by construction.
- The local pass uses the partial path (`reducedContext: true` → Groq recognizer's local fallback = Parakeet in the app),
  without a prompt, and runs only after a cloud final (a local final is never checked against itself).
- Cost measured as a separate Parakeet pass over each question case's audio after the bench (same engine instance),
  not inside the real-time run, so partial traffic does not blur it.

### Checks (P-05)
- `swift run -c release copilot-eval noise-bench --classifier on --agreement off|on`, `--classifier off --agreement on`:
  PASS (exit 0), numbers above. Local part NOT RUN (no owner recordings).
- `swift build` PASS; `swift test --no-parallel` **PASS 916 tests / 143 suites** (no flakes in this run).
- Live call: NOT RUN (owner, H-03).

### Next
P-06 — full checks, independent review (relay-review), signed app on the Desktop, owner retest H-03. No push.

## P-06 — full checks, review, app, H-03 (2026-12-08)

### Checks
- Run 1 on `c51e491` (parallel): 916 tests, **1 known wall-clock flake** `TurnRedecodeTests` «A pass over the budget gives
  nil…» (1.014 s vs 1.0 s budget); pipeline stopped there (EXIT=1). Not a code failure (same flake as COPILOT-31/P-01e).
- Run 2 on `c51e491` (`--no-parallel`): stopped by the executor after the evals stage to apply the review fixes (tests
  and evals had passed; secret-scan/l10n/build not reached).
- Run 3 on `608081a` (`swift test --no-parallel && run-evals && secret-scan && check-localization && build-app`),
  my run: `/private/tmp/claude-501/s/069842155377/scratchpad/pipeline-p06.txt` — **EXIT=0** — evidence of record:
  - tests: 919 tests in 143 suites PASS (`--no-parallel`);
  - evals: all PASS (filter-text 236/236, exam-followup 58/58, turn-manual PASS, bank top1 94.9%, materials AC-05 PASS, memory PASS);
  - secret-scan: exit 0 (script prints no summary line);
  - l10n: 1017 keys, 1024 translations, 0 missing, 0 format mismatches;
  - build-app: `dist/InterviewCopilot.app` built, Authority=InterviewCopilot.
- Extra run: the earlier scratchpad log `/private/tmp/claude-501/s/763059578883/scratchpad/pipeline3.txt` (same command on `608081a`) also ends `EXIT=0`, 919 tests PASS (verified by file read).
- Desktop copy: app not running (`pgrep -x InterviewCopilot` empty) → `~/Desktop/InterviewCopilot.app` replaced via `ditto --noextattr --noqtn`; `codesign --verify --deep --strict` PASS.
- `swift test --filter "ForeignMicRoute|VocalSound|QuestionGate|QuestionCheck"`: PASS 48 after the fixes (new tests red
  before the fixes).
- `swift run -c release copilot-eval noise-bench --classifier on` on the fix: partial 1/12, final 0/12, glued 1/8,
  cloud on noise 3, lost 0/26, damaged 1/26 — identical to P-04 (AC-06 holds).

### Independent review (relay-review, standard tier: Sonnet medium, fresh general-purpose subagent, 17 calls)
Verdict: **approve with fixes**. No critical findings.
| # | Finding | Action |
|---|---|---|
| 1 | All-nonverbal drop ignored voiced windows: a question spoken while laughing could be dropped whole | **Fixed** `608081a`: any window with speech ≥ 0.4 (`dropGuardThreshold`) blocks the whole drop. First try (speech ≥ 0.3) brought noise back (final 0→2, partial 1→5, cloud 3→10): bench cough windows reach 0.38, breathing 0.34, words under laughter 0.42–0.50 |
| 2 | Fail-open answered only the newest turn and cleared the pending lead-in / superseded turn | **Fixed**: fail-open answers `pending + new text` (not for a continuation of an answered question) |
| 3 | `incomplete`/`not_question` never re-checked: a complete question judged `incomplete` waits for the next turn | **Open — owner question at H-03** (spec R-02 says incomplete starts nothing; the answer key recovers it). Option: after ~6 s of interviewer silence answer the pending `incomplete` text fail-open |
| 4 | Auto with no call app captures the whole Mac but routed foreign mic speech as «Звонок» | **Fixed**: `ForeignMicRoute.mode(setting:resolved:)` — resolved `.allSystem` → «Весь Mac» route |
| 5 | `onNoAnswer` may cancel the next turn's speculative draft | Left: costs latency only |
| 6 | Manual/forced turn clears pending text the turn may not include | Left: rare (forced repeat answers the last final, which is the pending fragment) |
| 7 | Race timer task not cancelled | Left: harmless |
| 8 | Classifier runs on every partial | Left: measured cost not an issue in the bench; watch on live call |
| 9 | Profile keywords (résumé/job/stories) now sent to Groq as the check's term list | Noted: same data already goes to the answer model; owner informed |
| 10 | `noise-bench --verbose` prints recognised text to stdout | Left: opt-in dev CLI on the owner's Mac, not a log |
| 11 | `answered` map grows per session | Left: negligible |
Unchecked by the reviewer: TermBank/ProfileStore decode, discarded-audio store internals, bench scoring, tests.

### H-03 — проверка владельцем (живой звонок)
Перед звонком: «Настройки → Приватность» — включить «Сохранять аудио вопросов на этом Mac» и «Сохранять и отброшенный
шум (для настройки фильтра)». Режим источника — «Звонок».
1. Кашель, вздох, «ага», смех, обрывки фраз → плашка «Проверяю…», затем «Не вопрос» или «Жду продолжения»; подсказка не
   начинается.
2. Вопрос, начатый и законченный через паузу, → одна подсказка; заголовок — чистый вопрос без «э-э» и мусора, термины
   из «Термины» исправлены (например, «судочинство»).
3. Свой кашель/шмыганье в паузе собеседника в режиме «Звонок» → **не** появляется как вопрос.
4. Дыхание в тишине → нет серой строки распознавания.
5. Тихий короткий вопрос («А чому?», «Почему?») и вопрос под смех → отвечены.
6. Если вопрос завис на «Жду продолжения» — нажать клавишу ответа и сказать мне (вопрос ревью #3: отвечать ли
   автоматически через ~6 с тишины).
Ещё не сделано владельцем: AC-02 — `GROQ_API_KEY=… swift run -c release copilot-eval question-check --model
llama-3.1-8b-instant` и `… --model openai/gpt-oss-20b` (выбор модели проверки); по желанию `brew install ffmpeg` для
`scripts/replay-vocal-noise.sh --replay-test`.

### AC status
| AC | Status | Evidence |
|---|---|---|
| AC-01 | PASS | QuestionCheckTests (+ fail-open with pending, P-06) |
| AC-02 | NOT RUN | no Groq key for the CLI; owner command above |
| AC-03 | PASS | UISnapshots `panel-check-*`, l10n PASS (P-01e) |
| AC-04 | PASS (code) / live NOT RUN | P-02 diagnosis + ForeignMicRouteTests (+ Auto resolved, P-06) |
| AC-05 | PASS (synthetic) / local NOT RUN | P-03 baseline |
| AC-06 | PASS | P-04 numbers, unchanged after P-06 fix |
| AC-07 | PASS | latest on `ecb8b16` (P-08e): EXIT=0, 939 tests, evals, l10n 0 missing, build; Desktop copy + codesign PASS |
| AC-08 | PASS (owner) | live call PID 22089 on the P-08 build: 0 key presses, 12 hints from 12 answered turns, the 2-word `not_question` not answered; owner: «замечаний больше не заметил» (see «P-08 live call audit») |
| AC-11 | PASS (unit + live) | P-07 tests; live: 1 `incomplete` → `auto_after_wait` ms=4000 (4 s after R-22(d)) |
| AC-12 | PASS (unit + live) / Groq eval NOT RUN | P-08 tests; live: 0 manual turns, long `not_question` auto-answered, 2-word turn reached the check; `copilot-eval question-check` needs the owner's key |
| AC-09 | PASS (unit) / live NOT RUN | P-01 |
| AC-10 | PASS | P-03 (terms stay out of the Whisper prompt) |

### Next
Owner H-03 retest (checklist above) on the Desktop app. Open owner items: review #3 (auto-answer a stuck `incomplete`
after ~6 s), profile keywords sent to Groq, AC-02 Groq eval commands, optional ffmpeg. No push.

### Desktop copy re-check (parent session, after `32565a9`)
- `codesign --verify --deep --strict ~/Desktop/InterviewCopilot.app` later reports «resource fork, Finder information, or
  similar detritus not allowed»: iCloud File Provider re-added `com.apple.FinderInfo` / `com.apple.fileprovider.fpfs#P`
  on the bundle and both frameworks (Desktop is iCloud-synced); `xattr -cr` does not remove them (re-applied at once).
  Same as COPILOT-31. The Desktop executable is byte-identical to `dist/` (`cmp`), and `dist/InterviewCopilot.app`
  passes strict verification. AC-07 stays PASS (verified right after the copy); the metadata is iCloud's, not the build's.

## H-03 retest 1 audit (PID 29093, Desktop app on `608081a`, 2026-12-08 18:36:27–18:39:20, numbers only)
Owner: «проверка пройдена… модель справилась почти идеально».
- Turns: 9 `turn_end` (8 turns + 1 glued continuation of turn 3), 9 hints (`first_token`), 9 question audio files saved.
- **Question check: 0/9 ran.** All 9 `question_check … verdict=fail_open reason=http` in 48–73 ms. Cause: Groq shut down
  `llama-3.1-8b-instant` on 2026-08-16 (console.groq.com/docs/deprecations; replacement `openai/gpt-oss-20b`). Whisper
  and the hint model on the same Groq key worked, so not the key. Fail-open did its job: every turn was answered as
  before, but no verdict pill and no clean heading/term correction were exercised live → R-01…R-07/R-19 live NOT RUN.
- Noise: 13 segments filtered (12 `hallucination` after Groq, 1 `nonverbal` cough+hiccup before the cloud); 13
  discarded clips saved with numbers-only sidecars (R-12 works live). 3 `vocal_trim` (cough/hiccup/snoring cut at the
  edges of question segments, R-14 live). 0 `mic_foreign` events (no owner sound routed as a question, R-11).
- Fix `99b2acb`: default `groqCheck` = `openai/gpt-oss-20b`; a saved `llama-3.1-8b-instant` decodes to the default;
  `question_check_http status=<n>` logged (number only). Tests: `QuestionCheckModelTests` red before, 43 PASS after.
- Risk: gpt-oss-20b latency vs the 1.2 s budget is unmeasured (AC-02 NOT RUN); over budget → `reason=timeout`, still
  fail-open. Owner: `GROQ_API_KEY=… swift run -c release copilot-eval question-check --model openai/gpt-oss-20b`.

## H-03 retest 2 audit (PID 31191, same old Desktop build `608081a`, 2026-12-08 18:46:34–18:49:26, numbers only)
- Still the old build: 17/17 `question_check … fail_open reason=http` (47–202 ms, `llama-3.1-8b-instant`) — expected;
  the fix `99b2acb` is not on the Desktop yet.
- 9 turns, 17 `turn_end` (8 glued continuations: turns 1×2, 2, 3, 5, 7, 8, 9), 16 hint starts (`first_token`); the
  glue of turn 2 started no new hint (turn 2 itself was answered — not a lost question). Fragmented questions
  regenerating the hint is exactly what the `incomplete` verdict should absorb once the check runs.
- Noise: 7 filtered (6 `hallucination`, 1 `vad`; labels breathing / cough+hiccup+sneeze), 7 discarded clips saved;
  6 `vocal_trim` (breathing/snoring/cough/hiccup cut at edges); 0 `mic_foreign`.

### Next
Full checks on `99b2acb` (`swift test --no-parallel && scripts/run-evals.sh && scripts/secret-scan.sh &&
scripts/check-localization.sh && scripts/build-app.sh`), Desktop copy (app not running) + codesign, then owner retest 2:
the pill must now show «Проверяю…» → «Вопрос»/«Не вопрос»/«Жду продолжения»; check `question_check` verdicts and `ms`
in the log. No push.

## Retest 3 build (HEAD `4609d7f`, fix `99b2acb`, 2026-12-08)
- Checks on HEAD (`swift test --no-parallel && scripts/run-evals.sh && scripts/secret-scan.sh && scripts/check-localization.sh && scripts/build-app.sh`, EXIT=0, log `/private/tmp/claude-501/s/969470432897/scratchpad/checks-retest3.txt`):
  - `swift test --no-parallel`: 921 tests in 144 suites PASS (no flake this run; no rerun needed).
  - evals: turn 36/42/21 cases PASS; bank PASS; filter-text 236/236; exam-followup 58/58; memory PASS; materials PASS.
  - secret-scan: exit 0 (no output lines; part of the && chain).
  - check-localization: 1017 keys, 1024 translations, 0 missing, 0 format mismatches.
  - build-app: OK, `dist/InterviewCopilot.app`.
- Desktop: app was not running (`pgrep -x InterviewCopilot` exit 1). Replaced `~/Desktop/InterviewCopilot.app` from `dist/` (ditto --noextattr --noqtn); `codesign --verify --deep --strict` exit 0; `cmp` of the executable against `dist/` identical.
- Not verified here: gpt-oss-20b latency vs the 1.2 s budget (AC-02 NOT RUN); live question check (retest 3 by the owner).
- Next: owner retest 3 (pill «Проверяю…» → verdict, one hint per split question, clean heading); owner runs `GROQ_API_KEY=… swift run -c release copilot-eval question-check --model openai/gpt-oss-20b`. No push.

## H-03 retest 3 audit (PID 37888, Desktop build `4609d7f`, 2026-12-08 19:10:53–19:14:29, numbers only)
- **Question check ran live: 17/17 verdicts, 0 fail-open** (`openai/gpt-oss-20b`): 12 `question`, 3 `incomplete`,
  2 `not_question`. Latency 137–592 ms, p50 386 ms, p90 ≈ 553 ms (R-06 targets p50 ≤ 400, p90 ≤ 800, budget 1.2 s: met).
- Turns: 10 turns, 18 `turn_end` (8 glued continuations, 1 forced), 13 hint starts. Glues absorbed without a new hint:
  turn 4 (continuation `incomplete`), turn 8 (continuation `not_question`); turn 8 fragment `incomplete` → continuation
  `question` = one hint. Retest 2 (no check): 8 glues → 7 extra hint starts; here 8 glues → 4.
- Turn 2 `incomplete` was followed by forced turn 3 (answer key) — likely the owner answering a question held on
  «Жду продолжения» (review #3); owner to confirm.
- Noise: 30 filtered (29 `hallucination` after Groq, 1 `nonverbal`), 30 discarded clips saved; 4 `vocal_trim`
  (breathing, cough+breathing, sneeze, snoring+laughter); 0 `mic_foreign`.
- Owner context: the call was made in a café with loud background noise and voices — explains the 30 filtered
  segments; none became a hint.
- Not checked from the log (no text by design): whether clean headings and term corrections were right — owner's view.

### Owner decisions after retest 3 (2026-12-08)
- Turn 2 was a real question stuck on «Жду продолжения» → **implement auto-answer**: an `incomplete` pending text with
  no new interviewer turn for **6 s** is answered fail-open (pending text as the question, log `question_check
  verdict=auto_after_wait`), pill «Жду продолжения» → answer. New task step P-07 (review #3).
- Clean headings and term corrections were right (owner). R-07/R-19 live: PASS by the owner's view.
- Groq spend on café noise: all 30 discarded segments came on the **call** channel; 25/30 at −40…−44 dBFS, 19/30
  shorter than 1.5 s, 54 s of audio in 3.5 min. Options for the owner (no decision yet): measure a local-first gate
  (Parakeet 0 words + quiet + short → skip Groq) on the saved discarded clips and question audio before any change —
  P-05 showed zero margin on quiet uk questions, so a gate is adopted only with lost 0.

## P-07 — auto-answer a stuck `incomplete` after 6 s (R-21, AC-11; owner decision 2026-12-08)

| Step | Done | Commit | Checks | Next |
|---|---|---|---|---|
| P-07a | Failing tests in `QuestionGateTests` (`Tests/CopilotCoreTests/QuestionCheckTests.swift`) with an injected `ManualSleeper`: constant is 6 s; `incomplete` + silence → exactly one answer with the pending text (pill «Вопрос», pending cleared, second fire does nothing); continuation within the wait → one answer; `not_question` never arms; `reset()` cancels; manual turn cancels; turn right at the deadline → one answer | `92d87de` | `swift build --build-tests`: **FAIL** (compile: no `sleep:` init argument, `autoAnswerWait`, `PendingQuestionText.autoAnswerAfter`) — expected red | P-07b |
| P-07b | `PendingQuestionText.autoAnswerAfter = 6`; `QuestionGate(sleep:)` (default `Task.sleep`), `autoAnswerWait` task armed on `incomplete`, guarded by `waitToken`; cancelled by every `submit` (auto, manual, forced), `reset()`; fires once: log `question_check turn=<id> verdict=auto_after_wait reason=- model=- ms=6000 pending_words=<n> clean_words=<n>`, `onStatus(.question)`, `deliver(…, clean: pending text)`. No App change: `onStatus`/`onAnswer` already route to the pill and `answerTurn`; manual turns already call `resetQuestionGate()`. Test sleeper latches the deadline (first run hung: `fire()` came before the wait task started sleeping) | `8b2c440` | `swift test --no-parallel --filter QuestionGateTests` **PASS 15/15** | P-07c |
| P-07c | Spec R-21 / AC-11, plan step 7 (P-07), this section | `9f08b60` | docs only | P-07d |
| P-07d | Full checks on `9f08b60` (code = `8b2c440`): `swift build && swift test --no-parallel && scripts/run-evals.sh && scripts/secret-scan.sh && scripts/check-localization.sh && scripts/build-app.sh` → **PASS**, 928 tests / 144 suites (no flakes this run), evals and secret-scan exit 0 (silent), l10n 1017 keys 0 missing, build `OK dist/InterviewCopilot.app`, `EXIT=0`. App was not running → Desktop copy (`ditto --noextattr --noqtn`) + `codesign --verify --deep --strict` **PASS** | this commit | AC-11 unit: PASS; AC-11 live: NOT RUN (owner's next call) | owner's next call |

### Executor decisions (P-07)
- A continuation of an **already answered** question that gets `incomplete` and then waits 6 s is answered like
  fail-open: the turn stays a continuation with its glue heading (`cleanQuestion` nil), not retitled to the fragment.
  All other cases: `cleanQuestion` = pending text, delivered as a new question.
- The wait counts from the `incomplete` verdict, not from the end of speech; an interviewer still talking for more
  than 6 s without a delivered turn gets the auto-answer, and the later turn glues onto it as a continuation (one
  exchange, rebuilt hint) — the owner's rule «losing a question is worse».
- Default sleeper uses `Task.sleep`; a cancelled wait returns early and the `waitToken` check drops it.

## Data loss found (2026-12-08, parent session) — `swift test` wipes the owner's question audio
- The whole `~/Library/Application Support/InterviewCopilot/question-audio` folder (3 calls of 2026-12-08: question
  turns + discarded clips) disappeared at ~19:31 while no app was running (PID 37888 exited 19:14:42); a test run was
  active (`swiftpm-testing-helper` 19:30:44). Not in the Trash; Time Machine destination not mounted.
- Cause (pre-existing since COPILOT-17 `b8f018a`, 2026-11-23): `SessionController.deleteAll()`
  (`Sources/InterviewCopilot/History/SessionController.swift:20-25`) calls `QuestionAudioStore().deleteAll()` and
  `StoreDirectory.deleteAll(AppPaths.sttBakeoff)` with the **default real directories**. The test
  `SessionLifecycleAuditTests.ownerOnlySessionPersistsUntilDeleted(deleteAll: true)` gives `SessionController` a temp
  `SessionStore`, but the audio and bake-off wipes still hit the owner's real folders. Every `swift test` run deletes
  them (also `stt-bakeoff`).
- Fix needed (next step, before any further `swift test` on this Mac): inject the question-audio and bake-off
  directories into `SessionController` (defaults = `AppPaths`), pass temp dirs in the test, plus a guard test that
  `swift test` never touches `AppPaths` (e.g. set `INTERVIEWCOPILOT_HOME` to a temp dir for the whole test process).
  The bench on owner recordings (option 2) needs new recordings after the fix.

### Data-loss fix (2026-12-08, side session)
- `bede42e` red guard test `AppPathsIsolationTests` (failed: `AppPaths.root` = the real Application Support folder in
  the test process). `d4637da` fix:
  - `SessionController.init(store:questionAudio:sttBakeoff:)` — the folders `deleteAll()` wipes are injected
    (defaults `QuestionAudioStore()` / `AppPaths.sttBakeoff`); `SessionLifecycleAuditTests` passes temp dirs;
    new `deleteAllWipesOnlyInjectedFolders`.
  - Safety net in `AppPaths`: in a test process (`xctest`, `swiftpm-testing-helper`, `*PackageTests`, XCTest env, a
    loaded `.xctest` bundle) and without `INTERVIEWCOPILOT_HOME`, `root` is a per-run temp dir
    (`$TMPDIR/InterviewCopilot-tests-<pid>-<uuid>`); `models` stays the real `models` folder (read-only, tests need it).
- Executor decision: the guard lives in `AppPaths`, not in the test target — Swift Testing has no global setup that
  runs before every test, so setting `INTERVIEWCOPILOT_HOME` from the tests could not be guaranteed to run first.
- Checks on `d4637da`: `swift build` PASS; `swift test --no-parallel` PASS (931 tests, EXIT=0). Canary
  `question-audio/canary.txt` and `stt-bakeoff/canary.txt` created in the real folder before the run — both survived,
  `ls -la` of the real root unchanged; canaries and the two empty folders removed afterwards. Full pipeline (evals,
  secret-scan, l10n, build-app) NOT RUN for this fix.
- Lost data: the 3 owner calls of 2026-12-08 (question turns + discarded clips) are gone; Time Machine not checked
  (destination not mounted). The owner-recording bench needs new recordings.

### Checks after data-loss fix (2026-12-08, side session, HEAD `73c7e45`, code = `d4637da`)
- Canary: `question-audio/canary.txt` created in the real folder (folder did not exist; created) before the run.
- `swift test --no-parallel && scripts/run-evals.sh && scripts/secret-scan.sh && scripts/check-localization.sh &&
  scripts/build-app.sh` → **PASS**, `EXIT=0`: 931 tests / 145 suites passed (no flakes this run, no reruns); evals
  PASS (turn 36/42/21 cases 0 premature 0 missed, bank top1 94.9 %, filter-text 236/236, exam-followup 58/58,
  memory, materials); secret-scan exit 0 (silent); l10n 1017 keys 0 missing 0 format mismatches; build
  `OK dist/InterviewCopilot.app`.
- Canary survived the run; `ls -la` of the real `InterviewCopilot` root unchanged, `sessions` count 59 → 59. Only
  `canary.txt` removed afterwards (the empty `question-audio` folder stays; the app creates it anyway).
- **AC-07:** app was not running (`pgrep -x InterviewCopilot` → none) → `~/Desktop/InterviewCopilot.app` replaced
  (`ditto --noextattr --noqtn`), `codesign --verify --deep --strict` **PASS**, `cmp` of the executable against
  `dist/` **identical**. (iCloud may later add FinderInfo to the Desktop copy — known.)
- Live checks for the owner's next call: AC-11 (stuck «Жду продолжения» answered ~6 s later), pill verdicts and clean
  headings; recording settings «Сохранять аудио вопросов» + «Сохранять и отброшенный шум» on for the bench.

## Live call audit after the data-loss fix (PID 14337, Desktop build `73c7e45`, 2026-12-08 21:31:39–21:35:06, numbers only)
Owner's remark (paraphrased): recognition was almost all right, but answers often did not start by themselves — the
owner had to press the answer key; three questions were judged wrong (two near the start, one later on a security topic).

- **Question check: 11 verdicts, 0 fail-open, 0 timeouts, 0 `incomplete`, 0 `auto_after_wait`** (`openai/gpt-oss-20b`):
  8 `question`, **3 `not_question`**. ms: 158, 220, 297, 344, 442, 499, 504, 527, 536, 544, 608 → p50 499, p90 544
  (nearest rank). The `not_question` ones were the fastest (158 / 220 / 442 ms).
- Turns: 15 `turn_end` = 11 automatic (2 of them glued continuations) + **4 forced by the owner**; 12 hint starts
  (`first_token`); both glues rebuilt the hint (1 `turn_glued rebuild=replaced`).
- Hint LLM: 2 × Groq rate limit on `openai/gpt-oss-120b` (TPM 8000); hints still came (`first_token` 0.5–1.9 s after
  `turn_end`).
- Noise: 23 `filtered` (17 `vad`, 6 `hallucination`), 23 discarded clips saved; 6 `vocal_trim`; 0 `mic_foreign`.
- Recordings saved: 12 question turns + 23 discarded = 35 clips (all `call` channel), folder `question-audio`,
  session prefix `2026-12-08T21-31-33`.

### Every forced (manual) turn
| # | Time | Before it | Check | Gap to the key press | Same speech as before? |
|---|---|---|---|---|---|
| T1 | 21:31:49.9 | first final, **2 words**, arrived 6.8 s after speech end (5.8 s from `speech_gate` to the first Groq STT call) | **none** — the detector never fired: `TurnDetector.minWords = 3` | 10.7 s after speech end, 3.9 s after the final | — |
| T8 | 21:33:35.8 | T7, 6 words | `not_question` 220 ms | 5.5 s after the verdict | yes (same `speech_end_ms`, same words) |
| T11 | 21:34:27.9 | T10, 9 words | `not_question` 442 ms | 4.7 s after the verdict | yes |
| T13 | 21:34:56.6 | T12, 9 words | `not_question` 158 ms | 11.8 s after the verdict | yes |

- **All 3 `not_question` verdicts were real questions** (the owner answered the same text with the key every time):
  3/3 false `not_question`, 0 true ones in this call. P-07 auto-answer does not cover them — it is armed only on
  `incomplete`.
- No check was in flight and nothing timed out before any forced turn.
- Mapping the owner's "three wrong" to turns by time: `not_question` at T7 (+1:51), T10 (+2:43), T12 (+3:05); the
  first-minute miss is T1 (2-word turn, no check). The owner's "two near the start" cannot be told from the log without
  text: the only manual turn in the first 1:50 is T1; the owner to confirm whether the security-topic question is T12.

### Fix options (not implemented; owner decides)
1. **Narrow `not_question` in the check prompt**: only junk, sound words, acknowledgements, small talk, ≤ 3 words without
   a request; any longer addressed utterance is `question` or `incomplete`. Verify on the 3 saved turn clips (T7, T10,
   T12) locally, without committing their text, plus the synthetic `evals/question-check` cases (no regressions).
2. **Safety net**: a `not_question` of ≥ 5 words arms the same 6 s auto-answer as `incomplete` (`auto_after_wait`).
   Alone it is slower than the owner (key presses at 4.7 / 5.5 / 11.8 s) — would have beaten 1 of 3.
3. **Short turns**: let a 2-word final reach the check after the pause (the check decides) instead of `minWords = 3`
   blocking it — covers T1.
4. A different model (`gpt-oss-120b`) — not recommended now: the hint path already hits its TPM limit, and latency is
   fine; the problem is the bias, not speed.
- Recommendation: 1 + 3, with 2 as a fallback if 1 does not reach 3/3 on the saved clips.

## P-08 — fewer lost questions (R-22, AC-12; owner decision 2026-12-08: fix options 1, 3, 2)

| Step | Done | Commit | Checks | Next |
|---|---|---|---|---|
| P-08a | Failing tests: prompt narrows `not_question`; gate auto-answers a `not_question` ≥ 5 words after 6 s and cancels it like P-07; 4-word `not_question` does not arm; `TurnDetector` 2-word final fires with `shortTurnsToCheck`, not without, 1 word / backchannel never; eval dataset has kind `polite` | `c762d3d` | `swift build --build-tests` **FAIL** (compile: no `notQuestionAutoAnswerMinWords`, `shortTurnsToCheck`) — expected red | P-08b |
| P-08b | `QuestionCheck.systemPrompt`: `not_question` only for junk, sound words, ASR artifacts, acknowledgements, call small talk, ≤ 3 words without a request; > 3 words addressed to the candidate is never `not_question`; polite request without «?» is a question. `QuestionGate.notQuestionAutoAnswerMinWords = 5` arms `armAutoAnswer` (same log `auto_after_wait`). `TurnDetector.Config.shortTurnsToCheck` (2-word non-backchannel final fires after `waitMs`); `TurnController.setShortTurnsToCheck`, set by `App` at session start and on every auto turn from `questionChecker() != nil`. 9 synthetic `polite` cases in `evals/question-check/cases.jsonl` (41 → 50) | `a1350d5` | `swift build` PASS; `swift test --no-parallel` **PASS 939 tests / 145 suites**, EXIT=0. Canary `question-audio/canary-p08.txt` in the real folder before the run — survived (70 owner files + canary) | P-08c |
| P-08c | Spec R-22 / AC-12, plan step 8 (P-08) | `27c5edb` | docs only | P-08d |
| P-08d | Owner update 2026-12-08 (via the parent session): «только уменьши автоответ до 4 секунд если тишина» → `PendingQuestionText.autoAnswerAfter = 4` (both `incomplete` and long `not_question`), test `autoAnswerWaitIsFourSeconds`, spec R-22(d)/AC-12, plan. The first full pipeline (6 s code) was stopped before it finished — no result | this commit | `swift test --no-parallel` **PASS 939 tests / 145 suites**, EXIT=0; canary survived (71 files incl. canary) | P-08e |
| P-08e | Full checks on `ecb8b16`: `swift test --no-parallel && scripts/run-evals.sh && scripts/secret-scan.sh && scripts/check-localization.sh && scripts/build-app.sh` | this commit | **PASS**, EXIT=0: 939 tests / 145 suites (no flakes, no reruns), evals and secret-scan exit 0, l10n 1017 keys 0 missing 0 format mismatches, build `OK dist/InterviewCopilot.app`. Canary survived, then removed (70 owner files left). **AC-07:** app not running → Desktop copy (`ditto --noextattr --noqtn`), `codesign --verify --deep --strict` PASS, executable `cmp` identical | owner's next call |

### AC-12 evidence so far
- Unit: PASS (see P-08b).
- Owner clips T7/T10/T12 (session `2026-12-08T21-31-33`): transcribed locally (Whisper large-v3-turbo, `--lang uk`,
  `copilot-eval stt`) into git-ignored `evals/results/p08-owner-clips.jsonl` (text never committed or printed): 7, 10
  and 9 words, none ends with «?» — the failure shape. All 3 are ≥ 5 words, so option 2 auto-answers them after 4 s even
  if the check still says `not_question`. Live Groq verdict: **NOT RUN** (no `GROQ_API_KEY` in this session).
- Synthetic eval: **NOT RUN** (no key). Owner commands:
  `GROQ_API_KEY=… swift run -c release copilot-eval question-check --model openai/gpt-oss-20b`
  and `GROQ_API_KEY=… swift run -c release copilot-eval question-check --model openai/gpt-oss-20b --cases evals/results/p08-owner-clips.jsonl`.

### Executor decisions (P-08)
- The ≥ 5-word rule counts the turn's new text (`newPartText` for a continuation), not the pending text.
- Short turns are enabled only when a Groq checker exists; without a key the 3-word minimum stays (fail-open would
  answer 2-word junk otherwise). Drafts and the manual-mode «?» net keep `minWords = 3`.
- `canary-p08.txt` stays in the real `question-audio` folder until the full pipeline finishes; remove it afterwards.

### Next
Owner's next call, then audit by numbers («проверь последний лог»): auto turns vs forced presses, `not_question`
count, `auto_after_wait` (ms=4000), 2-word turns reaching the check. Owner runs the two Groq evals (AC-12, commands
above). Merge/PR is the owner's decision. No push.

## P-08 live call audit (PID 22089, Desktop build `ecb8b16`, 2026-12-08 22:03:39–22:07:56, numbers only)
Owner's remark (paraphrased): no more misses noticed; junk showed up in the live text but never became an answer.

- **Question check: 15 log lines, 13 verdicts + 2 `auto_after_wait`, 0 fail-open, 0 timeouts** (`openai/gpt-oss-20b`):
  10 `question`, 1 `incomplete`, 2 `not_question`. ms (13 verdicts): p50 499, p90 546 (nearest rank), min 172, max 561.
- **`auto_after_wait`: 2, both ms=4000** — (a) turn 3: glued 2-word continuation of an answered question got
  `incomplete`, answered 4.1 s later with the glue heading (`turn_glued rebuild=replaced`); (b) turn 10: a 17-word
  `not_question` armed the R-22 safety net and was answered 4.1 s later.
- **Turns: 13 `turn_end`, 0 forced, 0 `answer_press`** (owner pressed the key 0 times; previous call: 4); 1 glued
  continuation (turn 3). **Hint starts (`first_token`): 12** = turns 1–11 + the turn-3 rebuild; the only turn without a
  hint is turn 12.
- **2-word turns reaching the check: 1** (turn 12, 2 words) → `not_question`, no hint, no key press in the 19 s left
  before the log ended. `not_question` total 2: turn 10 (auto-answered), turn 12 (not answered, no press).
- Hint LLM: 0 rate limits, 0 `turn_stall`, 0 drafts.
- Noise: 12 `filtered` (8 `vad`, 2 `hallucination`, 2 `nonverbal`); 3 `vocal_trim`; 0 `mic_foreign`.
- Recordings: 25 clips in `question-audio` with prefix `2026-12-08T22-04-08` = 13 question turns (12 turns + 1 glued
  part) + 12 discarded (`d*`), all `call` channel.
- **Owner's claim confirmed by numbers**: junk was filtered before turns (12 `filtered`) and the one short
  `not_question` got no answer; every answer came from a `question` verdict or an auto-answer. Partial text is not
  logged, so «junk in partials» cannot be counted — only that none of it became a turn with a hint. Whether turn 10
  (17 words, `not_question` → auto-answered) was a real question is the owner's: no complaint reported.

### PR (2026-12-08)
Owner approved («да, пушь и открывай PR»): branch pushed, PR https://github.com/itmax04/interview-copilot/pull/13
to `main` (not merged, no auto-merge).

### Next
Owner reviews and merges PR #13 (owner's decision). Owner may still run the
two Groq evals (AC-02/AC-12, commands in «P-08»).

