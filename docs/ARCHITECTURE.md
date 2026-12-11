# Interview Copilot — architecture reference

For a new developer or agent: what the app does, how data flows, where things live, how to change and verify them.
Start with [`AGENTS.md`](../AGENTS.md) (onboarding), then this document, then `CLAUDE.md` (working rules) and the latest
task folder in `docs/changes/`.

## 1. What it is
A personal macOS app (Swift 6, SwiftUI + AppKit, SwiftPM, no `.xcodeproj`): a parrot in the menu bar, a main window and a
floating overlay. During a call (Google Meet in a browser, Zoom, Telegram) the app:
1. listens to the other person's audio (ScreenCaptureKit, audio of a single app) and, separately, to the owner's microphone;
2. transcribes speech via a **Cloud → Local STT chain** on the question channel (`CloudStreamingSession`: Gemini Transcribe Live 1 → Deepgram Nova-3 WebSocket → Speechmatics Real-Time WebSocket → `GroqWhisperRecognizer` `whisper-large-v3` with `turbo` fallback and `SpeechClarityProcessor` → local Parakeet v3 / Whisper turbo fallback; owner mic during online calls stays local);
3. filters out noise, foreign-language speech and other voices;
4. detects the end of a question (a turn);
5. shows an answer: a card from the owner's bank or a language-model hint (Groq → Cerebras → Gemini → DeepSeek →
   Claude → custom API), streamed; the first words appear about 1 s after the question ends;
6. remembers the whole interview: questions, the owner's answers, shown hints — and reviews it after the call.

Languages: Ukrainian, Russian, English. One user — the owner. By default no audio is written to disk (opt-in `question-audio/`, §4).

## 2. Data flow
```
call app audio ─► SystemAudioCapture ─► AudioRingBuffer (30 s) ─► StreamingTranscriber ─┐
owner mic ─► MicActivityDetector (is the owner speaking) ─► TurnDetector                  │
          └► second StreamingTranscriber (owner answers) ─► OwnerAnswerAssembler ─►       │
             re-decode of the answer's own audio ─► InterviewMemory.addAnswer             │
                                                                                          ▼
StreamingTranscriber: EnergyVAD splits phrases → [LocalVQE, off] → Silero "is it speech" →
  Parakeet (final ~0.1 s) → HallucinationFilter → CAM++ voiceprint (microphone mode) →
  events .partial / .final / .foreignVoice / .discarded;
  "Rehearsal with an interviewer" (mic mode): the verdict comes as .speaker before .final instead of .foreignVoice,
  `SpeakerRouter` sends the owner's voice to answers and other voices to questions
                                                                                          │
ListeningController.handle: language filter (LanguageGate + term dictionary; the language comes from SessionLanguageLock:
  "auto" settles on uk/ru or en after 3 phrases, whole English is dropped on every channel unless allowed) → overlay line or a gray line
                                                                                          ▼
TurnController → TurnDetector: pause T (1000 ms; 600 ms after "?"), owner speech, echo → Turn (phrase texts are
  provisional) → QuestionRedecoder: one Parakeet pass over the whole question audio (≤ 2 s, else phrase text) = Turn.text
  + speculative request (draft) only after the same re-decode of the audio so far (DraftGate), adopted when texts are equal
                                                                                          ▼
AppDelegate.turnCompleted → InterviewMemory.addQuestion(turnID) (a continuation: extendQuestion) → AnswerController.handle(turn)
  AnswerController: BankController.lookup (one bge-m3 embedding: bank cards + material chunks) →
  AnswerRouter (mode) → card | PromptBuilder (profile, instructions, <materials>, history) → ProviderChain
  (SSE streaming, key rotation, parallel request to another provider after `hedgeAfter`, fallback, last resort) →
  AnswerHistory (question → versions; each request writes only to its own version) → PanelModel → PanelView
  (overlay: toolbar, transcript strip, answer card, chat field)
                                                                                          ▼
hint → InterviewMemory.setHint(turnID); everything → SessionController → SessionStore (JSON, retention) →
ReviewController (post-call comments, summary, "Ask AI")
```

**Turns, glued questions, side data (COPILOT-22).** The model answers only the actual question: `PromptBuilder` marks the
question as the thing to answer and treats the story, preamble and examples around it as context. A question cut off by a pause
is glued: when new speech of the other side starts within the glue window after a fired turn and the owner has not spoken,
`TurnDetector` emits a **continuation** — the same `Turn.id`, `isContinuation`, `text` = delivered previous text + the re-decoded
new part, `utterances` / `newPartText` of the new part only. `AnswerController` rebuilds the hint of that turn (`AnswerHistory.glueDecision`:
the same version while it is still generating, otherwise a new version labelled «Вопрос продолжен»); `InterviewMemory.extendQuestion`
and `SessionController.retitleTurn` keep one exchange and one title per turn id; every owner action in R-13 ends gluing (`endGlue`).
The background Whisper pass runs **per part**: `HistoryPassScheduler.Job` carries the part's `utterances`, so the result revises only
that part's text (`InterviewMemory.reviseText`, a part-wise `TicketRootUpdate`) and its session lines (`SessionController.reviseQuestion`),
in whatever order the parts finish. Opt-in question audio names the second and later parts `<session start>-<turn>-<part>` (`QuestionAudioParts`,
`QuestionAudioStore.baseName`) — numbers only, never overwritten; `scripts/stt-bakeoff.py collect` reads every `*.wav` with its `.json`.

**Slurred & fast speech accuracy (COPILOT-28).** Before encoding WAV for Cloud STT, `SpeechClarityProcessor` applies a first-order 80 Hz high-pass rumble filter and 95th-percentile gain normalization with soft-knee `tanh` limiting so plosives/breaths never suppress quiet consonants, paired with wider live question utterance boundaries (`preRoll = 380 ms`, `hangoverMs = 400 ms`). `GroqWhisperRecognizer` defaults to full 32-decoder-layer `whisper-large-v3` with UTF-8 byte-bounded Whisper token clipping (`maxPromptUTF8Bytes = 430`, `< 224` Whisper tokens so Cyrillic prompts never trigger HTTP `400`), self-healing same-key no-prompt retry on HTTP `400`, and automatic same-key fallback to `whisper-large-v3-turbo` on HTTP `429`/`503`. When a single utterance was already decoded by Cloud STT, `StreamingTranscriber.redecodeQuestion` returns in 0 ms without a duplicate HTTP call, and `submitHistoryPass` skips cloud-decoded utterances so local 5-bit `q5_0` Whisper never overwrites cloud transcripts. `RecognitionVocabulary.prompt` (`limit = 360`) extracts rare per-card domain terms across all 90+ cards and materials plus optional `SessionConfig.subject` and `LiveSessionVocabulary` (`recentTopics` accumulated from clean reconstructed headings during the call). `FollowUpDetector.isExamFollowUp` separates standalone multi-word nominal exam tickets from short elliptical/anaphoric interruptions. `PromptBuilder` instructs phonetic/domain ASR reconstruction (banning invented terminology and removing `⚠️ Не розчув точно` / `<stt_warning>`), requires full coverage of compound multi-part tickets, gates RAG hits in `hintRequest` (`cards >= 0.62`, `materials >= 0.52`, compact root history/transcript ~1 900–2 200 Cyrillic tokens), and `AnswerController` parallelizes `ChainFactory` with `memoryContext` (skipping unused `earlier` `bge-m3` embeddings on root turns) while auto-retitling `AnswerHistory`, `ActiveTopic`, `InterviewMemory`, and `LiveSessionVocabulary` from line 1 `**Heading**` (`ReconstructedHeading.extract`).

**Perfect STT clarity on quiet, slurred and glued speech (COPILOT-29, supersedes parts of COPILOT-28).** `SpeechClarityProcessor` is strictly linear: a 2nd-order Butterworth 70 Hz high-pass (biquad, odd-reflection warm-up) and one gain for the clip (`targetPeak = 0.88`, ≤ +24 dB); only when the clip holds a lone burst (peak > 2 × the 95th percentile of 20 ms window peaks) it uses a smooth per-window gain envelope (5 ms look-ahead attack, 80 ms release) — no `tanh`, no per-sample saturation, THD of a sine < 1 %. Quiet syllables survive segmentation: `StreamingTranscriber.microphoneVAD.minSpeechDB = −55 dBFS` (the adaptive `noiseFloor + margin` handles noisy rooms), live question channel `preRoll = 0.45 s`, `hangoverMs = 460`; `SileroSpeechGate` uses threshold 0.35 and `accepts(_:cloudSTT:)` — locally max ≥ 0.38, with active cloud STT (`ListeningController.cloudSTTActiveFlag`) only short non-speech (< 0.25) is dropped and a ≥ 600 ms segment with speech energy is always kept. `QuestionAudioRange` reads the ring only when every pause between phrases is ≤ 600 ms, otherwise it joins stored phrases with 160 ms gaps. `RecognitionVocabulary.prompt` is 1–3 sentences in the session language («Попереднє питання: …. Предмет: …. Ключові терміни: …») built from the last reconstructed topic, the session subject and whole card phrases (≤ 420 UTF-8 bytes; `clipPromptToWhisperBudget` cuts at sentence ends). `GroqWhisperRecognizer` asks for `verbose_json`; when `avg_logprob < −0.45`, `compression_ratio > 2.4` or `no_speech_prob > 0.6` it retries once on the same key (without the prompt, or on the other model) and keeps the better `avg_logprob` (`groq_whisper low_confidence … retry=…` in `Log.metrics`). `FollowUpDetector.splitGluedConjunction` / `isOrdinalFollowUp` and `TurnDetector.isShortFollowUp` handle «Адруга», «Адруха», «Авцьому…», «а друга», «третій пункт», «а в кримінальному праві?»; `PromptBuilder` gives questions of ≤ 4 words `<active_topic>` (the previous topic via `AnswerController.previousTopic` when the detector called it new), keeps 190 chars of the last shown suggestion in compact history, and in exam mode allows «—» only for connection checks and bare thanks/greetings (`examNoAnswerRule`).

**No transcripts from non-speech sounds (COPILOT-30).** `WhisperEngine.clean` also strips `*…*` and `♪…♪`. `HallucinationFilter.isLikely` drops a ≤ 2.5 s clip made only of sound-event words (laughter, coughing, sniffing, sighs, applause … in uk/ru/en; plain nouns such as «Музика», «Тиша» stay) or non-lexical interjections («Шшш», «Кхм», «Хм», «Ху», «Апчхи»), and a ≤ 8-word subtitle credit («Субтитрувальниця …», «Субтитры сделал …», «Subtitles by …») up to 6 s. Groq results pass the duration-weighted `no_speech_prob` as `noSpeechProbability` (the transcriber drops ≥ 0.8). With cloud STT the «always keep ≥ 600 ms ≥ −60 dBFS» rule needs Silero max ≥ 0.10; every Silero decision logs `speech_gate` numbers.

**Prompt bias, grey partials of noise, quiet noise before Groq (COPILOT-31).** Every Groq Whisper call logs `groq_prompt` (bytes, terms, sentences, FNV-1a hash of the prompt actually sent — never its text). The first call keeps the bank prompt (eval `stt-prompt`: best WER and term hits, no more bank intrusions than no prompt); the low-confidence retry sends only the context sentences (previous question, subject) — `GroqWhisperRecognizer.lowConfidenceRetryPrompt` — or no prompt when there are none. `SpeechLevelTracker` (per transcriber) keeps the median dBFS of the last 9 emitted finals ≥ 1 s (known from the first, retest 3; reset when the VAD source changes); a segment < 2400 ms and ≥ 20 dB below it is quiet-short (`SpeechLevel.isQuietShort`). With cloud STT the Silero gate drops quiet-short segments before recognition (`filtered reason=vad`). `StreamingTranscriber` hides a `.partial` that is a sound tag / hallucination, and every partial of an utterance until its audio passes the quiet-short rule and the partial speech check (Silero `isSpeech`, `setPartialSpeechCheck`); a passed utterance is not re-checked, finals are unchanged.

**Cloud STT, Auto Answer On & ParakeetAI parity (COPILOT-27).** On the question channel (`call` system audio or `microphone` room/speakerphone mode), `ListeningController` streams normalized 16 kHz PCM (`StreamingAGC`) over native `URLSessionWebSocketTask` (`CloudStreamingSession`: Gemini Transcribe Live 1 → Deepgram Nova-3 with `keyterm` → Speechmatics Real-Time with `additional_vocab`), falling back automatically to `GroqWhisperRecognizer` (`whisper-large-v3-turbo` across saved Groq keys for finals/redecodes while keeping interim partials local) and finally to local `Parakeet v3 + Whisper turbo`. During online calls the owner's microphone remains purely local. Pre-VAD peak normalization (`SileroSpeechGate.normalizedForVAD`) prevents quiet call phrases (−45…−58 dBFS) from being dropped as non-speech, explicit session language and Cyrillic+Latin `RecognitionVocabulary` propagate through `QuestionRedecoder` and `HistoryPassScheduler`, speaker-channel `LanguageGate` gray-line drops are disabled by default, and `ownerVoiceOnly` is disabled on `.microphone` so room/speakerphone examiners are never filtered out. `SessionConfig` defaults to `Auto Answer On` (`autoAnswerV2 = true`) while manual `press` (`⌘↩`, `⌥`, F-key, «Ответить») always sets `forced: true` (never returning `—`). `PromptBuilder` treats standalone topic names/ticket titles without `?` as questions across all modes, formats answers as `**Bold Heading**` + 1-sentence intro + `3–5` bullets without `❓` or mandatory `**Приклад:**`, caps context to ~1 800 tokens, and `ChainFactory` pairs `openai/gpt-oss-120b` with `groqBackup = "llama-3.3-70b-versatile"` (`hedgeAfter = 1.2 s`, `speculativeAnswers = false`, `lastResortMaxWait = 4 s`). The overlay (`PanelView`) renders a continuous horizontal live transcript ticker (`PanelModel.tickerText`), 1-click `QuickAudioMode` (`Звонок` / `Микрофон` / `Весь Mac`) and `UK / RU / EN` selectors, and an interactive `StatusAndAutoBar` (`Автоответ Вкл/Выкл` + `Очистить ⌘R`).

**Manual answer mode (COPILOT-26, updated in COPILOT-27).** The default is manual (`SessionConfig.autoAnswer` off; the old `autoGenerate` key is ignored). `TurnController.autoEnabled` sets `TurnDetector.manual`; in manual mode the detector never fires a turn on pause alone. A turn starts only from a **press** or the **«?» safety net**:
- *Press* — three sources reach `App.answerPressed(source:)`: the answer key (`AnswerKeyMonitor`, a lone tap of right ⌥ via `ModifierTapDetector`, 300 ms, cancelled by any other key, modifier or mouse input; or an F-key registered through Carbon when `answerKeyChoice == .functionKey`), the overlay «Ответить» button, and ⌃⌥↩. `TurnController.press` → `TurnDetector.press(at:)`.
  - If the interviewer is speaking, or its final text is still being recognised, the press **waits** (`pendingPressAt`; the button reads «Жду конца фразы…»). The turn fires 250 ms after the phrase ends (`settleMs`), or at 15 s (`pressMaxWaitMs`). A second press while waiting fires at once.
  - Otherwise the whole pending text fires at once as one unforced turn. The pending text is capped at 150 words (`capManualPending`, newest kept).
  - A press with nothing new shows the notice «Нет нового текста от собеседника» for 2 s and repeats nothing. ⌃⌥↩ with nothing new still repeats the previous turn, as before.
- *Safety net* — if the pending text ends with «?», has at least `minWords`, and there has been 2 s of silence (`manualQuestionSilenceMs`) with no owner speech, the turn fires by itself. It is unforced as well.
- Manual turns do not use drafts, glue (a manual turn never opens the glue window) or the automatic `forced` path. Pause, Clear, voice-question recording and session end cancel a waiting press (`cancelPress`). Switching back to automatic also cancels it.
- The overlay line «Слышу: …» shows the last 12 words of the pending text (`TurnController.publishHeard`; PanelModel `heardLine`); a notice replaces it for 2 s. Automatic mode keeps the pause-based turns described above and the overlay switch «Автоответ».

**Answer key monitor and the optional permission (COPILOT-26).** `AnswerKeyMonitor` is installed when a live session starts (not for mock interviews or test calls, and only when `answerKeyChoice == .rightOption`) and removed at session end or when the key setting changes. It adds a global and a local `NSEvent` monitor for flags-changed, key, mouse and scroll events. The global monitor receives events from other apps only with the **Input Monitoring** permission, which the owner enables by hand; the app never requests it or writes TCC. `IOHIDCheckAccess` only reads the state (`granted` / `denied` / `unknown`, logged). Without the permission the local monitor still sees our own windows, and the button and ⌃⌥↩ keep working. Settings → Hotkeys → «Клавиша ответа» chooses right ⌥, an F-key (F5…F19) or off, and shows the state. Key codes and timing reach the log; no text does. Not yet measured on a signed build: the Input Monitoring spike is NOT RUN (COPILOT-26 handoff).

**Owner microphone switch (COPILOT-18).** «Микрофон выкл.» (overlay button, ⇧⌘M in a session, ⌃⌥M otherwise; call sessions only) makes the app ignore the owner microphone completely: the owner channel is deactivated (samples dropped, transcriber paused without cancelling the shared engine), pending owner phrases are discarded, "owner speaking" is reported false (the turn ends by pause only) and the silent-mic notice is suppressed. Meet and the macOS mute are untouched; `PanelModel.micHardwareMuted` is separate. Muted intervals (`MicMutedInterval`, times only) are stored in the session and marked in the history and the review. The automatic voice clarification (`OwnerQuestionDetector` → hint) runs only with the setting `ownerVoiceClarification` (off by default). A one-shot «Уточнить» (overlay button, ⇧⌘U in a session, ⌃⌥U otherwise; `VoiceClarifyArm`) treats only the next owner phrase as a clarification (`OwnerQuestionDetector.detectForced`), then disarms; it self-disarms after 15 s, on mute and at session start/end.

**Exam answers and refinements (COPILOT-24).** In exam and interview hints, cards and materials are a *guide*: their facts are kept and never contradicted, and the model adds its own knowledge (`PromptBuilder.examSystem`, interview card/material rules). Every exam answer, follow-ups included, ends with a bold example line («**Приклад:**»/«**Пример:**»/«**Example:**», ≤ 40 words; not on the «—» reply or the «⚠️» fallback), and the exam hint `maxTokens` is at least 600. Refinements carry a `RefineKind` (`short`, `detail`, `example`, `custom`): `AnswerController.refine(kind:)` logs it, passes it to `generate`, whose guard config comes from `OutputSanityGuard.config(for:)` — `requireUnderstoodLine` is off for `refine` (the refine prompt says «output only the new answer»), all other checks stay — and writes it to the optional `TurnRecord.refine`. Chips use `PromptBuilder.quickRefinement(_:exam:)` (exam variants: «Короче» core + one-sentence example, «Подробнее» keeps the example last, «Пример» leads with a new example); in an interview «Пример» also leads with the example.

**Voice question and phrase answer (COPILOT-23).** Two manual tools on the call channel. *Voice input* (⌃⌥V, no ⌘ variant; mic button in the chat field; call sources only, `VoiceQuestionAvailability`): `TurnController` (extension) starts a `VoiceQuestionCollector` at the phrase sounding at the press, feeds the detector nothing while recording (no automatic hint), tail-waits ≤ 1500 ms for ended phrases, stops by itself after 60 s, and `reset()`s the detector afterwards. The collected phrases are re-decoded as a whole (`ListeningController.redecodeVoiceQuestion`, budget 8 s, `turn: -1` — no question-audio saving, no Whisper pass), falling back to the joined phrase texts. ■ puts the text into the chat field; ↑ / Return sends it through `answerFiltered` (a forced turn with a new id). Esc, Pause, Clear and session end cancel; stale decodes are cut by `voiceGeneration`. *Phrase answer*: in the expanded transcript each sentence (`PhraseSplitter.sentences`) is a button → `AnswerController.answerPhrase`, a new «Фраза: …» version of the shown entry (forced turn with the entry's `turnID`, phrase as search query; the target is chosen before `cancelUnfinished`, `onEndGlue`, `bumpGeneration`); without a shown entry `App` asks a new question instead. Blocked in a test call, without a live session and while paused.

**Pause (COPILOT-21).** The overlay button «Пауза» ↔ «Продолжить» (⌃⌥P; amber while paused; hidden without a live session and in a test call, `PanelModel.pauseAvailable`) calls `App.togglePause` → `ListeningController.togglePause` (`.listening` ↔ `.paused`, capture off, `callSpeaking` and partial text reset). The same call cancels answer generation (`answers.cancel`), stops the turn pipeline (`turns.stop`: voice recording, decode, detector), cancels a screenshot in flight, disarms «Уточнение голосом» and opens a `PausedInterval` (Core; times only, `SessionRecord.pausedIntervals`, shown in history and review); resume restarts the detector and leaves the mic-off state (COPILOT-18) untouched. `PauseGate` (Core, pure) lists the blocked actions: answer now, strong model, screenshot, chat question and refine, voice question, voice clarify, owner answer (⌃⌥A), phrase click. `App.pauseAllows` guards the hotkey and menu handlers, chat submit, the phrase callback and the buttons (disabled, tooltip «На паузе»); a blocked hotkey logs `pause_blocked action=…` with no text. Chat mode «Сессия» (a note, no model) stays allowed. Hints already shown stay. Mock interview: `InterviewerController.pauseChanged` sets `state.paused` and `state.current.audio` false (`InterviewerPause`), cancels the question generation, and answers `start/replay/ended/answered/retry` with 409 while paused; on resume an interrupted question is requested again and a question being spoken is replayed from its start.
**Carry-over of a mock interview to a profile (COPILOT-20).** A button «Предложить для профиля» in the summary tab of `SessionDetail` (`History/CarryoverSection.swift`; drawn only when `CarryoverSelection.isAvailable`: a `.mock` record with a finished review that has at least one comment) starts `CarryoverController` (modelled on `ReviewController`: same chain and `PIIFilter` redaction, `purpose: .strong`, record saved after every step, single-flight, refused while any session is live). Steps come from the pure `CarryoverPlanner`: bank batches of ≤ 6 exchanges (`CarryoverSelection.candidates`: answered exchanges whose review comment has a non-empty `better`, session order, cap 10 — the review has no score), then one facts+style request. `CarryoverPrompt` builds the requests and parses tolerantly; `CarryoverValidator` drops invented digit runs, over-long or already-known facts and style notes (caps 10 / 8 / 5), marks placeholders («[цифра]», ru+en) and bad answer lengths `needsEdit` and is the single accept guard (`blockReason`, shared by UI and controller). Proposals live in `SessionRecord.carryover` (`SessionCarryover`, decoded with `try?`) and never touch the profile. After all steps `CarryoverMerge.resolve` (via `BankController.carryoverResolution`) runs the bank matcher with `bankThreshold` over the target profile's cards (a temporary `BankIndexBuilder` for a non-active profile) to turn a proposal into «add phrasings / replace answer» for the card it duplicates and to drop in-batch duplicates; without the embedding model every proposal stays new and the section says so. The target profile defaults to the session's (`CarryoverSelection.defaultTarget`) and can be changed in a picker; accepted items keep the profile they were written to. «Принять» is one press on one item: `CarryoverWriter.apply` reads the current file, parses it (an unparsable `questions.yaml` is refused untouched), changes one thing and writes through `QuestionBankWriter` / `ProfileLibrary.writeQuestions(_:of:)` (atomic, 600) in one synchronous section on the main actor, so the Profile window's own save cannot interleave; `BankController.profileFilesChanged` reloads only the active profile. A new card gets `nextID`, `prepared: false`, status `approved` (unedited) or `own` (edited) and the tag `mock:<yyyy-MM-dd>` (the session's start date); facts and style notes go into `stories.md` / profile `instructions.md` as one block per session under `## Из ИИ-собеседования <date> [mock:<session id>]`. `QuestionsView` shows the tag as a badge «ИИ-собеседование <date>». The live answer path is unchanged: a written card is found by the unchanged matcher after the reload. `copilot-eval bank --bank <yaml>` with `evals/bank/carryover-cards.yaml` checks that such cards do not degrade matching. Smoke: `--smoke-carryover` (synthetic profile, counts only).

The main actor (`@MainActor`) owns the UI and controllers. Recognition, embeddings, Keychain and networking run in the
background (`Task.detached`, transcriber queues). Cross-thread state uses small `…Box` classes with `NSLock`
(`TranscriberBox`, `VoiceGateBox`, `EnhancerBox`, `AudioRouteBox`).

## 3. Modules
| Folder | What | Key types |
|---|---|---|
| `Sources/CopilotCore/Audio` | capture, VAD, buffer, permissions | `SystemAudioCapture`, `MicrophoneCapture`, `EnergyVAD`, `AudioRingBuffer`, `AudioSourceResolver`, `MicSilenceDetector` |
| `…/STT` | recognition (cloud + local) | `CloudStreamingSTT` (`CloudStreamingSession`, `GeminiLiveProtocol`, `DeepgramProtocol`, `SpeechmaticsProtocol`, `StreamingAGC`), `CloudSTTProvider` (`GroqWhisperRecognizer`, `PCM16WAVEncoder`, `STTKeyVerifier`, `CloudSTTHealth`), `StreamingTranscriber` (segmentation, finals, refinement; Parakeet language hint, `PreciseQuestionMode`, question-audio sink), `QuestionRedecoder`, `QuestionAudioStore`, `ParakeetEngine`, `WhisperEngine`, `HybridRecognizer` |
| `…/Filter` | what not to recognize or show | `SileroSpeechGate`, `LanguageGate`, `SessionLanguageLock`, `TermDictionary`/`BuiltinTerms`, `VoicePrint`/`VoiceEmbedder`/`VoiceGateBox`, `SpeechEnhancer`, `HallucinationFilter` |
| `…/Turns` | end of question | `TurnDetector` (pure logic, fully tested), `TurnEval` |
| `…/Profiles` | profiles, file import, materials (COPILOT-08) | `ProfileLibrary` (create, switch, delete, migrate the old `profile/`, materials), `ProfileDocument`, `DocumentText` (PDF — PDFKit, .docx/.rtf — AppKit, .txt/.md), `MaterialChunker`, `MaterialIndex`, `MaterialIndexBuilder` |
| `…/Bank` | profile and answer bank | `Profile`, `ProfileStore.load`, `QuestionBank` (YAML: `BankCard` with an answer status, `QuestionBankWriter`), `QuestionImport` (rules + model), `QuestionPreparation` (phrasings, drafts), `BankMatcher`, `TextEmbedder` |
| `…/Answer` | card / no match / generation; answer history | `AnswerRouter`, `ScreenshotTask`/`ScreenshotTaskTracker` (screenshot task, 30 s, `<active_task>`), `FollowUpDetector` (short follow-ups), `AnswerStyle` (format, length, tone → prompt rule; `AnswerShape` checks the shape), `AnswerHistory` (`AnswerEntry` → `AnswerVersion`: hint / bank / strong / screenshot / refine, statuses, ←/→, "new answer") |
| `…/LLM` | providers and prompt | `PromptBuilder` (all rules for the model), `ProviderChain` + `ProviderHealth` + `ChainFactory`, `Providers` (Gemini, DeepSeek, Anthropic, OpenAI-compatible: Groq, Cerebras, custom API), `SSEClient` (incl. `SSE.redactIdentifiers`), `RetryHint`, `KeyVerifier` |
| `…/Memory` | interview memory | `InterviewMemory`, `SessionExchange`, `MemoryContext`, `ReferenceDetector`, `PromptScenarios` (live prompt checks) |
| `…/Storage` | session history | `SessionRecord` (with the session `config`, the owner's timed utterances and the review), `SessionStore` |
| `…/Review` | review after End (COPILOT-09) | `SessionReview` (status, `ReviewComment`, `ReviewSummary`, `ReviewQA`), `ReviewPrompt` (comments in batches, summary, "Ask AI"), `TimelineEntry` / `SessionRecord.timeline`, carry-over to a profile (COPILOT-20): `Carryover` (proposal and state model, `CarryoverSelection`, `CarryoverMerge`, `SessionCarryover`), `CarryoverPrompt`, `CarryoverValidator`/`CarryoverPlanner`, `CarryoverWriter` |
| `…/Session` | session (COPILOT-09) | `SessionConfig`/`SessionType`/`SessionPhase`/`SessionClock`, `Preflight` (pre-start check), `CallDetection`, `JobImport` |
| `…/Localization` | UI language (COPILOT-10) | `L10n` (key = Russian string, English from `en.lproj`, `Scope` for tests), `PageLocalization` (web pages via `en.json`) |
| `…/Settings` | settings, paths, overlay geometry | `AppSettings` (`schemaVersion` migrations), `SettingsStore` (UserDefaults `settings.v1`), `AppPaths`, `PanelResizing` |
| `…/Secrets` | API keys | `KeychainStore` (service `com.itmax04.interviewcopilot`, unlimited LLM slots `groq`, `groq#2`, … and Cloud STT slots `stt.deepgram`, `stt.speechmatics`), `KeySlots`, `STTProviderID`, `STTKeySlots` |
| `…/Interviewer`, `…/TestCall` | AI voice interview, browser test call | `InterviewerPrompt`, `SpeechSynth`, `AnswerCapture`, `LocalTestCallServer`, `TranscriptComparison` |
| `…/Hotkeys`, `…/Menu` | global hotkeys (Carbon), menu content | `HotkeyCenter`, `HotkeyAction`, `MenuLayout` (no AppKit — testable) |
| `…/Usage`, `…/Privacy`, `…/Models`, `…/Capture`, `…/Logging` | spending and budget, PII filter, model download with SHA256, screenshots, logs | `UsageMeter`, `PIIFilter`, `ModelDownloader`, `ScreenshotService`, `Log` |
| `Sources/CopilotEmbeddings` | bge-m3 via llama.cpp (separate because of ggml headers) | `LlamaEmbedder` |
| `Sources/InterviewCopilot` | the app: wires everything | `AppDelegate` (App.swift — all callback wiring), `LiveSessionController` (Start/End, timer, call detection), `Workspace/WorkspaceWindow` (main window: Today, Sessions, Profiles, AI interview, Settings; language and theme switchers in the sidebar), `Design/DesignSystem` (`IC` — dynamic light/dark colors and components, `ICDark` — overlay), `Design/Localization` (`UILanguage`, `localizedRoot`, `L(…)`, `Text(String)` overloads), `SessionWizard`, `AnswerStyleEditor`/`StylePreview`, `ListeningController` (incl. `standby` without a session), `TurnController`, `AnswerController`, `SessionController` (history), `ReviewController` (background review), `CarryoverController`/`CarryoverSection` (carry-over to a profile), `PanelController` (collapse, next screen, chat focus, visibility check)/`PanelResize`/`PanelView`/`AnswerCardView`, settings, profile, history |
| `Sources/copilot-eval` | measurement CLI | see §6 |

Rule: logic belongs in `CopilotCore` (tested without UI); the app only wires and displays.

## 4. Data on disk
`~/Library/Application Support/InterviewCopilot/` (override with `INTERVIEWCOPILOT_HOME`):
- `profiles/<id>/` — `profile.yaml` (name), `resume.md`, `stories.md` (facts about the candidate), `job.md`,
  `instructions.md` (profile instructions), `questions.yaml`, `sources/` (uploaded originals), `materials/` (text `*.md`
  + `sources/`), `materials-index.plist` (chunk vectors); permissions 700/600. A card or block added from an AI mock interview (COPILOT-20) is marked: card tag `mock:<yyyy-MM-dd>`; heading `## Из ИИ-собеседования <date> [mock:<session id>]` in `stories.md` / `instructions.md` — delete by hand to undo. Active profile — `AppSettings.activeProfileID`;
- `instructions.md` — the owner's general instructions (all profiles and "No profile"). The legacy `profile/` folder is
  migrated into `profiles/` on launch, an unchanged copy of the example is removed; `profile.example/` is for tests and evals only;
- `models/` — Whisper, bge-m3, Parakeet, Silero, CAM++, LocalVQE (lists and SHA256: `models.sha256`,
  `parakeet-models.json`, `filter-models.json`);
- `sessions/*.json` — history (utterances, turns, exchanges with the owner's answers, review, carry-over proposals), permissions 600, purged by
  retention; "Delete all history" also removes unreadable files;
- `question-audio/` — opt-in (`AppSettings.saveQuestionAudio`, default off): call-channel question WAV (16 kHz mono) + numbers-only sidecar,
  dir 700, files 600, excluded from backup, retention `questionAudioRetentionDays` (default 14), wiped by "Delete all history";
- `stt-bakeoff/` — COPILOT-19 (`AppPaths.sttBakeoff`, `StoreDirectory`): copies of question clips, `references.tsv`, per-clip results; dir 700, files 600, excluded from backup, no retention purge, wiped by "Delete all history". Written only by `scripts/stt-bakeoff.py`.
- `voice/owner.json` — voiceprint (192 numbers), 600; `usage.json` — spending.
Settings — UserDefaults `com.itmax04.interviewcopilot`, key `settings.v1`. API keys — Keychain only.

## 5. Making typical changes
- **Owner instructions** — the `<owner_instructions>` block at the end of `PromptBuilder.system`: outranks style and format
  rules but not the reliability rules; profile, materials and utterances remain data.
- **A rule for the model** — `PromptBuilder.system` / `user`; pin it with a test in `Tests/CopilotCoreTests/` and, if it is
  model behavior, a scenario in `PromptScenarios` plus a live `--smoke-memory` run.
- **An LLM provider** — `ProviderID` + `ProviderEndpoints` + an `LLMProvider` implementation (SSE) + `ChainFactory.providers` +
  an `AppSettings.chain` migration + `KeyVerifier`; stream fixtures in `Tests/CopilotCoreTests/Fixtures/`; set
  `acceptsImages = false` for text-only providers.
- **A setting** — a field in `AppSettings` (+ decoding with a default, `normalized()`), UI in `Settings/`, reaction in
  `AppDelegate.applySettings`.
- **A hotkey** — a new `HotkeyAction` **only at the end** of `allCases` (raw value = index), default in
  `HotkeyBinding.defaults`, handling in `AppDelegate.handle(_ action: HotkeyAction)`; UI labels via `hotkey(_:)`, not a literal.
- **A menu item** — `MenuAction` + `MenuLayout.sections` + `AppDelegate.handle(_ action: MenuAction)` (exhaustive switch) +
  `MenuLayoutTests`.
- **UI text** — a Russian string as one literal: SwiftUI literals translate themselves, code strings use `L("…")`
  (`CopilotCore` — `L10n.t`/`f`); translation in `Resources/en.lproj/Localizable.strings`; check with
  `scripts/check-localization.sh`. A new window: `.localizedRoot()` on the root and `UILanguage.shared.setTitle(_:of:)` for
  the title. Colors — `IC` tokens only.
- **Model chain** — order of attempts and failures in `ProviderChain` (sequential `run` and parallel `runHedged`): keys of a
  provider in turn → next provider → `lastResort` (wait ≤ 25 s for a key reset, patient timeout). Cool-downs in
  `ProviderHealth` (429 — per key, timeout/5xx — whole model). A model with its own timeout — `Step.minFirstTokenTimeout`.
- **Overlay size** — `PanelResizeHandle` strips (AppKit) around the window; geometry in `PanelResizing` (Core, tested).
- **Capture start/stop** — `ListeningController.captureWanted` is the single source of intent; every async capture
  operation re-checks it when it finishes.
- **A new field in history** — optional or `decodeIfPresent`: old files must keep loading.
- **A new dependency or model** — only via an entry in `docs/decisions/ADR-0001-stack.md`; models with SHA256.

## 6. Checks
| What | Command |
|---|---|
| Quick | `swift build && swift test` (361 tests) |
| Full | `swift test && scripts/run-evals.sh && scripts/secret-scan.sh && scripts/check-localization.sh && scripts/build-app.sh` |
| Translations | `scripts/check-localization.sh [--unused]` — keys without a translation, mismatched formats |
| Audio evals | `scripts/run-evals.sh filter voice` (needs Parakeet, Silero, CAM++) |
| CLI | `swift run -c release copilot-eval <stt|stt-parakeet|stt-hybrid|stt-stream|turn|bank|filter-text|filter|voice|voice-enroll|enhance|memory|exit-check>` |
| Live (spend free quota) | `dist/InterviewCopilot.app/Contents/MacOS/InterviewCopilot --smoke-llm`, `--smoke-memory 5`, `--smoke-prepare`, `--smoke-session`, `--smoke-review`, `--smoke-task evals/fixtures/two-sum.png`, `--smoke-screenshot evals/fixtures/two-sum.png`, `--smoke-panel-resize`, `--ui-snapshots <dir>` (window snapshots without audio) |
| Call metrics | `scripts/metrics.py --last 30m` (from the log, numbers only) |

Eval thresholds — `evals/README.md`. Live checks run from the signed `.app`: only it gets the keys from the Keychain without a prompt.

## 7. Log and debugging
`log show --predicate 'subsystem == "com.itmax04.interviewcopilot"' --info --last 30m` (in zsh — `/usr/bin/log`).
Categories: `audio`, `stt`, `turns`, `llm`, `metrics`, `app`. Important events: `transcript_final`, `redecode`, `whisper_history`,
`filtered reason=lang|vad|voice|echo|hallucination`, `speech_gate … max=… keep=…` (COPILOT-30), `voice_ok similarity=…`, `turn_end`, `draft_start/used/cancelled`,
`bank_match`, `no_match`, `first_token … ms_from_speech_end=…`, `not_a_question`, `last resort: …`,
`language_locked`/`language_unlocked`, `mic_silent`, `source_call_only`, `owner answering on/off`, `owner_final … redecoded=`, `redecode`/`redecode_failed`, `capture_restart`.
Manual mode (COPILOT-26), category `app`: `answer_press source=key|button|chord|auto_question action=fired|fired_after_wait|waiting|ignored`
(`reason=` no_session|test_call|mock|paused|voice|text_field|not_manual|nothing_new|nothing_new_after_wait; `wait_ms=`, `words=`);
`answer_key_monitor state=installed|removed input_monitoring=granted|denied|unknown`; `answer_key_tap source=global|local`.
These log only source, action, reason, timing and word counts — no text and no key labels beyond the source name.
**Utterance texts, answers and keys are never logged** — only events, numbers and model IDs; provider error messages are
redacted (`SSE.redactIdentifiers`).

## 8. Rules (short; full version in CLAUDE.md)
- Keys and personal data never go into code, logs, tests or commits; test data is synthetic.
- One task — `docs/changes/COPILOT-NN/` (intent → spec → [plan] → handoff) and a branch `feat/copilot-NN-…` from the previous
  one; commit after each step; push and merging into `main` by the owner's decision; no force-push or history rewriting.
- The handoff lists what was done, commits, checks PASS/FAIL/NOT RUN, executor decisions and the next step.

## 9. Task history
| Task | What | Branch |
|---|---|---|
| COPILOT-01 | v1: capture, Whisper, bank, Gemini/DeepSeek/Claude, overlay, menu, history | `feat/copilot-01` |
| COPILOT-02 | Parakeet v3 accuracy plan, a draft superseded by COPILOT-03/05; English copy in `docs/changes/COPILOT-02/` | `docs/copilot-02` (documents only) |
| COPILOT-03 | AI voice interview, Parakeet + hybrid with Whisper, "No profile" mode | `feat/copilot-03-ai-interviewer` |
| COPILOT-04 | instant answers: Groq/Cerebras, parallel requests, speculative request, custom API | `feat/copilot-04-instant-answers` |
| COPILOT-05 | filters: Silero, language with terms, voiceprint, LocalVQE, owner speech on calls | `feat/copilot-05-speech-filter` |
| COPILOT-06 | interview memory, "New interview", hint instead of an unrecorded answer, ⌃⌥A | `feat/copilot-06-session-memory` |
| COPILOT-07 | audit and polish: "you mentioned" traps, binding to the turn, "I'm answering now" menu item, history, `--smoke-memory` | `feat/copilot-07-hardening` |
| COPILOT-08 | profiles: Profile window, PDF/Word/RTF/text, owner instructions, materials, questions with answers | `feat/copilot-08-profiles` |
| COPILOT-09 | ParakeetAI parity: sessions (wizard, Start/End, pre-check, job import), live overlay, answer style, review after End, screenshot tasks, redesign from ImageGen references, multiple keys (0.7–0.13) | `feat/copilot-09-parakeet-parity` |
| COPILOT-10 | light and dark window theme, Russian and English UI (instant switch), review in the UI language (0.14) | `feat/copilot-10-theme-language` |
| COPILOT-11 | fixes after the test interview: chain "last resort", hedge to another provider, screenshots only to image-capable providers, Gemini timeout floor, "have you worked with X?" rule, interviewer monologue is not a question, overlay resizing, "Delete all" questions (0.15) | `feat/copilot-11-test-call-fixes` |
| COPILOT-12 | final review: capture start/stop race, history wipe, error redaction, Groq token budget, repository hygiene, English documentation and `AGENTS.md`, `main` fast-forwarded (0.15.1) | `feat/copilot-12-final-review` |
| COPILOT-13 | technical audit: finals lost to a stray cancel, microphone restart on device change, retention of unreadable sessions, save throttle, shared URLSession, job page decoding (in progress) | `feat/copilot-13-audit-fixes` |
| COPILOT-15 | accurate turns: whole-question Parakeet re-decode (`QuestionAudioRange`, `QuestionRedecoder`), provisional partials, one background Whisper pass per question (`HistoryPassScheduler`, history/memory only), pause 1000/600 ms, understood-question line in the hint, gated drafts (`DraftGate`), owner answers re-decoded as a whole (`OwnerAnswerAssembler`), prepared fallback B `StreamingTranscriber.Config.hintWaitsForWhisper` (off) (in progress) | `feat/copilot-15-accurate-turns` |
| COPILOT-16 | source and language: `LanguageGate` drops whole English/foreign phrases on the call channel, `SessionLanguageLock` ("auto" settles on the interview language, «Разрешить английский»), `MicSilenceDetector` ("Микрофон не даёт звука"), "All system audio" notice with «Только звонок» (in progress) | `feat/copilot-16-source-language` |
| COPILOT-17 | Ukrainian question accuracy: Parakeet language hint, exam new-ticket openers, Whisper text corrects the active ticket root (`TicketRootUpdate`), «Точный вопрос (+2 с)» setting (wait for Whisper, uk only, never for drafts/bank cards), opt-in local question audio (`QuestionAudioStore`) (in progress) | `feat/copilot-17-uk-question` |
| COPILOT-18 | owner microphone toggle «Микрофон выкл.» (overlay button, ⇧⌘M in a session / ⌃⌥M; owner channel fully ignored, `MicMutedInterval` marks in history and review) and the voice clarification setting (`ownerVoiceClarification`, off by default), one-shot «Уточнить» ⇧⌘U (D9) (in progress) | `feat/copilot-18-mic-toggle` |
| COPILOT-22 | answer the actual question and glue cut-off questions into one turn: prompt boundaries, `TurnDetector` continuation (`Turn.isContinuation`), hint rebuild («Вопрос продолжен»), per-part Whisper pass and question audio, `turn-glue` eval (in progress) | `feat/copilot-22-question-bounds` |
| COPILOT-24 | exam answers: material as a guide (exam + interview), exam example line, exam `maxTokens ≥ 600`, refinements without the «❓» guard requirement (`OutputSanityGuard.config(for:)`), `RefineKind` in the log and `TurnRecord.refine`, exam chip variants, exam live scenarios in `PromptScenarios` |
| COPILOT-23 | voice input of the interviewer (⌃⌥V, mic button, `VoiceQuestionCollector`, 60 s, 8 s re-decode budget) and click a transcript sentence to answer it (`PhraseSplitter`, `AnswerController.answerPhrase`) (in progress) | `feat/copilot-23-manual-question-v2` |
| COPILOT-21 | pause everything: overlay «Пауза» (⌃⌥P) cancels generation, recording and screenshots, `PauseGate` blocks model paths, `PausedInterval` in history and review, mock interviewer silenced through `state` (`InterviewerPause`) (in progress) | `feat/copilot-21-pause-all-v2` |
| COPILOT-20 | carry-over of a mock interview to a profile: button in the review summary, `CarryoverController` (bank batches + facts/style, resumable), validator and duplicate check by the bank matcher, one-press accept through `CarryoverWriter`, `mock:` tag and badge, `copilot-eval bank --bank` (in progress) | `feat/copilot-20-mock-carryover-v2` |
| COPILOT-19 | STT bake-off tooling: `scripts/stt-bakeoff.py` (`collect`, `run`, `self-test`, decision rule R-09), `evals/stt-bakeoff/script.json` (45 synthetic questions), `VocabularyPrompt` (+ `copilot-eval stt --vocab-profile`), `StoreDirectory`/`AppPaths.sttBakeoff`, Whisper large-v3 q5_0 as an opt-in candidate (ADR-0001 amendment). No default changed: no live clips yet | `feat/copilot-19-stt-bakeoff-v2` |

| COPILOT-26 | one key answers the question: manual mode (`autoAnswer`), right ⌥ tapped alone (`AnswerKeyMonitor`, optional Input Monitoring) or F-key, overlay «Ответить», «?» safety net after ~2 s, `turn-manual` eval | `feat/copilot-26-one-key-answer` |
| COPILOT-27 | ParakeetAI parity v2: Cloud → Local STT chain (Deepgram Nova-3 WS → Speechmatics WS → Groq Cloud Whisper → local Parakeet/Whisper), pre-VAD normalization, explicit redecode language & Cyrillic+Latin vocabulary, 1-click audio source (`Звонок` / `Микрофон` / `Весь Mac`) & `UK/RU/EN` switchers, `Auto Answer On` default (`autoAnswerV2`) + forced manual press & ParakeetAI `⌘` hotkeys, topics without `?` across all modes, bold-heading ParakeetAI card format (~1 800-token Groq prompt + `llama-3.3-70b-versatile` backup), continuous horizontal live transcript ticker & Cloud STT Keys UI | `feat/copilot-27-parakeet-parity-v2` |
| COPILOT-29 | perfect STT clarity: linear clarity filter (70 Hz biquad + peak/burst gain envelope, no `tanh`), −55 dBFS mic VAD floor, 0.45 s pre-roll / 460 ms hangover, soft Silero gate with cloud STT, `.joined` question audio over > 600 ms pauses, sentence-shaped Whisper prompt with the previous question, `verbose_json` confidence retry, glued/ordinal follow-ups, exam never answers «—» to subject matter | `feat/copilot-29-perfect-stt-clarity` |
| COPILOT-30 | sound-tag filter: Whisper sound-event / interjection / subtitle-credit outputs dropped, cloud `no_speech_prob` reaches the guard, Silero floor 0.10 for the cloud keep rule, `speech_gate` log | `feat/copilot-30-sound-tag-filter` |
| COPILOT-31 | prompt bias & grey partials: `groq_prompt` fingerprint log, `stt-prompt` eval, context-only low-confidence retry, session speech level + quiet-short noise dropped before Groq, partials hidden for sound tags and until the speech check passes | `feat/copilot-31-prompt-bias-partials` |

Branches form a chain (each from the previous one). `main` is fast-forwarded to the latest reviewed task by the owner's decision.

## 10. Known limitations and where to grow
- STT defaults (Slot F Parakeet, Slot P Whisper turbo) are not validated on live voice: the COPILOT-19 bake-off has only synthetic numbers; re-run `collect` → verify → `run` once real or scripted clips exist (rule R-09 is fixed in the spec).
- Parakeet's Ukrainian recognition is the main source of text errors; the Whisper refinement sometimes damages a phrase.
- Model answers are probabilistic: rules are checked with `--smoke-memory` but not guaranteed.
- Free Groq tiers (8 000 tokens per minute per key) and a ~6 000-token hint prompt mean about one hint per minute per key;
  a fast series of questions moves the chain to fallback models.
- No acoustic echo cancellation: echo is removed by the voiceprint and a timing rule (COPILOT-05 R-04).
- Ideas: "extend the voice sample", CI for the full check, a shorter prompt (fewer TPM tokens), English source comments.
