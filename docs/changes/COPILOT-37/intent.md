# COPILOT-37: Intent — fixes from the independent review of 2026-12-09

Status: approved by the owner's request («на основе отчёта независимого ревью устрани все баги и ошибки», 2026-12-09).

## Source
Independent review of `~/Desktop/InterviewCopilot.app` 0.15.1 (37), revision `1a707df`, report
`~/Desktop/InterviewCopilot-review.md` (not in the repository). 23 findings; review numbers are kept as requirement
numbers (`R-NN` = finding № NN). Verdict: changes needed in data handling; no personal data transfer was established.

## Problem
- Quick start could re-enable transcript saving after the owner declined it (№ 1) and silently switch the capture source
  to the microphone (№ 4); a screenshot started before End could still be sent (№ 5).
- UI and the macOS microphone text promised local-only recognition and no transcription of the owner's voice (№ 2, 3, 8).
- A recognized voice-clarification decision leaked the start of a phrase into the public log (№ 6).
- Legacy profile migration could delete the source after a read error and made moved folders untraversable (№ 7, 12).
- Deletion and retention gaps in history and audio (№ 9–11); late review ignored «Без профиля» (№ 13);
  strict mode could miss ⚠ (№ 14).
- Tooling: secret scan coverage and masking (№ 15), signature check after copy (№ 16), missing test fixture (№ 17),
  filter eval below threshold (№ 18), timing-dependent tests (№ 19), ambiguous build id (№ 20), `.DS_Store` in the
  bundle (№ 21), diagnostic transcript copies outside the app (№ 22), long time to first token (№ 23).

## Constraints
Project rules (CLAUDE.md/AGENTS.md): synthetic test data only, no personal data in logs/commits, no TCC changes,
owner decisions only at H-checkpoints. The two diagnostic files of № 22 are the owner's data: they are not read and not
deleted without the owner's decision.
