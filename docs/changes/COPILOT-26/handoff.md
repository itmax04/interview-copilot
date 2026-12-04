# COPILOT-26: Handoff

Branch: `feat/copilot-26-one-key-answer` (from `main` 9bfa721, which contains COPILOT-21…25). No push.

## State
- Intent drafted from the owner brainstorm of 2026-12-03: decisions D1–D10, open Q1–Q4 closed in the spec.
- **spec.md** written (commit 07c2a27): R-01…R-14, AC-01…AC-16. **plan.md** written: P-01…P-10, tiers, H-0, H-1.
- Findings from the code (spec F-1…F-13), the ones that change the task:
  - The overlay **already has** an «Ответ» button (⌃⌥↩); it is renamed «Ответить», not duplicated (F-2).
  - `force()` fires `pending` at once when the interviewer is mid-phrase and `pending` is non-empty → D4 needs a new "pending press" state (F-3).
  - `autoGenerate = true` in four places, and the wizard preloads the saved `lastSessionConfig` (`true`) → the default needs a new coding key `autoAnswer` (F-7, Q4).
  - A modifier alone (right ⌥) cannot be caught by Carbon; it needs an `NSEvent` monitor and **Input Monitoring**, a new permission the owner enables by hand (F-8, F-9).
  - The glue window would prefix the previous question to a press turn → glue is off in manual mode (F-5).
- Executor choices to confirm at H-0: see plan.md "H-0" (6 points).

## Checks
- No code changed; nothing built or run (documents only). `swift build && swift test`: NOT RUN. Nothing measured on the real Mac
  (Input Monitoring with the self-signed build, right ⌥ tap, `fn` row): NOT RUN until the P-03 spike.

## H-0 answers (owner, 2026-12-03)
Points 1, 3, 4, 5 of plan.md H-0 confirmed as written: right ⌥ tap (Input Monitoring; F-key fallback in Settings); new coding key
`autoAnswer`, no rewrite; empty press = notice only; press and «?» safety-net turns unforced. Points 2 («Ответ» → «Ответить») and 6
(250 ms / 15 s / 150 words) were not asked and stay as the spec says; the owner may change them later.

## Session notes (2026-12-04)
- The owner confirmed in chat: continue COPILOT-26 as planned (manual mode by default, one key); an automatic LLM end-of-turn
  judge stays out of scope.
- The local checkout `~/Developer/interview-copilot` was on `feat/copilot-13-audit-fixes`; it now has a local
  `feat/copilot-26-one-key-answer` tracking `origin` at 3df376b, clean. The old `~/interview-copilot-audit` folder no longer exists.
- P-01 was started in a separate light-tier session (in this checkout, no push). Its results land in this file as a
  "P-01 baseline" section; until that section exists, P-01 counts as NOT RUN.
- Executor note (not a decision): ParakeetAI, a public product in the same category, also pairs an «Answer» button with an
  «Auto Answer» toggle (parakeet-ai.com/private, read 2026-12-04) — consistent with D2/D5.
- Suggested to the owner (optional, no code): on the next call, trial the existing manual mode (wizard «Автоответ» off + ⌃⌥↩)
  to confirm one press per question is comfortable before P-05.

## Next step
H-0 done. P-01 (light) in progress; once its baseline section is here, P-02 (standard), then P-03, P-04 (standard), P-05 in its own new
session (strong: concurrency), P-06…P-08, P-09 review, H-1.
