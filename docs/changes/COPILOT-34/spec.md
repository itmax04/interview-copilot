# COPILOT-34: Spec — separate questions must not be glued

ID: COPILOT-34-spec · Status: **approved** (H-01, owner, 2026-12-09, all defaults) · Date: 2026-12-09 · Intent: `intent.md`

## Current behaviour (code on `9086213`)
- `TurnDetector.phraseFinal`: `inWindow = !manual && glueOpen && !ownerSpokeSinceFire && start − glueFiredAt ≤ glueWindowMs (4000)`;
  `continuing = inWindow`. `activeGluePrefix()` then returns the previous turn text, `fire` builds a `Turn` with the same
  id (`isContinuation`, `previousText`, `newPartText`, `glueGapMs`), `TurnController.emit` logs `glued=1`, and the hint
  is rebuilt on the joined text. Draft (`draft(at:)`) also uses the glued text.
- `QuestionGate.submit`: continuation → check input has `answeredContext`; `incomplete` / long `not_question` →
  `armAutoAnswer` (4 s) with no limit per chain.

## Requirements
- **R-01 New question ends gluing.** A phrase that *is a complete question on its own* is never a continuation: it
  starts a new turn (new id, own hint) even inside the glue window. «Complete question on its own» (default rule,
  H-01 may change thresholds): ends with `?` **and** ≥ `glueNewQuestionMinWords` (default **4**) words **and** does not
  start with a continuation word / lowercase-conjunction opener («а якщо», «и в», «and when»…). Pure text rule in
  `TurnDetector` (testable with a mocked clock); no network.
- **R-02 Answered question closes the glue to full questions only.** After the previous turn was answered with a
  `question` verdict, a new phrase glues only if it looks like a tail: ≤ `glueTailMaxWords` (default **3**) words, or
  starts with a continuation word, or the previous text `looksUnfinished`. Otherwise R-01-style «new turn». A
  not-yet-answered lead-in (`incomplete`, pending text) keeps the current behaviour: tails glue within the window.
- **R-03 Question-check arbitration (optional, H-01).** For a borderline phrase (4+ words, no `?`, inside the window)
  the check receives `answeredContext` and may return `question` for a standalone question; `QuestionGate` then
  delivers it as a **new** turn id, not `asAnswered(continuation)`. Default: **off**; adopted only if the rule-only
  R-01/R-02 leave real cases unresolved in the evals.
- **R-04 No repeated auto-answers on fragments.** `armAutoAnswer` (a) fires at most once per turn chain
  (a second `incomplete` on a continuation of an already auto-answered chain does not arm it), (b) is not armed when
  the pending text has < `autoAnswerMinWords` (default **4**) words in total, (c) never re-answers text that was
  already answered (the answered text is excluded from `pending` after `auto_after_wait`). Manual/forced bypass
  unchanged; fail-open unchanged.
- **R-05 Fragment pile cap.** More than `fragmentGlueMax` (default **3**) consecutive fragments (< 3 words each) are not
  glued onto one turn; the pile is checked as it is (the check already sees `pending`). H-01 may drop this.
- **R-06 Observability.** `turn_glued` log gets `reason=tail|unfinished|window` and a new `turn_unglued` line
  (`reason=new_question|answered`, `gap_ms`, `words`) — numbers only, no text; `copilot-eval latency` counts both.
- **R-07 Flag.** `AppSettings.separateQuestions` (default **on**, because the current behaviour is the defect;
  H-01 may flip it to off-by-default like COPILOT-33). Off == exactly the current behaviour (test).

## Acceptance criteria
- **AC-01** Red tests first (`TurnGlueTests` additions): three complete questions 3.5 s apart → 3 turns, ids 1/2/3,
  `isContinuation == false`; lead-in + 2-word tail 2 s later → one glued turn (as today); lead-in with dangling
  «який» + long tail → glued; a question after an answered turn, 4+ words with «?» → new turn; backchannel unchanged.
- **AC-02** `QuestionGate` tests (mock clock/sleep): `incomplete` twice in one chain → one `auto_after_wait`;
  fragments < 4 words total → none; flag off == old behaviour.
- **AC-03** Synthetic eval cases in `evals/turn/glue.jsonl` (no real speech): the PID-62089 shapes as invented
  sentences (3 separate questions at 3.5 s gap, 4 fragments, lead-in + tail). `scripts/run-evals.sh turn-glue` every
  case passes; `turn`, `turn-manual` unchanged.
- **AC-04** `swift test --no-parallel` PASS; full checks (`CLAUDE.md`) PASS on the final commit.
- **AC-05** Owner call on the Desktop build: separate questions give separate hints (no `turn_glued` with a gap > 2 s on
  complete questions), ≤ 1 `auto_after_wait` per chain, no real continuation lost. Audited by numbers from the log.

## Risks
- A real long continuation after a pause (a question split in the middle, 4+ words, «?» at the end) is now a new turn →
  two hints instead of one. Mitigation: continuation-opener rule (R-01) and `looksUnfinished` previous text; measured on
  evals; flag to turn off.
- Short real follow-ups («А статья?») must still glue/answer: R-02 keeps ≤ 3-word tails glued (COPILOT-22/29 cases).

## Defaults for H-01 (owner may change)
- New-question rule: «?» + ≥ 4 words + no continuation opener (a phrase the check would call `question` is not
  used for gluing in the first version — R-03 off).
- Tail ≤ 3 words; auto-answer minimum 4 words, once per chain; fragment cap 3; flag on by default.
