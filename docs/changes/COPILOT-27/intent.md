# COPILOT-27: Intent — ParakeetAI parity v2 (Cloud+Local STT chain, smart Auto-Answer, fast Groq chain, Parakeet live UI)

ID: COPILOT-27-intent · Status: **approved** (owner brainstorm D1–D16 of 2026-12-07) · Version: 1 · Date: 2026-12-07 · Owner: itmax04
Links: [spec.md](spec.md), [plan.md](plan.md), [handoff.md](handoff.md), [ADR-0001](../../decisions/ADR-0001-stack.md)

## Problem
Despite COPILOT-15…26, live recognition of the interlocutor's words and questions still lags behind commercial ParakeetAI:
1. `SileroSpeechGate` runs on un-normalized quiet audio before `WhisperEngine.normalized`, silently dropping up to 78% of real call phrases (`filtered reason=vad: 14`, `transcript_final: 3` in the 2026-12-05 live log).
2. Local 0.6B Parakeet v3 drifts on Ukrainian legal/technical terms, ignores vocabulary prompts, and shares a single `inferenceLock` across channels.
3. `StreamingTranscriber.runRedecode` passes `language = nil` when `nativeMultilingual == true` and `prompt = nil` on both redecode and history passes; `PreciseQuestionMode` is inactive under `.auto` language; `VocabularyPrompt` strips all Cyrillic terms.
4. Manual/auto turn detection mismatch: timer-only auto-mode previously fired mid-thought, leading COPILOT-26 to disable auto-answer by default, whereas the owner wants ParakeetAI's smart `Auto Answer On` by default (catching both questions with `?` and bare topic/ticket prompts without `?` across all modes), with manual press always guaranteed (`forced: true`).
5. Free Groq keys stall into 20–40 s `lastResort` waits due to ~6 000-token prompts, quota-burning speculative drafts, and single-model congestion (`openai/gpt-oss-120b` only).
6. Overlay UX hides previous sentences whenever a new `partial` arrives, lacks a 1-click Call vs Microphone/Room source switcher, and formats answers with `❓` and mandatory `Приклад:` instead of ParakeetAI's scannable bold heading + short intro definition + 3–5 bullets.

## Owner decisions (brainstorm, 2026-12-07)
- **D1–D2 (Cloud + Local STT chain, zero third-party SDKs):** Native `URLSessionWebSocketTask` + HTTP chain: **Deepgram Nova-3 WebSocket** ↔ **Speechmatics Real-Time WebSocket** → **Groq Cloud Whisper (`whisper-large-v3-turbo`, zero-setup using existing Groq keys)** → **fixed local `Parakeet v3 + Whisper turbo` fallback**.
- **D3 (Channel routing):** Only the question channel (call audio, or Mac microphone in room/speakerphone mode) uses cloud STT; the owner's microphone during online calls stays local.
- **D4 (Language & filters):** Default language is **Ukrainian (`uk`)** with 1-click `UK / RU / EN` switching in the overlay, English technical terms allowed inside Ukrainian speech, Cyrillic + Latin profile vocabulary injected into STT, and `LanguageGate` phrase-dropping disabled on the speaker question channel.
- **D5 (1-click audio source):** Quick selector on both the start screen and active overlay header: **Call (Meet/Zoom)** ↔ **Microphone / Speakerphone (room)** ↔ **Auto (both)**.
- **D6–D8 (Smart `Auto Answer On` by default + manual force):** `Auto Answer On` enabled by default (~0.8 s after explicit `?`, ~1.1 s on complete topic/question, ~2.3 s hold on unfinished conjunctions/hesitations, 4.5 s seamless continuation gluing, instant local backchannel filter). Both ParakeetAI session hotkeys (`⌘↩`, `⌘H`, `⌘B`, `⌘R`) and COPILOT-26's right `⌥` / F-key force an immediate answer with `forced: true` (never `—`).
- **D9–D10 (Topics without `?` & ParakeetAI answer format):** Bare topics, terms, and tickets without `?` are answered in all modes (Exam and Interview). Format: **`**Bold Topic/Question Heading**`** → **1 short introductory definition sentence** → **3–5 concise bullets** (no `❓` marker, no mandatory `Приклад:` on every card).
- **D11 (Groq free-tier turbo package):** Compact hint prompt (~1 800 tokens instead of ~6 000), `speculativeAnswers = false` by default, per-key Groq model fallback (`openai/gpt-oss-120b` → `llama-3.3-70b-versatile`), `hedgeAfter = 1.2 s`, `lastResortMaxWait = 4 s`.
- **D12 (ParakeetAI overlay UI):** Compact top toolbar, continuous horizontal live transcript ticker (words never vanish between phrases; `Слышу: …` line removed), clickable `Auto Answer On / Generating… / Question detected` status pill + `Clear ⌘R`, clean card keeping `← 1/N →` history and `Короче / Подробнее / Пример` chips, plus Cloud STT keys section in `Settings → Keys`.
