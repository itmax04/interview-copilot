# COPILOT-36: Handoff

ID: COPILOT-36-handoff · Branch: `feat/copilot-36-adherence-levels` (from `main` `6e89788`, COPILOT-35 merged) ·
Status: **P-01 done (red tests); next P-02 prompt rules**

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
- Full `scripts/run-evals.sh` (P-01, untouched sources, 2026-12-09): EXIT=0 — turn 36/49/21 cases 0 premature 0 missed
  PASS, bank top1 94.9 % top3 100 % false 0/12 PASS, filter-text 236/236, exam-followup 58/58, memory 8/8 · 0/2,
  materials it 23/24 · 2/8 PASS (0.52 gate: 21/24 · 2/8). law/tech sets are not in the default run (lines above).
- `swift test --no-parallel` (untouched sources): 1072 tests in 160 suites PASS, EXIT=0.

## P-01 (commit `11d5ba5`)
- Tests: `AdherenceLevelTests` (model, effective level, Codable of `AppSettings` / `SessionConfig`, hint temperature,
  provider bodies, R-06 budgets), `AdherencePromptTests` (golden sha256 of 50 `.standard` prompt kinds — hint system /
  user, follow-up user, refine, strong system / user × 4 session types × profile / none + bare — plus per-level rules,
  citation per level, reliability on every level, no forced «Yes» on `.materialsOnly`, R-04 repeat and its edges),
  `NoMaterialsMarkerTests` (split, streaming prefixes, verdict, marker rule in the prompt). Synthetic data only.
- Golden computed on sources whose `PromptBuilder` diff vs `6e89788` only adds ignored `adherence:` parameters, so it is
  the `6e89788` output.
- Compile-only stubs: `AdherenceLevel` (+ `effective` ignoring the session), `NoMaterialsVerdict`,
  `PromptBuilder.noMaterialsMarker` / `levelRules` (empty) / `splitNoMaterials` (no strip) / `noMaterialsVerdict`
  (`.none`), `adherence:` on `system` / `user` / `hintRequest` / `strongRequest` / `refine` (ignored),
  `LLMRequest.temperature` (never set or sent), `AppSettings.adherenceLevel` (encoded, not decoded),
  `SessionConfig.adherence` (not in `CodingKeys`).

## Checks
- P-01 `swift test --no-parallel`: 1094 tests, EXIT=1 — **only the 3 new suites fail (96 issues), by design**: 17 red
  (effective, both Codable, temperature, provider bodies, material + card budgets, level rules ×2, citation per level,
  materialsOnly «Yes», repeat ×2, marker split / streaming / verdict / rule); 5 green guards (cases, defaults, `.standard`
  golden, `.standard` request params, reliability). All 1072 old tests PASS.
- P-01 `scripts/run-evals.sh`: EXIT=0, every line equal to the baseline (diff without timings empty).
- secret-scan, l10n, build-app: NOT RUN (no strings, no app code; due in P-03/P-05/P-07).

## Executor decisions
- Wizard inherit option named «Как в настройках (<level>)», so «По умолчанию» stays a level name.
- ⚠ never shown when the profile and session have no materials and no cards.
- Stored `strictCitations = false` ignored (no UI existed), not mapped to «Свободно».
- Mechanics start values (spec R-06); gate 0.52 unchanged on every level.
- No-material marker: a fixed first line `⟦no-materials⟧` stripped by code + a deterministic code case.
- (P-01) The spec's `HintEntry.notFromMaterials` lives on `AnswerVersion` (the history type in `AnswerHistory.swift`);
  the flag is per answer version.
- (P-01) R-03 rules are exposed as `PromptBuilder.levelRules(_:sessionType:hasProfile:)` so the tests check
  presence without freezing wording; P-02 decides which rules apply per session type (cards / resume rules only where
  the prompt has cards / a profile).
- (P-01) Hint temperature is set on the request only on strict levels (`.free` / `.standard` keep nil → provider
  default 0.4), so the `.standard` request body stays byte-identical.
- (P-01) The R-04 repeat is checked through its header «Owner's instructions (repeat» (spec wording).
All listed as «Defaults proposed for H-01» in `spec.md`.

## Next
- **P-02** (standard, new session): R-03 rule constants + `levelRules`, applied in `system` / `regularSystem` /
  `examSystem` / `user` / `refine` / `strongRequest`; `.free` drops the citation rule; R-04 repeat block. Turns green:
  level rules ×2, citation per level, materialsOnly «Yes», repeat ×2. `.standard` golden must stay green. Then P-03…P-07
  per `plan.md`.

History: H-01 done (2026-12-09); `plan.md` written (steps: P-01 baseline + red tests for the level model and golden `.standard`; P-02 prompt
   rules + instruction repeat; P-03 marker + panel chip; P-04 mechanics + temperature; P-05 Settings / wizard UI +
   l10n; P-06 evals `--level` + live scenarios; P-07 full checks, review, Desktop build; H-02 owner call).
