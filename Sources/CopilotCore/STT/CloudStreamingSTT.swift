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

/// Потоковая WebSocket-сессия реального времени (Deepgram Nova-3 / Speechmatics) с автопереключением на локальный/Groq конвейер.
public final class CloudStreamingSession: @unchecked Sendable {
    /// Номера фраз облачного WebSocket начинаются с 1_000_000: они уже распознаны целиком потоковой моделью,
    /// поэтому `QuestionRedecoder` их не перезаписывает локальным Parakeet.
    public static let utteranceIDBase = 1_000_000

    private let provider: STTProviderID
    private let key: String
    private let slot: Int
    private let language: String?
    private let keywords: [String]
    private let health: CloudSTTHealth
    private let onEvent: @Sendable (TranscriptEvent) -> Void
    private let onDisconnected: @Sendable () -> Void

    private let queue = DispatchQueue(label: "com.itmax04.interviewcopilot.cloud-ws-stt", qos: .userInitiated)
    private var urlSession: URLSession?
    private var wsTask: URLSessionWebSocketTask?
    private var keepAliveTimer: DispatchSourceTimer?
    private var flushTimer: DispatchSourceTimer?
    private var agc = StreamingAGC()
    private var pcmCarry: [Float] = []
    private var readyToSendAudio = false
    private var preHandshakeQueue: [Data] = []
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
        queue.async { [weak self] in self?.teardownLocked(notifyFallback: false) }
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
                let gained = self.agc.process(chunk)
                let bytes = PCM16WAVEncoder.pcm16LE(gained, normalize: false)
                self.transmitAudioLocked(bytes)
            }
        }
    }

    private func connectLocked() {
        guard !closed else { return }
        let request: URLRequest
        switch provider {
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
        let task = session.webSocketTask(with: request)
        self.urlSession = session
        self.wsTask = task
        task.resume()

        if provider == .speechmatics {
            let handshake = SpeechmaticsProtocol.startRecognitionMessage(language: language, keywords: keywords)
            task.send(.string(handshake)) { [weak self] err in
                guard err != nil, let self else { return }
                self.queue.async { self.failLocked(status: nil) }
            }
        }

        startKeepAliveLocked()
        receiveNextLocked()
        Log.stt.info("cloud_ws_connect provider=\(self.provider.rawValue, privacy: .public) slot=\(self.slot)")
    }

    private func transmitAudioLocked(_ bytes: Data) {
        guard !closed, let task = wsTask else { return }
        if !readyToSendAudio {
            // Храним не больше ~3 секунд аудио до ответа RecognitionStarted.
            preHandshakeQueue.append(bytes)
            if preHandshakeQueue.count > 30 { preHandshakeQueue.removeFirst() }
            return
        }
        task.send(.data(bytes)) { [weak self] error in
            guard error != nil, let self else { return }
            self.queue.async { self.failLocked(status: nil) }
        }
    }

    private func receiveNextLocked() {
        guard !closed, let task = wsTask else { return }
        task.receive { [weak self] result in
            guard let self else { return }
            self.queue.async {
                guard !self.closed else { return }
                switch result {
                case .success(let message):
                    self.health.reportSuccess(self.slotHealthID)
                    let data: Data? = switch message {
                    case .string(let s): Data(s.utf8)
                    case .data(let d): d
                    @unknown default: nil
                    }
                    if let data { self.handleFrameLocked(data) }
                    self.receiveNextLocked()
                case .failure:
                    self.failLocked(status: nil)
                }
            }
        }
    }

    private func handleFrameLocked(_ data: Data) {
        switch provider {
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
                readyToSendAudio = true
                let pending = preHandshakeQueue
                preHandshakeQueue.removeAll()
                for chunk in pending { transmitAudioLocked(chunk) }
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
        Log.metrics.notice("cloud_stt provider=\(self.provider.rawValue, privacy: .public) slot=\(self.slot) words=\(cleaned.split(whereSeparator: \.isWhitespace).count)")
        onEvent(.final(utterance: u, text: cleaned, language: lang, phraseEnd: endedAt, emittedAt: now))
    }

    private func startKeepAliveLocked() {
        keepAliveTimer?.cancel()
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
        health.reportFailure(slotHealthID, status: status)
        Log.stt.notice("cloud_ws_failed provider=\(self.provider.rawValue, privacy: .public) slot=\(self.slot)")
        teardownLocked(notifyFallback: true)
    }

    private func teardownLocked(notifyFallback: Bool) {
        guard !closed else { return }
        closed = true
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
        if notifyFallback { onDisconnected() }
    }
}
