# COPILOT-35: Plan — hint facts: no invented citation numbers, session terms from materials

ID: COPILOT-35-plan · Status: **approved with the spec** (H-01, owner, 2026-12-09, defaults + amendment A1: every
session type and domain) · Spec: `spec.md`

Tiers: standard unless stated. Commit after every step; update `handoff.md` after every step. No push.
Red tests first in every code step; synthetic data only (`evals/`, `profile.example/`).

| Step | What | Checks | Tier |
|---|---|---|---|
| **H-01** | Owner approves intent + spec + defaults — **approved 2026-12-09, A1: not law-exam only** | — | owner |
| P-01 | **Measure retrieval first (R-06).** Write `evals/materials-law/` and `evals/materials-tech/` (docs + `cases.jsonl`: clean, garbled, unrelated); `copilot-eval materials --set it\|law\|tech`, report at 0.47 and at the 0.52 hint gate, `number_kept` after the 280-char clip; `scripts/run-evals.sh` gets `materials-law`, `materials-tech` (report-only until thresholds are recorded); table in `evals/README.md`. No production change | `scripts/run-evals.sh materials materials-law materials-tech` (it-set = baseline 23/24, 2/8) | standard |
| P-02 | **Citation detector (R-02).** `Citation.references(in:)`, `Citation.unsupported(answer:sources:)` in `CopilotCore/LLM/`; `CitationTests` (≥ 30 strings, AC-02) red first | `swift build && swift test --no-parallel` | standard |
| P-03 | **Citation rule (R-01, R-03, R-08 `strictCitations`).** `PromptBuilder.citationRule` in `examSystem`, `regularSystem`, `system`, refine / follow-up instructions; exam loophole removed; `hint_citation cited= unsupported=` log after a finished hint (`AnswerController`, sources = prompt parts); `copilot-eval latency` sums it; flag off == `52a2012` prompts. `PromptBuilderTests` red first (AC-01) | `swift test --no-parallel`, `scripts/run-evals.sh exam-followup`, l10n if strings | standard |
| P-04 ✅ | **Session terms from materials (R-05, R-08 `autoSessionTerms`).** `MaterialTerms.extract` (pure, `MaterialTermsTests` red first, AC-03); wizard pre-fill marked «из материалов», owner text never overwritten; runtime fallback for an empty field (`sessionVocabulary.reset`); `session_terms auto=N` log; Russian UI string + en translation | `swift test --no-parallel`, `scripts/check-localization.sh`, `swift build` | standard |
| P-05 | **Retrieval fix only on P-01 evidence (R-07).** Smallest fix for a measured defect (query from the corrected question text, clip around the best sentence, or the gate); it-set must stay ≥ 23/24, ≤ 2/8. If P-01 is clean: record «no fix» and skip | `scripts/run-evals.sh materials materials-law materials-tech`, `swift test --no-parallel` | standard; strong only if two attempts fail (named reason) |
| P-06 | **Live scenarios (AC-04).** New legal + tech-interview scenarios in `PromptScenarios` with the `Citation` check; run `--smoke-memory 3` if the owner's key is present, else NOT RUN. Decide R-04 (strip) only if `unsupported > 0` remains — that decision is an owner question at H-02 | signed app `--smoke-memory 3` or NOT RUN | standard |
| P-07 | Full checks, independent review (relay-review, standard), Desktop copy + codesign; AC table in `handoff.md` | `swift test && scripts/run-evals.sh && scripts/secret-scan.sh && scripts/check-localization.sh && scripts/build-app.sh` | standard |
| **H-02** | Owner calls on the build: one interview + one legal session, terms left empty → audit by numbers (AC-06); R-04 decision if needed | log audit | owner |

Commands (`CLAUDE.md`): quick `swift build && swift test`; full
`swift test && scripts/run-evals.sh && scripts/secret-scan.sh && scripts/check-localization.sh && scripts/build-app.sh`.
A command that does not exist yet (e.g. `--set law` before P-01) is written NOT RUN, never an invented result.
