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

## Next step
H-0 done. Then P-01 (light), P-02…P-04 (standard), P-05 in its own new
session (strong: concurrency), P-06…P-08, P-09 review, H-1.
