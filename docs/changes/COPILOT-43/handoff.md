# COPILOT-43: Handoff

ID: COPILOT-43-handoff · Branch: `feat/copilot-43-review-repaired-text` (from `main` `e595dc1`). Small fix; no separate
intent / spec / plan.

## Problem
The post-session review could name a topic taken from a misrecognised phrase that the live path had already repaired
(recognised «відпотоку», delivered to the hint as «від потоку»).

## Cause
`ReviewPrompt.transcriptText` (used by the summary, which names the topics, and by «Спросить ИИ») reads
`SessionRecord.utterances`, which keep the recognised text. The repaired / check-restored question is stored only in
`turns` and `exchanges`. Per-answer comments read `exchanges` and were already correct.

Also found: `utterances` are Parakeet text even when the hint used the Whisper re-decode of the question.

## Fix
- `SessionRecord.Utterance.restored` (optional, old files load): what the review reads instead of `text`; `""` — the line
  is part of the question stored on an earlier line; nil — `text`.
- `SessionRecord.restoreQuestion` / `QuestionLines` (chain of a continued question).
- `App.swift`: every turn is marked with the deterministic repair before the check; the delivered question replaces it in
  `answerTurn`.
- `reviseQuestion` (background Whisper pass) changes the line in place, so `restored` survives it.
- The history view (`timeline` text) still shows the recognised words.

## Evidence
- `ReviewRepairedTextTests` (synthetic): red before the fix for the summary and «Спросить ИИ» requests (6 issues), then
  5 tests PASS.
- `swift build && swift test`: PASS (1227 tests). `scripts/run-evals.sh`: PASS (exit 0).
- Delivery run (2026-12-10, same tree): `scripts/secret-scan.sh` with history: PASS (0 findings);
  `scripts/check-localization.sh`: PASS (1055 keys, 0 missing, 0 format mismatches); `scripts/build-app.sh`: PASS
  (`dist/InterviewCopilot.app`, built and signed).
- Review: self-review of the diff only (not independent); it found and fixed the lost chain head (`QuestionLines`).
- NOT RUN: live smoke in the app and a real Groq review (not allowed here). The `App.swift` wiring has no test (app
  target); `QuestionLines` covers its call order.

## Executor decisions
- The review reads the exact delivered question, so check restorations are covered too, not only the dictionary repair.
  It is the check's cleaned wording, so fillers it dropped are not in the review either.
- When a later recognition pass changes a line whose question differs from the recognised text, the delivered question
  wins; an unchanged question leaves no mark and the later pass is used.

## Limits
- Sessions recorded before this change keep the recognised text in their review.
- A fragment the check held back and merged into a later question stays as its own line (repaired by dictionary), so the
  review may read it twice.

## State
Committed on the branch (base `e595dc1`), pushed, PR to `main` open: https://github.com/itmax04/interview-copilot/pull/54. Not merged.

## Next
1. Owner reviews and merges the PR.
2. Live check: after a session with a repaired phrase, run «Сделать разбор» and look at the topics.
