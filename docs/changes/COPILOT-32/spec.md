# COPILOT-32: Spec — question check, owner-sound leak, noise bench and classifier

ID: COPILOT-32-spec · Status: **approved** (owner, H-01, 2026-12-08) · Date: 2026-12-08 · Intent: [intent.md](intent.md)

Order follows the owner's decision: the question check (R-01…R-09) comes first; the leak (R-10, R-11), the bench
(R-12, R-13), the classifier (R-14, R-15) and the Parakeet agreement check (R-16) follow. «Losing a question is worse
than an occasional junk line» decides every ambiguous case below.

## Requirements

### Question check (ParakeetAI-style)
- **R-01 (Check step):** an automatic interviewer turn delivered by `TurnController` (after redecode, the text that
  today goes to `AnswerController.handle`) first goes through a question check. The check input is the **pending text**
  (R-03) plus the new turn's text, and — when the turn is a glued continuation of an answered question — that answered
  question as read-only context. The check returns exactly one verdict:
  - `question` + `clean` — a clean question text: the interviewer's question as one sentence (or a few), merged from
    the pending phrases, without filler words, sound words, ASR junk and repeated lead-ins; the language of the
    original; terms kept as heard (no translation, no new facts, no answer);
  - `incomplete` — a lead-in or a fragment that is likely to be continued (keep the text, wait);
  - `not_question` — junk, small talk, acknowledgements, the interviewer's own monologue without a request.
- **R-02 (What starts an answer):** only `question` starts an answer. The answer request, the bank/material match, the
  follow-up detection and the history entry use `clean` instead of the raw transcript. `incomplete` and
  `not_question` start nothing: the previous answer, its heading and its version stay as they are, no version is
  cancelled, no draft is adopted.
- **R-03 (Pending text):** text since the last answered question. `incomplete` and `not_question` turns are appended
  (the model, not the code, decides that a `not_question` phrase may still be a lead-in). The pending text is cleared
  when a `question` verdict starts an answer, on Clear/pause (the `generation` bump), and drops phrases older than
  **90 s** or beyond **600 characters** (oldest first). A fragment followed by its continuation produces **one** answer,
  not two (no answer on the fragment, so the glue-regeneration path is not taken).
- **R-04 (Bias to «question»):** the check prompt states that missing a real question is worse than answering junk;
  when in doubt between `question` and anything else it answers `question`. Any failure — network error, HTTP 429,
  timeout (R-06), unparsable output, an empty `clean` — **fails open**: the turn is answered as today on the raw text,
  and the log says why (R-08). A failed check never drops a turn.
- **R-05 (Model and limits):** the check uses Groq with a small fast model, chosen by the executor from the eval
  (R-09) among Groq production models (candidates: `llama-3.1-8b-instant`, `openai/gpt-oss-20b` with
  `reasoning_effort: low`; the choice and numbers go to the handoff). Separate model ID in `AppSettings.ModelIDs`
  (`groqCheck`), existing Groq key slots; no new provider, no new dependency. On 429 the check honours
  `Retry-After`/`RetryHint`: for that window the check is skipped (fail-open, `reason=rate_limited`) instead of
  retrying inside the latency budget. Without a Groq key the check is off and turns are answered as today.
- **R-06 (Latency budget):** the check adds at most **1.2 s** to the turn → answer start; at 1.2 s it is abandoned
  (fail-open, `reason=timeout`). Target p50 ≤ 400 ms, p90 ≤ 800 ms on the eval. Output is limited to a short JSON
  (≤ 200 tokens). The check runs after redecode, so its text is the final one; the speculative draft (`DraftGate`,
  `prefetch`) is adopted only after a `question` verdict and only when the draft text equals `clean` or the raw text
  of the same turn.
- **R-07 (Status pill and heading):** the overlay/panel shows a status pill for the latest automatic turn:
  «Проверяю…» while the check runs → «Вопрос» (answer starts) / «Жду продолжения» (`incomplete`) /
  «Не вопрос» (`not_question`). The pill fades after 2 s for `not_question`, stays while `incomplete` is pending, and
  is replaced by the answer for `question`; fail-open shows no verdict pill. The answer heading is `clean`
  (`AnswerHistory.begin`/`applyGlue` receive `clean`); the raw transcript lines stay in the transcript. Strings are
  single Russian literals through `L(…)` with English translations in `Resources/en.lproj/Localizable.strings`;
  colours via `ICDark` (overlay) and `IC` (window); the fade respects Reduce Motion.
- **R-08 (Log):** `question_check turn=<id> verdict=question|incomplete|not_question|fail_open reason=<-|timeout|rate_limited|http|parse|no_key>
  model=<id> ms=<n> pending_words=<n> clean_words=<n>` (`Log.metrics`). Never the text.
- **R-09 (Scope):** manual turns (answer key, `turn.forced`, `turn.manual`), the owner's voice question
  (`handleOwnerQuestion`), voice input, screenshots and chat bypass the check — the owner asked for an answer. Exam
  mode uses the same check; an exam ticket topic counts as `question`.
- **R-21 (Auto-answer a stuck `incomplete`; owner decision 2026-12-08 after retest 3, review #3):** when the check
  returns `incomplete` and no new interviewer turn reaches the gate for **6 s** (`PendingQuestionText.autoAnswerAfter`),
  the pending text is answered automatically, fail-open: the pending text is the question (`cleanQuestion` = pending
  text; a continuation of an already answered question keeps its glue heading, as in fail-open). The pill goes
  «Жду продолжения» → «Вопрос» → answer. The wait is cancelled by any new turn submitted to the gate, a manual/forced
  turn, Clear/pause/session change (`reset()`) and a `question` verdict; `not_question` never arms it. The same pending
  text is never answered twice. Log: `question_check turn=<id> verdict=auto_after_wait reason=- model=- ms=6000
  pending_words=<n> clean_words=<n>` (numbers only). The draft rule (R-06) is unchanged.

- **R-22 (Fewer lost questions after live call PID 14337; owner decision 2026-12-08, fix options 1, 3, 2):** in the
  live call 3 of 3 `not_question` verdicts were real 6–9-word questions and a 2-word question never reached the check.
  (a) The check prompt narrows `not_question` to junk, sound words, ASR artifacts, acknowledgements, call small talk
  and utterances of 3 words or fewer without a request; an utterance of more than 3 words addressed to the candidate
  is `question` (or `incomplete` if cut off); a polite request without a question mark is a `question`.
  (b) A `not_question` verdict on a turn of ≥ 5 words (`QuestionGate.notQuestionAutoAnswerMinWords`) arms the same
  auto-answer as R-21 (same log `verdict=auto_after_wait`, same cancellation). This amends R-21's «`not_question`
  never arms it» for long turns. (c) With the check on (Groq key and check model set),
  `TurnDetector.Config.shortTurnsToCheck`: a 2-word final that is not backchannel becomes a turn after the normal
  pause and goes to the check; one word stays out; the upstream filler/sound-word filters are unchanged. Without the
  check the 3-word minimum stays.
  (d) Owner decision 2026-12-08 («только уменьши автоответ до 4 секунд если тишина»): the auto-answer wait
  (`PendingQuestionText.autoAnswerAfter`) is **4 s** instead of R-21's 6 s, for both `incomplete` and the long
  `not_question`; the log becomes `verdict=auto_after_wait … ms=4000`.

### Term bank (owner decision, 2026-12-08: «Да, добавить»)
Numbered R-17…R-20 so that R-10…R-16 keep their numbers.
Today there is no owner-curated term list: `RecognitionVocabulary.keywords` extracts terms automatically from cards
(`questions.yaml`), materials and profile texts; `TermDictionary` (`LanguageGate`) is built from the same texts; the
session wizard has a free-text subject (`LiveSessionVocabulary`). The term bank **extends these sources**: no second
vocabulary.
- **R-17 (Profile term bank):** the profile folder gets `terms.md`: one term per line (terms, abbreviations, names;
  optional `term — spelling variants` form). `ProfileStore` loads it into `Profile.terms`; it is the owner's data,
  stored with the profile, never in code or Git. Profile settings let the owner edit it. The session wizard, next to
  the subject, has a field for extra terms for this session (stored with the session config, not written back to the
  profile). New UI strings are single Russian literals via `L(…)` with English translations.
- **R-18 (One merged list):** `RecognitionVocabulary` gets a single term source: profile terms + session terms
  first (owner-curated, in the owner's order), then the existing auto-extracted keywords, de-duplicated
  case-insensitively. `TermDictionary` includes the owner terms too, so English terms from the bank pass the language
  gate.
- **R-19 (Use in the question check, P-01):** the check request (R-01) receives the session subject and the merged
  list (owner terms first, capped at **80 terms / 1200 characters**). The prompt tells the model to correct a
  misheard term in `clean` to the closest bank term when the sound and the context match (example from the
  ParakeetAI video: «свадочинство» → «судочинство»), never to insert a term that was not said, and to treat a fragment
  about a bank topic as `incomplete` rather than `not_question`. The raw transcript is unchanged.
- **R-20 (Whisper prompt only after measurement):** the Whisper prompt (`RecognitionVocabulary.prompt`, limit
  `maxPromptUTF8Bytes` = 420) stays as today until P-03. A selected part of the owner terms enters it only if
  `copilot-eval stt-prompt` shows **no growth** of bank intrusions against the current policy and the noise bench
  shows no growth of noise → text (terms in the prompt make Whisper «hear» them in a cough, COPILOT-31). Otherwise the
  terms are used only by the question check, and the decision with numbers goes to the handoff.
- Answer generation (`PromptBuilder`, materials search) is not changed by the term bank.

### Owner-sound leak in «Звонок» mode
- **R-10 (Leak diagnosis):** the cause of the owner's cough/sniff appearing as the interviewer's question in «Звонок»
  mode is found from logs and code, not guessed: which channel produced the final (`owner_final`, call channel
  finals, `filtered reason=…`, `turn_end`), whether the capture is limited to the call app's process, whether
  `TurnDetector` glues owner-mic finals into the interviewer turn, whether the call app returns the owner's audio.
  The diagnosis with evidence goes to the handoff.
- **R-11 (Leak fix):** the found cause is fixed so that owner-mic audio never becomes interviewer text in «Звонок»
  mode; a regression test reproduces the found path with synthetic events.

### Bench
- **R-12 (Discarded-segment recording):** a local, opt-in setting (off by default, next to «Сохранять аудио вопросов
  на этом Mac») also keeps segments that the pipeline discarded (`filtered reason=…`) and junk finals, with a
  numbers-only sidecar (reason, duration, dBFS, Silero score, classifier labels — no text), same storage folder and
  retention as question audio, never in the repository.
- **R-13 (Bench and metrics):** `copilot-eval noise-bench` replays a labeled set — synthetic (open noise clips +
  `say` questions mixed with noise, downloaded/generated into a git-ignored folder with SHA256 pinned) and local
  (owner recordings outside the repository, path given at run time) — through the real STT path and reports two
  numbers together: **noise → text** (partials, finals, glued into a question, cloud calls spent) and **questions
  lost or damaged** (quiet/short ru/uk questions dropped or with junk words inside). Baseline numbers before P-04.

### Classifier
- **R-14 (Window trimming):** the Apple SoundAnalysis classifier (draft `VocalSoundClassifier.swift`) labels windows;
  nonverbal windows (cough, sneeze, sniff, breathing, laughter family, gasp, sigh, hiccup) are **cut out** of the
  segment audio before recognition instead of deciding for the whole segment. A segment that is all nonverbal is
  dropped (`filtered reason=nonverbal`); a cough next to a question keeps the question and drops the cough.
- **R-15 (No loss):** on the bench R-14 loses **no** question that the baseline keeps, and grey partials use the
  same decision as finals.
- **R-16 (Parakeet agreement, candidate):** local Parakeet hearing almost nothing while Whisper returns a phrase marks
  a hallucination. Adopted only if the bench shows no loss of quiet ru/uk questions; otherwise documented and dropped.

## Acceptance criteria
- **AC-01 (Check logic):** Swift Testing tests (synthetic data, `MockTransport`) show: verdict parsing and fail-open
  on error/429/timeout/garbage (R-04…R-06); pending text accumulation, 90 s / 600-char trimming and clearing (R-03);
  fragment + continuation → exactly one answer with `clean` as heading (R-02, R-07); manual turns bypass (R-09);
  draft adopted only after `question` (R-06). They fail before the change.
- **AC-02 (Check eval):** `copilot-eval question-check` over `evals/question-check/cases.jsonl` (synthetic ru/uk/en:
  junk finals, sound words, lead-in + continuation, small talk, real questions incl. short and quiet-style ones, exam
  topics) runs against live Groq for each candidate model; the handoff has, per model: real questions classified
  `question` (target **100 %**, at least ≥ 98 %), junk classified `not_question`/`incomplete`, `clean` keeping all
  terms, p50/p90 latency. Without a key the eval is NOT RUN, not invented.
- **AC-09 (Term bank):** tests show `terms.md` loading, session terms merged after profile terms, de-duplication with
  the auto keywords, owner terms in `TermDictionary` (R-17, R-18); a synthetic check case with a misheard term
  (e.g. «свадочинство» with «судочинство» in the bank) gets the corrected term in the `clean` heading — unit test with
  `MockTransport` for the request (subject and terms sent, cap respected) and an eval case in `evals/question-check/`
  for the live model (R-19).
- **AC-10 (No intrusion growth):** `copilot-eval stt-prompt` with owner terms in the prompt reports bank intrusions
  ≤ the current policy; the noise bench reports noise → text ≤ baseline. If either grows, the terms stay out of the
  Whisper prompt (R-20) — both outcomes PASS when recorded with numbers.
- **AC-03 (UI):** pill states shown in `UISnapshots` (light/dark window, dark overlay); `scripts/check-localization.sh`
  PASS.
- **AC-04 (Leak):** diagnosis with log/code evidence in the handoff; regression test for the found path (R-11).
- **AC-05 (Bench):** `copilot-eval noise-bench` baseline numbers (both metrics) in the handoff; the local part runs on
  the owner's recordings only if the owner has made them, otherwise NOT RUN.
- **AC-06 (Classifier):** bench numbers after R-14 vs baseline — noise → text lower, questions lost not higher
  (R-15). R-16 decision with numbers.
- **AC-07 (Pipeline):** full checks PASS; signed app rebuilt and copied to the Desktop; `codesign --verify --deep
  --strict` PASS.
- **AC-08 (Owner retest):** the owner's live call — junk and fragments get «Не вопрос»/«Жду продолжения», real
  questions are answered under a clean heading, no own cough as a question in «Звонок» mode — owner's.
- **AC-11 (Auto-answer after 6 s, R-21):** Swift Testing tests with an injected sleeper (no wall-clock wait) show:
  `incomplete` + 6 s with no new turn → exactly one answer with the pending text; a continuation within 6 s cancels
  it (one answer); `not_question` never auto-answers; `reset()` and a manual turn cancel it; a turn arriving right at
  the deadline gives one answer. They fail before the change. Live: owner's next call (a lead-in left hanging is
  answered about 6 s later; a continuation within 6 s still gives one answer).

- **AC-12 (R-22):** Swift Testing tests: the prompt carries the narrowed `not_question` rule; a `not_question` on
  ≥ 5 words is auto-answered once after the 4 s wait (`autoAnswerAfter == 4`, injected sleeper) and is cancelled by a new turn, `reset()` and a
  manual turn; a 4-word `not_question` does not arm; with `shortTurnsToCheck` a 2-word final fires after the pause,
  without it it does not, one word and backchannel never fire. They fail before the change. Live eval
  (`copilot-eval question-check`, needs `GROQ_API_KEY`): no regression on `evals/question-check` and the new `polite`
  cases are `question`; the owner's saved turns T7/T10/T12 (session `2026-12-08T21-31-33`, transcribed locally into the
  git-ignored `evals/results/`, text never committed) are `question` — 3/3 is the target, counts only. Live: the
  owner's next call (questions answered without the key, 2-word questions answered, junk still «Не вопрос»).

## Out of scope
Raising loudness thresholds or shortening VAD; buying or adding a cloud STT provider; a voiceprint for single
background talkers; new dependencies beyond system frameworks (Groq is already a provider).
