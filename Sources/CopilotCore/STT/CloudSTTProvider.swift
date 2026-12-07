import Foundation

/// Кодирование 16 кГц моно PCM Float32 в 16-бит little-endian PCM и WAV в памяти (без записи на диск, COPILOT-27 R-05).
public enum PCM16WAVEncoder {
    public static func pcm16LE(_ samples: [Float], normalize: Bool = false) -> Data {
        let source = (normalize && EnergyVAD.rmsDB(samples[...]) >= WhisperEngine.silenceDB)
            ? WhisperEngine.normalized(samples)
            : samples
        var data = Data(capacity: source.count * 2)
        for s in source {
            let clamped = max(-1.0, min(1.0, s))
            let intVal = Int16((clamped * 32767.0).rounded())
            var le = intVal.littleEndian
            withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
        }
        return data
    }

    public static func wav16kMono(_ samples: [Float], sampleRate: UInt32 = 16_000, normalize: Bool = true) -> Data {
        let pcm = pcm16LE(samples, normalize: normalize)
        let dataSize = UInt32(pcm.count)
        let riffSize = 36 + dataSize
        let byteRate = sampleRate * 2
        var header = Data(capacity: 44 + pcm.count)
        func appendASCII(_ s: String) { header.append(contentsOf: s.utf8) }
        func appendU32(_ v: UInt32) { var le = v.littleEndian; withUnsafeBytes(of: &le) { header.append(contentsOf: $0) } }
        func appendU16(_ v: UInt16) { var le = v.littleEndian; withUnsafeBytes(of: &le) { header.append(contentsOf: $0) } }

        appendASCII("RIFF")
        appendU32(riffSize)
        appendASCII("WAVE")
        appendASCII("fmt ")
        appendU32(16)          // PCM fmt chunk size
        appendU16(1)           // AudioFormat = 1 (PCM)
        appendU16(1)           // NumChannels = 1
        appendU32(sampleRate)
        appendU32(byteRate)
        appendU16(2)           // BlockAlign = 2 bytes
        appendU16(16)          // BitsPerSample = 16
        appendASCII("data")
        appendU32(dataSize)
        header.append(pcm)
        return header
    }
}

/// Проверка ключей облачного STT в Settings → Keys (COPILOT-27 R-04). Значение ключа никогда не попадает в лог или статус.
public struct STTKeyVerifier: Sendable {
    let transport: HTTPTransport

    public init(transport: HTTPTransport = URLSessionTransport()) {
        self.transport = transport
    }

    public func verify(_ provider: STTProviderID, key: String) async -> KeyCheckResult {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .failed(message: L10n.t("нет ключа")) }
        let request = Self.verificationRequest(provider, key: trimmed)
        do {
            let (data, response) = try await transport.data(for: request)
            switch response.statusCode {
            case 200..<300:
                let modelName = provider == .deepgram ? "nova-3" : "enhanced-rt"
                return .ok(models: [modelName])
            case 400, 401, 403:
                return .invalidKey(status: response.statusCode, message: KeyVerifier.errorMessage(data, redacting: trimmed))
            case 429:
                return .failed(message: L10n.t("лимит запросов (HTTP 429), повторите позже"))
            default:
                let detail = KeyVerifier.errorMessage(data, redacting: trimmed)
                return .failed(message: "HTTP \(response.statusCode)" + (detail.isEmpty ? "" : ": \(detail)"))
            }
        } catch let error as URLError {
            return .failed(message: L10n.f("сеть: %@", error.code == .timedOut ? L10n.t("таймаут") : error.localizedDescription))
        } catch {
            return .failed(message: error.localizedDescription)
        }
    }

    public static func verificationRequest(_ provider: STTProviderID, key: String) -> URLRequest {
        switch provider {
        case .deepgram:
            var r = URLRequest(url: URL(string: "https://api.deepgram.com/v1/projects")!)
            r.setValue("Token \(key)", forHTTPHeaderField: "Authorization")
            r.timeoutInterval = 8
            return r
        case .speechmatics:
            var r = URLRequest(url: URL(string: "https://asr.api.speechmatics.com/v2/jobs?limit=1")!)
            r.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            r.timeoutInterval = 8
            return r
        }
    }
}

/// Остывание слотов ключей облачного STT при 401/429/сетевых сбоях.
public final class CloudSTTHealth: @unchecked Sendable {
    public static let shared = CloudSTTHealth()
    private let lock = NSLock()
    private var until: [String: Date] = [:]

    public init() {}

    public func isCoolingDown(_ id: String, now: Date = Date()) -> Bool {
        lock.withLock { (until[id] ?? .distantPast) > now }
    }

    public func reportFailure(_ id: String, status: Int?, now: Date = Date()) {
        let seconds: TimeInterval = switch status {
        case 401, 403: 1800
        case 429: 60
        default: 45
        }
        lock.withLock { until[id] = now.addingTimeInterval(seconds) }
    }

    public func reportSuccess(_ id: String) {
        lock.withLock { until[id] = nil }
    }

    public func reset() {
        lock.withLock { until.removeAll() }
    }
}

/// Облачный Whisper на Groq (`whisper-large-v3-turbo`) с авто-ротацией всех сохранённых ключей Groq и прозрачным
/// откатом на локальный движок (Parakeet v3 + Whisper turbo) без потери фразы (COPILOT-27 R-05).
/// Промежуточные `partial` (`reducedContext == true`) исполняются локально за ~60 мс, не расходуя RPM-квоту Groq.
public final class GroqWhisperRecognizer: SpeechRecognizer, @unchecked Sendable {
    public static let endpoint = URL(string: "https://api.groq.com/openai/v1/audio/transcriptions")!
    public static let defaultModel = "whisper-large-v3-turbo"

    public var nativeMultilingual: Bool { fallback.nativeMultilingual }
    private let fallback: SpeechRecognizer
    private let secrets: SecretStore
    private let transport: HTTPTransport
    private let health: CloudSTTHealth
    private let isCloudEnabled: @Sendable () -> Bool
    private let onCloudUsed: (@Sendable (Bool) -> Void)?
    private let timeoutSeconds: TimeInterval

    public init(fallback: SpeechRecognizer,
                secrets: SecretStore,
                transport: HTTPTransport = URLSessionTransport(),
                health: CloudSTTHealth = .shared,
                timeoutSeconds: TimeInterval = 3.8,
                isCloudEnabled: @escaping @Sendable () -> Bool = { true },
                onCloudUsed: (@Sendable (Bool) -> Void)? = nil) {
        self.fallback = fallback
        self.secrets = secrets
        self.transport = transport
        self.health = health
        self.timeoutSeconds = timeoutSeconds
        self.isCloudEnabled = isCloudEnabled
        self.onCloudUsed = onCloudUsed
    }

    public func detectLanguage(_ samples: [Float]) throws -> (String, [String: Float]) {
        try fallback.detectLanguage(samples)
    }

    public func cancel() {
        fallback.cancel()
    }

    public func cancelRevision() {
        fallback.cancelRevision()
    }

    public func revisionNeeded(_ first: Transcription, language: String?) -> Bool {
        // Облачный whisper-large-v3-turbo имеет averageTokenProbability == 0.99 (метка ниже): повторный локальный Whisper ему не нужен.
        if first.averageTokenProbability >= 0.985 { return false }
        return fallback.revisionNeeded(first, language: language)
    }

    public func revise(_ samples: [Float], language: String?, prompt: String?) throws -> Transcription? {
        try fallback.revise(samples, language: language, prompt: prompt)
    }

    public func transcribe(_ samples: [Float], language: String?, prompt: String?, reducedContext: Bool) throws -> Transcription {
        // Быстрые промежуточные partial-прогоны и тишина обрабатываются локально, экономя бесплатный лимит Groq.
        if reducedContext || !isCloudEnabled() || samples.count < 3_200 {
            return try fallback.transcribe(samples, language: language, prompt: prompt, reducedContext: reducedContext)
        }
        guard EnergyVAD.rmsDB(samples[...]) >= WhisperEngine.silenceDB else {
            return Transcription(text: "", language: language ?? "uk", languageProbabilities: [:],
                                 audioSeconds: Double(samples.count) / 16_000, elapsedMs: 0, noSpeechProbability: 1)
        }
        let allKeys = secrets.keys(.groq)
        guard !allKeys.isEmpty else {
            onCloudUsed?(false)
            return try fallback.transcribe(samples, language: language, prompt: prompt, reducedContext: reducedContext)
        }
        let fresh = allKeys.filter { !health.isCoolingDown("groq_stt#\($0.slot)") }
        let ordered = fresh.isEmpty ? allKeys : fresh
        let wav = PCM16WAVEncoder.wav16kMono(samples, normalize: true)
        let audioSeconds = Double(samples.count) / 16_000

        for entry in ordered {
            let slotID = "groq_stt#\(entry.slot)"
            let started = Date()
            if let outcome = callGroqSync(wav: wav, key: entry.key, language: language, prompt: prompt) {
                switch outcome {
                case .success(let rawText):
                    health.reportSuccess(slotID)
                    let cleaned = WhisperEngine.clean(rawText)
                    let elapsedMs = Date().timeIntervalSince(started) * 1000
                    let resolvedLang = language ?? ParakeetEngine.language(of: cleaned)
                    Log.metrics.notice("cloud_stt provider=groq_whisper slot=\(entry.slot) audio_ms=\(Int(audioSeconds * 1000)) stt_ms=\(Int(elapsedMs))")
                    onCloudUsed?(true)
                    return Transcription(
                        text: cleaned,
                        language: resolvedLang,
                        languageProbabilities: [:],
                        audioSeconds: audioSeconds,
                        elapsedMs: elapsedMs,
                        noSpeechProbability: cleaned.isEmpty ? 1 : 0,
                        averageTokenProbability: 0.99
                    )
                case .httpError(let status):
                    health.reportFailure(slotID, status: status)
                    Log.stt.notice("groq_whisper slot=\(entry.slot) http=\(status), trying next")
                case .networkError:
                    health.reportFailure(slotID, status: nil)
                    Log.stt.notice("groq_whisper slot=\(entry.slot) network/timeout, trying next")
                }
            }
        }
        onCloudUsed?(false)
        return try fallback.transcribe(samples, language: language, prompt: prompt, reducedContext: reducedContext)
    }

    private enum CallOutcome: Sendable {
        case success(String)
        case httpError(Int)
        case networkError
    }

    private func callGroqSync(wav: Data, key: String, language: String?, prompt: String?) -> CallOutcome? {
        let request = Self.makeMultipartRequest(wav: wav, key: key, language: language, prompt: prompt, timeout: timeoutSeconds)
        let sema = DispatchSemaphore(value: 0)
        final class Box: @unchecked Sendable { var value: CallOutcome = .networkError }
        let box = Box()
        let transport = self.transport
        Task.detached(priority: .userInitiated) {
            do {
                let (data, http) = try await transport.data(for: request)
                if (200..<300).contains(http.statusCode),
                   let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let text = json["text"] as? String {
                    box.value = .success(text)
                } else {
                    box.value = .httpError(http.statusCode)
                }
            } catch {
                box.value = .networkError
            }
            sema.signal()
        }
        let waitResult = sema.wait(timeout: .now() + timeoutSeconds + 0.4)
        if waitResult == .timedOut { return .networkError }
        return box.value
    }

    public static func makeMultipartRequest(wav: Data, key: String, language: String?, prompt: String?,
                                            model: String = defaultModel, timeout: TimeInterval = 3.8) -> URLRequest {
        let boundary = "Boundary-\(UUID().uuidString)"
        var req = URLRequest(url: endpoint)
        req.httpMethod = "POST"
        req.timeoutInterval = timeout
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")

        var body = Data()
        func addField(_ name: String, _ value: String) {
            body.append(contentsOf: "--\(boundary)\r\n".utf8)
            body.append(contentsOf: "Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".utf8)
            body.append(contentsOf: "\(value)\r\n".utf8)
        }
        addField("model", model)
        addField("response_format", "json")
        addField("temperature", "0")
        if let language, ["uk", "ru", "en"].contains(language.lowercased()) {
            addField("language", language.lowercased())
        }
        if let prompt, !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            addField("prompt", String(prompt.prefix(400)))
        }
        body.append(contentsOf: "--\(boundary)\r\n".utf8)
        body.append(contentsOf: "Content-Disposition: form-data; name=\"file\"; filename=\"audio.wav\"\r\n".utf8)
        body.append(contentsOf: "Content-Type: audio/wav\r\n\r\n".utf8)
        body.append(wav)
        body.append(contentsOf: "\r\n--\(boundary)--\r\n".utf8)
        req.httpBody = body
        return req
    }
}
