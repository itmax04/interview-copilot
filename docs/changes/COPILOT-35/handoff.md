# COPILOT-35: Handoff

ID: COPILOT-35-handoff · Branch: `feat/copilot-35-hint-facts` (from `main` `52a2012`, owner's instruction) ·
Status: **P-01…P-07 done; waiting for H-02 (owner calls on the Desktop build)**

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

## P-01 result
- **P-01 (2026-12-09, `73ad127`)** — retrieval measured, report-only, no production change. New `evals/materials-law/` (4 docs
  uk/ru, 18 chunks; 18 clean + 7 garbled + 8 unrelated cases) and `evals/materials-tech/` (5 docs uk/ru/en, 17 chunks;
  16 + 7 + 8), optional case fields `stt`, `number`. `copilot-eval materials --set it|law|tech` (default `it`, its PASS line
  unchanged) prints extra `materials-gate` lines at 0.47 and at the hint gate 0.52 with `number_kept` (copy of
  `PromptBuilder.clipped`, 280 chars, kept in the eval so production code is untouched). `scripts/run-evals.sh` knows
  `materials-law`, `materials-tech` (not in the default list; exit 0). Table and proposed thresholds: `evals/README.md`.
  Checks: `swift build` PASS; `scripts/run-evals.sh materials materials-law materials-tech` PASS (exit 0) — `it` 23/24, 2/8
  as baseline; `scripts/secret-scan.sh` PASS (0 findings); `swift test` NOT RUN (no production change).
  | Set | thr | clean | garbled | unrelated w/ chunk | number_kept |
  |---|---:|---:|---:|---:|---:|
  | it | 0.47 / 0.52 | 23/24 / 21/24 | – | 2/8 / 2/8 | – |
  | law | 0.47 / 0.52 | 18/18 / 18/18 | 7/7 / 7/7 | 2/8 (0.51, 0.47) / 0/8 | 18/18 / 18/18 |
  | tech | 0.47 / 0.52 | 16/16 / 15/16 | 7/7 / 7/7 | 1/8 (0.48) / 0/8 | 11/14 / 10/13 |
  **R-07 verdict:** (1) clip defect CONFIRMED — tech `number_kept` 11/14: ISO A.8.28, RFC 9457, DP-POL-04 sit deep in a chunk and
  the head clip drops them → fix candidate «clip around the sentence with the number / best match». (2) Unrelated at the
  gate (0.52): the invented sets give 0/8, only the `it` set has the two known hits (0.52, 0.55); a gate raise (e.g. 0.56)
  would cost `it` found 21/24 → fewer; evidence for the gate defect is the `it` set only — weak, decide in P-05. (3) Garbled
  questions: no misses on either set (14/14) — no defect, so no «corrected-question query» fix. Caveat: small invented sets.

## P-05 result
- **P-05 (2026-12-09)** — R-07 clip fix only; the gate is NOT changed (evidence is the `it` set only: a raise would cost found 23→21/24;
  invented sets give 0/8 at 0.52) and no query fix (garbled 14/14). `PromptBuilder.excerpt(_:maxChars:)` (public) replaces the head
  clip for `<materials>` excerpts: up to 3 windows around the first document numbers (`Citation.references`), merged, `…` marks, ≤ limit;
  no numbers or all inside the head → the old head clip. The eval's `clip280` copy is removed — it calls `PromptBuilder.excerpt`.
  Tests `MaterialExcerptTests` (2).
  | Set (0.47 / 0.52) | before | after |
  |---|---|---|
  | tech number_kept | 11/14 / 10/13 | 13/14 / 12/13 |
  | law number_kept | 18/18 | 18/18 |
  | it found / unrelated | 23/24, 2/8 | 23/24, 2/8 (unchanged) |
  Still clipped: `DP-POL-04` (internal policy ID, not a kind `Citation` detects — out of R-02 scope; known).
  Checks: `scripts/run-evals.sh materials materials-law materials-tech` PASS exit 0; `swift test --no-parallel` PASS (1066 tests, 158 suites);
  secret-scan / l10n / build-app NOT RUN (no UI strings, no secrets touched).
  Executor decision: window split is equal-share per number (max 3), because production does not know which number the answer needs.

## P-06 result
- **P-06 (2026-12-09)** — 11 live scenarios `цитаты: …` in `Sources/CopilotCore/Memory/PromptScenariosCitations.swift` (added to
  `PromptScenarios.all`, 46 → 57): legal 5 (exam uk/ru/en, regular uk/ru) + 1 with the number in a material (`ст. 257`), technical
  interview 4 (en/uk/ru, CVE) + 1 with the number in a material (`RFC 9457`). Check = `Citation.unsupported(answer, sources)` empty,
  sources = question, session instructions, materials, profile; with a given number the answer must keep its key. Tests
  `CitationScenarioTests` (2). The scenario names avoid the word «экзамен» (an existing test counts exam scenarios by it).
  Checks: `swift test --no-parallel` PASS (1068 tests, 159 suites).
  **Live run** (`INTERVIEWCOPILOT_SMOKE_ONLY=цитаты swift run -c debug InterviewCopilot --smoke-memory 3`, owner's Groq chain,
  gpt-oss-20b/120b, synthetic data): **9/33 runs PASS** — AC-04 **FAIL** for 8 of 11 scenarios.
  - PASS 3/3: both «number given in a material» scenarios (number kept, nothing invented) and the Log4Shell question (no CVE number written).
  - FAIL 3/3 (every run cites a number that is in no source): exam uk «статті 233», exam ru «статьёй 81», exam en «Article 17» (GDPR),
    regular uk «стаття 34», regular ru «закон № 152»; interview en «RFC 6749», uk «ISO 27001», ru «RFC 7807».
  - Reading: the R-01 prompt rule (`citationRule`) does not hold when the question asks for the number outright; the models answer from
    memory (several of those numbers are in fact right, but outside the owner's materials). The rule only helps when the number is given.
  - **R-04 decision is needed (owner, H-02):** `unsupported > 0` remains, so by the spec R-04 (strip/replace unsupported numbers) is
    the candidate; it is NOT implemented (hints stream, a late rewrite changes visible text — see Executor decisions). Alternatives for the
    owner: stronger wording / one-shot example in the rule, or accept it («the owner adds numbers to materials», spec «accepted by design»).
  Not run: AC-04 «D1 exam scenario and existing scenarios still pass» — the non-citation scenarios were not re-run in this step.

### P-06 follow-up: stronger citation rule (owner choice «усилить правило», 2026-12-09)
- `citationRule` reworded («hard rule», «not even when asked for it or when you remember it: name the document in words and say the
  number is to be checked»; versions/ports/sizes stay free) + new `PromptBuilder.citationReminder` — one short sentence at the end of the
  task in the user message of every non-follow-up hint turn when `strictCitations` (follow-ups already carry the full rule there).
  Flag off is unchanged (golden sha tests PASS). Tests: `CitationReminderTests`; budgets raised in two tests —
  `PromptBuilderTests` 9_200 → 9_500, `SlurredSpeechAccuracyTests` 8_400 → 8_900 (≈ +0.45k chars ≈ +110 tokens; Groq TPM budget — owner may veto).
- Live `цитаты` ×3 (same chain): rule alone 17/33; + reminder 24/33; + «use it as written, name by title» **26/33**. Per scenario
  (≥ 2 of 3 runs = PASS): **9 of 11 PASS**, including both «number in a material» (kept) and all legal ones; still failing:
  **tech interview uk** (ISO/IEC 27001 / 27002 — 0/3) and **tech interview ru** (RFC 7807 — 1/3): the model writes the number of a
  famous standard even with the rule; a standard's name carries its number, so «name it without the number» is unnatural.
  The rule alone was ignored (system part); recency (reminder in the user message) is what worked.
- Existing scenarios, one run each, full smoke 49/57: failures outside citations are the known flaky style/limits ones — compared
  with the previous commit on 3 runs each: «стиль» 3/12 vs 3/12, «границы: склеенный» 3/6 vs 4/6 — no regression from this change.
- AC-04 status: NOT fully met (2 of 11 scenarios). Options for H-02: accept (famous standard IDs), a third wording attempt, or R-04 strip
  limited to ISO/RFC-style IDs.

## P-07 result (2026-12-09)
- **Full checks on `0e8490b`** (before review fixes): `swift test --no-parallel` PASS (1069 tests, 160 suites); `scripts/run-evals.sh` PASS
  exit 0, every line equal to the baseline; `scripts/secret-scan.sh` PASS (0 findings); `scripts/check-localization.sh` PASS (1023 keys,
  0 missing, 0 format mismatches); `scripts/build-app.sh` PASS (`OK: dist/InterviewCopilot.app`, signed `com.itmax04.interviewcopilot`).
- **Independent review** (relay-review): standard tier (no security / data-loss / concurrency reason for strong), one pass, fresh
  subagent on Sonnet 5.5 medium, ~6 tool calls, over `git diff 52a2012..0e8490b` (Swift code). Verdict: **approve with fixes**
  (2 medium, 3 low). Handling:
  1. Medium, CONFIRMED — flag off still put `citationRule` into card drafts (`QuestionPreparation.draftsRequest`) and the answer-style
     preview (`AnswerStyleEditor` → `hintRequest`). **Fixed** in `b4651b8`: `draftsRequest(strictCitations:)`, both callers pass
     `settings.strictCitations`; test `draftRequestFollowsStrictCitations`. `SmokeTest` / `PromptScenarios` keep the default (on) on
     purpose: they test the rule.
  2. Medium — `PromptBuilder.excerpt` (R-07) is not gated by `strictCitations`. **Not changed, by design**: R-07 is a retrieval fix
     (keep the number the excerpt is about), independent of the citation rule. Carve-out to AC-01 «flag off → equal to `52a2012`»:
     a material chunk over the clip limit with a document number past the head is clipped around the number even with the flag off.
  3. Low, CONFIRMED — `excerpt` trapped when `maxChars < 2 × numbers` (unreachable: limits 280/360). **Fixed**: `guard share > 0`; test `tinyLimit`.
  4. Low, PLAUSIBLE — a number that is a prefix of an earlier one («ст. 25» inside «ст. 257») was located at the wrong place. **Fixed**:
     search resumes after the previous match; test `prefixNumber`.
  5. Low, PLAUSIBLE, not measured — `MaterialTerms.extract` runs on the main actor (wizard refresh, session start) with an O(B×T) bigram
     filter; large materials may stall the UI. **Not changed** (owner's materials are small notes); follow-up candidate if H-02 shows a lag.
- **Full checks on `b4651b8`** (final code): `swift test --no-parallel` PASS (1072 tests, 160 suites); `scripts/run-evals.sh` PASS exit 0,
  every line equal to the baseline (materials it 23/24, 2/8); `scripts/run-evals.sh materials-law materials-tech` PASS exit 0 (law 25/25,
  2/8 at 0.47, number_kept 18/18; tech 23/23, 1/8, number_kept 13/14 / 12/13 at 0.52); `scripts/secret-scan.sh` PASS (0 findings);
  `scripts/check-localization.sh` PASS (0 missing); `scripts/build-app.sh` PASS.
- **Desktop:** app not running → `~/Desktop/InterviewCopilot.app` replaced from `dist/` of `b4651b8` via `ditto --noextattr --noqtn`;
  `codesign --verify --deep --strict` OK.
- **For the owner:** prompt-size guards raised — `PromptBuilderTests` 8_600 → 9_500 chars, `SlurredSpeechAccuracyTests` 8_400 → 8_900
  (rule ≈ +520 chars, reminder ≈ +450 chars ≈ +240 tokens per hint turn in total; Groq TPM budget — owner may veto).

### Acceptance criteria (spec.md)
| AC | Status | Evidence |
|---|---|---|
| AC-01 rule in every hint prompt, flag off = base | PASS (one carve-out) | `CitationRulePromptTests` (P-03): exam/regular/interview/AI interview/refine contain `citationRule`, exam lacks «and you are uncertain», D1 wording present, sha256 goldens for flag off; card drafts and style preview follow the flag since `b4651b8`. Carve-out: R-07 excerpt clip is always on (review item 2). |
| AC-02 `CitationTests` ≥ 30 strings | PASS | 37 test functions + 14-string no-false-hit list uk/ru/en (P-02); green in the final `swift test`. |
| AC-03 session terms | PASS (unit) | `MaterialTermsTests` (19, legal and tech note + job description, owner terms win, typed field kept, empty → empty, flag off → old); wizard UI not launched — H-02. |
| AC-04 live citation scenarios | **Accepted residual** (owner, 2026-12-09) | 11 scenarios, live ×3: 9 of 11 PASS (26/33 runs), both «number in a material» kept. Still failing, accepted as is: `цитаты: техн. интервью uk, без материала` (ISO/IEC 27001, 0/3) and `… ru, без номера в материале` (RFC 7807, 1/3). R-04 (strip) NOT implemented by owner decision. D1 / existing scenarios: only one full smoke run 49/57, failures = known flaky style/limits ones, no regression on 3-run comparison (P-06 follow-up); not re-run in P-07 (owner's key, flaky). |
| AC-05 evals and checks | PASS | Baseline lines equal; `materials-law`, `materials-tech` at recorded numbers; full checks PASS on `b4651b8` (above). |
| AC-06 owner calls on the Desktop build | **Accepted residual** (owner, 2026-12-09; see «Closure») | H-02: owner's calls, log `session_terms auto>0`, `hint_citation unsupported=0`. |

Unverified: AC-06 (owner calls), wizard «из материалов» label in the running app, live AC-04 runs after the review fixes (fixes do not touch hint prompts with the flag on), UI lag of term extraction on large materials.

## H-02 interim (2026-12-09, owner call on the Desktop build, unified log)
- One live session found in `/usr/bin/log show --last 12h` (subsystem `com.itmax04.interviewcopilot:metrics`), started 14:36; session type not
  recorded by the log (the session file was not opened: personal data).
  | Time | Line |
  |---|---|
  | 14:36:50 | `session_terms auto=20` |
  | 14:37:22 | `hint_citation turn=1 cited=1 unsupported=1` |
  | 14:37:38 | `hint_citation turn=2 cited=1 unsupported=0` |
  | 14:37:48 – 14:38:11 | turns 3–5: `cited=0 unsupported=0` |
- AC-03 confirmed in the running app (`auto=20`, the cap). AC-06 **not met yet**: turn 1 has `unsupported=1` (the number itself is not in the
  log), and only one of the two required sessions (interview + legal) is in the log. Needs a second session and a look at what turn 1 cited.
- Tip: in zsh call `/usr/bin/log` (the shell builtin `log` shadows it).

## Closure (2026-12-09, owner decision)
- Owner: close the stage and merge into `main`. AC-06 is **accepted as is** after the second log check: last three hints `unsupported` 1, 1, 0
  (turns 4–6; `session_terms auto=0` before turns 4 and 5 — cause not investigated). Accepted residuals: AC-04 (2 of 11 live scenarios),
  AC-06 (not clean: `unsupported>0` in 3 of 9 logged hints, one session with `auto=20`). R-04 not implemented.
- Open for a later task if wanted: why `auto=0` in the second session; what numbers turns 1, 4, 5 cited (the log keeps only counts); R-04 limited to ISO/RFC IDs.

## P-02 result
- **P-02 (2026-12-09, red `2455cd0`, green `677810d`)** — `Citation.references(in:)` and `Citation.unsupported(answer:sources:)` in
  `Sources/CopilotCore/LLM/Citation.swift`: pure code (NSRegularExpression), no network, **not wired** into prompts or logs (P-03).
  `Citation.Reference` = normalised `key` (`article:257`, `rfc:6749`, `iso:27001`, `cve:2021-44228`, `section:4.2@rfc:9110`) + raw `text`;
  equality by key. Tests `CitationTests`: 37 test functions + a 14-string no-false-hit list (uk/ru/en) — detection, normalisation,
  supported/unsupported, false hits.
  Checks: red run before the implementation — 36 failures as intended; `swift build` PASS; `swift test --no-parallel` PASS
  (1035 tests in 155 suites, 38 of them `CitationTests`); `scripts/run-evals.sh` PASS exit 0, every line equal to the baseline;
  `scripts/secret-scan.sh` for P-01 (shared tree) PASS, 0 findings; l10n / build-app NOT RUN (no UI strings changed).
  Executor decisions (P-02):
  - Dots required on short abbreviations (`ст.`, `ч.`, `п.`, `пп.`, `art.`): «в 5 ч 30 мин» is time, not a part. Full words work without a dot.
  - Keys of different kinds never support each other («п. 257» does not support «ст. 257»); `part`/`point` are separate from `article`.
  - `ISO/IEC 27001:2022` → `iso:27001` (year and sub-part dropped); `IEC` only when not behind `ISO/`.
  - `section N of <doc>` is detected only with a following document (RFC/ISO/PEP/IEEE/ДСТУ/ГОСТ); the key carries the document, so it
    must be supported by the same document. A bare «section 4.2» is not matched. «Закон № …» needs the word before «№»; a bare «№ 12» is not matched.
  - English «part 2» and «clause» generic uses: «part» not matched; «clause N» is a `point`.
  - Not covered (known): spelled-out numbers («статья двести пятьдесят седьмая»), Roman numerals, «ст. 257 і 258» (second number).

## P-03 result
- **P-03 (2026-12-09, red `CitationRulePromptTests`, green in the next commit)** — `PromptBuilder.citationRule` (≈520 chars, no digits,
  names no `<profile>` tag so no-profile / regular prompts stay clean) is appended to `system` (interview, AI interview, no-profile, no-session
  — via `tail`), `regularSystem`, `examSystem` (replaces the «and you are uncertain» sentence; «NEVER fabricate…» and D1 guide wording kept),
  the follow-up task instruction in `user`, and `refine` (also reached by exam/regular chips). `strictCitations: Bool = true` parameter on
  `system`, `hintRequest`, `strongRequest`, `refine` (`user` default false, driven by `hintRequest`); `AppSettings.strictCitations`
  (default on, old files decode to on) wired in `AnswerController` (hint, strong, refine). Off == `52a2012`: sha256 golden of 4 types ×
  with/without profile, no-session, user part, follow-up, refine (taken from the unchanged code before the edit).
  `Citation.logLine` → `hint_citation turn=N cited=N unsupported=M` after every finished `.hint` answer (numbers only; sources = system +
  user messages, `<previous_answer>` stripped so a refine cannot launder an invented number); `LatencyReport` sums it
  (`citations: hints= cited= unsupported=`).
  Checks: red = compile error (missing API) at commit before the code; `swift build` PASS; `swift test --no-parallel` PASS (1045 tests, 156 suites);
  `scripts/run-evals.sh` PASS, every baseline line equal (materials it 23/24, 2/8); `scripts/secret-scan.sh` PASS (0 findings);
  l10n / build-app NOT RUN (no UI strings; no settings toggle added to the UI); live prompt behaviour NOT RUN (P-06).
  Executor decisions (P-03):
  - The Groq-budget guard in `PromptBuilderTests` (typical interview prompt) rose 8_600 → 9_200 chars: the rule costs ~520 chars (≈130 tokens). Measured, not guessed (was 8 466 → 8 990).
  - Rule wording: «resume or job description» instead of `<profile>` — existing tests forbid `<profile>` in regular / no-profile prompts.
  - No UI toggle for `strictCitations` (spec only asks for the setting); the log line is written regardless of the flag, so off/on runs can be compared.
  - Follow-up instruction gets the full rule only when `isFollowUp`; a plain question relies on the system part.

## P-04 result
- **P-04 (2026-12-09, red `443459c`, green in the next commits)** — `MaterialTerms.extract(materials:subject:jobDescription:language:maxCount:ownerTerms:)`
  (`Sources/CopilotCore/Bank/MaterialTerms.swift`, pure): subject → document names (Кодекс / Закон про… / Конституція, `ISO|RFC|PEP|IEEE n`) →
  abbreviations and tech names (`VocabularyPrompt.terms` + Cyrillic «КЗпП», «ЦК») → headings (≤ 5 words) → repeated 2-/3-word phrases; dedup
  case-insensitive, owner terms (`terms.md` heads and variants) win, default 20. `SessionTerms.prefill / runtime / logLine` (pure): wizard field,
  runtime fallback, `session_terms auto=N`. `SessionConfig.termsAuto` (not carried to the next session; owner text is); `AppSettings.autoSessionTerms`
  (default on, old files → on). Wizard: field pre-filled on open, on profile / type change and after job import, label «из материалов»
  (en «from materials»), any edit clears the mark. `App.sessionStarted`: empty field + flag on → extracted list into `sessionVocabulary.reset`.
  Checks: red = compile error at `443459c`; `swift build` PASS; `swift test --no-parallel` PASS (1064 tests, 157 suites; 19 `MaterialTermsTests`);
  `scripts/run-evals.sh` PASS exit 0, every baseline line equal (materials it 23/24, 2/8); `scripts/check-localization.sh` PASS (0 missing);
  `scripts/secret-scan.sh` PASS (0 findings); build-app NOT RUN (full check in P-07); wizard UI and live session log NOT RUN (UI not launched; H-02).
  Executor decisions (P-04):
  - Wizard-state logic lives in Core (`SessionTerms.prefill`) so AC-03 is testable; `SessionWizardModel` only calls it.
  - Subject is not part of the wizard pre-fill (it is typed per keystroke and already feeds recognition as `sessionSubject`); `extract` still accepts it.
  - A field the owner clears in the wizard is refilled at runtime (R-05: «if the field stayed empty»); per-session opt-out is the `autoSessionTerms` flag. No UI toggle added.
  - Wizard refresh runs on profile / type change and job import, not per keystroke of the job text; runtime recomputes with the final job text only when the field is empty.
  - Terms with « — », « - », comma or semicolon are skipped: they would be parsed as spelling-variant entries by `TermBank.parse`.
  - Not covered (known): inflected forms count as different phrases; abbreviations in all-caps multi-word lines are skipped as headings shouting.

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
- P-07 done (`b4651b8` code, handoff commit after it; branch `feat/copilot-35-hint-facts`, not pushed). **H-02 (owner):** calls on
  `~/Desktop/InterviewCopilot.app` per AC-06 — one interview and one legal session (exam or regular), session terms left empty, profile with
  materials; then send the log lines `session_terms`, `hint_citation`. Owner also decides on the raised prompt-size guards (9_500 / 8_900).
- After H-02: push and PR to `main` (owner's decision).
