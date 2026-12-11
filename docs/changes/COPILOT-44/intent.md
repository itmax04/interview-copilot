# COPILOT-44: Intent — Gemini Transcribe Live 1 as a Cloud STT candidate, measured first

Status: started 2026-12-10 on the owner's request («мне именно качество нужно», «давай»). Branch
`feat/copilot-44-gemini-live-stt` from `feat/copilot-43-review-repaired-text` (`c48c903`).

## Problem
Recognition quality on the question channel is the owner's priority. Live evidence of 2026-12-10 (session files stay on
the owner's Mac): Ukrainian IT terms misheard («кешування» → «кушування» / «Cash One»), lead-ins heard as real words,
background foreign speech forced into `uk` with an invented closing phrase passing `HallucinationFilter`. The day's
sessions ran on Groq Whisper because Deepgram failed at start (`cloud_ws_failed provider=deepgram`, cause unknown).
Groq Whisper accepts a prompt of < 224 tokens (`maxPromptUTF8Bytes = 430`), so the session's terms barely fit.

## Opportunity
Google released (2026-12-10) `gemini-transcribe-live-1` (streaming) and `gemini-transcribe-1` (batch). Facts from the
official pages (read 2026-12-10, see links):
- Live 1: WebSocket `BidiGenerateContent` (Gemini Live API), raw 16-bit PCM mono 16 kHz, 100 ms chunks, base64 in
  `realtimeInput.audio`; interim (`interim_input_transcription`) and final (`input_transcription`) results; server VAD
  by default, hybrid VAD (`audio_stream_end` finalizes at once) or manual VAD (`activityStart` / `activityEnd`).
- `uk-UA` and `ru-RU` supported (88 languages); `languageCodes` biases the language (whether it forces it is not stated).
- `customVocabulary`: up to 1 000 terms (Google: best results up to ~100).
- No diarization, no word timestamps on Live 1; session limit 10 minutes; no published latency numbers; rate limits not
  on the model pages.
- Price: paid ≈ $0.38 / audio hour (Live 1), ≈ $0.19 (batch); free tier exists, but free-tier data is used to improve
  Google's products — real interviews need the paid tier.
- The API key is a Gemini API key (the app already stores Gemini LLM keys).

Links: https://aistudio.google.com/docs/live-api/live-transcribe ·
https://aistudio.google.com/docs/models/gemini-transcribe-live-1 · https://aistudio.google.com/docs/pricing

Vendor accuracy figures (WER 2.6 %, Voice Arena) are not evidence for uk/ru speech with English terms.

## Idea
1. Measure before integrating: one eval command decodes the same synthetic uk/ru/en question audio (clean, noisy,
   noise-only) with Gemini Live 1, Deepgram Nova-3 and Groq Whisper, with and without vocabulary, and reports WER, term
   hits, noise→text and end-of-audio→final latency. Synthetic audio only, so a free key is acceptable for this step.
2. The same run shows why Deepgram fails (handshake status), since the chain's first link must be a working baseline.
3. Only if Gemini wins by the decision rule: a `GeminiLiveProtocol` in `CloudStreamingSession`, first in the chain,
   vocabulary from the session terms, reconnect before the 10-minute limit, Deepgram / Speechmatics / Groq / local as
   fallbacks; the speech privacy notice says the paid tier is required.

## Constraints
Synthetic audio only in evals and tests; no key, utterance text or audio in logs, commits or the PR; keys for the eval
CLI from environment variables only (the CLI is unsigned and does not read the Keychain); no TCC / Keychain changes; no
new dependency (raw `URLSessionWebSocketTask`, as for Deepgram); no force-push / reset / merge into `main`.
