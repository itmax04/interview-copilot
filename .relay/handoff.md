# Handoff pointer

- Newest: `docs/changes/COPILOT-31/handoff.md` (branch `feat/copilot-31-prompt-bias-partials` from COPILOT-30 `ac6e8b0`, HEAD `25942b2` + uncommitted P-02 tests and `stt-prompt` eval scaffolding): prompt fingerprint log, prompt A/B eval, grey-partial gating, quiet-short noise drop before Groq. Next: record eval numbers, choose prompt policy, commit failing tests, implement P-03/P-04, full checks, review, app rebuild. No push.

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
