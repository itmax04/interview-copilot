# COPILOT-42: Spec

Status: executor scope from the parent session's brief (items a–d) and the live evidence in `intent.md`. Evidence per AC
in `handoff.md`; design choices in «Executor decisions».

| R | Requirement | AC |
|---|---|---|
| R-01 | Check prompt (`QuestionCheck.systemPrompt`): (1) a misheard word is restored only to an ordinary word of the language that sounds the same, or to a term written in the pending phrases, the new text, the answered question or the term list; a term found nowhere in the input is never written — the words stay as heard; (2) no example names a restored term that is absent from its own text or term list (the «cache invalidation» example goes); (3) pending phrases that repeat the question heard differently give that question once, without the misheard lead-ins; (4) a sentence that starts with a sound-alike of «Що таке» / «Что такое» («все-таки», «все таке», «ще таке») and names a term is that question | unit tests on the prompt text; new `question-check` cases with `must_not_contain`; live smoke (R-07) |
| R-02 | Novel-term guard (`QuestionCheck.novelLatinWords`, applied in `QuestionChecker.check`): a Latin-script word of 4+ letters in a `question`'s `clean` that matches no word of the input (pending, new text, answered question, subject, terms) exactly or by a rough consonant skeleton across Latin / Cyrillic → `clean` becomes the raw merged text (pending + new text), verdict stays `question`; the outcome carries the count; the gate logs `question_check_guard turn= novel=` (count only); the smokes print it | unit tests (red first): invented «cache invalidation» from «Cash One» is caught; «кафка» → «Kafka», «докер» → «Docker», a term from the list, Latin words of the input pass |
| R-03 | Lead-in repair (`GluedWords`, deterministic): a sentence that starts with «все-таки», «все таки», «все таке», «ще таке», «ще таки», «що таки» (uk) or «все-таки», «всё-таки», «все таки», «всё таки» (ru), followed by 1–3 words up to the sentence end, the first of them not a pronoun / function / evaluative word → «Що таке …?» / «Что такое …?» (language from the text's letters, else the session language); counted as a repair | unit tests; catalog kind `leadin` (restored ≥ 90 % per language) and `leadin-clean` real sentences (0 changed) in `copilot-eval gluing` |
| R-04 | The check-input repair is logged: `glued_words turn= stage=check repaired= leadin= suspects= ms=`; the delivered repair keeps its line with `stage=deliver`; counts only | unit test of the line; gate test that the check input is repaired |
| R-05 | Lexicon: general (non-IT) uk / ru words the macOS dictionaries miss, found by a probe over the repository's synthetic texts, are known (`GluedWords.commonStems`); «різняється» and its forms are not suspects | probe output in `handoff.md`; unit test; catalog `clean` / `heldout` changed not worse than COPILOT-41 |
| R-06 | Whisper vocabulary prompt with Cyrillic IT terms (`RecognitionVocabulary.prompt(itTerms:)`, off by default): measured on a new synthetic `stt-prompt` IT set (local `whisper-large-v3` q5, `say` audio, clean + noise); the app sends it only if `it` has more term hits than `bank` and no more bank / owner intrusions or decoy words (COPILOT-32 R-20 rule) | `copilot-eval stt-prompt --cases evals/stt-prompt/it-cases.json` output in `handoff.md`; adopted or not, with the numbers |
| R-06b | (peer finding 2026-12-10) Cyrillic owner terms in the Whisper prompt: the live Groq prompt is `RecognitionVocabulary.prompt` (limit 360 chars / 420 UTF-8 bytes: previous question, subject, Cyrillic card phrases); profile and typed session terms are NOT passed (`ownerTerms` off since COPILOT-32 R-20); `VocabularyPrompt` (ASCII only, 200 chars) feeds only `keywords` (Deepgram / Speechmatics). Measure policy `terms` (profile + session terms, spoken form, 10–30 terms) against `bank` on the IT set with a synthetic owner list that has «кешування», and decide the budget split (previous question → subject → owner terms → card phrases → IT list) | `copilot-eval stt-prompt --cases evals/stt-prompt/it-cases.json` with `ownerTerms` added to the IT set: term hits / intrusions per policy in `handoff.md`; live with / without the list for «кешування» only with the owner (H-01) |
| R-07 | Live, only with the owner's Groq quota (H-01): `--smoke-question-check` on the new `inv-` / `lead-` cases and the full set — the new cases pass, no regression against the COPILOT-41 run (questions 33/34 measured earlier, junk 16/16) | live smokes in `handoff.md` (NOT RUN until H-01) |

## Out of scope
- Real-word sound-alikes inside a sentence («вік потоку», «новіші потреби») and garbled sentences («ще такий індекс був
  з …»): no deterministic signal; they stay with the LLM check.
- Restoring a sound-alike non-word to a known term by a one-letter vowel change («кушування» → «кешування»): possible
  with the COPILOT-41 lexicon, but it is a separate repair kind with its own false-change risk — a later task.
- The speculative draft path (unchanged since COPILOT-41).

## Risks
- The guard sends the raw text on a legitimate English restoration the skeleton does not match (e.g. a term spoken in
  Cyrillic with an unusual spelling). Cost: the hint sees the raw words (as on fail-open), not a lost question.
- The lead-in repair could turn a real «все-таки <word>.» remark into a question. Guarded by the 1–3 word limit, the
  sentence start and the stop list, and measured by `leadin-clean`.
- A Whisper prompt with generic terms can push those terms into the transcript (COPILOT-32 AC-10 saw one intrusion with
  owner terms) — hence measure first, adopt only on evidence.
