# COPILOT-20: Plan

ID: COPILOT-20-plan · Status: **draft** · Date: 2026-12-02
Links: [intent.md](intent.md) · [spec.md](spec.md) · [handoff.md](handoff.md)

Branch `feat/copilot-20-mock-carryover-v2` (from `main` at 3122efd). Commit after every step; no push. After every step update `handoff.md`
(what was done, commit, checks PASS/FAIL/NOT RUN, next step). A command that does not exist yet, or lacks a model, key or signed app, is
written **NOT RUN** with the reason. Code is not touched before H-0 is answered.

## Checks
| Name | Command | Available |
|---|---|---|
| Quick | `swift build && swift test` | now |
| New Core suites | `swift test --filter CarryoverTests` · `--filter CarryoverWriterTests` | **NOT RUN until P-02/P-03** (suites do not exist yet) |
| Evals | `scripts/run-evals.sh` (turn, turn-glue, bank, filter-text, exam-followup, memory, materials) — equal to P-01 | now |
| Bank bloat | `swift run -c release copilot-eval bank --bank <merged yaml>` | **NOT RUN until P-06** (`--bank` does not exist yet) |
| Live smoke | `dist/InterviewCopilot.app/Contents/MacOS/InterviewCopilot --smoke-carryover` (synthetic profile; spends free quota) | **NOT RUN until P-04**; needs signed app and keys |
| UI snapshots | `dist/InterviewCopilot.app/Contents/MacOS/InterviewCopilot --ui-snapshots <dir>` | now (new PNGs from P-05) |
| Localization, secrets | `scripts/check-localization.sh` · `scripts/secret-scan.sh` | now |
| Full | `swift test && scripts/run-evals.sh && scripts/secret-scan.sh && scripts/check-localization.sh && scripts/build-app.sh` | now |

## Steps
| Step | Tier | What | Req | Check |
|---|---|---|---|---|
| P-01 | light | Baseline on `main` 3122efd, no code change: quick check, evals; record test count and the `bank`, `turn`, `turn-glue` numbers; note the known load-sensitive timing test | — | Quick, Evals |
| P-02 | standard | **Core model, selection, merge, writers.** `SessionCarryover`/`CarryoverProposal` (Codable) and `SessionRecord.carryover` (`decodeIfPresent`/`try?`); `CarryoverSelection` (candidates, Q4 order, cap 10, availability R-01); `CarryoverMerge` (decision from `BankMatch` + in-batch dedupe); `CarryoverWriter` (card add/merge with tag and status, facts/style block per session id, idempotent lines, refusal on an unparsable file); `ProfileLibrary.writeQuestions(_:of:)`; state machine (pending/accepted/rejected, target change). Tests `CarryoverTests` (selection, merge, state machine, record round-trip), `CarryoverWriterTests` (temp dirs, parser round-trip, 600, matcher finds the new card with a fake embedder) | R-01, R-02, R-06, R-09…R-11, R-13, R-14 | Quick; Evals equal |
| P-03 | standard | **Core generation prompt, parser, validator.** `CarryoverPrompt` (bank batch request ≤ 6, facts+style request; data-block rule, no-invention rule, placeholder rule, language of the exchange), tolerant JSON parser (reuse `JSONExtract`), `CarryoverValidator` (digits vs answer/profile/question, placeholders ru+en → `needsEdit`, length flags, caps 10/8/5, already-in-profile and exact-duplicate drops), accept-guard function. Tests with recorded/hand-written model replies (synthetic), including a reply with an invented number and a wrong exchange id | R-03…R-05, R-07, R-08, R-12 (planner) | Quick; Evals equal |
| P-04 | standard | **App controller.** `CarryoverController` modelled on `ReviewController` (chain, redaction, steps, save after each, retry, single-flight, blocked while any session is live); `BankController.matchCards(for:questions:)` (active index, or a temporary `BankIndexBuilder` over the target's cards with the shared embedder and cache; nil without a model); apply path (re-read file → `CarryoverWriter` → `BankController.save`/`ProfileLibrary.writeQuestions`, reload only for the active profile); log events of R-16; wiring in `App`; `--smoke-carryover` (synthetic `profile.example`, one canned mock exchange list, prints counts only). May be raised to strong **only** for a named concurrency reason (a background write racing the Profile window's own save of the same file) found while writing it | R-06, R-10…R-12, R-16 | Quick; Evals equal; smoke NOT RUN until signed app |
| P-05 | standard | **UI.** Section in `SessionDetail` summary tab (mock + finished review): button «Предложить для профиля» with states (idle / running with progress / failed + «Повторить» / empty result / done), target-profile picker, proposal cards (kind chip, source exchange number, editable fields, merge presentation with old/new answer side by side, placeholder warning, «Принять» / «Изменить» / «Отклонить», accepted and rejected states, style-note warning about affecting every hint); `QuestionsView` badge for `mock:` tags; VoiceOver labels; Reduce Motion; strings + English lines. Snapshots: idle, running, proposals (bank new, bank merge, placeholder-blocked, fact, style), failed, accepted, light/dark/English | R-09, R-15 | Quick; Localization, secrets; snapshots viewed |
| P-06 | standard | **Bank bloat eval and docs.** `copilot-eval bank --bank <path>` (default path unchanged), `evals/bank/carryover-cards.yaml` (invented cards only), `evals/README.md` entry, run and record the numbers (AC-12); `ARCHITECTURE.md` (paragraph, COPILOT-20 row, modules, data on disk note on the `mock:` marker), `AGENTS.md` (glossary «Carry-over», log events, §8 row if useful), `CLAUDE.md` latest-task line | R-14, R-17 | Quick; Evals; Localization |
| P-07 | standard | Independent review of the diff (fresh subagent per `relay-review`, brief sized to the diff; focus: any profile write without a per-item press, an unparsable `questions.yaml` overwritten, a write to the wrong profile after a target change, a number or fact invented by the model reaching a file, text in logs, a generation started during a live session, `SessionRecord` decoding of old files); fix findings; full check. Strong only if the diff is large or a write-path P0/P1 survives the first pass (name the reason) | all | Full |
| **H-1** | owner | Live check (below) | AC-15 | owner's answer |
| P-08 | standard | Apply H-1 findings; full check; AC table; unverified list in `handoff.md` | all | Full |
| **H-2** | owner | Acceptance; push only if allowed | — | owner |

Tiers: P-01 light; P-02…P-06 standard (no design with open trade-offs left after H-0, no security/data-loss decision beyond R-11, which is
pinned by tests); P-07 standard; P-08 standard.

## H-0 — owner review of spec and plan
Answer «Принимаю» or change any item. The defaults:
1. **Source (Q1):** mock sessions only; real-interview reviews later with the same flow.
2. **Kinds (Q2):** bank + facts + style notes, in that order; style notes are capped at 5 and warned about, because instructions outrank style rules for every hint.
3. **Where and when (Q3):** a section of the summary tab of the review screen, filled by a button «Предложить для профиля» — not automatically after the review (2–3 model calls of free quota; nothing happens unasked).
4. **Limit and order (Q4):** ≤ 10 bank proposals; the review has **no score**, so the order is the session order among answered exchanges that have a «Лучше сказать» text. Facts ≤ 8, style ≤ 5.
5. **Target and writing:** the session's profile by default (picker for others); «Принять» writes immediately, one item at a time, no «accept all»; cards get the tag `mock:<date>` (badge in «Вопросы»), facts and notes go in a dated block `## Из ИИ-собеседования …` that can be deleted by hand; new cards are `approved` (unedited) or `own` (edited), `prepared: false` so «Подготовить» does the uk/ru/en phrasings.
6. **Safety:** a draft with placeholders like «[цифра]» cannot be accepted until edited; numbers not found in the owner's answer or profile are dropped; a duplicate (same matcher and threshold) is offered as «добавить формулировки» or «заменить ответ», never silently; generation is blocked while any session is live; the question text is the recognised speech of the synthetic voice (the generated text is not stored), so the owner edits it before accepting.

## H-1 — owner live check
Signed app, one real AI mock interview (3–5 questions) with a real profile, then:
1. End the session → review finishes → open the review: the section «Предложить для профиля» is there; during a live session the button is disabled with a tooltip.
2. Press it → progress → proposals: bank cards with your question as recognised and 1–2 phrasings, an answer in your words; facts you said that the profile lacks; a few style notes.
3. A draft with «[цифра]»-style placeholders: «Принять» is disabled until you edit it.
4. Accept one bank card as is, edit and accept another, reject one → «Вопросы» shows the first two with the «ИИ-собеседование» badge, nothing else changed; rejected state remains after reopening the session.
5. A question already in your bank → offered as «добавить формулировки / заменить ответ» with the old answer shown.
6. Accept a fact and a style note → `stories.md` / `instructions.md` have a dated block; accepting a second item extends the same block.
7. Start a live session (or a test call) and ask the accepted question → the new card answers within about a second.
8. Remove one accepted card by hand → nothing else breaks.

Unverified items go into the P-08 AC table as NOT RUN with the reason.
