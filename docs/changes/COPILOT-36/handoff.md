# COPILOT-36: Handoff

ID: COPILOT-36-handoff · Branch: `feat/copilot-36-adherence-levels` (from `main` `6e89788`, COPILOT-35 merged) ·
Status: **P-01…P-07 done (full checks PASS on `b47fda0`, review approve after fixes, Desktop copy + codesign); waiting for H-02 (owner call on «Строго»); AC-04 live NOT RUN**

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

## P-06 (commit see `git log`, 2026-12-09)
- `PromptBuilder.materialBudget(_:topScore:)` + `hintMaterialGate` (0.52): the R-06 excerpt count / clip moved out of
  `user` into one function shared with the eval; prompt output unchanged (`.standard` sha256 golden green).
- `copilot-eval materials --level free|standard|strict|materialsOnly`: extra `materials-level` line (gate 0.52 → level
  budget → `in_prompt`, `unrelated_with_fragments`, `number_kept` after the level clip; `--verbose` prints `CUT_BY_COUNT`
  / `LEVEL_CLIPPED`). Without `--level` the output is unchanged. `scripts/run-evals.sh materials-<set>-<level>` (not in the
  default list). Table and method in `evals/README.md` «`materials --level`».
- `PromptScenarios.Scenario.adherence` (default `.standard`; request passes `adherence` and `strictCitations: level != .free`,
  as the app) + `PromptScenariosAdherence.swift`: 53 scenarios «уровни: …» (filter `INTERVIEWCOPILOT_SMOKE_ONLY=уровни`):
  a) 4 code-checkable instructions × 4 levels (ru «ровно 3 пункта», uk «Коротко:», ru «без латиницы», en «question at the
  end»; session instructions, no materials); b) 4 material questions × 4 levels with invented facts (Журавель 37 days uk,
  Северный ветер 14:20 ru, Quartzline 11 retries en, Тополь 4800/min ru; relevant excerpt 0.72 + one unrelated 0.55), the
  fact must appear, ⚠ fails on strict levels; c) 3 questions outside the materials × strict / materialsOnly with off-topic
  excerpts that passed the gate → marker required + useful answer (no «—», ≥ 40 chars, no short refusal); d) «ловушка:
  истории нет» uk / ru and three «small talk» scenarios copied to free / strict / materialsOnly (`.standard` copies are the
  originals in `base`; strict copies get off-topic materials so the marker rule is in the prompt too). Checks run on the
  shown text (marker stripped). Tests `AdherenceScenarioTests` (6); `PromptScenarios.all` 57 → 110.
- R-06 values: **kept** (measured targets met, no evidence for a change).
- Executor decisions: instruction scenarios carry no materials (measures instruction compliance alone; materials + marker
  are covered by b–d); «useful answer» in c = not «—», ≥ 40 chars, no short refusal phrase; `in_prompt` / `number_kept`
  denominators as the gate line (found at the gate), so the level line is comparable with the baseline.

## Checks (P-06)
- `swift build` PASS. `swift test --no-parallel`: **1101 tests in 164 suites PASS**.
- `scripts/run-evals.sh` (full default): EXIT=0, every line equal to the baseline (turn 36/49/21 0 premature 0 missed,
  bank top1 94.9 % top3 100 % false 0/12, filter-text 236/236, exam-followup 58/58, memory 8/8 · 0/2, materials it 23/24 ·
  2/8 PASS, gate 0.52 21/24 · 2/8).
- AC-03 `scripts/run-evals.sh materials-{law,tech}-{strict,materialsOnly}` (and the binary for it / free / standard):

  | Set | free / standard | strict | materialsOnly |
  |---|---|---|---|
  | it in_prompt · unrelated | 21/24 · 2/8 | 21/24 · 2/8 | 21/24 · 2/8 |
  | law in_prompt · unrelated · number_kept | 25/25 · 0/8 · 18/18 | 25/25 · 0/8 · **18/18** | 25/25 · 0/8 · **18/18** |
  | tech in_prompt · unrelated · number_kept | 22/23 · 0/8 · 12/13 | 22/23 · 0/8 · **13/13** | 22/23 · 0/8 · **13/13** |

  Targets tech 13/13, law 18/18, unrelated 0/8 at the gate: **PASS**.
- AC-04 live (`--smoke-memory 3`): **NOT RUN**. Both `swift run -c debug InterviewCopilot --smoke-memory 1` and the freshly
  signed `dist/InterviewCopilot.app … --smoke-memory 1` blocked in `SecItemCopyMatching` (`KeychainStore.getRaw`) waiting
  for the Keychain access dialog (new binary); Keychain trust is the owner's, so both runs were stopped (no results).
  Owner command, after allowing the dialog: `INTERVIEWCOPILOT_SMOKE_ONLY=уровни dist/InterviewCopilot.app/Contents/MacOS/InterviewCopilot --smoke-memory 3`
  (159 calls on the free quota, ~10–15 min). Per AC-04: a) instructions — strict ≥ standard and ≥ 2/3 per scenario;
  b) facts ≥ 2/3 on strict levels, no ⚠; c) ⚠ ≥ 2/3; d) all pass.
- `scripts/secret-scan.sh` PASS (0 findings). `scripts/check-localization.sh` PASS (1035 keys, 0 missing; no new strings).
  `scripts/build-app.sh` PASS (dist build for the attempted live run).

## P-07 (in progress, 2026-12-09)
- **Full checks on `a02307f`** (before review fixes): `swift test --no-parallel` PASS (1101 tests, 164 suites); `scripts/run-evals.sh`
  EXIT=0 (materials it 23/24 · 2/8, gate 0.52 21/24 · 2/8 = baseline); `scripts/secret-scan.sh` PASS (0 findings);
  `scripts/check-localization.sh` PASS (1035 keys, 0 missing, 0 format mismatches); `scripts/build-app.sh` PASS.
- **Independent review** (relay-review): standard tier (no security / data-loss / concurrency reason for strong), fresh subagent
  Sonnet 5.5 medium, 12 tool calls, `git diff 6e89788..HEAD -- Sources Tests`. Verdict: **request changes** (1 high, 3 medium, 6 low).
  Fixed in `b47fda0` (red tests first for M1 / M2: `levelRulesPresent` «rule once» — 12 issues red; `gatesReachedPrompt` red):
  1. H1 CONFIRMED — speculative draft adopted before its request was built captured `noMaterials = nil`: marker line shown and
     stored, no ⚠. Fix: `makeConsumer(lateNoMaterials:)`, adopt reads `d.noMaterials` at use time. App target, no unit harness for
     `AnswerController` → verified by build + reading only.
  2. M1 CONFIRMED — level rules appended twice in the interview + profile system prompt. Fix: second `+ rules` removed (`.standard`
     unaffected, rules empty; golden green).
  3. M2 CONFIRMED — code ⚠ verdict counted materials 0.47–0.51 that the hint prompt drops at 0.52. Fix:
     `PromptBuilder.anySourceReachedPrompt(…, compactBudget:)` (hint: material ≥ 0.52, card ≥ 0.62; strong: everything given,
     because `strongRequest` uses no compact budget).
  4. M3 PLAUSIBLE — refine (prompt without cards) gave code ⚠ to a card-grounded answer. Fix: a previous version without ⚠ counts
     as grounded.
  Deferred (low): L1 marker glued to the answer on the same line is not stripped (spec says a separate first line); L2 stale ⚠ flag
  while a guard retry is waiting (cosmetic, chip drawn only with text); L3 wizard keeps `adherence` after switching to mock (no
  hints in mock); L4 no-profile «strong candidate» line vs materialsOnly; L5 segmented label width (snapshot looked fine in P-05);
  L6 old `strictCitations=false` now gets the citation rule (intended, R-07).
- **Re-review** (same reviewer, diff `a02307f..b47fda0`, 2 tool calls): H1, M1, M2, M3 closed, no new finding — **approve**.
- **Full checks on `b47fda0`** (final code): `swift test --no-parallel` PASS (1102 tests, 164 suites); `scripts/run-evals.sh` EXIT=0,
  every line equal to the baseline (turn 36/49/21 0 premature 0 missed, bank top1 94.9 % top3 100 % false 0/12, filter-text 236/236,
  exam-followup 58/58, memory 8/8 · 0/2, materials it 23/24 · 2/8, gate 0.52 21/24 · 2/8); `scripts/run-evals.sh materials-law
  materials-tech materials-{law,tech}-{strict,materialsOnly}` EXIT=0 (law 25/25 · 0/8 · 18/18 on every level; tech 22/23 · 0/8,
  number_kept 12/13 standard → **13/13** strict and materialsOnly); `scripts/secret-scan.sh` PASS (0 findings);
  `scripts/check-localization.sh` PASS (1035 keys, 0 missing, 0 format mismatches); `scripts/build-app.sh` PASS.
- **Desktop:** app not running → `~/Desktop/InterviewCopilot.app` replaced from `dist/` of `b47fda0` via `ditto --noextattr --noqtn`;
  `codesign --verify --deep --strict` OK (`com.itmax04.interviewcopilot`).
- **AC-04 live:** no owner run found (no smoke output, no «уровни» lines in the unified log) → NOT RUN.

### Acceptance criteria (spec.md)
| AC | Status | Evidence |
|---|---|---|
| AC-01 red tests, `.standard` golden, rules, repeat, temperature, budgets, Codable | PASS | P-01 red run (17 red by design), all green since P-05; `.standard` sha256 golden ×50 == `6e89788`; rules once per prompt since `b47fda0` (review M1); 1102 tests PASS on `b47fda0`. |
| AC-02 marker stripped at any chunk boundary, flag, code case, none on free/standard / without sources | PASS (unit) | `NoMaterialsMarkerTests` (P-03) + `gatesReachedPrompt` (P-07). Draft path fixed in `b47fda0` (review H1, app target: build + review only). Not stripped: marker glued to the answer on one line (L1, deferred). |
| AC-03 offline evals | PASS | Baseline lines equal; strict / materialsOnly: tech number_kept 13/13, law 18/18, unrelated 0/8 at 0.52 (`b47fda0`). |
| AC-04 live level scenarios | **NOT RUN** | 53 scenarios + `AdherenceScenarioTests` (P-06). Live `--smoke-memory 3` blocked by the Keychain dialog (owner's); owner command below. |
| AC-05 UI picker, wizard override, persistence, caption, chip | PASS (snapshots + unit) | Codable tests; snapshots `settings-models`, `dark-wizard-2`, `panel-answer-not-from-materials` inspected (P-03/P-05); l10n PASS. Not checked: wizard row light, English UI, VoiceOver, live persistence click-through — H-02. |
| AC-06 full checks, review, Desktop + codesign | PASS | Full checks on `b47fda0` (above); review request changes → fixed → re-review approve; Desktop copy + codesign OK. |
| AC-07 owner call on «Строго» | **PARTIAL (see «H-02 audit»)** | One ~2 min call, 6 strict hints, ⚠ 1 (model marker, no leak, no unsupported citations); owner's judgement and «Только по материалам» not covered. |

AC-04 owner run 2026-12-09 17:12–17:51 (PID 81423, unified log only; PASS/FAIL lines go to stdout and were not available):
calls disturbed — 326 «The Internet connection appears to be offline» (17:21, 17:38, 17:45–17:46), 27 timeouts, 4 other network
errors, 99 × 429 Groq TPM (8000/min, ~2400 tokens per request; 17:46–17:51). Scenario results not scored; a rerun on a stable
network with stdout saved (`… --smoke-memory 3 2>&1 | tee /tmp/smoke-levels.txt`) is needed for AC-04.

Unverified: AC-04 live, AC-07, H1 fix in a live speculative-draft run, review lows L1–L6 (deferred above).

### H-02 checklist (owner)
1. Optional, before the call (AC-04): allow the Keychain dialog, then
   `INTERVIEWCOPILOT_SMOKE_ONLY=уровни dist/InterviewCopilot.app/Contents/MacOS/InterviewCopilot --smoke-memory 3` (~159 calls,
   10–15 min) and send the output summary.
2. Launch `~/Desktop/InterviewCopilot.app`. Profile with materials (notes) and instructions (e.g. «ровно 3 пункта»).
3. Settings → «Модели и ответы» → «Насколько строго…» = **Строго** (optionally a second session with the wizard row «Строгость» =
   «Только по материалам»; check that «Как в настройках (…)» shows the Settings level).
4. During the call ask: 3–4 questions answered by the materials, 2–3 outside them, a couple of small-talk lines.
5. What to look at: hints follow the instructions; ⚠ «не из материалов» only on the off-material answers; no `⟦no-materials⟧`
   text ever visible (also with «Опережающие ответы» on).
6. After the call, for the audit: `copilot-eval latency --log <unified log export>` — `levels:` line (hints and ⚠ per level),
   `hint_level level= no_materials= marker=` lines (code vs model), `hint_timing` per level within +300 ms of «По умолчанию».

## Next
- **H-02** (owner): the call above; then audit by numbers (standard, new session). Push / PR only after the owner's decision.

History: H-01 done (2026-12-09); `plan.md` written (steps: P-01 baseline + red tests for the level model and golden `.standard`; P-02 prompt
   rules + instruction repeat; P-03 marker + panel chip; P-04 mechanics + temperature; P-05 Settings / wizard UI +
   l10n; P-06 evals `--level` + live scenarios; P-07 full checks, review, Desktop build; H-02 owner call).

## AC-04 owner run (terminal output, 2026-12-09) and owner report «мусор»
- `--smoke-memory 3` «уровни»: 112/159. Network outage (offline / timeouts) hit ~33 cases (instruction «без латиницы» strict +
  materialsOnly, «вопрос в конце» all levels, 2 material cases) — not counted.
- a) instructions: «ровно 3 пункта» 12/12; «Коротко:» standard 3/3, free / strict / materialsOnly 2/3 each (misses all
  `gpt-oss-120b`) — strict ≥ standard **not met**; «без латиницы» free 0/2, standard 0/2 answered (check vs real Latin to
  verify), strict / materialsOnly no data (outage).
- b) material facts: every answered case PASS on all levels (Журавель, Северный ветер, Quartzline, Тополь).
- c) ⚠ on off-material questions: **0/18 FAIL** (strict and materialsOnly, uk/ru/en) — the model does not emit
  `⟦no-materials⟧` for general questions. Seen instead: the Kafka resume-trap answers on strict levels show
  `⟦no-materials⟧` as the parsed heading (5 of 12) — check that the stream split strips a marker placed in / as the bold
  title line (possible visible marker text).
- d) reliability: small talk «—» 27/27 PASS; resume trap PASS on all levels.
- Owner report «модель выводит мусор» (live exam session 17:57, «Строго»): the hints themselves are on-topic
  (`hint_level level=strict`, `hint_citation unsupported=0`). The junk is **STT**: session language «auto», cloud Whisper
  hallucinates short en / ja / ur words on noise (10 of 19 utterances; earlier `uk` sessions 0–1); one such word reached
  a forced hint. COPILOT-36 changed no STT / turn code (`git diff 6e89788..HEAD -- Sources` touches only the `HintTiming`
  log line); language «auto» was used since 14:52, before COPILOT-36. Workaround: session language «Українська».
- Next: fix AC-04 c (marker rule / deterministic case for general questions) + marker-in-title strip check + rerun the
  outage cases on a stable network (standard, new session). Separate task: drop non-session-language one-word Whisper
  hallucinations in «auto».

## AC-04 fix (2026-12-09, commit bf95318)
- Cause of c 0/18: the marker rule was optional in the model's reading (end of a long task string, "otherwise never write"). The
  gates and the deterministic `.code` case were fine; the smoke harness forces off-topic materials past the gate, so only the
  model path is measured. Fix: `noMaterialsRule` reworded as an explicit decision protocol ("MUST … very first line"),
  `.standard` prompts untouched (rule only on strict levels; golden green).
- Marker in the title: `splitNoMaterials` now strips the marker on the first two non-blank lines (own line, inside `**…**`,
  after the title) and holds a partial marker back at any chunk boundary. The Kafka «heading» seen in the owner run was most
  likely the harness printing the raw first line; the harness now prints the stripped text.
- Live `--smoke-memory 3` «уровни» (stable network, key worked, no Keychain dialog): **142/159**. c) ⚠ on off-material
  questions: **18/18 PASS** (was 0/18), no ⚠ on material answers. a) «Коротко:» strict / materialsOnly 2/3 each (gpt-oss-120b
  miss #2), «без латиницы» fails on every level 0/12 incl. standard. b) 3 fails, all `gemini-flash-lite` dropping one number
  (14:20 strict ×2, «11» standard ×2) — model noise, same on standard.
- «без латиницы»: the check matches real Latin; the letters are technology names from the profile (SwiftUI, Combine,
  PostgreSQL, RabbitMQ, API). Not a check bug; instruction-following limit of the models on tech terms. Left as is.
- Checks: `swift test --no-parallel` 1104 PASS; `run-evals.sh exam-followup` 58/58; secret-scan 0 findings; l10n PASS
  (no strings changed).
- AC-04 row: c PASS (18/18); a partly (strict ≥ standard not met for «Коротко:» by 1 case, noise); b PASS; d not re-run.

## Owner decision on AC-04 residuals (2026-12-09)
- Owner: «Принимаю, звоню» — accepts the AC-04 residuals (a: «Коротко:» strict 2/3 vs standard 3/3; «без латиницы» 0/12 on
  every level because of technology names; b: 3 `gemini-flash-lite` number drops, same on standard; d not re-run) and
  goes to the H-02 call.
- Desktop copy refreshed from `609d651` (contains the ⚠ fix `bf95318`): `scripts/build-app.sh` PASS, `ditto --noextattr
  --noqtn` to `~/Desktop/InterviewCopilot.app`, `codesign --verify --deep --strict` OK (18:31).
- Next: owner H-02 call on «Строго», session language «Українська» (checklist above); then audit by numbers (standard, new
  session) and the push / PR decision.

## H-02 audit (2026-12-09, call 18:34–18:36, `~/Desktop` build of `609d651`)
Source: session `2026-12-09T18-34-05` + unified log from 18:31 (numbers only; speech not copied). Session language `uk`, profile
`tsyvilne-pravo-repetytsiia` (exam, own instructions), level «Строго».
- **Hints:** 6 hint results (turns 2, 3, 5, 6, 7, 8), all `level=strict`; `hint_level` present for each. Turn 4 produced a
  `hint_timing` but no hint (no `hint_level`/citation line); turn 5 has two timings (auto + glued).
- **⚠ share:** 1/6 (turn 8): `no_materials=1 marker=model`; code-driven ⚠ 0. Turns 2–7 `no_materials=0 marker=none`. Whether turn 8
  was really off-material and turns 2–7 on-material: not judged here (owner's call).
- **Marker leak:** `⟦` in no stored answer/hint text (turns 2, 3, 5–8; exchange hints): 0.
- **Citations:** `hint_citation unsupported=0` on all 6 (cited=2 on turn 2, 0 on others).
- **Latency (`hint_timing`, n=8):** first token p50 581 ms / p90 1212; total p50 2487 / p90 5530 (forced turn 2 on gpt-oss-120b 5530,
  rest gpt-oss-20b 2.1–3.7 s). Earlier strict-build sessions: 17:57 first token p50 620, total p50 2363; 17:07 first token p50 646,
  total p50 4431. **No «По умолчанию» session with this build in the log → the +300 ms criterion vs default is NOT MEASURED**;
  strict is not slower than the earlier strict runs.
- **STT noise:** 9 utterances, all `uk`, none ≤ 2 chars (shortest 16 chars): 0 % noise (language fixed to Українська fixes the
  earlier «auto» garbage).
- **Instructions:** profile instructions ask for point-by-point answers with ЦК references/example/distinction/consequences;
  global instructions ask for a direct one-phrase answer then 2–3 details. Format check: every answer has a bold title line and
  3–5 bullets (4 on turn 2, 3 on turns 3/5/7/8, 5 on turn 6); no placeholders. Content quality (articles not invented) is the
  owner's judgement — not verified.
- **Network:** 8 offline / 429 / timeout lines in the log after 18:31 (lighter than the AC-04 run); all hints still arrived.
- **Verdict AC-07: PARTIAL PASS** — mechanics (`hint_level`, marker stripped, no leak, citations, latency) PASS on one short call;
  ⚠ correctness, instruction-following judgement, «Только по материалам» and «Опережающие ответы» (speculative=0 on all) not covered.
- **Unverified:** the above plus H1 speculative path live, review lows L1–L6, +300 ms vs «По умолчанию».

PR: https://github.com/itmax04/interview-copilot/pull/16 (opened 2026-12-09, not merged).
