# COPILOT-35: Handoff

ID: COPILOT-35-handoff · Branch: `feat/copilot-35-hint-facts` (from `main` `52a2012`, owner's instruction) ·
Status: **intent + spec draft; waits for H-01 (owner approves intent/spec and the defaults)**

## Identity
- Base: `main` `52a2012` (COPILOT-33 + 34 merged, PR #14). Tree clean at the start. Not pushed.
- `docs/OPEN-ITEMS.md` lives on branch `docs/open-items-audit` (`0d4caa9`, not pushed, not merged); this branch does
  not contain it.

## Goal and scope
`intent.md`: (1) narrow strict rule — article/law numbers only from materials, cards, active topic, the question or
owner instructions; (2) session terms auto-filled from materials; (3) material retrieval measured on legal notes.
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
- Mock (AI interviewer) prompt not in R-01: it generates questions, not hints.

## Next
- **H-01:** owner approves `intent.md` / `spec.md` and the «Defaults for H-01».
- Then `plan.md` (steps P-01… with red tests first: R-02 detector, R-01 prompts, R-05 terms, R-06 eval, R-07 on evidence).
