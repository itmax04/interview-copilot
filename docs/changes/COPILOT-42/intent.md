# COPILOT-42: Intent — restore misheard terms only to words the call already has

Status: started 2026-12-10 from the owner's live test on build 37.639 (`main` = `04384bb`, PRs #20 and #21 merged).
Branch `feat/copilot-42-term-restore` from `main` `04384bb`.

## Problem (owner's live test, 2026-12-10 16:47; the session file stays on the owner's Mac, nothing copied here)
1. A Ukrainian «що таке <term>» was asked several times. Whisper heard the lead-in as the real words «все-таки» /
   «все таке» and the term as an English phrase («Cash One») or a sound-alike non-word («кушування»).
2. The question check merged the fragments and wrote a different English term that nobody said («cache
   invalidation»), although the right Cyrillic term was in the same pending text. The hint answered the invented
   question. The invented term is the «meant» side of the English example in the check prompt (COPILOT-40), so the
   example itself taught it.
3. The lead-in fragments («все-таки <term>.») were `not_question`: right for the words heard, but the question was lost
   until a later fragment, and a stale fragment was glued to the next question.
4. The glued-word repair of the check input (COPILOT-41) leaves no log line, so a repaired «від потоку» left no trace;
   a real Ukrainian word the macOS dictionary misses («різняється») was a suspect.

## Idea
- Check prompt: a misheard word is restored only to an ordinary word that sounds the same or to a term that is already
  in the pending text, the new text, the answered question or the term list — never to a new term; no example that
  names a term absent from its own text; a question repeated in the pending phrases is written once.
- A deterministic guard after the check: an English word in `clean` that sounds like nothing in the input means the
  model invented it — the turn is answered on the raw text instead.
- A deterministic lead-in repair: a short sentence «все-таки / все таке / ще таке <term>» is «Що таке <term>?».
- Logs: the check-input repair gets its own `glued_words … stage=check` line (counts only).
- Lexicon: general words the macOS dictionaries miss, found by a probe, count as known.
- Whisper vocabulary prompt with Cyrillic IT terms (owner item 4, secondary): measured on a synthetic local set first;
  it enters the live prompt only if it helps with no new intrusions (the COPILOT-32 R-20 rule).

## Constraints
Synthetic data only; no utterance text in logs, commits or the PR; no TCC / Keychain changes; no force-push / reset /
merge into `main`. Groq quota is shared with the owner's manual tests (TPD 200K per model): live smokes only with the
owner's go-ahead, never on a day of a manual test.
