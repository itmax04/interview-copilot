# COPILOT-27: Spec — ParakeetAI parity v2

ID: COPILOT-27-spec · Status: **approved** · Date: 2026-12-07 · Links: [intent.md](intent.md), [plan.md](plan.md), [handoff.md](handoff.md)

## Requirements

### Audio & STT Pipeline
- **R-01 (Pre-VAD normalization):** Normalize quiet utterance audio (`WhisperEngine.normalized`) *before* running `SileroSpeechGate` in `StreamingTranscriber.runFinal`, and accept short single-chunk utterances with speech probability ≥ 0.65 so quiet/short phrases are not dropped.
- **R-02 (Redecode language & vocabulary):** Pass the explicit or resolved session language (`uk`/`ru`/`en`) and the active vocabulary prompt (up to 400 chars, Cyrillic + Latin terms from profile job, resume, cards, and materials) into `QuestionRedecoder` and `HistoryPassScheduler`. Enable `recognitionPromptFromBank = true` by default.
- **R-03 (Default Ukrainian & question-channel filter):** Default `RecognitionLanguage` for new settings and new sessions is `.uk` (`Українська`). On the speaker question channel (`.call` and room `.mic`), `LanguageGate` does not drop utterances into gray ignored lines (only `.allSystem` when explicitly filtering background media or owner-mic without voiceprint uses language drop if configured; call/exam speaker phrases always reach turn detection).
- **R-04 (Cloud STT key storage):** Add `STTProviderID` (`deepgram`, `speechmatics`) stored in Keychain (`stt.deepgram`, `stt.speechmatics`, multi-slot `#2…`) via `SecretStore` raw-account helpers without altering `ProviderID.allCases`. Add key management and verification UI in `Settings → Keys`.
- **R-05 (Cloud + Local STT chain):** Implement native `DeepgramStreamingClient` (WebSocket `nova-3`, `interim_results=true`, `smart_format=true`, `keyterm` boosting), `SpeechmaticsStreamingClient` (WebSocket `StartRecognition`, `enable_partials=true`, `max_delay=1.0`, `additional_vocab`), and `GroqWhisperClient` (`POST /openai/v1/audio/transcriptions`, `whisper-large-v3-turbo`, reusing existing `groq` keys). Route the active question channel through `CloudSTTCoordinator` (`Deepgram → Speechmatics → Groq Whisper → Local Fixed Engine`) with automatic failover; keep the owner's online-call microphone channel local.
- **R-06 (1-click audio source mode):** Expose a 3-way capture mode selector (`Call (Meet/Zoom)`, `Microphone / Speakerphone`, `Auto (both)`) in the no-session quick-start card and active overlay header.

### Smart Auto-Answer & Hotkeys
- **R-07 (Smart `Auto Answer On` default):** Default `SessionConfig.autoGenerate = true` (stored under coding key `autoAnswerV2` so new sessions default to `Auto Answer On` while preserving future explicit user toggles). Tune `TurnDetector` pause windows: ~800 ms for explicit `?` or complete interrogative clauses, ~1 100 ms for declarative topics/prompts, ~2 300 ms hold on trailing conjunctions/prepositions/hesitations, instant backchannel drop (`isBackchannel`) whenever `pending` is empty, and 4.5 s continuation glue window.
- **R-08 (Guaranteed manual force & hotkeys):** Pressing `Ответить`, right `⌥`, F-key, `⌘↩`, or `⌃⌥↩` works in both Auto and Manual modes: if speech is mid-phrase in Manual (or empty `pending` mid-phrase in Auto), wait for phrase settle (`250 ms`); otherwise fire immediately with `forced: true` so `PromptBuilder` forbids `—`. Update `HotkeyBinding.sessionDefaults` to include `⌘↩` (Answer), `⌘H` (Screenshot), `⌘B` (Hide/Show overlay), `⌘R` (Clear transcript), `⌘←`/`⌘→` (Prev/Next).

### Fast Groq Chain & ParakeetAI Answer Format
- **R-09 (Topic-as-question & ParakeetAI card format):** In `PromptBuilder`, treat named topics, ticket titles, and prompts without `?` as answerable questions across `interview`, `exam`, and `regular` sessions (replying `—` only to greetings, sound/screen checks, call logistics, or remarks addressed by first name to a third party on unforced turns). Format answers as: line 1 `**<Detected Topic or Question Title>**`, followed by 1 concise opening sentence/definition, then 3–5 concise bullet points. Remove the `❓` marker (`understoodLine = false`, `OutputSanityGuard` `requireUnderstoodLine = false`) and remove the mandatory `**Приклад:**` footer on default exam hints (keep it on the `Пример` refinement chip).
- **R-10 (Compact prompt & Groq multi-model turbo):** Cap `<materials>` and `<interview_history>` excerpts so standard hint requests stay around ~1 500–2 200 tokens. Set `speculativeAnswers = false`, `hedgeAfter = 1.2`, `lastResortMaxWait = 4` by default, and add `ModelIDs.groqBackup = "llama-3.3-70b-versatile"` into `ChainFactory` so each Groq key automatically falls back to a separate TPM bucket before failing over.

### ParakeetAI Overlay UI
- **R-11 (Compact toolbar, rolling live ticker, status toggle):** Redesign `PanelView`:
  1. Compact ParakeetAI-style top toolbar (`Ответить ⌘↩`, `Скриншот ⌘H`, `Чат`, `⌘B`, `Пауза`, 1-click Source & Language pills, audio wave + `Cloud/Local` badge, session timer, red `Выход`).
  2. Continuous horizontal auto-scrolling live transcript ticker combining recent finalized phrases and live `partial` words so earlier words never disappear mid-question (expandable into full clickable sentence rows); remove the redundant `Слышу: …` row.
  3. Status/control row directly below the ticker: clickable `• Auto Answer On / Off` pill (showing `⟳ Generating…` and `• Question detected` states) + `Очистить ⌘R`.

## Acceptance Criteria
- **AC-01:** Quiet speech (−52 dBFS) passes `SileroSpeechGate` after pre-VAD normalization; unit tests verify quiet and short utterances are kept.
- **AC-02:** `QuestionRedecoder` and `HistoryPassScheduler` receive the session language (`uk`) and Cyrillic+Latin vocabulary prompt; unit tests verify both.
- **AC-03:** `DeepgramStreamingClient`, `SpeechmaticsStreamingClient`, `GroqWhisperClient`, and `CloudSTTCoordinator` parse streaming/chunked transcripts and fail over cleanly to local STT under mock transport/WebSocket tests.
- **AC-04:** `TurnDetector` defaults to `Auto Answer On`, fires on both `?` questions and bare topics, filters standalone backchannel, glues continuations within 4.5 s, and always sets `forced = true` on manual press; all `turn`, `turn-glue`, and `turn-manual` evals pass.
- **AC-05:** `PromptBuilder` produces the ParakeetAI bold-title + intro + bullets format without `❓` or mandatory `Приклад:`, treats bare topics as questions in Interview and Exam modes, keeps prompt size compact, and `ChainFactory` includes `groqBackup` (`llama-3.3-70b-versatile`).
- **AC-06:** `PanelView` renders the rolling live transcript ticker, `Auto Answer On` toggle pill, 1-click Source/Language selectors, and `Settings → Keys` renders Deepgram/Speechmatics slots; `--ui-snapshots` succeeds.
- **AC-07:** Full verification passes: `swift test && scripts/run-evals.sh && scripts/secret-scan.sh && scripts/check-localization.sh && scripts/build-app.sh`.
