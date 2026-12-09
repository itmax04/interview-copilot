# COPILOT-35: Spec — hint facts: no invented citation numbers, session terms from materials

ID: COPILOT-35-spec · Status: **approved** (H-01, owner, 2026-12-09: defaults accepted + amendment A1 — every rule applies to all session types and domains, not only law exams) · Date: 2026-12-09 · Intent: `intent.md`

## Baseline (`main` `52a2012`, 2026-12-09, `scripts/run-evals.sh` exit 0)
turn 36: premature 0, missed 0/26, mean 791 ms · turn-glue 49: missed 0/49 · turn-manual 21: missed 0/21 ·
bank 51: top1 94.9 %, top3 100 %, false 0/12 · filter-text 236/236 · exam-followup 58/58 · memory 8/8, 0/2 ·
materials: found_in_top4 23/24, unrelated_with_fragments 2/8. `copilot-eval materials --verbose`: MISS «реентерабельность
акторов»; EXTRA «conflict with your manager» → 0.52 and «зарплатные ожидания» → 0.55, both the same en chunk
(«Questions to ask the interviewer…»). Both are ≥ 0.52, so the compact-budget gate of the hint path keeps them too.

## Current behaviour (code on `52a2012`)
- `PromptBuilder.examSystem`: «NEVER fabricate or guess specific article numbers … If the exact article number is absent
  from <materials> **and you are uncertain**, state the rule … without inventing a fake article number». `system`
  (interview) and the regular-call prompt have no article rule; both allow «answer from your own knowledge». Refine
  «Пример» (exam) says «never invent article numbers»; «Подробнее» limits candidate facts only.
- Main hint path (`PromptBuilder` line ~581) always uses `compactBudget: true`: material excerpts with score ≥ 0.52,
  2–3 of them, each clipped to 280 characters; `MaterialIndex.search` itself uses `minScore` 0.47, limit 4.
- Terms: `SessionConfig.terms` (wizard field, owner only) + profile `terms.md` → `TermDictionary`, STT keywords
  (`RecognitionVocabulary.keywords`, owner terms first) and the question check (`mergedTerms`, owner terms + auto
  keywords). Auto keywords from materials are single words by frequency (`topMaterialTerms`), ≥ 4 letters; not shown
  to the owner; multi-word terms and code names are never extracted.

## Requirements
- **R-01 Narrow citation rule, every hint prompt (A1).** One shared rule (`PromptBuilder.citationRule`) in all three
  hint system prompts — `examSystem` (exam), `regularSystem` (regular call) and `system` (interview **and** AI
  interview, which fall through to it) — and in the refine / follow-up instructions: «Write the identifying number of a
  document or of its provision — an article, part, clause, section or paragraph of a law, code, regulation, standard or
  specification; the number or date of a law or regulation; a standard or specification ID (ISO/IEC, ДСТУ, ГОСТ, RFC,
  PEP, CVE and similar) — **only** if that exact number appears in <materials>, <cards>, <active_topic>, <profile>
  (resume, job description), the question/<transcript> or the owner's instructions. Otherwise name the document or the rule without any number.
  Versions of products and languages, status codes, ports, sizes and other technical values are not citations: the
  rules above apply to them.» Replaces the exam loophole («and you are uncertain»). D1 wording (COPILOT-24 R-01, R-02)
  and the existing rules on numbers about the candidate are unchanged and still present (test).
- **R-02 Citation detector (pure code, no network).** `Citation.references(in:)` finds citation numbers in uk/ru/en:
  legal — «ст. 257», «статья/стаття 257», «ч. 2 ст. 3», «п. 4», «пункт», «частина», «Article 12», «§ 5», «Закон № 2464»;
  standards and specs — «ISO 27001», «ISO/IEC 27001:2022», «ДСТУ 3008», «ГОСТ 34», «RFC 6749», «PEP 8»,
  «CVE-2021-44228», «IEEE 802.11», «section 4.2 of RFC …». `Citation.unsupported(answer:sources:)` returns cited
  numbers absent from the sources (normalised: «ст.257» == «статті 257», «RFC6749» == «RFC 6749»). Versions
  («Swift 6», «Java 21»), HTTP codes, years, money, percentages are not matched. Used by evals, live scenarios and the
  log; unit tests on synthetic strings.
- **R-03 Observability.** After each finished hint: `hint_citation cited=N unsupported=M` (numbers only, no text) in the
  session log; `copilot-eval latency` (log audit) sums them. Lets the owner run be audited by numbers.
- **R-04 Strip unsupported numbers (optional; off at H-01).** When the hint is complete, an unsupported citation is rewritten
  to the bare document name («за ст. 233 КЗпП» → «за КЗпП», «RFC 6749» → «RFC»: only the number
  is removed, nothing is rewritten by a model). Default: **off** (the hint streams; a late rewrite changes
  text the owner may be reading). Adopted only if R-01 leaves `unsupported > 0` in the live scenarios (AC-04).
- **R-05 Session terms from materials (A1: every session type).** `MaterialTerms.extract(materials:subject:jobDescription:language:maxCount:)`
  (pure code): terms from the active profile's materials, the session subject and, for interviews, the session's job
  description — document names (codes, laws, standards: «Кодекс законів про працю», «ISO 27001»), abbreviations as
  written in the text («КЗпП», «ЦК», «CQRS», «SLA»), technology and product names (Latin words with an inner capital,
  digits or all capitals, known products — `VocabularyPrompt` rules), headings, and repeated two-/three-word phrases
  in Cyrillic or Latin («трудове право», «позовна давність», «event sourcing»); dedup by `TermBank.head`, owner terms
  win; default `maxCount` **20**.
  - Wizard: when the session's «Термины на эту сессию» field is empty and the profile has materials, the field shows the
    extracted terms as a pre-filled, editable value (marked «из материалов»); the owner can clear or edit it. A field the
    owner typed is never overwritten.
  - Runtime: the same list is used as session terms if the field stayed empty (e.g. a session started from the menu),
    feeding `TermDictionary`, STT keywords and the question check exactly like owner session terms.
  - Terms are kept in memory and in the session config only; never logged as text (`session_terms auto=N` count only).
- **R-06 Materials eval on two domains (A1).** Two new synthetic sets (invented notes with citation numbers inside the
  text, ≥ 12 chunks each): `evals/materials-law/` (uk, ru: labour law, civil procedure, limitation periods) and
  `evals/materials-tech/` (uk, ru, en: security and standards, auth protocols, a company's engineering process — ISO,
  RFC, CVE numbers inside). Cases per set: ≥ 12 clean questions, ≥ 6 STT-garbled variants of them (a term replaced by a
  similar-sounding word, as in F-4, invented), ≥ 6 unrelated questions (personal / behavioural interview questions
  among them — the shape of today's two EXTRA hits). `copilot-eval materials` gets `--set it|law|tech` (`it` = the
  existing set, unchanged, the regression guard); it reports found_in_top4, unrelated_with_fragments at the search
  threshold **and** at the hint gate (0.52), and `number_kept` — whether the expected citation number survives the
  280-character clip of the excerpt. `scripts/run-evals.sh` runs `materials-law` and `materials-tech`. Thresholds are
  set from the first measurement (recorded in `evals/README.md`), not guessed.
- **R-07 Retrieval fix only on evidence.** If R-06 shows a defect in any set (garbled questions miss, unrelated questions get a
  chunk, or the citation number is clipped), the plan picks the smallest fix: query = text corrected by the
  question check (if it already exists for the turn), clip around the best-matching sentence instead of the head, or a
  different gate. The IT set must not get worse (≥ 23/24, ≤ 2/8). No fix if R-06 is clean — the result is recorded.
- **R-08 Flags.** `AppSettings.strictCitations` (R-01/R-03, default **on**: the current behaviour is the defect) and
  `AppSettings.autoSessionTerms` (R-05, default **on**). Off == exactly the current prompts / terms (tests).

## Acceptance criteria
- **AC-01** Red tests first, `PromptBuilderTests`: every hint system prompt (exam, regular, interview, AI interview) and refine
  instruction contains `citationRule`; the exam prompt no longer contains «and you are uncertain»; the D1 guide
  wording is still present; flag off → prompts equal to `52a2012`.
- **AC-02** `CitationTests`: ≥ 30 synthetic strings (uk/ru/en, legal and technical) — detection, normalisation,
  supported vs unsupported, no false hits on versions, HTTP codes, years, money, percentages, list numbers, times.
- **AC-03** `MaterialTermsTests` and wizard-state tests: from a synthetic legal note (code names, abbreviations) **and** a
  synthetic tech note + job description (technologies, abbreviations, phrases),
  owner terms win, an owner-typed field is not overwritten, empty materials → empty list, flag off → old behaviour.
- **AC-04** Live scenarios (`PromptScenarios`, run `--smoke-memory 3`, needs the owner's key), uk / ru / en:
  ≥ 4 legal questions (exam and regular) and ≥ 4 technical interview questions about standards/specs (interview type)
  with no number in the materials, plus ≥ 1 of each with the number in a material excerpt. PASS: `unsupported == 0` in
  ≥ 2 of 3 runs per scenario; the excerpt's number is kept when given; the D1 exam scenario (COPILOT-24 AC-06 d) and
  the existing interview scenarios still pass. NOT RUN without a key — stated so in the handoff.
- **AC-05** `scripts/run-evals.sh` PASS with every baseline line equal or better (`materials` it-set ≥ 23/24, ≤ 2/8),
  plus `materials-law` and `materials-tech` at their recorded thresholds; `swift test --no-parallel` PASS; full checks
  (`CLAUDE.md`) PASS on the final commit.
- **AC-06** Owner calls (H-02) on the Desktop build, session terms left empty, profile with materials: one interview and
  one legal session (exam or regular). `session_terms auto>0`, `hint_citation unsupported=0` on every hint, the key
  terms recognised (owner's judgement, no repeats of the question). Audited by numbers from the log.

## Risks
- The model drops correct, well-known numbers too («RFC 6749», «ISO 27001», a famous article) — less useful hints.
  Accepted by design (A1): the owner adds the numbers to materials or cards; measured in AC-04 as «number kept when given».
- Auto terms add noise to STT keywords (wrong bias) — capped at 20, owner terms first, flag to turn off.
- Detector false positives on ordinary numbers → only counted in logs/evals while R-04 is off.
- The garbled-question set is invented and may not match real STT errors; AC-06 checks live.

## Defaults (accepted at H-01, 2026-12-09)
- R-01 applies to all session types (confirmed by A1); R-04 (strip) off; auto terms on, max 20, shown in the wizard;
  eval sets law (uk, ru) and tech (uk, ru, en); retrieval fix only on evidence (R-07).
