# Handoff — accuracy-first speech pipeline (comparison stage, 2026-11-20)

## Identity
- No COPILOT-NN yet. This worktree: branch `claude/focused-lumiere-43529c` @ `2ae16bd` (= origin/main), no code changes.
- Related unmerged branch: `claude/stt-revision-voice-gate-193912` (revision backlog fix `revisionMaxQueueDelay = 8 s`,
  whole-word `InterviewMemory.reviseText`, rehearsal voice routing). Its handoff: `.relay/handoff.md` on that branch.
- Full comparison and experiment scripts (outside the repo):
  `~/Library/Application Support/Claude/side-session-notes/local_821aa300-b4f5-44b9-b483-c1ee7c36a3c7/stt-accuracy-architecture.md`
  and `…/stt-accuracy-experiment/` (`make.py`, `texts.json`).

## Goal and scope
Owner: accuracy first; a few extra seconds are acceptable for one accurate, coherent answer. Never build the final
answer from unfinished fragments; intermediate recognition is never the final transcript. Before any code: compare
≥ 3 architectures, recommend, owner picks; then write `docs/changes/COPILOT-15/` (intent + spec per AGENTS.md) on
`feat/copilot-15-<short-name>`, commit, no push without permission.

## Done
- Diagnosis from the live log 2026-11-20 15:40–17:05 (numbers only): VAD phrases median 1.12 s, 78% < 1.5 s;
  Whisper revision changed 91% of phrases; revision backlog up to 107 s; hint speech_end→first_token median 2.2 s,
  p90 7.5 s (slow only during the backlog). Turn text = concatenated per-phrase Parakeet finals; revised text never
  reaches the hint.
- Experiment (synthetic Lesya/Milena, 6 dense questions, 112 words, cuts ~1.1 s): Parakeet per chunk WER 23.2%,
  Whisper per chunk 19.6%, Parakeet whole question 4.5% (0.12 s), Parakeet joined chunks + 150 ms gaps 8.0%,
  Whisper whole question 4.5% (2.3 s). Turn eval at T 700/1000/1200/1500: 0 premature, 0 missed; mean latency
  596/739/835/978 ms.
- Candidates A–F compared and sent to the owner (in Russian). Recommendation: A (re-decode whole question with
  Parakeet at turn end and draft time; partials only provisional; drop per-phrase Whisper) + C (T 1000 ms, 600 ms
  after "?") + D' (hint starts with the understood question) + E (drafts only on re-decoded text); Whisper once per
  question in background for history; B (hint waits for Whisper) as a fallback decided at the live check.

## Verified
- `swift build -c release --product copilot-eval` — PASS at 2ae16bd. Experiment runs and `copilot-eval turn` — results above.
- No `swift test` / full checks run: no code changed (NOT RUN).

## Open
- Unmeasured: D/D' latency (estimates), live uk→ru drift of Parakeet on the owner's voice, benefit of C on long pauses.
- Rejected: F (text-level merge cannot rebuild cut words).

## Next
Wait for the owner's choice (asked: "Recommended A+C+D'" vs "A+B with Whisper"). Then create `docs/changes/COPILOT-15/`
intent.md + spec.md from the notes file, branch `feat/copilot-15-accurate-turns` from
`claude/stt-revision-voice-gate-193912` (unless the owner says COPILOT-14), commit, no push. Stop and ask the owner
only for that choice and the branch base.
