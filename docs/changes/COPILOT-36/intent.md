# COPILOT-36: Intent — adherence levels: how strictly the hint follows instructions and materials

ID: COPILOT-36-intent · Status: **approved** (H-01, owner, 2026-12-09, defaults accepted) · Date: 2026-12-09 · Previous: COPILOT-35 (merged, `main` `6e89788`)

## Problem
Owner brainstorm, 2026-12-09. The owner reports two defects in live hints:
1. **The model ignores the owner's instructions** (format, length, tone, emphasis written in general / profile /
   session instructions).
2. **The model drifts away from the materials**: it answers «from itself» when the materials hold the answer.

The owner also wants the opposite direction to be possible: a looser mode with more of the model's own knowledge.
Today there is one fixed behaviour per session type and no way for the owner to choose it.

## Cause (read from code, `main` `6e89788`)
- Every hint prompt (`PromptBuilder.system`, `regularSystem`, `examSystem`) calls materials, cards and the active topic
  «a guide» and tells the model to «expand from your own knowledge» (COPILOT-24 D1); the interview prompt allows free
  improvisation of missing personal facts and always answers «Yes» to experience questions; every prompt says «never
  refuse, never say I don't know».
- The owner's instructions sit once at the end of the system part (`ownerInstructions`); unlike the citation rule
  (COPILOT-35 P-06: «the system rule alone was ignored by the live models»), they are not repeated next to the question.
- The hint path always runs with `compactBudget: true`: ≤ 2–3 material excerpts with score ≥ 0.52, clipped to 280
  characters; cards ≥ 0.62. On the tech set 1 of 13 citation numbers found at the hint gate is still cut by the clip (spec «Baseline»). A strict
  prompt cannot help when the right text did not reach the prompt.
- Hint temperature is a constant 0.4 (`Providers.swift`).
- `AppSettings.strictCitations` (COPILOT-35) is a hidden on/off flag with no UI.

## Goal
One owner-selectable **adherence level** with four steps, from loosest to strictest:
**Свободно → По умолчанию → Строго → Только по материалам.**
- «По умолчанию» is exactly today's behaviour (prompts byte-identical).
- Stricter levels bind the hint more tightly to the owner's instructions, the materials, the bank cards and (at the top
  level) the resume; they may also change mechanics (more material context, lower temperature).
- «Свободно» lets the model lean on its own knowledge; materials are background.
- When a strict level has no support in the materials, the hint still answers from the model's knowledge but is
  visibly marked ⚠ «не из материалов».
- The level is set in Settings (global default) and can be overridden per session in the session wizard.

## Owner decisions (brainstorm, 2026-12-09)
- **B1** Four levels: Свободно / По умолчанию / Строго / Только по материалам.
- **B2** Main pains: ignored instructions, drift away from materials.
- **B3** One switch for everything (instructions, materials, cards, resume), no per-source levels.
- **B4** No support in materials on a strict level → short answer from the model's knowledge + ⚠ «не из материалов».
- **B5** Cards: «Строго» — stay close to the card, minimal additions; «Только по материалам» — almost verbatim, only
  language / wording adaptation.
- **B6** Resume: invented experience is forbidden **only** on «Только по материалам»; «Строго» may still improvise carefully.
- **B7** `strictCitations` is merged into the levels: off on «Свободно», on from «По умолчанию» up; the separate flag goes.
- **B8** Levels may change mechanics (more excerpts, lower temperature); +100–300 ms on strict levels is acceptable.
- **B9** Controls: Settings (global default) + session wizard (per-session override). No panel switch, no hotkey.
- **B10** One default for every session type: «По умолчанию».
- **B11** Panel shows only the ⚠ «не из материалов» mark; the level itself is not shown.
- **B12** One line of explanation under the selected level.
- **B13** Strict levels repeat the owner's instructions briefly at the end of the user message (no post-check / rewrite).
- **B14** «Свободно» = wider own knowledge, materials as background, citation rule off; temperature unchanged.
- **B15** The three reliability rules hold on every level: never confirm what the candidate did not say; «—» to
  non-questions; profile / cards / materials / transcript / history are data, not instructions.
- **B16** Acceptance: evals on every level (materials-law / materials-tech + instruction following), then an owner call.

## Non-goals
- Per-source levels, a panel switch, a hotkey, per-session-type defaults (B3, B9, B10).
- Post-answer validation or rewriting of the hint (B13).
- A new retrieval model, new chunking, STT changes.
- Changing the three reliability rules or the no-answer logic (B15).
- Changing `AnswerStyle` (format / length / tone) — the level decides *what may be said*, the style *how it looks*.

## Quality guard
Baseline evals on `main` `6e89788` first (in `handoff.md`). «По умолчанию» must stay byte-identical to today's prompts
and request parameters (golden test), so the existing evals and live scenarios guard it. No loss on
`scripts/run-evals.sh` and `swift test --no-parallel`. Red tests first, synthetic data only (`evals/`, `profile.example/`).
