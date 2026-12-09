# COPILOT-36: Handoff

ID: COPILOT-36-handoff · Branch: `feat/copilot-36-adherence-levels` (from `main` `6e89788`, COPILOT-35 merged) ·
Status: **H-01 approved; plan.md written; P-01 in progress**

## Identity
- Base: `main` `6e89788`. Tree clean at the start. Not pushed.

## Goal and scope
`intent.md`: one owner-selectable adherence level — Свободно / По умолчанию / Строго / Только по материалам — binding
the hint to the owner's instructions, materials, cards and (top level) the resume; «По умолчанию» = today byte for
byte; ⚠ «не из материалов» on strict levels; Settings default + wizard override; `strictCitations` merged into levels.
Owner decisions B1–B16 from the brainstorm of 2026-12-09.

## Done
- Brainstorm with the owner (16 questions, decisions B1–B16 in `intent.md`).
- `intent.md`, `spec.md` written from reading `PromptBuilder` (`system`, `regularSystem`, `examSystem`,
  `ownerInstructions`, user part with `compactBudget`), `Providers.swift` (hint temperature 0.4), `LLMRequest`,
  `MaterialIndex` limits, `AppSettings`, `SessionConfig.style`, `OtherSettingsViews` «Стиль ответа по умолчанию»,
  `SessionWizard` style row.
- Baseline (below).
- **H-01 approved** by the owner on 2026-12-09 («Утверждаю, новая сессия»): spec as written, all «Defaults proposed
  for H-01» accepted (level names and captions R-08, wizard inherit option, no ⚠ without materials/cards, R-06 start
  values with gate 0.52, stored `strictCitations` ignored, card drafts follow only the citation part). `intent.md` and
  `spec.md` status → approved.

## Baseline (`main` `6e89788`, 2026-12-09)
`scripts/run-evals.sh materials materials-law materials-tech exam-followup` — exit 0:
- materials it: found_in_top4 23/24, unrelated 2/8 — PASS.
- law: 25/25 found, unrelated 0/8 at the hint gate 0.52, number_kept 18/18.
- tech: 22/23 found at 0.52, unrelated 0/8, number_kept 12/13 at 0.52 (13/14 at 0.47).
- exam-followup 58/58 PASS.
- Full `scripts/run-evals.sh`, `swift test --no-parallel`: NOT RUN (P-01's first command).

## Checks
- Docs only, no code changed: build / tests NOT RUN (not needed for this step).

## Executor decisions
- Wizard inherit option named «Как в настройках (<level>)», so «По умолчанию» stays a level name.
- ⚠ never shown when the profile and session have no materials and no cards.
- Stored `strictCitations = false` ignored (no UI existed), not mapped to «Свободно».
- Mechanics start values (spec R-06); gate 0.52 unchanged on every level.
- No-material marker: a fixed first line `⟦no-materials⟧` stripped by code + a deterministic code case.
All listed as «Defaults proposed for H-01» in `spec.md`.

## Next
1. ~~H-01~~ done (2026-12-09).
2. ~~`plan.md`~~ written (steps: P-01 baseline + red tests for the level model and golden `.standard`; P-02 prompt
   rules + instruction repeat; P-03 marker + panel chip; P-04 mechanics + temperature; P-05 Settings / wizard UI +
   l10n; P-06 evals `--level` + live scenarios; P-07 full checks, review, Desktop build; H-02 owner call).
