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
