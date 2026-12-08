# COPILOT-31: Spec — prompt bias, grey partials of noise, noise before Groq

ID: COPILOT-31-spec · Status: **approved** · Date: 2026-12-08 · Intent: [intent.md](intent.md)

## Requirements
- **R-01 (Prompt fingerprint):** every Groq Whisper call (first decode and every retry) logs
  `groq_prompt call=first|retry_400|retry_noprompt|retry_altmodel|turbo_429 bytes=<n> terms=<n> sentences=<n> hash=<8 hex>`
  (`Log.metrics`). `bytes` — UTF-8 bytes of the prompt actually sent (0 without a prompt), `terms` — items of the
  «Key terms» sentence, `hash` — FNV-1a 32 of the sent prompt (stable across runs). Never the text.
- **R-02 (Prompt A/B eval):** `copilot-eval stt-prompt` decodes synthetic questions (`evals/stt-prompt/`, audio from
  macOS `say`, not in Git) with the local `whisper-large-v3` weights (same model family as Groq) under each prompt
  policy and reports, per policy: WER, **bank intrusions** (decoded words that come from the prompt's card phrases but
  are in neither the reference nor the previous question / subject), and term hits (reference terms decoded right).
- **R-03 (Prompt policy):** chosen from the R-02 numbers (executor decision in handoff). The prompt sent to Whisper
  must not add more bank intrusions than no prompt at all on the eval, and quiet short follow-ups keep the previous
  question as context.
- **R-04 (No partial for non-speech):** `StreamingTranscriber` emits no `.partial` whose text is a sound tag,
  interjection or known hallucination (`HallucinationFilter`), and no `.partial` for an utterance until its audio so
  far passes the partial speech check (R-05 quiet-short rule + Silero `isSpeech` when the gate is installed). Once an
  utterance has passed, later partials of it are not re-checked. Finals are unchanged by this check.
- **R-05 (Session speech level):** each transcriber tracks the median dBFS of its last 9 emitted finals of ≥ 1 s
  (known after 3; known from the first final since the retest 3 fix — see handoff). A clip is **quiet-short** when it is < 2400 ms and its dBFS is ≥ 20 dB below that level. Before
  the level is known nothing is quiet-short.
- **R-06 (Noise before Groq):** with cloud STT, a quiet-short segment is dropped before recognition
  (`filtered reason=vad`); `speech_gate` adds `level=<dBFS|-> quiet=0|1`. Local STT rules are unchanged.

## Acceptance criteria
- **AC-01:** Swift Testing tests (synthetic data only) show R-01, R-03, R-04, R-05, R-06; they fail before the change.
- **AC-02:** `copilot-eval stt-prompt` numbers for every policy are in the handoff; the chosen policy has no more
  bank intrusions than «no prompt».
- **AC-03:** on the retest numbers (audit), the R-05/R-06 rule keeps every kept final of PID 25477 (incl. utt 22, 32,
  51, 52) and drops most noise clips — checked by a test with those numbers.
- **AC-04:** full pipeline PASS; signed app rebuilt and copied to the Desktop; `codesign --verify --deep --strict` PASS.
- **AC-05:** owner live retest (no grey text on sniffs, no bank-word substitutions) — owner's.
