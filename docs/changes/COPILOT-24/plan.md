# COPILOT-24: Plan

ID: COPILOT-24-plan · Status: **draft** · Date: 2026-12-02
Links: [intent.md](intent.md) · [spec.md](spec.md) · [handoff.md](handoff.md)

Branch: `feat/copilot-24-exam-answers` (from `main` at 3285200). Commit after every step; no push. After every step update
`handoff.md` (what was done, commit, checks PASS/FAIL/NOT RUN, next step). Quick check: `swift build && swift test`. A command that
does not exist yet, or lacks a key or signed app, is written **NOT RUN** with the reason.

## Checks
| Name | Command | Available |
|---|---|---|
| Quick | `swift build && swift test` | now |
| Focused suites | `swift test --filter PromptBuilderTests` · `--filter OutputSanityGuardTests` · `--filter SessionTests` | now (new cases from P-02/P-03) |
| Eval run | `scripts/run-evals.sh` (turn, turn-glue, bank, filter-text, exam-followup, memory, materials) | now |
| Live prompt scenarios | `scripts/build-app.sh`, then `INTERVIEWCOPILOT_SMOKE_ONLY="экзамен" dist/InterviewCopilot.app/Contents/MacOS/InterviewCopilot --smoke-memory 3`; full set without the filter | now (signed app, keys in Keychain; spends free quota); exam scenarios **NOT RUN until P-04** |
| Localization, secrets | `scripts/check-localization.sh` · `scripts/secret-scan.sh` | now |
| Full | `swift test && scripts/run-evals.sh && scripts/secret-scan.sh && scripts/check-localization.sh && scripts/build-app.sh` | now |

## Steps
| Step | What | Requirements | Check |
|---|---|---|---|
| P-01 | Baseline: quick check, eval run, full `--smoke-memory 3` (record test count, eval numbers and smoke PASS/total per scenario for AC-08) | — | Quick, Eval run, Live prompt scenarios |
| P-02 | **Refinement guard and chip code.** Core: guard config chosen by generation kind (`hint`, `draft`, `clarify`, `refine`) with `requireUnderstoodLine` off for `refine`; `RefineKind` (`short`, `detail`, `example`, `custom`); `TurnRecord.refine` optional field. App: `refine` takes the kind, logs `kind=`, passes it to `generate` (guard) and to `AnswerRecord` → session; chip handler maps chip → kind, chat «Уточнить» → `custom`. Tests: `OutputSanityGuardTests`, `SessionTests` | R-06, R-07 | Quick; Focused suites; Eval run equal to P-01 |
| P-03 | **Prompts.** Exam: guide rule (R-01), example rule with labels and exceptions (R-03), follow-up rule keeps the example; interview: card and materials guide wording (R-02); exam `maxTokens ≥ 600` (R-04); `quickRefinement(_:exam:)` with exam variants and the interview «Пример» lead (R-05), used by the chip handler with the session type. Tests: `PromptBuilderTests` (AC-01, AC-02, AC-04) | R-01…R-05 | Quick; Focused suites; Eval run equal to P-01 |
| P-04 | **Live scenarios.** Add exam scenarios (a)–(f) of AC-06 to `PromptScenarios` (synthetic questions and material only — no owner data); the refine scenarios apply the refinement guard config (AC-07). Run the exam filter ×3 and the full set ×3; compare with P-01. If a scenario is below 2/3, adjust the prompt wording in P-03's places and rerun (at most two rounds; then record the miss) | AC-06, AC-07, AC-08 | Live prompt scenarios |
| P-05 | **Docs.** `docs/ARCHITECTURE.md` (prompt rules: guide, exam example; refine kinds; task row), `AGENTS.md` (log event `refine … kind=`, session field), `CLAUDE.md` latest task → COPILOT-24 | R-07, R-08 | Quick; Localization |
| P-06 | Independent review of the whole diff (fresh subagent, brief per `relay-review`; focus: guard still active for ordinary hints and drafts, example rule not leaking into interview/regular prompts, «—» and «⚠️» exceptions intact, persistence compatibility); fix findings; full check | R-01…R-08, AC-01…AC-09 | Full |
| **H-1** | **Owner live check** (below) | AC-07, AC-10 | owner's answer; numbers from the log in the handoff |
| P-07 | Apply H-1 findings; full check; AC evidence table in the handoff; unverified items listed | all | Full |
| **H-2** | Owner acceptance. Push only if the owner allows it | — | owner's answer |

Order: H-0 → P-01 → … → P-06 → H-1 → P-07 → H-2.
Tiers (relay): P-01, P-05 light; P-02, P-03, P-04, P-06, P-07 standard. No strong step: no concurrency or data-loss risk; the guard
change is one configuration choice with tests.

**H-0 — owner review of intent, spec and plan** (before P-01). The owner answers only what should change. Executor defaults that
the owner's words did not fix: (1) D1 applies to exam **and** interview hints, not to regular calls (R-01, R-02); (2) the example is
the last line with a bold «Приклад:/Пример:» label, ≤ 40 words, also on follow-ups (R-03); (3) «Пример» in an exam replaces the
answer with a new example as the lead; «Короче» keeps a one-sentence example (R-05); (4) the interview «Пример» also puts the example
first (R-05); (5) latency issues (Groq 429, `gemini-3.8-flash`, Whisper wait) are a separate task.

## H-1 — owner live check
An exam session (any subject, the owner's own materials or none), Groq first in the chain, signed app:
1. Ask 3–4 questions → every hint ends with «Приклад: …» (or «Пример: …» in Russian); the examples fit the question.
2. A question covered by a material or card → the answer keeps its key facts and adds explanation beyond it.
3. Press «Подробнее» on a Groq hint → the refined version appears in about the normal hint time, no «Уточняю ответ…», ends with
   the example.
4. Press «Пример» → the new version starts with a different, concrete example.
5. Press «Короче» → two short sentences plus a one-sentence example.
6. A short follow-up («А винятки?») → focused answer that still ends with an example.
7. After the session: `/usr/bin/log show --predicate 'subsystem == "com.itmax04.interviewcopilot"' --info --last 30m | grep -E "refine|output_guard"`
   → `refine … kind=…` lines and no `output_guard_rejected` for refinements; the session file has `refine` codes.
