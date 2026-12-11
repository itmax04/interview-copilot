import Foundation

/// Плавная автоматическая регулировка уровня для потокового PCM WebSocket: усиливает тихий звук созвона (−48…−58 dBFS)
/// без резких скачков громкости на границах пакетов и без усиления цифровой тишины (< −66 dBFS).
public struct StreamingAGC: Sendable {
    private var currentGain: Float = 1.0
    public let targetPeak: Float = 0.38
    public let maxGain: Float = 16.0

    public init() {}

    public mutating func process(_ samples: [Float]) -> [Float] {
        guard !samples.isEmpty else { return [] }
        guard EnergyVAD.rmsDB(samples[...]) >= -66 else { return samples }
        var peak: Float = 0
        for s in samples { peak = max(peak, abs(s)) }
        guard peak > 0.0002 else { return samples }
        let desired = min(maxGain, max(1.0, targetPeak / peak))
        // Быстрое снижение при громком пике (без клиппинга), плавное поднятие на тихой речи.
        let alpha: Float = desired < currentGain ? 0.55 : 0.18
        currentGain += alpha * (desired - currentGain)
        guard currentGain > 1.05 else { return samples }
        let gain = currentGain
        return samples.map { max(-0.98, min(0.98, $0 * gain)) }
    }
}

/// Протокол Deepgram Nova-3 Real-Time WebSocket (чистые функции формирования URL и разбора кадров — покрыты тестами).
public enum DeepgramProtocol {
    public enum Frame: Equatable, Sendable {
        case speechStarted
        case utteranceEnd
        case transcript(text: String, isFinal: Bool, speechFinal: Bool, language: String?)
        case error(String)
        case other
    }

    public static func makeURL(language: String?, keywords: [String]) -> URL? {
        var components = URLComponents(string: "wss://api.deepgram.com/v1/listen")
        let langParam: String = switch language?.lowercased() {
        case "uk": "uk"
        case "ru": "ru"
        case "en": "en"
        default: "multi"
        }
        var items: [URLQueryItem] = [
            URLQueryItem(name: "model", value: "nova-3"),
            URLQueryItem(name: "language", value: langParam),
            URLQueryItem(name: "encoding", value: "linear16"),
            URLQueryItem(name: "sample_rate", value: "16000"),
            URLQueryItem(name: "channels", value: "1"),
            URLQueryItem(name: "interim_results", value: "true"),
            URLQueryItem(name: "smart_format", value: "true"),
            URLQueryItem(name: "punctuate", value: "true"),
            URLQueryItem(name: "vad_events", value: "true"),
            URLQueryItem(name: "endpointing", value: "450"),
            URLQueryItem(name: "utterance_end_ms", value: "1000"),
        ]
        for kw in keywords.prefix(30) {
            let trimmed = kw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { items.append(URLQueryItem(name: "keyterm", value: trimmed)) }
        }
        components?.queryItems = items
        return components?.url
    }

    public static func parse(_ data: Data) -> Frame {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return .other }
        let type = json["type"] as? String ?? ""
        switch type {
        case "SpeechStarted":
            return .speechStarted
        case "UtteranceEnd":
            return .utteranceEnd
        case "Error":
            return .error((json["description"] as? String) ?? (json["message"] as? String) ?? "Deepgram error")
        case "Results":
            let isFinal = (json["is_final"] as? Bool) ?? false
            let speechFinal = (json["speech_final"] as? Bool) ?? false
            guard let channel = json["channel"] as? [String: Any],
                  let alts = channel["alternatives"] as? [[String: Any]],
                  let first = alts.first else { return .other }
            let text = (first["transcript"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let langs = first["languages"] as? [String]
            return .transcript(text: text, isFinal: isFinal, speechFinal: speechFinal, language: langs?.first)
        default:
            return .other
        }
    }
}

/// Протокол Speechmatics Real-Time WebSocket (движок коммерческого ParakeetAI; чистые функции для тестов).
public enum SpeechmaticsProtocol {
    public static let defaultEndpoint = URL(string: "wss://eu2.rt.speechmatics.com/v2")!

    public enum Frame: Equatable, Sendable {
        case recognitionStarted
        case partial(String)
        case finalSegment(String)
        case endOfUtterance
        case error(String)
        case other
    }

    public static func startRecognitionMessage(language: String?, keywords: [String]) -> String {
        let lang = ["uk", "ru", "en"].contains(language?.lowercased() ?? "") ? language!.lowercased() : "uk"
        let vocab: [[String: Any]] = keywords.prefix(60).compactMap { term in
            let clean = term.trimmingCharacters(in: .whitespacesAndNewlines)
            return clean.count >= 2 ? ["content": clean] : nil
        }
        var transcriptionConfig: [String: Any] = [
            "language": lang,
            "enable_partials": true,
            "max_delay": 1.0,
            "max_delay_mode": "flexible",
            "operating_point": "enhanced",
            "conversation_config": ["end_of_utterance_silence_trigger": 0.65],
        ]
        if !vocab.isEmpty { transcriptionConfig["additional_vocab"] = vocab }
        let payload: [String: Any] = [
            "message": "StartRecognition",
            "audio_format": [
                "type": "raw",
                "encoding": "pcm_s16le",
                "sample_rate": 16_000,
            ],
            "transcription_config": transcriptionConfig,
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let str = String(data: data, encoding: .utf8) else { return "{}" }
        return str
    }

    public static func parse(_ data: Data) -> Frame {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let msg = json["message"] as? String else { return .other }
        switch msg {
        case "RecognitionStarted":
            return .recognitionStarted
        case "AddPartialTranscript":
            let meta = json["metadata"] as? [String: Any]
            let text = (meta?["transcript"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return .partial(text)
        case "AddTranscript":
            let meta = json["metadata"] as? [String: Any]
            let text = (meta?["transcript"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return .finalSegment(text)
        case "EndOfUtterance":
            return .endOfUtterance
        case "Error":
            return .error((json["reason"] as? String) ?? "Speechmatics error")
        default:
            return .other
        }
    }
}

protocol CloudSTTSocket: AnyObject, Sendable {
    var response: URLResponse? { get }
    var closeCode: URLSessionWebSocketTask.CloseCode { get }
    var closeReason: Data? { get }
    func resume()
    func cancel(with closeCode: URLSessionWebSocketTask.CloseCode, reason: Data?)
    func send(_ message: URLSessionWebSocketTask.Message, completionHandler: @escaping @Sendable (Error?) -> Void)
    func receive(completionHandler: @escaping @Sendable (Result<URLSessionWebSocketTask.Message, Error>) -> Void)
}

extension URLSessionWebSocketTask: CloudSTTSocket {}

struct GeminiLiveRotation {
    let startedAt: TimeInterval
    var goAway = false

    func isDue(now: TimeInterval, busy: Bool) -> Bool {
        !busy && (goAway || now - startedAt >= GeminiLiveProtocol.sessionLimitSeconds - 30)
    }
}

/// Потоковая WebSocket-сессия реального времени (Deepgram Nova-3 / Speechmatics) с автопереключением на локальный/Groq конвейер.
public final class CloudStreamingSession: @unchecked Sendable {
    /// Номера фраз облачного WebSocket начинаются с 1_000_000: они уже распознаны целиком потоковой моделью,
    /// поэтому `QuestionRedecoder` их не перезаписывает локальным Parakeet.
    public static let utteranceIDBase = 1_000_000

    public let provider: STTProviderID
    private let key: String
    private let slot: Int
    private let language: String?
    private let keywords: [String]
    private let health: CloudSTTHealth
    private let onEvent: @Sendable (TranscriptEvent) -> Void
    private let onDisconnected: @Sendable () -> Void

    private let queue = DispatchQueue(label: "com.itmax04.interviewcopilot.cloud-ws-stt", qos: .userInitiated)
    private var urlSession: URLSession?
    private var wsTask: (any CloudSTTSocket)?
    private var keepAliveTimer: DispatchSourceTimer?
    private var flushTimer: DispatchSourceTimer?
    private var agc = StreamingAGC()
    private var pcmCarry: [Float] = []
    private var readyToSendAudio = false
    private var preHandshakeQueue: [URLSessionWebSocketTask.Message] = []
    private var afterEndAudio: [[Float]] = []
    private var serverFinishedDuringSpeech = false
    private var requiresPairedCompletion = false
    private var rotation = GeminiLiveRotation(startedAt: 0)
    var uptime: @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    private var geminiVAD = EnergyVAD()
    private var awaitingGeminiFinal = false
    private var geminiFinalDeadline: DispatchWorkItem?
    private var setupDeadline: DispatchWorkItem?
    // Socket factory is overridden by transport tests before start().
    var makeTask: @Sendable (URLSession, URLRequest) -> any CloudSTTSocket = { $0.webSocketTask(with: $1) }
    private var closed = false

    private var currentUtterance = CloudStreamingSession.utteranceIDBase
    private var utteranceActive = false
    private var accumulatedFinals: [String] = []
    private var latestInterim = ""
    private var lastAudioActivityAt: UInt64 = 0

    public var providerBadge: String { provider.displayName }
    private var slotHealthID: String { "\(provider.accountPrefix)#\(slot)" }

    public init(provider: STTProviderID,
                key: String,
                slot: Int,
                language: String?,
                keywords: [String],
                health: CloudSTTHealth = .shared,
                onEvent: @escaping @Sendable (TranscriptEvent) -> Void,
                onDisconnected: @escaping @Sendable () -> Void) {
        self.provider = provider
        self.key = key
        self.slot = slot
        self.language = language
        self.keywords = keywords
        self.health = health
        self.onEvent = onEvent
        self.onDisconnected = onDisconnected
    }

    public func start() {
        queue.async { [weak self] in self?.connectLocked() }
    }

    public func stop() {
        queue.async { self.teardownLocked(notifyFallback: false) }
    }

    public func send(samples: [Float]) {
        guard !samples.isEmpty else { return }
        queue.async { [weak self] in
            guard let self, !self.closed else { return }
            self.pcmCarry.append(contentsOf: samples)
            // Отправляем пакетами по ~100 мс (1 600 сэмплов = 3 200 байт PCM16).
            while self.pcmCarry.count >= 1_600 {
                let chunk = Array(self.pcmCarry.prefix(1_600))
                self.pcmCarry.removeFirst(1_600)
                self.processChunkLocked(chunk)
            }
        }
    }

    private func processChunkLocked(_ chunk: [Float]) {
        guard !closed else { return }
        let gained = agc.process(chunk)
        if provider == .geminiLive {
            processGeminiAudioLocked(gained)
        } else {
            sendWhenReadyLocked(.data(PCM16WAVEncoder.pcm16LE(gained, normalize: false)))
        }
    }

    private func processGeminiAudioLocked(_ samples: [Float]) {
        guard !closed else { return }
        // Freeze input to this turn at its end marker until its authoritative response arrives.
        // This also preserves the next onset if goAway arrives while a final is still in flight.
        if awaitingGeminiFinal {
            guard afterEndAudio.count < 120 else { failLocked(status: nil); return }
            afterEndAudio.append(samples)
            return
        }
        // Split a packet only at a VAD end. The next attack can be in the very same 100 ms packet.
        var offset = 0
        while offset < samples.count {
            let end = min(offset + geminiVAD.frameSize, samples.count)
            let changes = geminiVAD.process(Array(samples[offset..<end]))
            offset = end
            if changes.contains(true) { serverFinishedDuringSpeech = false }
            guard changes.contains(false) else { continue }
            sendGeminiAudioLocked(Array(samples.prefix(end)))
            sendWhenReadyLocked(.string(GeminiLiveProtocol.audioStreamEndMessage()))
            awaitingGeminiFinal = !serverFinishedDuringSpeech
            serverFinishedDuringSpeech = false
            if awaitingGeminiFinal && readyToSendAudio { scheduleGeminiBoundaryLocked() }
            if end < samples.count { processGeminiAudioLocked(Array(samples.dropFirst(end))) }
            return
        }
        sendGeminiAudioLocked(samples)
    }

    private func sendGeminiAudioLocked(_ samples: [Float]) {
        let bytes = PCM16WAVEncoder.pcm16LE(samples, normalize: false)
        sendWhenReadyLocked(.string(GeminiLiveProtocol.audioMessage(pcm16: bytes)))
    }

    private func connectLocked() {
        guard !closed else { return }
        let request: URLRequest
        switch provider {
        case .geminiLive:
            requiresPairedCompletion = false
            rotation = GeminiLiveRotation(startedAt: uptime())
            request = GeminiLiveProtocol.makeRequest(key: key)
            readyToSendAudio = false
        case .deepgram:
            guard let url = DeepgramProtocol.makeURL(language: language, keywords: keywords) else {
                teardownLocked(notifyFallback: true)
                return
            }
            var r = URLRequest(url: url)
            r.setValue("Token \(key)", forHTTPHeaderField: "Authorization")
            r.timeoutInterval = 10
            request = r
            readyToSendAudio = true
        case .speechmatics:
            var r = URLRequest(url: SpeechmaticsProtocol.defaultEndpoint)
            r.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            r.timeoutInterval = 10
            request = r
            readyToSendAudio = false
        }

        let cfg = URLSessionConfiguration.ephemeral
        cfg.waitsForConnectivity = false
        let session = URLSession(configuration: cfg)
        let task = makeTask(session, request)
        self.urlSession = session
        self.wsTask = task
        task.resume()

        if !readyToSendAudio {
            let handshake = provider == .geminiLive
                ? GeminiLiveProtocol.setupMessage(language: language, vocabulary: keywords)
                : SpeechmaticsProtocol.startRecognitionMessage(language: language, keywords: keywords)
            sendLocked(.string(handshake), on: task)
            let deadline = DispatchWorkItem { [weak self] in
                guard let self, self.wsTask === task, !self.readyToSendAudio else { return }
                self.failLocked(status: nil)
            }
            setupDeadline = deadline
            queue.asyncAfter(deadline: .now() + 10, execute: deadline)
        }

        startKeepAliveLocked()
        receiveNextLocked()
        Log.stt.info("cloud_ws_connect provider=\(self.provider.rawValue, privacy: .public) slot=\(self.slot)")
    }

    private func sendWhenReadyLocked(_ message: URLSessionWebSocketTask.Message) {
        guard !closed, let task = wsTask else { return }
        guard readyToSendAudio else {
            // The handshake has a 10 s deadline. Preserve audio and end markers in capture order.
            guard preHandshakeQueue.count < 120 else {
                failLocked(status: nil)
                return
            }
            preHandshakeQueue.append(message)
            return
        }
        sendLocked(message, on: task)
    }

    private func sendLocked(_ message: URLSessionWebSocketTask.Message, on task: any CloudSTTSocket) {
        task.send(message) { [weak self] error in
            guard error != nil, let self else { return }
            self.queue.async {
                guard self.wsTask === task else { return }
                self.failLocked(status: nil)
            }
        }
    }

    private func setupCompleteLocked() {
        setupDeadline?.cancel()
        setupDeadline = nil
        readyToSendAudio = true
        for message in preHandshakeQueue { sendWhenReadyLocked(message) }
        preHandshakeQueue.removeAll()
        if awaitingGeminiFinal { scheduleGeminiBoundaryLocked() }
    }

    private func receiveNextLocked() {
        guard !closed, let task = wsTask else { return }
        task.receive { [weak self] result in
            guard let self else { return }
            self.queue.async {
                guard !self.closed, self.wsTask === task else { return }
                switch result {
                case .success(let message):
                    self.health.reportSuccess(self.slotHealthID)
                    let data: Data? = switch message {
                    case .string(let s): Data(s.utf8)
                    case .data(let d): d
                    @unknown default: nil
                    }
                    if let data { self.handleFrameLocked(data) }
                    if self.wsTask === task { self.receiveNextLocked() }
                case .failure:
                    self.failLocked(status: nil)
                }
            }
        }
    }

    private func handleFrameLocked(_ data: Data) {
        switch provider {
        case .geminiLive:
            let frames = GeminiLiveProtocol.parse(data)
            let finalInMessage = frames.contains { if case .final = $0 { true } else { false } }
            for frame in frames {
                switch frame {
                case .setupComplete:
                    setupCompleteLocked()
                case .interim(let text):
                    serverFinishedDuringSpeech = false
                    ensureUtteranceStartedLocked()
                    latestInterim = text
                    lastAudioActivityAt = DispatchTime.now().uptimeNanoseconds
                    onEvent(.partial(utterance: currentUtterance, text: (accumulatedFinals + [text]).joined(separator: " ")))
                case .final(let text):
                    serverFinishedDuringSpeech = false
                    ensureUtteranceStartedLocked()
                    accumulatedFinals = CloudSTTBench.mergeFinal(accumulatedFinals, text)
                    latestInterim = ""
                    lastAudioActivityAt = DispatchTime.now().uptimeNanoseconds
                    scheduleGeminiBoundaryLocked()
                case .turnComplete:
                    // After a grace-published turn, a standalone completion on this socket has no turn ID.
                    // A paired final is unambiguous. Other finals can still publish via the grace timer.
                    if !requiresPairedCompletion || finalInMessage { finishGeminiTurnLocked() }
                case .goAway:
                    rotation.goAway = true
                case .error(let code):
                    failLocked(status: Int(code.prefix(while: { $0.isNumber })))
                    return
                case .other:
                    break
                }
            }
            advanceGeminiInputLocked()
        case .deepgram:
            switch DeepgramProtocol.parse(data) {
            case .speechStarted:
                ensureUtteranceStartedLocked()
            case .transcript(let text, let isFinal, let speechFinal, let detectedLang):
                if !text.isEmpty {
                    ensureUtteranceStartedLocked()
                    lastAudioActivityAt = DispatchTime.now().uptimeNanoseconds
                    if isFinal {
                        accumulatedFinals.append(text)
                        latestInterim = ""
                        let combined = accumulatedFinals.joined(separator: " ")
                        if speechFinal {
                            emitFinalUtteranceLocked(languageOverride: detectedLang)
                        } else {
                            onEvent(.partial(utterance: currentUtterance, text: combined))
                            scheduleSafetyFlushLocked()
                        }
                    } else {
                        latestInterim = text
                        let preview = (accumulatedFinals + [text]).filter { !$0.isEmpty }.joined(separator: " ")
                        onEvent(.partial(utterance: currentUtterance, text: preview))
                        scheduleSafetyFlushLocked()
                    }
                } else if speechFinal, !accumulatedFinals.isEmpty {
                    emitFinalUtteranceLocked(languageOverride: detectedLang)
                }
            case .utteranceEnd:
                if !accumulatedFinals.isEmpty || !latestInterim.isEmpty {
                    emitFinalUtteranceLocked(languageOverride: nil)
                }
            case .error:
                failLocked(status: 400)
            case .other:
                break
            }

        case .speechmatics:
            switch SpeechmaticsProtocol.parse(data) {
            case .recognitionStarted:
                setupCompleteLocked()
            case .partial(let text):
                guard !text.isEmpty else { return }
                ensureUtteranceStartedLocked()
                lastAudioActivityAt = DispatchTime.now().uptimeNanoseconds
                latestInterim = text
                let preview = (accumulatedFinals + [text]).filter { !$0.isEmpty }.joined(separator: " ")
                onEvent(.partial(utterance: currentUtterance, text: preview))
                scheduleSafetyFlushLocked()
            case .finalSegment(let text):
                guard !text.isEmpty else { return }
                ensureUtteranceStartedLocked()
                lastAudioActivityAt = DispatchTime.now().uptimeNanoseconds
                accumulatedFinals.append(text)
                latestInterim = ""
                let combined = accumulatedFinals.joined(separator: " ")
                if let last = combined.last, ".?!".contains(last) {
                    emitFinalUtteranceLocked(languageOverride: nil)
                } else {
                    onEvent(.partial(utterance: currentUtterance, text: combined))
                    scheduleSafetyFlushLocked()
                }
            case .endOfUtterance:
                if !accumulatedFinals.isEmpty || !latestInterim.isEmpty {
                    emitFinalUtteranceLocked(languageOverride: nil)
                }
            case .error:
                failLocked(status: 400)
            case .other:
                break
            }
        }
    }

    private func ensureUtteranceStartedLocked() {
        guard !utteranceActive else { return }
        currentUtterance += 1
        utteranceActive = true
        lastAudioActivityAt = DispatchTime.now().uptimeNanoseconds
        onEvent(.speechStarted(utterance: currentUtterance))
    }

    private func scheduleSafetyFlushLocked() {
        flushTimer?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + .milliseconds(1150))
        timer.setEventHandler { [weak self] in
            guard let self, !self.closed, self.utteranceActive else { return }
            self.emitFinalUtteranceLocked(languageOverride: nil)
        }
        timer.resume()
        flushTimer = timer
    }

    private func emitFinalUtteranceLocked(languageOverride: String?) {
        flushTimer?.cancel()
        flushTimer = nil
        guard utteranceActive else { return }
        let pieces = accumulatedFinals.isEmpty ? [latestInterim] : accumulatedFinals
        let raw = pieces.filter { !$0.isEmpty }.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        let u = currentUtterance
        let now = DispatchTime.now().uptimeNanoseconds
        let endedAt = lastAudioActivityAt > 0 ? lastAudioActivityAt : now
        utteranceActive = false
        accumulatedFinals.removeAll()
        latestInterim = ""

        onEvent(.speechEnded(utterance: u, at: endedAt))
        let cleaned = WhisperEngine.clean(raw)
        guard !cleaned.isEmpty, !HallucinationFilter.isLikely(cleaned, audioSeconds: 1.2) else {
            onEvent(.discarded(utterance: u, phraseEnd: endedAt))
            return
        }
        let lang = language ?? languageOverride ?? ParakeetEngine.language(of: cleaned)
        let metricID = provider == .geminiLive ? "gemini-live" : provider.rawValue
        Log.metrics.notice("cloud_stt provider=\(metricID, privacy: .public) slot=\(self.slot) words=\(cleaned.split(whereSeparator: \.isWhitespace).count)")
        onEvent(.final(utterance: u, text: cleaned, language: lang, phraseEnd: endedAt, emittedAt: now))
    }

    // Some final frames have no turnComplete. Allow adjacent final segments to arrive before publishing.
    private func scheduleGeminiBoundaryLocked() {
        geminiFinalDeadline?.cancel()
        let deadline = DispatchWorkItem { [weak self] in
            guard let self, !self.closed else { return }
            if self.geminiVAD.isSpeech { return }
            if self.awaitingGeminiFinal && self.accumulatedFinals.isEmpty {
                // A provisional hypothesis is not an authoritative final.
                self.failLocked(status: nil)
                return
            }
            if !self.accumulatedFinals.isEmpty { self.requiresPairedCompletion = true }
            self.finishGeminiTurnLocked()
            self.advanceGeminiInputLocked()
        }
        geminiFinalDeadline = deadline
        queue.asyncAfter(deadline: .now() + (accumulatedFinals.isEmpty ? 3 : 0.35), execute: deadline)
    }

    private func finishGeminiTurnLocked() {
        geminiFinalDeadline?.cancel()
        geminiFinalDeadline = nil
        awaitingGeminiFinal = false
        serverFinishedDuringSpeech = geminiVAD.isSpeech
        if accumulatedFinals.isEmpty { latestInterim = "" }
        emitFinalUtteranceLocked(languageOverride: nil)
    }

    private func advanceGeminiInputLocked() {
        guard !closed, !awaitingGeminiFinal else { return }
        rotateGeminiIfIdleLocked()
        let pending = afterEndAudio
        afterEndAudio.removeAll()
        for samples in pending { processGeminiAudioLocked(samples) }
    }

    private func rotateGeminiIfIdleLocked() {
        let busy = !readyToSendAudio || geminiVAD.isSpeech || utteranceActive || awaitingGeminiFinal
        guard !closed, rotation.isDue(now: uptime(), busy: busy) else { return }
        wsTask?.cancel(with: .goingAway, reason: nil)
        urlSession?.invalidateAndCancel()
        connectLocked()
    }

    private func startKeepAliveLocked() {
        keepAliveTimer?.cancel()
        if provider == .geminiLive {
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now() + 1, repeating: 1)
            timer.setEventHandler { [weak self] in self?.rotateGeminiIfIdleLocked() }
            timer.resume()
            keepAliveTimer = timer
            return
        }
        guard provider == .deepgram else { return }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + .seconds(8), repeating: .seconds(8))
        timer.setEventHandler { [weak self] in
            guard let self, !self.closed else { return }
            self.wsTask?.send(.string("{\"type\":\"KeepAlive\"}")) { _ in }
        }
        timer.resume()
        keepAliveTimer = timer
    }

    private func failLocked(status: Int?) {
        guard !closed else { return }
        let http = (wsTask?.response as? HTTPURLResponse)?.statusCode
        let code = wsTask?.closeCode.rawValue ?? 0
        let reason = Self.closeCategory(wsTask?.closeReason)
        let failure = status ?? http
        Log.stt.notice("cloud_ws_close provider=\(self.provider.rawValue, privacy: .public) code=\(code) http=\(failure ?? 0) reason=\(reason, privacy: .public)")
        health.reportFailure(slotHealthID, status: failure)
        Log.stt.notice("cloud_ws_failed provider=\(self.provider.rawValue, privacy: .public) slot=\(self.slot)")
        teardownLocked(notifyFallback: true)
    }

    // A close reason is untrusted text and can echo request data. Only fixed diagnostic labels reach logs.
    public static func closeCategory(_ data: Data?) -> String {
        guard let data, let reason = String(data: data, encoding: .utf8)?.lowercased(), !reason.isEmpty else { return "none" }
        if reason.contains("api key") || reason.contains("permission") { return "credentials" }
        if reason.contains("quota") || reason.contains("rate limit") { return "quota" }
        if reason.contains("duration") || reason.contains("time limit") { return "session_limit" }
        return "other"
    }

    private func teardownLocked(notifyFallback: Bool) {
        guard !closed else { return }
        closed = true
        setupDeadline?.cancel()
        geminiFinalDeadline?.cancel()
        if provider == .geminiLive && accumulatedFinals.isEmpty { latestInterim = "" }
        keepAliveTimer?.cancel()
        keepAliveTimer = nil
        flushTimer?.cancel()
        flushTimer = nil
        if utteranceActive {
            emitFinalUtteranceLocked(languageOverride: nil)
        }
        wsTask?.cancel(with: .goingAway, reason: nil)
        wsTask = nil
        urlSession?.invalidateAndCancel()
        urlSession = nil
        preHandshakeQueue.removeAll()
        afterEndAudio.removeAll()
        if notifyFallback { onDisconnected() }
    }
}
