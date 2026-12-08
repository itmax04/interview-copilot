import Foundation
import Testing
@testable import CopilotCore

/// COPILOT-31 — отпечаток prompt, серые partial шума, шум до Groq (AC-01, AC-03). Тексты синтетические, числа
/// AC-03 — из аудита живого лога (только dBFS и длительность).
@Suite("COPILOT-31 — prompt fingerprint, partial gating, quiet-short noise (AC-01, AC-03)")
struct PromptBiasPartialTests {
    // MARK: R-01

    @Test("R-01: the groq_prompt log line carries numbers only")
    func promptLogLineHasNoText() {
        let prompt = "Попереднє питання: Що таке юридичний факт? Предмет: Цивільне право. Ключові терміни: емфітевзис, сервітут та суперфіцій."
        let line = GroqWhisperRecognizer.promptLogLine(call: "first", prompt: prompt)
        #expect(line.hasPrefix("groq_prompt call=first bytes="))
        #expect(line.contains("terms=3"))
        #expect(line.contains("sentences=3"))
        #expect(line.range(of: #"hash=[0-9a-f]{8}$"#, options: .regularExpression) != nil)
        for word in ["емфітевзис", "Цивільне", "факт", "Попереднє"] { #expect(!line.contains(word)) }
        // Без prompt — нули и `none`; хеш стабилен и зависит от текста.
        #expect(GroqWhisperRecognizer.promptLogLine(call: "retry_noprompt", prompt: nil)
            == "groq_prompt call=retry_noprompt bytes=0 terms=0 sentences=0 hash=none")
        #expect(PromptFingerprint(prompt).hash == PromptFingerprint(prompt).hash)
        #expect(PromptFingerprint("Предмет: Право.").hash != PromptFingerprint("Предмет: Права.").hash)
    }

    @Test("R-01: the logged size is the prompt actually sent (clipped to the Groq budget)")
    func promptLogLineUsesClippedPrompt() {
        let long = "Ключові терміни: " + (1...80).map { "термін\($0)" }.joined(separator: ", ") + "."
        let line = GroqWhisperRecognizer.promptLogLine(call: "first", prompt: long)
        let bytes = Int(line.split(separator: " ").first { $0.hasPrefix("bytes=") }!.dropFirst(6))!
        #expect(bytes <= GroqWhisperRecognizer.maxPromptUTF8Bytes)
        #expect(bytes == GroqWhisperRecognizer.clipPromptToWhisperBudget(long).utf8.count)
    }

    // MARK: R-03

    @Test("R-03: the low-confidence retry keeps the context sentences and drops the bank part")
    func lowConfidenceRetryKeepsContext() {
        let full = "Попереднє питання: Що таке юридичний факт? Предмет: Цивільне право. Ключові терміни: емфітевзис, сервітут та суперфіцій."
        #expect(GroqWhisperRecognizer.lowConfidenceRetryPrompt(sent: full)
            == "Попереднє питання: Що таке юридичний факт? Предмет: Цивільне право.")
        #expect(PromptBiasGuard.bankOnlyWords(prompt: GroqWhisperRecognizer.lowConfidenceRetryPrompt(sent: full) ?? "", cardQuestions: ["сервітут"]).isEmpty)
        // Without any context a retry can omit the prompt.
        #expect(GroqWhisperRecognizer.lowConfidenceRetryPrompt(sent: "Ключові терміни: емфітевзис та сервітут.") == nil)
        #expect(GroqWhisperRecognizer.lowConfidenceRetryPrompt(sent: "Що таке сервітут? Що таке емфітевзис?") == nil)
        let context = "Предыдущий вопрос: Что такое сервитут? Предмет: Право."
        let retry = GroqWhisperRecognizer.confidenceRetry(sent: context, model: GroqWhisperRecognizer.defaultModel)
        #expect(retry?.prompt == context)
        #expect(retry?.model == GroqWhisperRecognizer.turboFallbackModel)
        #expect(GroqWhisperRecognizer.confidenceRetry(sent: context, model: GroqWhisperRecognizer.turboFallbackModel) == nil)
        #expect(GroqWhisperRecognizer.lowConfidenceRetryPrompt(sent: nil) == nil)
        #expect(GroqWhisperRecognizer.lowConfidenceRetryPrompt(sent: "  ") == nil)
    }

    @Test func multiSentenceContextSurvivesRetry() {
        let context = "Previous question: Define ownership. Explain servitudes? Subject: Law."
        let prompt = context + " Key terms: restitution."
        #expect(PromptBiasGuard.contextOnly(prompt) == context)
        #expect(PromptBiasGuard.bankOnlyWords(prompt: prompt, cardQuestions: ["servitudes restitution"]) == ["restitution"])
    }

    @Test func listFormattingDoesNotIntroduceBankVocabulary() {
        let prompt = "Key terms: restitution and servitude."
        #expect(PromptBiasGuard.bankOnlyWords(prompt: prompt, cardQuestions: ["restitution", "servitude", "absent"])
                == ["restitution", "servitude"])
    }

    @Test func similarLegalTermsAreDistinct() {
        let prompt = "Предыдущий вопрос: Что такое необходимая оборона? Ключевые термины: крайняя необходимость."
        #expect(PromptBiasGuard.bankOnlyWords(prompt: prompt, cardQuestions: ["крайняя необходимость"]).contains("необходимость"))
        let decoded = WordErrorRate.words("крайняя необходимость")
        #expect(!PromptBiasGuard.containsTerm("необходимая", in: decoded))
        #expect(PromptBiasGuard.containsTerm("крайняя необходимость", in: decoded))
    }

    // MARK: R-05

    @Test("R-05: session speech level is the median of the last 9 finals ≥ 1 s, known from the first")
    func sessionSpeechLevel() {
        let tracker = SpeechLevelTracker()
        #expect(tracker.level == nil)
        tracker.record(dBFS: -60, durationMs: 900)    // короче 1 с — не учитывается
        #expect(tracker.level == nil)
        tracker.record(dBFS: -30, durationMs: 1000)
        #expect(tracker.level == -30)                 // retest 3: уровень нужен с первого итога
        tracker.record(dBFS: -34, durationMs: 2000)
        #expect(tracker.level == -32)                 // два итога — среднее
        tracker.record(dBFS: -32, durationMs: 1500)
        #expect(tracker.level == -32)
        for _ in 0..<9 { tracker.record(dBFS: -50, durationMs: 4000) }
        #expect(tracker.level == -50)                 // окно — 9 последних
        tracker.reset()
        #expect(tracker.level == nil)
    }

    @Test("R-05: quiet-short is < 2400 ms and ≥ 20 dB below the session level")
    func quietShortRule() {
        #expect(SpeechLevel.isQuietShort(durationMs: 1000, energyDB: -55, sessionSpeechDB: -33))
        #expect(!SpeechLevel.isQuietShort(durationMs: 1000, energyDB: -52, sessionSpeechDB: -33))   // 19 дБ
        #expect(!SpeechLevel.isQuietShort(durationMs: 2400, energyDB: -60, sessionSpeechDB: -33))   // длинная
        #expect(!SpeechLevel.isQuietShort(durationMs: 1000, energyDB: -60, sessionSpeechDB: nil))   // уровень неизвестен
    }

    @Test func calibrationSurvivesResumeOnSameSource() {
        let (t, _, _, _) = make(text: "synthetic speech")
        let config = StreamingTranscriber.Config().vad
        t.setVADConfig(config, source: .microphone)
        t.speechLevel.record(dBFS: -30, durationMs: 1200)
        t.setPaused(true)
        t.setVADConfig(config, source: .microphone)
        t.setPaused(false)
        #expect(t.speechLevel.level == -30)
        t.resetSessionSpeechLevel()
        #expect(t.speechLevel.level == nil)
    }

    @Test func sourceSwitchDuringFinalIsolatesCalibration() async {
        let (t, buffer, _, sink) = make(text: "synthetic speech")
        let config = StreamingTranscriber.Config().vad
        t.setVADConfig(config, source: .microphone)
        let oldLevel = t.speechLevel
        // Switch after submission, before the final records its level.
        t.setSpeechGate { [weak t] _ in
            t?.setVADConfig(config, source: .allSystem)
            return true
        }
        await speak(t, buffer)
        #expect(await sink.waitFor(Self.hasFinal))
        #expect(oldLevel.level != nil)
        #expect(t.speechLevel.level == nil)
    }

    @Test func longSoundTagIsHiddenOnlyFromPartial() {
        #expect(HallucinationFilter.isLikely("Кашель.", audioSeconds: 3, isPartial: true))
        #expect(!HallucinationFilter.isLikely("Кашель.", audioSeconds: 3))
        #expect(!HallucinationFilter.isLikely("Что означает кашель?", audioSeconds: 3, isPartial: true))
    }

    // MARK: R-06

    @Test("R-06: with cloud STT a quiet-short clip is dropped before recognition; local rules unchanged")
    func cloudDropsQuietShort() {
        let speechy = (max: Float(1.0), speechChunks: 4)
        #expect(!SileroSpeechGate.accepts(speechy, durationMs: 1100, energyDB: -57, cloudSTT: true, sessionSpeechDB: -33))
        #expect(SileroSpeechGate.accepts(speechy, durationMs: 1100, energyDB: -57, cloudSTT: true, sessionSpeechDB: nil))
        #expect(SileroSpeechGate.accepts(speechy, durationMs: 1100, energyDB: -57, cloudSTT: false, sessionSpeechDB: -33))
        // Тихий настоящий вопрос (≈ −50 dBFS, ≥ 2,4 с) остаётся даже с Silero 0,16 (utt 52 был 2,37 с при −51,0).
        #expect(SileroSpeechGate.accepts((max: 0.16, speechChunks: 0), durationMs: 2500, energyDB: -51, cloudSTT: true, sessionSpeechDB: -33))
        #expect(SileroSpeechGate.accepts((max: 0.16, speechChunks: 0), durationMs: 2370, energyDB: -51, cloudSTT: true, sessionSpeechDB: -34.2))
    }

    @Test("Retest 3: a quiet short filler right after the first final is dropped before Groq")
    func earlyQuietFillerIsDropped() {
        // Числа аудита: первый итог ретеста 1 (−34,3 dBFS) и utt 3 (1970 мс, −54,8); ретеста 3 (−29,9) и utt 5 (1130 мс, −57,2).
        for (first, filler) in [((db: Float(-34.3), ms: 4000), (db: Float(-54.8), ms: 1970)),
                                ((db: Float(-29.9), ms: 3000), (db: Float(-57.2), ms: 1130))] {
            let tracker = SpeechLevelTracker()
            tracker.record(dBFS: first.db, durationMs: first.ms)
            #expect(!SileroSpeechGate.accepts((max: 1, speechChunks: 5), durationMs: filler.ms, energyDB: filler.db,
                                              cloudSTT: true, sessionSpeechDB: tracker.level))
            // Тихий настоящий вопрос не короче 2,4 с остаётся и при уровне из одного итога.
            #expect(SileroSpeechGate.accepts((max: 0.16, speechChunks: 0), durationMs: 2500, energyDB: -53.2,
                                             cloudSTT: true, sessionSpeechDB: tracker.level))
        }
    }

    /// Хронология живого лога PID 25477 (utt 1…52 без utt 24): F — оставленный итог, N — шум.
    static let retest: [(kind: Character, db: Float, ms: Int)] = [
        ("F", -31.4, 2870), ("F", -34.1, 6290), ("F", -31.8, 6790), ("N", -52.0, 2390), ("N", -59.6, 910), ("N", -58.9, 950),
        ("N", -56.5, 1730), ("F", -36.6, 1330), ("F", -25.3, 1970), ("N", -61.1, 930), ("F", -32.1, 3110), ("N", -58.8, 970),
        ("N", -60.1, 910), ("F", -33.8, 4670), ("F", -32.7, 3430), ("N", -58.1, 1170), ("N", -57.3, 950), ("F", -35.8, 1350),
        ("F", -34.3, 4510), ("N", -59.8, 910), ("F", -33.0, 3430), ("F", -53.2, 2530), ("N", -41.3, 1670), ("N", -58.6, 1750),
        ("F", -42.1, 3310), ("F", -42.9, 3250), ("F", -41.7, 6610), ("N", -56.5, 1250), ("N", -49.4, 1130), ("F", -31.0, 7790),
        ("F", -48.0, 2850), ("F", -34.2, 11590), ("N", -53.3, 1390), ("N", -60.1, 1010), ("N", -54.3, 1150), ("F", -33.3, 5950),
        ("N", -53.9, 1070), ("N", -55.7, 910), ("F", -33.1, 3490), ("F", -34.4, 3910), ("N", -45.2, 1630), ("F", -34.7, 3170),
        ("N", -56.7, 1470), ("N", -52.6, 1350), ("N", -55.9, 1170), ("N", -58.9, 1470), ("N", -57.6, 1550), ("F", -33.2, 2770),
        ("N", -56.7, 2490), ("F", -50.7, 3490), ("F", -51.0, 2370),
    ]

    @Test("AC-03: on the retest timeline every kept final stays and most noise is dropped before Groq")
    func retestTimeline() {
        let tracker = SpeechLevelTracker()
        var lostFinals = 0, droppedNoise = 0, noise = 0
        for clip in Self.retest {
            let dropped = !SileroSpeechGate.accepts((max: 1, speechChunks: 4), durationMs: clip.ms, energyDB: clip.db,
                                                     cloudSTT: true, sessionSpeechDB: tracker.level)
            if clip.kind == "F" {
                if dropped { lostFinals += 1 }
                tracker.record(dBFS: clip.db, durationMs: clip.ms)
            } else {
                noise += 1
                if dropped { droppedNoise += 1 }
            }
        }
        #expect(noise == 26)
        #expect(lostFinals == 0)
        // Окно из 9 итогов (не медиана всей сессии, как в аудите: там 19 из 26) после серии тихих итогов ≈ −42 dBFS
        // опускает уровень до −41,7 — три клипа шума проходят. 16 из 26 — большая часть, итоги не теряются.
        #expect(droppedNoise >= 16, "dropped \(droppedNoise) of \(noise)")
    }

    // MARK: R-04

    func feed(_ t: StreamingTranscriber, _ buffer: AudioRingBuffer, _ samples: [Float]) {
        var i = 0
        while i < samples.count {
            let chunk = Array(samples[i..<min(i + 320, samples.count)])
            buffer.append(chunk)
            t.process(chunk)
            i += 320
        }
    }

    func make(text: String, multilingual: Bool = false) -> (StreamingTranscriber, AudioRingBuffer, FakeRecognizer, EventSink) {
        let buffer = AudioRingBuffer(seconds: 30)
        let fake = FakeRecognizer()
        fake.text = text
        fake.nativeMultilingual = multilingual
        let sink = EventSink()
        var config = StreamingTranscriber.Config()
        config.partialInterval = 0.5
        let t = StreamingTranscriber(recognizer: fake, buffer: buffer, config: config) { sink.add($0) }
        t.setLanguage("uk")
        return (t, buffer, fake, sink)
    }

    /// Фраза 2,5 с: partial успевают несколько раз, затем пауза закрывает реплику.
    func speak(_ t: StreamingTranscriber, _ buffer: AudioRingBuffer, amplitude: Float = 0.3) async {
        feed(t, buffer, EnergyVADTests.noise(ms: 300, amplitude: 0.001))
        feed(t, buffer, EnergyVADTests.tone(ms: 1200, amplitude: amplitude))
        try? await Task.sleep(for: .milliseconds(60))
        feed(t, buffer, EnergyVADTests.tone(ms: 700, amplitude: amplitude))
        try? await Task.sleep(for: .milliseconds(60))
        feed(t, buffer, EnergyVADTests.tone(ms: 600, amplitude: amplitude))
        try? await Task.sleep(for: .milliseconds(60))
        feed(t, buffer, EnergyVADTests.noise(ms: 600, amplitude: 0.001))
    }

    static func partials(_ events: [TranscriptEvent]) -> [String] {
        events.compactMap { if case .partial(_, let text) = $0 { text } else { nil } }
    }

    static func hasFinal(_ events: [TranscriptEvent]) -> Bool {
        events.contains { if case .final = $0 { true } else { false } }
    }

    @Test("R-04: a sound-tag partial is never shown (Whisper and Parakeet paths)", arguments: [false, true])
    func soundTagPartialIsHidden(multilingual: Bool) async {
        let (t, buffer, _, sink) = make(text: "Сміх.", multilingual: multilingual)
        await speak(t, buffer)
        _ = await sink.waitFor { $0.contains { if case .discarded = $0 { true } else { false } } }
        #expect(Self.partials(sink.events).isEmpty)
    }

    @Test("R-04 control: the same audio with speech text does show partials (both paths)", arguments: [false, true])
    func speechPartialIsShown(multilingual: Bool) async {
        let (t, buffer, _, sink) = make(text: "Що таке юридичний факт", multilingual: multilingual)
        await speak(t, buffer)
        #expect(await sink.waitFor(Self.hasFinal))
        #expect(!Self.partials(sink.events).isEmpty)
    }

    @Test("R-04: no partial until the speech check passes; the final is unchanged")
    func partialWaitsForSpeechCheck() async {
        let (t, buffer, _, sink) = make(text: "Що таке юридичний факт")
        t.setPartialSpeechCheck { _ in false }
        await speak(t, buffer)
        #expect(await sink.waitFor(Self.hasFinal))
        #expect(Self.partials(sink.events).isEmpty)
    }

    @Test("R-04: once an utterance passes the check, later partials are not re-checked")
    func passedUtteranceIsNotRechecked() async {
        let (t, buffer, _, sink) = make(text: "Що таке юридичний факт")
        final class Counter: @unchecked Sendable { let lock = NSLock(); var n = 0 }
        let counter = Counter()
        t.setPartialSpeechCheck { _ in counter.lock.withLock { counter.n += 1 }; return true }
        await speak(t, buffer)
        #expect(await sink.waitFor(Self.hasFinal))
        #expect(Self.partials(sink.events).count >= 2)
        #expect(counter.lock.withLock { counter.n } == 1)
    }

    @Test("R-04/R-05: a quiet-short utterance shows no partial once the session level is known")
    func quietShortPartialIsHidden() async {
        #expect(await Self.quietShortPartials(levelKnown: true).isEmpty)
    }

    @Test("R-04/R-05 control: the same quiet utterance shows partials while the session level is unknown")
    func quietShortPartialShownWithoutLevel() async {
        #expect(!(await Self.quietShortPartials(levelKnown: false)).isEmpty)
    }

    static func quietShortPartials(levelKnown: Bool) async -> [String] {
        let suite = PromptBiasPartialTests()
        let (t, buffer, _, sink) = suite.make(text: "Що таке юридичний факт")
        if levelKnown { for _ in 0..<3 { t.speechLevel.record(dBFS: -12, durationMs: 3000) } }   // громкая речь сессии
        let feed = suite.feed
        feed(t, buffer, EnergyVADTests.noise(ms: 300, amplitude: 0.001))
        feed(t, buffer, EnergyVADTests.tone(ms: 1200, amplitude: 0.02))       // ≈ −37 dBFS: на 25 дБ тише
        try? await Task.sleep(for: .milliseconds(60))
        feed(t, buffer, EnergyVADTests.tone(ms: 500, amplitude: 0.02))
        try? await Task.sleep(for: .milliseconds(60))
        feed(t, buffer, EnergyVADTests.noise(ms: 600, amplitude: 0.001))
        _ = await sink.waitFor(Self.hasFinal)
        return Self.partials(sink.events)
    }

    @Test("R-05/R-06: finals feed the session level and the speech gate receives it")
    func gateReceivesSessionLevel() async {
        let (t, buffer, _, sink) = make(text: "Що таке юридичний факт")
        final class Levels: @unchecked Sendable { let lock = NSLock(); var seen: [Float?] = [] }
        let levels = Levels()
        t.setSpeechGate(withLevel: { _, level in levels.lock.withLock { levels.seen.append(level) }; return true })
        for i in 1...4 {
            await speak(t, buffer)
            _ = await sink.waitFor { $0.filter { if case .final = $0 { true } else { false } }.count >= i }
        }
        let seen = levels.lock.withLock { levels.seen }
        #expect(seen.count == 4)
        #expect(seen.first.flatMap { $0 } == nil)
        #expect(seen.dropFirst().allSatisfy { $0 != nil })   // уровень известен с первого итога
        #expect(t.speechLevel.level != nil)
    }
}
