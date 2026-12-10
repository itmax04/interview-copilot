# COPILOT-45 — invented closing phrases kept out of the transcript

Branch `feat/copilot-45-invented-closing-phrases` from `feat/copilot-43-review-repaired-text` (`c48c903`).

## Problem
In a local session background speech in a foreign language was forced to `language=uk`. The recogniser answered with
the invented closing «Кінець брифінгу», which passed `HallucinationFilter`, reached both `utterances` and
`ownerUtterances`, and the post-session review judged the candidate by it.

## Change
- `HallucinationFilter`: «кінець брифінгу / брифінґу», «конец брифинга», «end of (the) briefing» are closing
  phrases, dropped at any length. A line made only of such closing sentences (for example the phrase twice) is
  dropped too. A longer sentence that contains the words is kept.
- Owner channel: it already used the same filter (a second `StreamingTranscriber`). The gap was the whole-audio
  re-decode (`QuestionRedecoder`, owner answer and question), whose result was not filtered: it now applies the same
  filter and, on a hit, the text of the single phrases is kept.

## Executor decisions
- The language variants (ru, en, «брифінґ») were not seen in the session; they are added as close variants.
- Already saved sessions and their reviews are not rewritten.

## Checks
- `swift build`: PASS. `swift test`: PASS, 1229 tests (new tests failed before the change).
- One earlier full run had 2 failures in `GluedWordsTests` (system spell checker); not reproduced alone, without the
  change or on the next full run: treated as flaky, not fixed here.
- `scripts/run-evals.sh`, `scripts/secret-scan.sh`, `scripts/check-localization.sh`, `scripts/build-app.sh`: PASS
  (build 37.665 in the worktree's `dist/`, not installed).

## Review
Self-review of the diff only (small change, no independent reviewer).

## Not verified
Live recognition (no live Groq smokes by the task) and the app UI.

## Next
PR https://github.com/itmax04/interview-copilot/pull/55 is open, no CI checks configured. Owner decides on the merge into `main`. Watch for other invented closings in later sessions.
