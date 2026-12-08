# Handoff pointer

- Newest: COPILOT-32 spec + plan approved by the owner (H-01, 2026-12-08; includes the term bank R-17…R-20). Next: P-01a failing tests (QuestionCheckTests, TermBankTests), then P-01b…f (standard). Classifier draft still uncommitted. No push.
- Newest: COPILOT-32 (branch `feat/copilot-32-non-speech-filter`): owner brainstorm done, `docs/changes/COPILOT-32/intent.md` + `handoff.md` written. Draft classifier code is uncommitted and unverified. Owner then chose a ParakeetAI-style question check (Checking → question / not a question, clean question heading) as P-01. Next: spec + plan (see COPILOT-32 handoff «Next»). No push.
- Newest (HEAD `ad9cb27`, branch `feat/copilot-31-prompt-bias-partials`, tree clean): retest 4 audited (`d31c4c4`, section «Retest 4 audit (PID 64153)» in `docs/changes/COPILOT-31/handoff.md`); both leftovers fixed in `ad9cb27` — punctuation-only finals dropped at any length, uk/ru «attention on screen» filler added to the multi-word outro phrases. Verified: new tests red before, `swift build && swift test` 832 tests PASS (1 `TurnRedecodeTests` wall-clock flake, PASS alone). Full pipeline on `ad9cb27` was started in the old session, output `/private/tmp/claude-501/-Users-macbook-Developer-interview-copilot/1fa29401-aa5d-4932-9971-271ebe35c1f7/scratchpad/pipeline4.txt` (last line `EXIT=<n>`); result NOT RUN/unknown here — if missing or incomplete, rerun. Next: pipeline result → Desktop copy (app not running) + codesign → handoff Checks + this file → short Russian report; retest 5 checks: no «.» final, no «attention on screen» line. No push.
- Newest: COPILOT-31 retest 3 leftovers fixed — `8602d10` (hyphenated interjection-only finals dropped at any length), `8337687` (session speech level from the first final ≥ 1 s). Full pipeline PASS on `8337687` (830 tests), Desktop copy codesign PASS. Next: owner retest 4, then merge/PR decision. No push.
- Newest: COPILOT-31 retest 3 (PID 56405) audited: owner passed, no recognition errors, low-confidence fillers all dropped. Left: «attention» filler in the first finals (level not ready) and a hyphenated cough interjection — candidate follow-ups in the handoff. Next: owner decides follow-ups vs merge/PR. No push.
- Newest: COPILOT-31 retest 2 (PID 49273) audited in the handoff: owner passed the live check; outro rule and quiet-short drop work; left: 2 single-word thanks + 1 laughter tag > 2.5 s after low_confidence retries, 1 confident misrecognition. Leftovers fixed in `c902dc4` (low-confidence single-word fillers / sound tags dropped at any length). Next: owner retest 3, then merge/PR decision. No push.
- Newest: `docs/changes/COPILOT-31/handoff.md` — retest audit (PID 43975): 2 thanks-for-watching filler finals on 6010/7790 ms clips passed both length caps; fix `73e7982` drops multi-word outro phrases at any length. Open: utt 3 quiet filler passed while the session level had < 3 finals. Full pipeline PASS on `73e7982`, Desktop copy codesign PASS. No push.
- Newest: `docs/changes/COPILOT-31/handoff.md` (branch `feat/copilot-31-prompt-bias-partials`, HEAD after `dc4aa2b`): R-01…R-06 implemented, review closed (N1 stale-partial re-check, N5 positive controls applied), full pipeline PASS on `dc4aa2b` (run 4, `--no-parallel`; runs 2–3 had load-flaky wall-clock tests in untouched suites), Desktop copy codesign PASS. Status ready for the owner retest. No push.

- Newest: `docs/changes/COPILOT-30/handoff.md` (branch `feat/copilot-30-sound-tag-filter` from COPILOT-29 `c7d17b3`): audit of the COPILOT-29 live test (PID 16060) + fix — Whisper sound tags / interjections / subtitle credits dropped, cloud no_speech reaches the guard, Silero floor 0.10 for the cloud keep rule, `speech_gate` log. Full pipeline PASS on `9da7664` (run 2), Desktop copy codesign PASS. Owner retest audited (PID 25477, section at the end of the handoff): sound tags gone, grey live partials remain, a confident misrecognition likely biased by the bank prompt, latency up from Groq STT. Next: COPILOT-31 (prompt bias + grey partials). No push.
- Newest: `docs/changes/COPILOT-29/handoff.md` (branch `feat/copilot-29-perfect-stt-clarity` from COPILOT-28 `61a6528`): linear STT clarity filter, softer VAD/Silero, sentence Whisper prompt, verbose_json retry, joined audio, glued follow-ups, exam «—» rule. P-01…P-07 + review fixes committed; full pipeline PASS on `98a1327` (run 2; run 1 had 3 load-flaky timing tests, PASS alone), Desktop copy passes codesign. Status ready_for_review; next: owner live test. No push.
- Newest: `docs/changes/COPILOT-26/handoff.md` (branch `feat/copilot-26-one-key-answer` from `main` 9bfa721, which holds
  COPILOT-21…25): one key answers the question, manual mode by default, «?» safety net after ~2 s. Intent, spec (R-01…R-14),
  plan (P-01…P-10) written; P-01…P-08 done (P-08: docs — ARCHITECTURE turn flow and key monitor, AGENTS glossary and optional
  Input Monitoring, evals `turn-manual`; commit ebd2b30); P-09 done (Opus review: 2 important findings fixed — tap debounce, empty second press —
  plus R4/F8/F6/F5; R3/R5/R9 left as owner questions); 766→775 tests; P-10 part 1 done (R5 «Слышу» + partial, R9 owner-speech guard on the «?» net; `turn-manual` 21 cases 0/0); spike NOT RUN. Next: H-1 owner live check
  (+ Input Monitoring spike on the signed app, R3 open), then P-10 part 2. No push.
- Latest: `docs/changes/COPILOT-24/handoff.md` (branch `feat/copilot-24-exam-answers` from `main` 3285200): hints use cards and
  materials as a guide and add own knowledge (D1), every exam answer ends with an example (D2), refinements no longer rejected for a
  missing «❓» line (the cause of ~20 s «Подробнее» with Groq), chip code logged and stored. Intent, spec, plan written; waiting on
  H-0 (owner review of defaults in plan.md). Next: P-01 baseline (light), then P-02…P-04 (standard). No push.
- `main` (3285200) holds COPILOT-19…23 merged (PR 4–8); the per-task pointers that were here are history.
- Research 2026-12-02 (chat only; no repo changes, HEAD `e0af128`, tree clean; nothing measured — NOT RUN):
  - Gemini 4 Live (`gemini-4-live`, preview, released 2026-12-02): speech-to-speech, audio out; ru/uk not confirmed. Not a fit for
    hints; possible fit for the mock interviewer (`InterviewerController`). Owner did not decide.
  - Cloud streaming STT candidates for the COPILOT-19 bake-off (public numbers do not beat Parakeet on clean ru; win only possible on
    Meet audio/terms): ElevenLabs Scribe Realtime (~$0.39/h, ru CV 4.9% per AssemblyAI), Google `gemini-3.5-transcribe-live`
    (stable, ru/uk official, custom_vocabulary ≤1000, 10-min sessions, ~$0.54/h), Soniox `stt-rt-v6` ($0.12/h, no retention/training).
    Dropped: Deepgram (ru 13%), MAI-Transcribe-2 (no streaming documented), OpenAI gpt-live-transcribe (no ru/uk list).
    Cloud STT would need an ADR-0001 amendment (call audio leaves the Mac). Owner did not decide.
- Idea backlog (not tasks yet, unverified): hint latency (Groq 429 on both keys, `gemini-3.8-flash` failing, ~1.4 s Whisper wait
  before every hint, 3 generations on one glued turn); hint as talking points that follow the owner's voice; hint robust to ASR
  errors (both engine texts + profile vocabulary to the LLM); bank cards drafted from each call's review.

## Update (COPILOT-31, after c902dc4)
- Full pipeline on `c902dc4`: PASS (EXIT=0), 828 tests, evals/secret-scan/l10n/build OK. Desktop copy + codesign: PASS.
- Next: owner's retest 3 (no single «спасибо» or laughter tag on screen, even on long noise; no outro phrases). Merge/PR is the owner's decision. No push.
- Full pipeline on `ad9cb27`: PASS (EXIT=0), 832 tests, evals/secret-scan/l10n/build OK. Desktop copy + codesign: PASS.
- Next: owner's retest 5 (no punctuation-only final, no «attention on screen» filler, no cough interjections, quiet 2nd-clip fillers dropped). Merge/PR is the owner's decision. No push.
- Stage closed 2026-12-08: owner merged COPILOT-26…31 into `main` via PR #11 (merge `b4ad58e`). Retest 5 on live audio not done. Stale remote branches left untouched (not in `main`): `claude/focused-lumiere-43529c`, `docs/copilot-02`, `feat/copilot-23-manual-question` (superseded by `-v2`, PR #5). Next task would be COPILOT-32 from `main`.
