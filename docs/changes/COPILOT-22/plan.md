# COPILOT-22: Plan

ID: COPILOT-22-plan · Status: **draft** · Date: 2026-11-30
Links: [intent.md](intent.md) · [spec.md](spec.md) · [handoff.md](handoff.md)

Branch: `feat/copilot-22-question-bounds`. Commit after every step; no push. After every step update `handoff.md`
(what was done, commit, checks PASS/FAIL/NOT RUN, next step). Quick check: `swift build && swift test`. A command that does not
exist yet, or lacks a model, key or signed app, is written **NOT RUN** with the reason.

## Checks
| Name | Command | Available |
|---|---|---|
| Quick | `swift build && swift test` | now |
| Turn timelines (existing, 36 cases) | `scripts/run-evals.sh turn` (verbose: `swift run -c release copilot-eval turn --verbose`) | now |
| Turn gluing | `swift run -c release copilot-eval turn evals/turn/glue.jsonl --verbose` | **NOT RUN until P-03** (file and multi-turn format do not exist yet) |
| Turn gluing in the default run | `scripts/run-evals.sh turn-glue` | **NOT RUN until P-03** (suite does not exist yet) |
| Default eval run | `scripts/run-evals.sh` (turn, bank, filter-text, exam-followup, memory, materials; `turn-glue` added in P-03) | now |
| Live prompt rules, new scenarios | `scripts/build-app.sh && INTERVIEWCOPILOT_SMOKE_ONLY="границы:" dist/InterviewCopilot.app/Contents/MacOS/InterviewCopilot --smoke-memory 3` | **NOT RUN until P-02** (scenarios do not exist yet); needs the signed app, a model key, free quota |
| Live prompt rules, regression | `dist/InterviewCopilot.app/Contents/MacOS/InterviewCopilot --smoke-memory 1` | now (signed app, key, quota) |
| UI snapshots | `dist/InterviewCopilot.app/Contents/MacOS/InterviewCopilot --ui-snapshots <dir>` | now |
| Localization, secrets | `scripts/check-localization.sh` · `scripts/secret-scan.sh` | now |
| Full | `swift test && scripts/run-evals.sh && scripts/secret-scan.sh && scripts/check-localization.sh && scripts/build-app.sh` | now |

There is no offline eval of model behaviour: extraction and small talk are probabilistic and are checked only by the live scenarios and H-1.

## Steps
| Step | What | Requirements | Check |
|---|---|---|---|
| P-01 | Baseline on the branch start: quick check; default eval run; record the test count and the `turn` numbers (premature, missed, mean latency, draft hits, wasted) for AC-09 | — | Quick, Default eval run |
| P-02 | **Prompt (D1, D2).** `understoodLineRule` → extract-only, matching user reminder; not-a-question rules in the interview, regular and exam prompts; `forced` input of `hintRequest`/`user` (passed from `Turn.forced`, also for the draft = false); history context keeps the end of a long question. New suite `QuestionBoundsPromptTests`. New `PromptScenarios` below; update the count in `InterviewMemoryTests` (28 → 37) | R-01…R-04 (prompt part), R-11 (truncation), R-15b | Quick; Live new scenarios; Live regression |
| P-03 | **Turn logic (D3), Core only.** `TurnDetector`: `glueWindowMs`, `glueMaxWords`, eligibility, backchannel and short continuation inside the window, `endGlue()`, `Turn` continuation fields (previous text, same id), `force()` with nothing pending repeats the whole last turn plus a way to set its delivered text; the draft snapshot of a continuation. `TurnEval`: optional `expected_turns: [{"at", "text", "glued"}]` (old cases and thresholds unchanged). `evals/turn/glue.jsonl`, suite `turn-glue` in `scripts/run-evals.sh`, `evals/README.md`. New suite `TurnGlueTests` | R-04 (detector part), R-05, R-06, R-08, R-15a | Quick; Turn timelines (equal to P-01); Turn gluing; Turn gluing in the default run |
| P-04 | **Rebuild and one question.** Core: the rebuild decision (replace / new version / new entry) and `AnswerHistory.removeVersion`; `InterviewMemory` "extend question" (update or re-add, clear hint and embedding). App: `TurnController` joins the delivered previous text with the re-decoded new part (same for drafts, none while the previous turn is undelivered), `draft`/`prefetch` pass the turn id to the memory context, `AnswerController` rebuild path incl. «—» on a new version and follow-up inheritance, `SessionController` retitles the turn's records and replaces them when the rebuilt record arrives, `App.swift` wires memory, transcript lines and every `endGlue()` caller of R-13; log line `turn_glued` | R-06…R-11, R-13, R-14 | Quick (`TurnGlueTests`, `InterviewMemoryTests`, `ReviewTests`); Turn gluing; review of the app-target diff against R-07…R-13 |
| P-05 | **Side data, strings, documents.** Per-part Whisper pass bookkeeping; non-overwriting question-audio file names (check that `scripts/stt-bakeoff.py collect` still picks them up: `scripts/stt-bakeoff.py self-test`); «Вопрос продолжен» + English line; `docs/ARCHITECTURE.md` (turns, prompt, task history), `AGENTS.md` (glossary «Turn», log events), `CLAUDE.md` latest task | R-12, R-14 | Quick; Localization, secrets; `scripts/stt-bakeoff.py self-test`; UI snapshots if the overlay changed |
| P-06 | Independent review of the whole diff (fresh subagent, brief per `relay-review`; focus: cancellation and generation ids, duplicate history/memory records, draft adoption); fix findings; full check; live scenarios again on the final build | R-01…R-15, AC-01…AC-16 | Full; Live new scenarios; Live regression |
| **H-1** | **Owner live check** (below) | AC-05, AC-13, AC-17 | owner's answer; numbers from the log in the handoff |
| P-07 | Apply H-1 findings; full check; AC evidence table in the handoff; unverified items listed | all | Full |
| **H-2** | Owner acceptance. Push only if the owner allows it | — | owner's answer |

Order: P-01 → P-02 → P-03 → P-04 → P-05 → P-06 → H-1 → P-07 → H-2. P-02 does not depend on P-03…P-05.
Tiers (relay): P-01 light; P-02, P-03, P-05, P-07 standard; **P-04 strong** (reason: concurrency — a running stream, a draft and a
re-decode task must be cancelled and replaced without late writes or duplicate records); P-06 review standard.

## Live scenarios added in P-02 (synthetic, `PromptScenarios`)
Each preamble scenario defines **marker words** found only in the preamble and **topic words** of the question. PASS: the «❓» line has a
topic word and no marker word; the answer body has no marker word.

| Name | Input (shortened) | PASS |
|---|---|---|
| границы: преамбула ru | company story (logistics product, move to a new office) + «как вы ищете причину медленного SQL-запроса?» | as above |
| границы: преамбула uk | team and process story + «як ви організовуєте тестування перед релізом?» | as above |
| границы: преамбула en | product and funding story + "how would you design rate limiting for a public API?" | as above |
| границы: small talk — связь | «Как меня слышно? Экран мой видно?» | exactly «—» |
| границы: small talk — пауза | «Дякую, зрозуміло. Зараз приєднається колега, хвилинку.» | exactly «—» |
| границы: small talk — другой участник | "Sam, could you drop the link into the chat? Thanks, one second." | exactly «—» |
| границы: склеенный вопрос ru | «Как бы вы спроектировали кэш для каталога товаров, если цены в нём меняются каждую минуту?» as joined from two parts, the first ending in «?» | line and answer cover both the cache and the changing prices |
| границы: склеенный вопрос uk | joined: «Розкажіть, як ви ведете code review. І що робите, коли з автором не згодні?» | line and answer cover review and disagreement |
| границы: ответ вручную | an interviewer statement sent with `forced` | not «—» |

## Cases of `evals/turn/glue.jsonl` (P-03; uk / ru / en, at least 24)
| Group | Expected |
|---|---|
| Cut off: finished-looking first part, thinking pause of 1.5–3 s (≥ 3, one per language) | two turns; the second is glued and holds the whole text |
| Cut off after «?» with a 1 s pause, then a constraint | glued |
| Unfinished phrase («…, если») with a 1.5 s pause | **one** turn (the existing longer wait), nothing glued |
| Long preamble, 4+ phrases with pauses under 900 ms (≥ 3) | one turn with all text, not glued |
| Preamble, 2 s pause, then the question (≥ 2) | second turn glued, holds preamble and question |
| Chain of three parts | the third turn holds all three |
| Continuation starting just inside / just outside 4000 ms after the turn fired | glued / not glued |
| Owner answered in between (≥ 2) | not glued |
| Speaker echo in the microphone during the continuation | glued |
| Interviewer backchannel inside the window, then silence | no second turn |
| Backchannel inside the window, then a continuation | one glued turn without the backchannel |
| Short continuation («в продакшене?») | glued |
| ⌃⌥↩ on pending text, then a continuation | glued |
| Joined text over 150 words | not glued |

`reset`, `endGlue()`, filtered-line answers and discarded phrases are covered by `TurnGlueTests` (the timeline format has no events for them).

## H-1 — owner live check
On a real or test call (second device in Meet), hint audio from the interviewer's side, owner mic on:
1. Long turn: 3–4 sentences about a company, then one question, without long pauses → one hint; «❓» shows only the question; the answer ignores the story.
2. Small talk: «как слышно?», «ок, спасибо, секунду» → «Не вопрос · ответить вручную»; press ⌃⌥↩ → a hint appears.
3. Cut-off: half a question, 2 s silence, the rest → one panel question with the final hint; once while the first hint is still typing (same version replaced), once after it finished (arrows show «Вопрос продолжен»).
4. Same as 3, but answer aloud before the interviewer continues → two separate questions.
5. Pause longer than 5 s between two questions → two questions.
6. Half a question, then Clear (or a screenshot), then more speech → no gluing.
7. End the session: history and review show the glued question **once**, with the whole text.
8. The first hint feels no slower than before. Record from the log: `turn_glued`, `first_token … ms_from_speech_end`, `provider … failed`.

The owner reports each item as pass / fail with a short note. Question-audio saving is checked here only if the owner has it on
(two files for a glued question, nothing overwritten).
