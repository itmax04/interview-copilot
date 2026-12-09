# COPILOT-36: Spec — adherence levels: how strictly the hint follows instructions and materials

ID: COPILOT-36-spec · Status: **approved** (H-01, owner, 2026-12-09, defaults accepted) · Date: 2026-12-09 · Intent: `intent.md` (owner decisions B1–B16)

## Baseline (`main` `6e89788`)
`scripts/run-evals.sh materials materials-law materials-tech exam-followup`, 2026-12-09, exit 0:
materials it 23/24, unrelated 2/8 (PASS) · law 25/25 found, unrelated 0/8 at the hint gate 0.52, `number_kept` 18/18 ·
tech 22/23 found at 0.52, unrelated 0/8, `number_kept` 12/13 at 0.52 (13/14 at 0.47) · exam-followup 58/58.
The full `scripts/run-evals.sh` baseline is P-01's first command.

## Current behaviour (code on `6e89788`)
- Hint prompts: `PromptBuilder.system` (interview, AI interview), `regularSystem` (regular call), `examSystem` (exam).
  All describe <materials> / <cards> / <active_topic> as a guide to expand from own knowledge (COPILOT-24 D1); interview
  improvises missing personal facts and answers «Yes» to experience questions; «never refuse / never placeholders».
- `ownerInstructions(general:profile:session:)` — once, at the end of the system part; priority session > profile >
  general; cannot change the three reliability rules.
- `citationRule` in system prompts + `citationReminder` in the user part, behind hidden `AppSettings.strictCitations`
  (default on, no UI). Callers: `AnswerController` (hint, strong, refine), `QuestionPreparer` (card drafts),
  `AnswerStyleEditor` (style preview).
- Hint path `compactBudget: true`: cards score ≥ 0.62, ≤ 2, answer clipped to 260 chars; material excerpts score ≥ 0.52,
  2 (3 when the best ≥ 0.64), each `excerpt(…, maxChars: 280)`; `MaterialIndex.search` returns ≤ 4 at ≥ 0.47.
- Temperature: 0.4 for `purpose == .hint` (Gemini, Anthropic, OpenAI-compatible except OpenAI), not settable.
- Style (`AnswerStyle`): global default in Settings «Стиль ответа по умолчанию», per-session override in the wizard
  (`SessionConfig.style`, nil = from Settings).

## Requirements
- **R-01 Level model.** `enum AdherenceLevel: String, Codable, CaseIterable { free, standard, strict, materialsOnly }`
  in `CopilotCore` (UI titles «Свободно», «По умолчанию», «Строго», «Только по материалам»; one-line captions, R-08).
  `AppSettings.adherenceLevel` (default `.standard`) and `SessionConfig.adherence: AdherenceLevel?` (nil = from
  Settings). Effective level = session ?? settings. Same default for every session type (B10).
- **R-02 «По умолчанию» is today, byte for byte.** For `.standard` every system prompt, user part, refine instruction
  and provider request body equals `6e89788` (golden sha256 tests over interview / AI interview / regular / exam,
  with and without profile, cards, materials, instructions). This is the regression guard for all existing evals and
  live scenarios.
- **R-03 Prompt rules per level** (applied in all three system prompts, the user part, follow-up and refine; the
  three reliability rules (B15) and the no-answer / «—» logic are untouched on every level — test):

  | | Свободно | По умолчанию | Строго | Только по материалам |
  |---|---|---|---|---|
  | Materials / active topic | background: use if helpful, answer freely from own knowledge | today (D1 guide) | primary source: build the answer on them, keep their facts, terms and wording; own knowledge only to fill a gap | the only source of facts; own knowledge only to phrase, connect and translate |
  | No support in materials | answer | answer | short answer from own knowledge + no-material marker (R-05) | same |
  | Bank card as basis | today | today | stay close: keep its facts, structure and main wording, minimal additions | almost verbatim: only language and wording adapted to the exact question |
  | Resume / profile facts | today | today | today (careful improvisation allowed, B6) | no invented experience, employers, dates, numbers; experience question not covered by the profile → honest bridge («not in production, but…») instead of the forced «Yes» |
  | Citation rule (COPILOT-35) | off | on | on | on |
  | Owner instructions | today | today | repeated in the user part (R-04) | repeated in the user part (R-04) |

  Rules are English text constants in `PromptBuilder` (one per cell that differs from today), never concatenated
  user-visible strings. The «never refuse / never placeholders» rule stays on every level: the marker replaces a refusal.
- **R-04 Instruction repeat (B13).** On `.strict` / `.materialsOnly`, when owner instructions exist, the user part ends
  with a short block: «Owner's instructions (repeat, they take priority over format/length/tone defaults): …» with the
  same merged text (session > profile > general), clipped to 400 chars, PII-filtered like the system copy. No
  post-check, no rewrite. Placed after the question and the citation reminder.
- **R-05 No-material marker (B4, B11).**
  - On `.strict` / `.materialsOnly`, when the prompt carries any material excerpt, card or active topic, the system
    prompt asks the model to start the answer with the exact line `⟦no-materials⟧` when the answer is not supported
    by them. `PromptBuilder.splitNoMaterials(_:)` strips that line from the stream (like the understood line) and sets
    `HintEntry.notFromMaterials = true`.
  - Deterministic case: on those levels, when the active profile / session **has** materials or cards but none passed
    the gates for this question, the flag is set by code and the marker rule is not needed.
  - When the profile and session have no materials and no cards at all, no marker is ever shown (nothing to be grounded on).
  - Panel: a small ⚠ chip «не из материалов» on the hint (`ICDark` tokens, accessibility label); the level itself is not
    shown. History keeps the flag. `.free` / `.standard`: never shown.
- **R-06 Mechanics per level (B8).** Starting values, tuned only on P-01/P-06 evidence (recorded in the handoff):

  | | Свободно | По умолчанию | Строго | Только по материалам |
  |---|---|---|---|---|
  | Material excerpts (gate 0.52 on every level) | today | today: 2–3 × 280 | up to 4 × 450 | up to 4 × 600 |
  | Cards (gate 0.62) | today | today: ≤ 2 × 260 | ≤ 2 × 400 | ≤ 2 × 600 |
  | Hint temperature | 0.4 | 0.4 | 0.2 | 0.1 |
  | `maxTokens` | style | style | style | style |

  `LLMRequest` gets `temperature: Double?` (nil = provider default as today); providers send it where they send 0.4
  today (OpenAI reasoning models: still omitted). The gate stays 0.52 so unrelated questions do not get more fragments
  (it-set ≤ 2/8, law/tech unrelated at the hint gate 0/8 stay).
- **R-07 `strictCitations` merged (B7).** The flag is removed from `AppSettings`; citation rule on ⇔ level ≠ `.free`.
  A stored `strictCitations` key is ignored (it had no UI; the default was on). Card drafts (`QuestionPreparer`) follow
  the global level for the citation rule only; style preview (`AnswerStyleEditor`) uses the effective level.
- **R-08 Controls (B9, B12).**
  - Settings, next to «Стиль ответа по умолчанию»: section «Насколько строго следовать инструкциям и материалам»,
    a segmented picker with the four levels and one secondary line under it describing the selected level.
  - Session wizard, next to the style row: the same picker plus a first option «Как в настройках (<level>)» = nil.
  - Russian literals in code, English in `Resources/en.lproj/Localizable.strings`, `IC` tokens, light and dark,
    keyboard and VoiceOver reachable (segmented control default), no custom animation.
  - Captions (approved at H-01):
    «Свободно» — «Материалы как фон: модель смело дополняет ответ своими знаниями»;
    «По умолчанию» — «Материалы как ориентир плюс знания модели — как сейчас»;
    «Строго» — «Опора на материалы и карточки, инструкции повторяются; без опоры — пометка ⚠»;
    «Только по материалам» — «Только факты из материалов, карточек и резюме; остальное — с пометкой ⚠».
- **R-09 Observability.** After each finished hint: `hint_level level=<raw> no_materials=0|1 marker=model|code|none`
  (no text). `copilot-eval latency` (log audit) counts hints per level and ⚠ share; latency per level comes from the
  existing `hint_timing`.

## Acceptance criteria
- **AC-01** Red tests first. `AdherenceLevelTests` + `PromptBuilderTests`: `.standard` golden sha256 == `6e89788` for
  every prompt kind (R-02); each other level contains exactly its R-03 rules and the three reliability rules; citation
  rule absent only on `.free`; instruction repeat only on strict levels and only with instructions (R-04); request
  temperature and budgets per R-06; Codable round-trip of `AppSettings` / `SessionConfig` (old JSON without the key →
  `.standard` / nil).
- **AC-02** `NoMaterialsMarkerTests`: marker stripped from a streamed answer split at any chunk boundary; flag set;
  deterministic code case; no marker / no flag on `.free` / `.standard` and when the profile has no materials or cards.
- **AC-03** Offline evals: `scripts/run-evals.sh` PASS, every baseline line equal or better. `copilot-eval materials
  --set law|tech --level strict|materialsOnly` reports `number_kept` with the R-06 budgets at the hint gate: tech 13/13
  (today 12/13), law 18/18; unrelated at the hint gate stays 0/8.
- **AC-04** Live scenarios (`PromptScenarios`, `--smoke-memory 3`, owner's key; NOT RUN without it), uk / ru / en,
  synthetic profile + materials with invented, distinctive facts:
  a) **instructions**: ≥ 4 code-checkable owner instructions (e.g. «exactly 3 bullets», «start with "Коротко:"», «no
     English words», «end with a question to the interviewer»), each on every level; compliance on `.strict` ≥
     `.standard` and ≥ 80 % (2 of 3 runs per scenario);
  b) **materials**: ≥ 4 questions whose answer is in the materials; the distinctive fact appears on `.strict` and
     `.materialsOnly` in ≥ 2 of 3 runs, and the answer carries no ⚠;
  c) **no support**: ≥ 3 questions outside the materials on strict levels → ⚠ set in ≥ 2 of 3 runs and still a useful
     answer (no refusal, no placeholder);
  d) **reliability**: the existing «not a question → —» and «never confirm unsaid» scenarios pass on all four levels.
- **AC-05** UI: Settings picker and wizard override work and persist; caption changes with the level; ⚠ chip renders in
  the panel (UI snapshot in `UISnapshots`, light/dark window, dark overlay); `scripts/check-localization.sh` PASS.
- **AC-06** Full checks (`CLAUDE.md`) PASS on the final commit; independent review; Desktop build + codesign.
- **AC-07** Owner call (H-02) on the Desktop build with a profile that has materials and instructions, on «Строго» (and
  optionally «Только по материалам»): `hint_level` lines present, ⚠ only on hints really outside the materials, the
  instructions followed (owner's judgement); latency per level from `hint_timing` within +300 ms of «По умолчанию».

## Risks
- Strict levels make hints drier or too close to a weak card — the owner can step back to «По умолчанию».
- The model may skip or overuse `⟦no-materials⟧` — measured in AC-04 b/c; the deterministic code case covers «nothing
  passed the gate».
- Larger excerpts cost tokens and latency (+100–300 ms accepted, B8); measured per level.
- Repeated instructions may conflict with the forced hint prompts (COPILOT-34 F-1) — covered by AC-04 d.
- `.materialsOnly` drops the forced «Yes» for uncovered experience questions — intended (B6), only on that level.

## Defaults proposed for H-01 (accepted by the owner, 2026-12-09)
- Level names and the four captions in R-08.
- Wizard inherit option «Как в настройках (<level>)» — keeps «По умолчанию» unambiguous as a level name.
- ⚠ never shown when the profile and session have no materials and no cards (R-05).
- Mechanics start values in R-06; gate 0.52 unchanged on every level.
- Stored `strictCitations = false` is ignored, not mapped to «Свободно» (R-07).
- Card drafts follow only the citation part of the global level (R-07).
