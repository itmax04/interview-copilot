# COPILOT-35: Handoff

ID: COPILOT-35-handoff · Branch: `feat/copilot-35-hint-facts` (from `main` `52a2012`, owner's instruction) ·
Status: **H-01 approved 2026-12-09 (defaults + amendment A1); plan.md written; P-01 next**

## Identity
- Base: `main` `52a2012` (COPILOT-33 + 34 merged, PR #14). Tree clean at the start. Not pushed.
- `docs/OPEN-ITEMS.md` lives on branch `docs/open-items-audit` (`0d4caa9`, not pushed, not merged); this branch does
  not contain it.

## Goal and scope
`intent.md`: (1) narrow strict rule — citation numbers of documents and their provisions (law/code articles, standards,
RFC, CVE…) only from materials, cards, active topic, profile, the question or owner instructions; (2) session terms
auto-filled from materials; (3) material retrieval measured on legal and technical notes. All session types (A1).
COPILOT-24 D1 (material is a guide) kept.

## Done
- Baseline evals on `52a2012` (see below).
- `intent.md`, `spec.md` written from reading `PromptBuilder` (`examSystem`, `regularSystem`, `system`, user part with
  `compactBudget`), `MaterialIndex`, `RecognitionVocabulary.keywords` / `mergedTerms` / `topMaterialTerms`, `TermBank`,
  `App.swift` term wiring, `SessionWizard` terms field, `evals/materials`.

## Baseline (2026-12-09, `scripts/run-evals.sh`, exit 0)
| Suite | Result |
|---|---|
| turn | 36 cases, premature 0, missed 0/26, mean 791 ms — PASS |
| turn-glue | 49 cases, missed 0/49 — PASS |
| turn-manual | 21 cases, missed 0/21 — PASS |
| bank | 51 cases, top1 94.9 %, top3 100 %, false 0/12 — PASS |
| filter-text | 236/236 — PASS |
| exam-followup | 58/58 — PASS |
| memory | 8/8, 0/2 — PASS |
| materials | found_in_top4 23/24, unrelated_with_fragments 2/8 — PASS |

`copilot-eval materials --verbose`: MISS «Расскажите про реентерабельность акторов»; EXTRA «Tell me about a conflict
with your manager.» 0.52 and «Какие у вас зарплатные ожидания?» 0.55 (same en chunk). Both pass the 0.52 hint gate.
Not run: `swift test`, audio evals (`filter voice stt-dense`), Groq question-check evals, live scenarios (need key).

## Executor decisions
- Branch from `main` as the owner asked (CLAUDE.md default is «from the previous task's branch»; 34 is merged into main).
- R-04 (strip unsupported numbers) proposed off by default: hints stream, a late rewrite would change visible text.
- AI interview (mock) gets R-01 through `system` (it falls through to the interview prompt) — corrected after reading `PromptBuilder` line 285.

## H-01 (owner, 2026-12-09)
Approved with the defaults. **Amendment A1:** «the rules must apply not only to law exams but in general to
interviews etc.» Applied: R-01 covers every hint prompt and any numbered document (laws, codes, standards, RFC, CVE…);
R-02 detector covers legal and technical citations; R-05 terms cover technologies/abbreviations and the session job
description; R-06 has a `tech` set beside `law`; AC-04 and AC-06 include interview scenarios / an interview call.

## Executor decisions (A1)
- Not citations (not restricted): product/language versions, HTTP status codes, ports, sizes — restricting them would
  cut ordinary technical answers; D1 own knowledge stays.
- `<profile>` (resume, job description) counts as a source for citation numbers in the interview prompt.

## Next
- P-01: legal and tech materials eval sets, report-only (plan.md). Tier standard.
