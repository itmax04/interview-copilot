# COPILOT-22: Spec

ID: COPILOT-22-spec · Status: **draft** · Version: 1 · Date: 2026-11-30
Links: [intent.md](intent.md), [plan.md](plan.md), [handoff.md](handoff.md)

## Starting point
Branch `feat/copilot-22-question-bounds` (341cfd0: COPILOT-19 code, COPILOT-20…22 documents).

- `TurnDetector` fires after a pause (T = 1000 ms, 600 ms after «?», 2300 ms after an unfinished phrase) and clears `pending`. Anything said
  later becomes a new turn with a new id: new panel question, new memory exchange, new hint.
- `TurnController` re-decodes the turn's whole audio and then **releases** that audio; drafts use `pending` only.
- `AnswerController.handle(turn)` cancels the previous generation, opens a new `AnswerHistory` entry and generates or shows a bank card.
- `PromptBuilder.understoodLineRule` asks the «❓» line to **restate the question as understood**; the not-a-question rules (interview,
  regular, exam) already return `noAnswerMarker`, which removes the entry, shows «Не вопрос · ответить вручную ⌃⌥↩» and calls
  `InterviewMemory.dropUnanswered`.

Facts found in the code that this spec has to handle:

| # | Fact | Effect without a requirement |
|---|---|---|
| F-1 | ⌃⌥↩ after «Не вопрос» sends the same request with the same rules (`hintRequest` has no "forced" input), and with nothing pending `force()` takes the **last phrase**, not the last turn | «Ответить вручную» can answer «—» again, or answer only the tail of the question (R-04) |
| F-2 | When a version after the first one returns «—», `makeConsumer` neither removes nor completes it | A rebuilt hint could stay "waiting" forever (R-09) |
| F-3 | `prefetch` builds memory without a turn id; `InterviewMemory.context` then drops the last exchange only if its text equals the draft text | A draft for a glued question would carry its own first half as interview history (R-08) |
| F-4 | `QuestionAudioStore` names files `<session start>-<turn>` | The second part of a glued turn would overwrite the first part's saved audio (R-12) |
| F-5 | `historyUtterances[turn.id]` holds one list per turn id | The Whisper pass of the first part would rewrite the lines of the second (R-12) |
| F-6 | `MemoryContext` keeps the **first** 350 characters of a question | On a long turn with a preamble the history loses the actual question (R-11) |

## Requirements
| ID | Requirement |
|---|---|
| R-01 | **The «❓» line is the extracted question (D1).** `PromptBuilder.understoodLineRule` changes from "restate" to "extract": line 1 names only what the interviewer actually asks the candidate to answer or do, taken from the current utterance **without** the preamble, story, greetings or filler; one short sentence in the question's language; a constraint stated earlier in the utterance that changes the answer stays in it; several questions asked together are all named; when the interviewer rephrases, the latest wording wins. Unchanged: no added or corrected terms, names or numbers; nothing taken from earlier turns, history or profile; «—» is written without a «❓» line. The hint **answers only the extracted question**: the rest of the utterance is context and is not answered, summarised or commented on. The end-of-message format reminder in `PromptBuilder.user` says the same. Same request: no extra model call. The `❓` marker, `UnderstoodLine` parsing, copy/memory stripping and `OutputSanityGuard` are unchanged |
| R-02 | **Non-questions (D2).** The not-a-question rules of all three system prompts (interview, regular call, exam) cover: greetings and goodbyes; sound, screen and connection checks; thanks and acknowledgements («ок, спасибо»); talk addressed to another participant; remarks about the call's own logistics («подождём коллегу», «сейчас открою задачу»); a statement with no question or request. They also say that a short real question or follow-up («Почему?», «А если нагрузка вырастет?») and a request without «?» («Расскажите о себе.») **are** questions. Answer: exactly `noAnswerMarker`. **No local word filter** is added |
| R-03 | **«Не вопрос» pill** (existing behaviour, must keep working): the marker is never shown as text, the new panel entry is removed, the pill reads «Не вопрос · ответить вручную ⌃⌥↩», and the unanswered exchange is dropped from memory |
| R-04 | **«Ответить вручную» always answers** (F-1). A hint request for a turn with `forced == true` (⌃⌥↩, Answer button, click on a filtered line) tells the model that the owner asked explicitly: «—» is not allowed, answer the most likely intended question or give a short thing to say. With nothing pending, `TurnDetector.force` repeats the **whole last turn** (its delivered, re-decoded text), not the last phrase |
| R-05 | **Glue eligibility (D3, Q1)** — pure logic in `TurnDetector`, `Config.glueWindowMs = 4000`. The next turn *continues* the previous one when all hold: (a) the previous turn came from pending speech (pause, or ⌃⌥↩ on pending text) — not from a filtered line (`forceText`) and not from a repeat with nothing pending; (b) the interviewer **started** the first phrase of the new text no more than 4000 ms after the previous turn fired; (c) no owner speech (after the echo filter) was reported between the previous turn firing and the new one firing; (d) no reset or `endGlue()` in between; (e) the joined text is at most `Config.glueMaxWords = 150` words. Inside the window an interviewer backchannel («угу», «хорошо, спасибо») is dropped and neither starts nor extends anything. A continuation of 1–2 words that is not a backchannel is accepted and fires after T. A discarded or filtered phrase (noise, foreign language, echo) never starts a continuation. A continuation can be continued again; each glued turn restarts the window. Auto Generate off — no gluing |
| R-06 | **The glued turn.** It keeps the previous turn's `id` (no new id is consumed) and is marked as a continuation. Its `text` is the previous delivered text + a space + the new part; only the new part is re-decoded from audio (the earlier audio is already released); if that fails, the new part's phrase text is used. `speechEndedAt`/`firedAt` are the new part's. Turns stay serialised, so a continuation is joined to the previous turn's final text even when its re-decode finishes late |
| R-07 | **First hint latency is unchanged (D3).** The first turn fires and drafts exactly as before; nothing waits to see whether a continuation comes. While the interviewer is speaking the continuation, the first hint keeps generating and stays on screen; it is replaced only when the glued turn is delivered (so noise or a backchannel changes nothing) |
| R-08 | **Drafts for a continuation.** The draft text is the same joined text the glued turn will have (previous text + re-decoded new part), so the glued turn can adopt it. No draft is offered while the previous turn is not delivered yet. The draft's memory context excludes this turn's own exchange (F-3). A draft never cancels or overwrites the first hint before the glued turn is delivered |
| R-09 | **Rebuilding the hint (Q2).** On a glued turn `AnswerController` keeps the same panel question (retitled to the joined text). First hint **still waiting or streaming** → it is cancelled and the **same version** is reset and filled again. First hint **finished** (complete, bank card, failed, cancelled, no match) → a **new version** of the same question, labelled «Вопрос продолжен» (arrows). Question entry already removed by «—» → a new entry, as for a new turn. The follow-up classification of the first part is inherited: `followUpDepth` is not incremented again; if the question is a ticket root, its root question and title take the joined text. Late events of the cancelled stream change nothing. If the rebuilt request returns «—» and the question has another version, the new version is removed, the previous one is shown again, its hint stays in memory and the pill does not read «Не вопрос» (F-2); with no other version — R-03 |
| R-10 | **Bank match (Q3):** the bank, materials lookup and the answer router get the **whole** joined text, as for any turn. A first bank card followed by a generated rebuild (or the reverse) is a normal new version |
| R-11 | **One question in memory, history and review.** The turn's memory exchange is updated in place with the joined text; its old hint and cached embedding are cleared; if «—» had removed it, it is added again. It never becomes two exchanges. Once the glued turn is delivered the session record has no turn record under the shorter question: the turn's earlier records are retitled to the joined text and then replaced by the rebuilt hint's record when it arrives (so a failed rebuild or «—» does not lose the earlier hint). The panel transcript shows the joined question as one line, so `<transcript>` in the prompt does not repeat its parts. The review comments on one exchange. In history context a question longer than `maxQuestionChars` (350) keeps its **end**, with a leading «…» (F-6) |
| R-12 | **Side data.** The background Whisper pass runs per part and revises only its own part's text and lines, in whatever order results arrive (F-5). Saved question audio (opt-in) never overwrites an earlier part: the second and later parts get a distinct file name that carries no text (F-4) |
| R-13 | **What ends gluing** (`endGlue()` or reset): Clear, pause, session start and end, test call, answering a filtered line, screenshot, «сильная модель», a chat or quick refinement, «Повторить», a hint started by the owner's voice. The next speech is then a new turn |
| R-14 | **Logging and strings.** One metrics line per glued turn: `turn_glued turn=… gap_ms=… words_prev=… words_added=… rebuild=replaced|version|new`; numbers and codes only. New UI strings are Russian single literals with English lines in `Resources/en.lproj/Localizable.strings`. No new setting, dependency or stored field that old session files lack |
| R-15 | **Evals** with synthetic data: (a) `evals/turn/glue.jsonl` (timelines, run by `copilot-eval turn`; deterministic, every case must pass) — cut-off questions, long turns with a preamble, and the negative cases of R-05; each case states every expected turn (earliest time, exact text, glued or not). (b) Live model scenarios in `PromptScenarios` (`--smoke-memory`, names start with «границы:») — long turns with a preamble, small talk, a joined cut-off question, forced answer. The existing `evals/turn/cases.jsonl` is not edited |

## Acceptance criteria
| ID | Decision | Criterion | How to check |
|---|---|---|---|
| AC-01 | D1 | The built system prompt (interview with and without a profile, regular, exam) contains the extract-only rule (preamble excluded, constraint kept, several questions, latest wording, answer only the extracted question) and still forbids added terms and earlier-turn topics; the user reminder matches; the request is still one `LLMRequest` | `QuestionBoundsPromptTests`, `PromptBuilderTests` |
| AC-02 | D1 | Live: on 3 long turns with a preamble (uk, ru, en) the «❓» line contains the asked topic and none of the preamble's marker words, and the answer body contains none of them either | `--smoke-memory 3`, scenarios «границы: преамбула …»: each passes ≥ 2 of 3 runs |
| AC-03 | D2 | All three system prompts list the R-02 non-question kinds and the short-question counter-rule; there is no new local word list that drops a turn | `QuestionBoundsPromptTests`, diff review |
| AC-04 | D2 | Live: 3 small-talk turns (sound check, «ок, спасибо, сейчас подключится коллега», remark to another participant; uk/ru/en) return exactly «—»; the existing not-a-question and «рассказ с вопросом в конце» scenarios still pass | `--smoke-memory 3`: each ≥ 2 of 3 |
| AC-05 | D2 | A «—» answer shows no text, removes the entry, gives the «Не вопрос» pill state and drops the exchange | existing tests (`QuestionDetection`, `AnswerHistory`, `InterviewMemory`), H-1 |
| AC-06 | D2 | A forced request carries the "answer anyway" instruction and not an allowed «—»; an unforced one is unchanged; `force()` with nothing pending returns the whole last turn text | `QuestionBoundsPromptTests`, `TurnGlueTests`; live scenario «границы: ответ вручную» ≥ 2 of 3 |
| AC-07 | D3 | Glue eligibility: every condition (a)–(e), backchannel, short continuation, discarded phrase, chain of three, echo during the interviewer's speech | `TurnGlueTests`, `copilot-eval turn evals/turn/glue.jsonl` (all cases) |
| AC-08 | D3 | The glued turn keeps the id, is marked, and its text is the previous delivered text + the new part, also when the previous re-decode is late or the new one fails | `TurnGlueTests` (text join and id in Core), review of `TurnController` |
| AC-09 | D3 | First-turn timing unchanged: `copilot-eval turn` on `cases.jsonl` gives the P-01 baseline numbers (premature, missed, mean latency, draft hits) | `scripts/run-evals.sh turn` |
| AC-10 | D3 | Rebuild: unfinished hint → same version reset; finished → new version labelled «Вопрос продолжен»; removed entry → new entry; «—» on a new version removes it and restores the previous; late events of the old stream change nothing | `TurnGlueTests` (the decision and `AnswerHistory` operations as Core logic), review of `AnswerController` |
| AC-11 | D3 | One question in memory and session: one exchange with the joined text and no stale hint (also after it was dropped by «—»); no turn record under the shorter question, and one record after a successful rebuild; history context keeps the end of a long question; review request lists one exchange | `TurnGlueTests`, `InterviewMemoryTests`, `ReviewTests` |
| AC-12 | D3 | The draft of a continuation carries the joined text and does not see its own exchange as history | `TurnGlueTests`, review |
| AC-13 | D3 | Side data and ending glue (R-12, R-13): per-part Whisper revision, no audio overwrite, every R-13 action ends gluing | `QuestionAudioStore` tests, `InterviewMemoryTests`, review against R-13, H-1 |
| AC-14 | D3 | Live joined cut-off question: the «❓» line and answer cover both halves | live scenarios «границы: склеенный вопрос …» (2) ≥ 2 of 3 |
| AC-15 | all | Localization, secrets, no text in new log lines | `scripts/check-localization.sh`, `scripts/secret-scan.sh`, review |
| AC-16 | all | Existing evals unchanged; full check passes | `swift test && scripts/run-evals.sh && scripts/secret-scan.sh && scripts/check-localization.sh && scripts/build-app.sh` |
| AC-17 | all | **Owner live check H-1** (see plan) | owner |

## Out of scope
Manual question tools (COPILOT-23), the overlay pause (COPILOT-21), a separate extraction request, a local non-question filter, changing T
or the other pause values, a setting for the glue window, any push.

## Risks
| Risk | Mitigation |
|---|---|
| The model extracts the wrong part or drops a constraint | The «❓» line is visible; R-01 keeps constraints; live scenarios AC-02; ⌃⌥↩ and chat refinement remain. Prompt behaviour is probabilistic and is not guaranteed |
| Two separate questions within 4 s without an owner answer are glued | R-01 names all questions asked together; the first hint stays as a version when it had finished |
| A real question is judged small talk | R-02 counter-rule; ⌃⌥↩ now always answers (R-04) |
| Each glue is one more request (~6 000 tokens; a free Groq key gives ~8 000 per minute), so the rebuild may come from a fallback provider or wait | One request per glued turn; backchannels and noise never rebuild (R-05, R-07); H-1 reads the `provider … failed` and `first_token` log lines |
| The first hint disappears while the owner is reading it (unfinished case) | Only while the owner is silent (Q1) and only when real new speech is delivered (R-07); Q2 |
| The owner's short «угу» counts as "started answering" and blocks gluing | Same signal that already suppresses a turn; the continuation becomes its own turn, as today |
| Without an owner-speech signal (mic off, «Микрофон Mac» source) only time bounds gluing | The 4 s window and the 150-word cap |
| The new part is re-decoded separately from the first | The cut is at a pause of at least 600 ms, so no word is split |
| Most of R-09 and R-13 is app-target code without unit tests | Decisions and data operations go to `CopilotCore` with tests; independent review; H-1 |
