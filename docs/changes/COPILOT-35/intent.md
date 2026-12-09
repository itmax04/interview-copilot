# COPILOT-35: Intent — hint facts: no invented citation numbers, session terms from materials

ID: COPILOT-35-intent · Status: **approved** (H-01, owner, 2026-12-09: defaults accepted; amendment A1 — the rules apply to every session type and domain, not only law exams) · Date: 2026-12-09 · Previous: COPILOT-34 (merged, `main` `52a2012`)

## Problem
Owner run PID 62089 (2026-12-09, evidence in `docs/changes/COPILOT-33/handoff.md` «Owner run PID 62089») and the
COPILOT-34 checks (`docs/changes/COPILOT-34/handoff.md`, F-4); `docs/OPEN-ITEMS.md` («Known, out of scope of 34»).
The session speech is personal data and is not copied here — turns are referred to by number only.
1. **Hint facts cite wrong articles and codes** (PID 62089 turns 3–4; COPILOT-34 check call turns 6, 9, 10). The
   session type was `regular`.
2. **STT garbles legal terms while session `terms` is empty** (the branch-of-law term heard as another word; the owner
   repeated the question 3×). The owner did not fill the «Термины на эту сессию» field.
3. **A hint drifted to an unrelated topic** (PID 62089 turns 3–4); the source (materials, bank or previous answer) was
   not verified. The `materials` eval has accepted 2 of 8 unrelated questions getting a fragment since 2026-10-24.

## Cause (read from code, `main` `52a2012`)
- The rule against invented article numbers exists **only in the exam prompt** (`PromptBuilder.examSystem`) and has a
  loophole: «if the exact article number is absent from <materials> **and you are uncertain**». The regular-call and
  interview prompts have no such rule and say «answer from your own knowledge». The model is rarely «uncertain».
- Session terms come only from the owner (`SessionConfig.terms`, profile `terms.md`). Material terms reach STT keywords
  and the question check only as automatic single words by frequency (`RecognitionVocabulary.topMaterialTerms`), not
  as multi-word terms («трудове право», «Кодекс законів про працю»), and the owner does not see them.
- Material retrieval is measured only on IT notes (`evals/materials`: Swift, system design, company); no legal notes,
  no STT-garbled questions; the eval checks `MaterialIndex.search` at 0.47, while the main hint path gates excerpts at
  0.52 and clips them to 280 characters (an article number at the end of a long excerpt can be cut).

## Goal (for every session type: interview, AI interview, regular call, exam — owner amendment A1)
- A hint **never shows the identifying number of a document or of its provision** — an article/part/clause/section of a
  law, code, regulation, standard or specification; a law's number or date; a standard/spec ID (ISO/IEC, ДСТУ, ГОСТ,
  RFC, PEP, CVE…) — unless that number is in the materials, cards, active topic, the question/transcript or the owner's
  instructions. Without a source, the hint names the document or the rule without the number.
- Session terms are **filled from the materials automatically** when the owner left them empty — legal terms for an
  exam, technologies, products, abbreviations and domain phrases for an interview — so STT and the question check know
  them; the owner sees and can edit them.
- Material retrieval is **measured on legal and on technical material** (clean and STT-garbled questions, unrelated
  ones), and the effective gate is the one measured.

## Owner decisions
- **A1 (H-01, 2026-12-09):** the rules are not law-exam only; they apply to interviews and every other session type.
- **COPILOT-24 D1 stays:** materials, cards and the active topic are a guide; the model adds its own knowledge (reason,
  context, distinctions, exceptions). The new rule is narrow: it restricts **only citation numbers of documents and
  their provisions**, not facts, explanations or other numbers (versions, status codes, sizes stay as today; numbers
  about the candidate keep their existing rules).

## Non-goals
- Wrong **document name** without a number (e.g. the wrong code named for labour law): measured, not fixed by a rule here.
- A new STT model, Whisper/Parakeet changes, retrieval model change (bge-m3 stays).
- Screenshot prompt, gluing (COPILOT-34), latency.
- Legal knowledge base or web lookup of laws.

## Quality guard
Baseline eval first (recorded in `handoff.md`); no loss on `scripts/run-evals.sh` (every line equal or better, `materials`
IT set: found ≥ 23/24, unrelated ≤ 2/8) and `swift test --no-parallel`. Every behaviour change ships with red tests first
and synthetic data only (`evals/`, `profile.example/`).
