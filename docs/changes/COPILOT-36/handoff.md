# COPILOT-36: Handoff

ID: COPILOT-36-handoff · Branch: `feat/copilot-36-adherence-levels` (from `main` `6e89788`, COPILOT-35 merged) ·
Status: **P-04 done (budgets, temperature, strictCitations merge); next P-05 Settings / wizard + effective + Codable**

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

## P-02 (commit see `git log`, 2026-12-09)
- `AdherenceLevel.swift`: `PromptBuilder.levelRules(_:sessionType:hasProfile:)` (empty on `.standard`) + `levelRuleBullets`.
  Rules per level: materials / cards / active topic (free = background, strict = primary source, materialsOnly = only
  source of facts), card rule (strict close, materialsOnly almost verbatim; not on regular calls), resume rule
  (materialsOnly, interview / mock: no invented experience, honest bridge instead of the forced «Yes»).
- `PromptBuilder`: `system` / `regularSystem` / `examSystem` take `adherence` and append the rules after the citation
  bullet; effective citations = `strictCitations && adherence != .free` in system, regular, exam, `user` (follow-up rule
  and reminder) and `refine`. Interview prompt with a profile drops the bullets a level replaces (materials guide on all
  non-standard levels, card guide on strict / materialsOnly, personal-facts + «Yes» bullets on materialsOnly); no-profile
  interview drops the «plausible example» bullet on materialsOnly. `.standard` text untouched.
- R-04: `user(... adherence:, ownerInstructionsText:)`; on strict / materialsOnly the task ends with
  «Owner's instructions (repeat, they take priority over format/length/tone defaults): …» (merged session > profile >
  general via `mergedInstructions`, PII-filtered, ≤ 400 chars, after the question and the citation reminder). Wired in
  `hintRequest` and `strongRequest`.
- Executor decisions: the three level rules say «this replaces the guidance about them above» instead of deleting every
  conflicting sentence of `common` (own-knowledge line, regular materials line stay); the no-material marker is NOT in the
  rules yet (P-03).

## Checks (P-02)
- `swift build` PASS. `swift test --no-parallel`: 1094 tests, EXIT=1 — all of `AdherencePromptTests` GREEN (`.standard`
  sha256 golden ×50, `.standard` request params, level rules ×2, citation per level, materialsOnly no forced «Yes», repeat
  ×2, reliability); all 1072 old tests PASS. Still red by design (13 tests, later steps): `effective` (P-05), both Codable
  (P-05), hint temperature + provider bodies (P-04), material / card budgets (P-04), marker split / streaming / verdict /
  rule (P-03).
- `scripts/run-evals.sh exam-followup`: 58/58 PASS. secret-scan, l10n, build-app: NOT RUN (no strings / app code yet).

## P-03 (commit see `git log`, 2026-12-09)
- `AdherenceLevel.swift`: `splitNoMaterials` (strips the `⟦no-materials⟧` first line tolerant of spaces / `**` / `_`; while the text so far is only a prefix of the marker it returns an empty `rest`, so no piece is ever shown), `noMaterialsVerdict` (strict levels + sources only; none passed → `.code`, else the model marker → `.model`), `NoMaterialsContext`, `noMaterialsRule`, `hintLevelLogLine`.
- `PromptBuilder.user`: the marker rule is added to the task on strict levels only when materials / shown cards / base card / active topic are in the prompt (user part, because only there the data is known; the combined system + user prompt satisfies the test).
- `AnswerVersion.notFromMaterials` (per version). `AnswerController`: `adherenceLevel(settings)` (session override via `AdherenceLevel.effective`, still the P-01 stub until P-05), `noMaterialsContext` (sources = materials index or bank cards of the profile in use; regular calls count materials only), `gatesPassed` (material, base card, card ≥ 0.62 or active topic), threaded through `generate` / `makeConsumer` for route, speculative draft, strong and refine; consumer shows / stores the stripped text and sets the flag during streaming and at finish. `hint_level level= no_materials= marker=` logged for finished hints (all levels). Level now passed to `hintRequest` / `strongRequest` / `refine` (no effect until the setting is real: P-05).
- Panel: `NotFromMaterialsChip` (⚠ «не из материалов», `ICDark.amber` new token = `IC.amber` dark, static so Reduce Motion is respected, accessibility label «Ответ не из материалов»), l10n pair in `en.lproj`. `LatencyReport` counts `hint_level` per level and ⚠ per level (`levels:` line).
- Executor decisions: marker rule lives in the user task, not the system prompt; `anyPassedGate` counts an active topic as a source reached the prompt (avoids false code ⚠ on follow-ups); marker is not looked for after a «❓» line (hints never use the understood line).

## Checks (P-03)
- `swift build` PASS. `swift test --no-parallel`: 1095 tests, EXIT=1 — `NoMaterialsMarkerTests` all GREEN (5 incl. new log / latency test), `.standard` golden + all old tests PASS; red by design (7 tests, 19 issues, P-04/P-05): effective level, both Codable, hint temperature, provider bodies, material and card budgets.
- `scripts/check-localization.sh` PASS (1025 keys, 0 missing). `scripts/secret-scan.sh` PASS (0 findings). `scripts/run-evals.sh exam-followup` 58/58 PASS.
- UI snapshot `panel-answer-not-from-materials` (`--ui-snapshots`, 165/165 PNG) inspected: chip renders above the answer. Light-theme / narrow variants of the chip: NOT RUN. Live model behaviour of the marker: NOT RUN (P-06). `build-app`: NOT RUN (P-07).

## P-04 (commit see `git log`, 2026-12-09)
- `PromptBuilder.user` (compactBudget only): card answer limit 260 → 400 strict / 600 materialsOnly (≤ 2 cards, gate 0.62); excerpt limit 280 → 450 / 600 and count = today's rule (3 if top score ≥ 0.64 else 2) + 1 on strict levels (so «up to 4»), gate 0.52 unchanged on every level. `.free` / `.standard` = today.
- `AdherenceLevel.hintTemperature` (nil / nil / 0.2 / 0.1) set only in `hintRequest` (`strongRequest` stays nil; `refine` copies the request, so it keeps it). Providers (Gemini `generationConfig`, OpenAI-compatible, custom non-OpenAI) send `request.temperature ?? 0.4` exactly where 0.4 was sent; OpenAI reasoning / `api.openai.com` still omit it.
- R-07: `AppSettings.strictCitations` removed (stored key ignored by the decoder, not re-encoded). `AnswerController` no longer passes it (citation rule on ⇔ level ≠ `.free`, already in `PromptBuilder`); `QuestionPreparer` passes `settings.adherenceLevel != .free` (global level, citation only); `AnswerStyleEditor` preview uses `AdherenceLevel.effective(session: context.sessionAdherence, settings:)`, the wizard passes `config.adherence`.
- Old test `CitationRulePromptTests.settings` (flag default / round trip) replaced by «stored key is ignored» — it tested the removed setting; the `strictCitations:` prompt parameter and its tests stay.
- Executor decisions: «up to 4 excerpts» = today's count rule + 1, not always 4; the preview context gets `sessionAdherence` (nil until P-05 makes `effective` real).

## Checks (P-04)
- `swift build` PASS. `swift test --no-parallel`: 1095 tests, EXIT=1 — budgets, temperature, provider bodies, `.standard` golden and all old tests GREEN; red by design (3 tests, 9 issues, P-05): `effective`, `AppSettings` Codable, `SessionConfig` Codable.
- `scripts/run-evals.sh materials materials-law materials-tech exam-followup`: EXIT=0, every line equal to the baseline (it 23/24 · 2/8; law 25/25, 0/8 at 0.52, number_kept 18/18; tech 22/23, 0/8, 12/13; exam-followup 58/58). Budgets affect only the prompt, not retrieval, so number_kept at the hint gate is unchanged (eval `--level` is P-06).
- `scripts/secret-scan.sh` PASS (0 findings). l10n, build-app: NOT RUN (no new strings; due in P-05/P-07). Live temperature effect: NOT RUN (P-06).

## P-05 (commit see `git log`, 2026-12-09)
- `AdherenceLevel.effective` = `session ?? settings`. `AppSettings.adherenceLevel` decoded (old JSON → `.standard`); `SessionConfig.adherence` added to `CodingKeys` and decoded (absent / invalid → nil).
- `Settings/AdherenceLevelUI.swift`: `title` / `caption` (R-08 captions, `L("…")`). Settings → «Модели и ответы»: section «Насколько строго следовать инструкциям и материалам» (segmented picker + one caption line) after the style section. Wizard step 2: row «Строгость» (menu picker, first option «Как в настройках (<level>)» = nil, caption of the effective level) under the style row; hidden for mock sessions (no hints). `AnswerController` already used `effective` → the hint path now follows the level. English strings added (10 pairs).
- Executor decisions: wizard uses a menu picker, not segmented (five options, the long first one does not fit); row title «Строгость» (short, EN «Strictness»); no row for AI mock-interview sessions.

## Checks (P-05)
- `swift build` PASS. `swift test --no-parallel`: 1095 tests PASS (all green: effective, both Codable, `.standard` golden). `scripts/check-localization.sh` PASS (1035 keys, 0 missing). `scripts/secret-scan.sh` PASS (0 findings).
- UI snapshots (`--ui-snapshots`, 165/165 PNG) inspected: `settings-models` (light, Settings section) and `dark-wizard-2` (dark, wizard row) look right. Wizard row in light, English variants, VoiceOver pass: NOT RUN. evals, build-app: NOT RUN (P-06 / P-07).

## Next
- **P-06** (standard, new session): evals `--level` + live scenarios.

History: H-01 done (2026-12-09); `plan.md` written (steps: P-01 baseline + red tests for the level model and golden `.standard`; P-02 prompt
   rules + instruction repeat; P-03 marker + panel chip; P-04 mechanics + temperature; P-05 Settings / wizard UI +
   l10n; P-06 evals `--level` + live scenarios; P-07 full checks, review, Desktop build; H-02 owner call).
