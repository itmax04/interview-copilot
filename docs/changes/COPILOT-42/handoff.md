# COPILOT-42: Handoff

ID: COPILOT-42-handoff · Branch: `feat/copilot-42-term-restore` (from `main` `04384bb`).

## Done
- `38c5406` P-01 task documents.
- `cbc6b27` P-02 red tests `TermRestoreTests.swift` (prompt rule, guard, lead-in, log line, common words) with
  compile-only stubs: 14 tests, 31 issues red; the «real remarks stay» guard green.
- `6b3cbb3` P-03 implementation:
  - R-01 check prompt: restore only to an ordinary word or a term already in the pending phrases / new text / answered
    question / term list, «Never restore to a term that appears nowhere in the input»; a repeated question is written once
    without the misheard lead-ins; a sound-alike of «Що таке» / «Что такое» + a term is that question. The English example
    «cash in validation → cache invalidation» (the likely source of the live invented term) is replaced by «cue → queue».
  - R-02 `QuestionCheck.novelLatinWords` / `guarded`, applied in `QuestionChecker.check`: a Latin word of 4+ letters in
    `clean` whose consonant skeleton (first 3 classes, Latin and Cyrillic mapped together: «кафка» ~ Kafka, «докер» ~
    Docker) matches no input word → `clean` = raw merged text, verdict `question`; `QuestionCheckOutcome.novelTerms`;
    gate log `question_check_guard turn= novel=`.
  - R-03 `GluedWords.restoreLeadIns` (step 0 of `repair`): sentence = «все-таки / все таки / все таке / все-таке /
    ще таке / ще таки / що таки / всё-таки / всё таки» + 1–3 words, no stop word, no verb ending, one word of 4+ letters →
    «Що таке …?» / «Что такое …?» (language letters, else `sessionLanguage` from the app settings: ru → ru, else uk).
  - R-04 `GluedWords.logLine(turn:stage:result:ms:)` → `glued_words turn= stage=check|deliver repaired= leadin=
    suspects= ms=`; the gate now logs the check-input repair (`stage=check`), the delivered repair is `stage=deliver`.
  - R-05 `GluedWords.commonWords` (exact forms, strictly known) + particles «б», «ж» as standalone single letters.
- `f4eb322` P-04 evals: catalog kinds `leadin` (uk 100, ru 80) and `leadin-clean` (uk 13, ru 11) — catalog 1332 cases,
  `--check` PASS; `copilot-eval gluing` passes `leadin` ≥ 90 % and `leadin-clean` 0 changed; per-language detectors with
  the case language. `question-check`: `must_not_contain`, kinds `invented` (4), `leadin` (2), `repeated` (1), summary
  `no_invented` / `guarded` (CLI and `--smoke-question-check`).
- `22bb65b` P-05 R-06 code: `RecognitionVocabulary.prompt(itTerms:)` (default empty = prompt unchanged, unit test),
  `cyrillicITTerms` (12 uk + 12 ru), `copilot-eval stt-prompt --cases`, policy `it` + `it_intrusions`,
  `evals/stt-prompt/it-cases.json` (16 synthetic cases), fixtures `scripts/make-prompt-fixtures.py --cases`.

## Evidence

### R-03 / R-05 catalog (`copilot-eval gluing`, this Mac)
| lang | glued | tailglued | split | shift | clean changed | heldout changed / marked | leadin | leadin-clean changed |
|---|---|---|---|---|---|---|---|---|
| uk | 127/130 | 4/7 | 8/8 | 28/28 | 0/292 | 0/72 / 52 | 100/100 | 0/13 |
| ru | 136/136 | 5/8 | 8/8 | 27/28 | 0/311 | 0/72 / 38 | 80/80 | 0/11 |

COPILOT-41 numbers unchanged. `leadin-clean` was written together with the stop list and verb endings (one miss,
«Ще таке буває.», was fixed by adding 3rd-person verb endings) — so 0/24 is optimistic, like the COPILOT-41 case rules.

### R-05 dictionary probe (1031 Cyrillic sentences of the repository's synthetic texts: question-check, turn, memory,
bank, exam-followup, materials evals, `profile.example`, `PromptScenarios`)
- Before (COPILOT-41 `main`): 10 sentences changed — 4 intended (test texts with «відпотоку»), 6 false: «за просмотр»
  → «запросмотр» (join via the IT stem «запрос»), «проді» → «прод і», «созвоне» → «со звоне», «могли б» → «мог либ»,
  «трекері» → «трекер і», «зіставляємо» → «зі ставляємо». Suspects: real words the dictionaries miss, e.g. uk
  «шифруються», «мінімальності»; ru «распознавание», «подстройка», «экспоненциальной», «логистическую»,
  «претензионного», «двухфакторную» (plus IT jargon, typos and truncated stems in the test texts).
- After: 6 changed — the 4 intended, «за просмотр» (open, see «Next»), and «Ще таки цивільне право.» → «Що таке
  цивільне право?» — a correct lead-in repair: `PromptBuilder` and `PromptScenarios` already describe this phrase as
  a garbled «Що таке цивільне право».

## Executor decisions
- Scope (parent brief items a–d): all four taken; (b) is split into the prompt rule (R-01) and a deterministic guard
  (R-02), because the 20b check missed prompt-only restoration rules twice (COPILOT-39/40 live smokes). The lead-in
  sound-alike (R-03) is added from the same evidence (fragments «все-таки <term>.» were the lost question).
- (a) Whisper IT terms is measured before it is adopted (R-06), as owner terms were in COPILOT-32 R-20.
- Guard on Latin words only: the live invention was English; a Cyrillic invention cannot be told from a legitimate
  sound-alike restoration («новіші потреби» → «навіщо») by spelling, so it stays with the prompt rule.
- Guard action = raw merged text with verdict `question` (like fail-open), never `not_question`: losing a question is
  worse than answering the raw words.
- `commonWords` are exact forms, strictly known (they stop false splits of the word itself); stems were rejected because
  a loose stem made unrelated words known and enabled the «за просмотр» kind of join.
- The eval cases recreate the live pattern with varied wording (no session text copied); the catalog forbids the live
  phrases («таке кешування», «Cash One», «кушування»).
- The live prompt test file `RealWordRestoreTests` keeps its old asserts; `GluedWordsTests.logLine` moved to the
  staged format (R-04 changes the line on purpose).

## R-06 / R-06b measure (local `whisper-large-v3` q5, `say` audio, clean + noise, this Mac, 2026-12-10)
`copilot-eval stt-prompt --verbose` with `--cases evals/stt-prompt/it-cases.json` (16 cases × 2) and on the legal set
(19 cases × 2); both exit 0. Run on `9604d3e` plus the uncommitted owner terms, committed with `65152ba`.

| policy | IT WER | IT term hits /32 | IT intrusions / decoys | legal WER | legal term hits /54 | legal intrusions / decoys |
|---|---|---|---|---|---|---|
| none | 20.8 % | 18 | 0 / 0 | 10.7 % | 40 | 0 / 0 |
| bank | 15.5 % | 23 | 0 / 0 | 8.3 % | 44 | 0 / 0 |
| context | 14.9 % | 22 | 0 / 0 | 12.7 % | 40 | 0 / 0 |
| guarded | 15.5 % | 23 | 0 / 0 | 9.9 % | 41 | 0 / 0 |
| terms | 12.5 % | 27 | 0 / 0 | 9.1 % | 42 | **owner 1 / decoy 1** |
| terms-guarded | 17.9 % | 19 | 0 / 0 | 9.5 % | 41 | 0 / 0 |
| it | 13.1 % | 27 | 0 / 0 | 10.7 % | **39** | 0 / 0 |

**Decision: neither `itTerms:` nor `ownerTerms:` is adopted; `App.updateRecognitionPrompt` is unchanged.** Both `terms`
and `it` beat `bank` on the IT set (27 vs 23) but fail the spec rule on the legal set: `terms` has 42 < 44 term hits plus
one owner intrusion and one decoy word, `it` has 39 < 44. No budget split (R-06b) is needed. The code stays off by
default. A later attempt would have to send the IT list only for IT subjects and be measured the same way.

## Checks
- P-02: `swift test --filter "TermRestore|NovelTermGuard|LeadInRepair|CommonWords"` → FAIL as intended (14 tests,
  31 issues) on `cbc6b27`.
- P-03/P-04: `swift test --filter "TermRestore|NovelTermGuard|LeadInRepair|CommonWords|GluedWords|RealWordRestore|QuestionCheck"`
  92 tests PASS; `QuestionGatePrecheck|QuestionGateLatency` intermittently FAIL 1 of 20 (`resetDropsThePrecheck`,
  `differentFinalIsCheckedAgainAndUsesTheFinalVerdict`) — the known pre-existing timing flakes (COPILOT-38/40 handoffs).
- `swift test` (full) on `22bb65b`: **PASS**, 1219 tests in 186 suites.
- R-06 / R-06b measure: done, table above (fixtures: `python3 -I scripts/make-prompt-fixtures.py --cases
  evals/stt-prompt/it-cases.json`, git-ignored audio).
- Review fixes (`41e07da`, no code change after `65152ba`): `swift test` **PASS**, 1222 tests in 186 suites;
  `copilot-eval gluing` **PASS**, 1344 cases: `leadin` uk 100/100, ru 80/80, `leadin-clean` 0/19 uk and 0/17 ru
  changed, the other rows as in the table above (COPILOT-41 numbers unchanged).
- Full checks on the same code: `scripts/run-evals.sh` **PASS** (exit 0), `scripts/secret-scan.sh` **PASS** (0 findings),
  `scripts/check-localization.sh` **PASS** (0 missing, 0 format mismatches), `scripts/build-app.sh` **PASS**.

## Review (2026-12-10, sdlc:reviewer, Sonnet medium, `04384bb..9604d3e`, verdict changes-required)
Fixes are in the commit «review fixes F-1..F-5, F-7» (`65152ba`), built and tested (see «Checks»); the fix diff was not
re-reviewed:
- F-1 (P1) guarded continuation of an answered question delivers `clean: nil` (keeps the glue heading); gate test added
  (`ScriptedChecker` got a `novel:` script).
- F-2 (P1) `.!?…` ends a sentence only before whitespace / end («Node.js» stays).
- F-3 (P1) lead-in stop list + prepositions / conjunctions / possessives; `leadInRemarkEndings` (past tense, 1st
  person) for words of 5+ letters, «-но» for 6+; 12 new `leadin-clean` rows (catalog regenerated, 1344 cases).
- F-4 (P2) source words are also joined in 2–3 for the skeleton; F-5 (P2) spelling variants (ch → к/х, soft g, «ign»,
  «sch») and doubled consonants collapsed.
- F-6 (P2) false negatives (short / colliding keys: Spring ~ «спрашивать») — accepted, not fixed: the guard is lenient
  on purpose. F-5 leftovers: spelled-out acronyms («эйч ти ти пи»), Java ~ «ява».
- F-7 (P3) reused exact precheck with a guarded verdict takes the final's text.

## Next
1. Done: PR #22 merged into `main` by the owner's decision (2026-12-10). COPILOT-42 is closed.
2. H-01 owner: live `--smoke-question-check` (`INTERVIEWCOPILOT_SMOKE_ONLY=inv-` / `lead-` / `rep-`, then the full set)
   on fresh Groq quota, never on a manual-test day. Live smokes are NOT RUN (R-07).
3. Later task: the COPILOT-41 IT-stem join «за просмотр» → «запросмотр»; a vowel-swap repair «кушування» → «кешування».

## Live check and state after merge (2026-12-10)
- PR #22 merged (`e595dc1`); build 37.657 installed in `/Applications` and on the Desktop (`scripts/install-app.sh`,
  signature verified). Branches kept.
- Owner's live test (session `2026-12-10T18-55-54`, uk, transcript not copied): owner reports no complaints; 8 of 8
  answers on topic, no invented term, the lead-in repair and «від потоку» worked. NOT RUN live: Russian questions, an
  ordinary «все-таки» remark, Groq smokes (H-01).
- Found: the post-session review listed a topic derived from the misheard «відпотоку» that the hint had received
  repaired. Cause not checked in code (assumption: the review reads raw utterances). Proposed as COPILOT-43
  (task card `task_89634b27` in the delivery session; not started).
