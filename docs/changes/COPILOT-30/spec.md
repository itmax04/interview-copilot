# COPILOT-30: Spec — sound-tag filter

ID: COPILOT-30-spec · Status: **approved** · Date: 2026-12-08 · Intent: [intent.md](intent.md)

## Requirements
- **R-01 (Sound annotations are stripped):** `WhisperEngine.clean` removes `*…*` and `♪…♪` spans in addition to
  `[…]` and `(…)`.
- **R-02 (Sound-event-only clips are dropped):** `HallucinationFilter.isLikely` returns true for a clip ≤ 2.5 s whose
  normalized text consists only of sound-event words (laughter, cough, sneeze, sniff, sigh, breath, applause, music,
  noise, silence — uk / ru / en forms) and/or non-lexical interjections (sh+, ts+, khm, hm+, gm+, mm+, khu+, pf+,
  achoo). A real question that contains such a word among other words is kept.
- **R-03 (Subtitle credits are dropped):** a text of ≤ 8 words that starts with a subtitle-credit prefix
  (uk «Субтитрувальниця…», «Субтитри створено/зроблено…», ru «Субтитры сделал/подготовил/создавал…»,
  «Субтитровщик…», «Редактор субтитров…», en «Subtitles by…») is dropped for clips up to 6 s.
- **R-04 (Cloud no-speech reaches the guard):** Groq results report the duration-weighted `no_speech_prob`
  (`meanNoSpeechProb`, else the max, else 0) as `Transcription.noSpeechProbability`, so the existing
  `noSpeechProbability < 0.8` guard in `StreamingTranscriber` applies to cloud STT too.
- **R-05 (Cloud keep needs a trace of speech):** with cloud STT, a segment ≥ 600 ms and ≥ −60 dBFS is kept regardless
  of the 0.25 cloud floor only when Silero max ≥ 0.10 (`cloudKeepMinProbability`); below that it is dropped as
  non-speech. Local STT rules are unchanged.
- **R-06 (Gate numbers are logged):** every Silero decision logs `speech_gate audio_ms=… db=… max=… mean=… chunks=…
  cloud=0|1 keep=0|1` (`Log.metrics`, numbers only).

## Acceptance criteria
- **AC-01:** unit tests (Swift Testing, synthetic text only) show R-01…R-05; they fail before the change.
- **AC-02:** existing filter tests and `scripts/run-evals.sh filter-text` stay PASS; real short questions and answers
  («А друга?», «Скільки років?», «Що таке сміх?») are kept.
- **AC-03:** full pipeline PASS; signed app rebuilt and copied to the Desktop; `codesign --verify --deep --strict` PASS.
- **AC-04:** owner live retest (sniffs / coughs produce no transcript lines) — owner's.
