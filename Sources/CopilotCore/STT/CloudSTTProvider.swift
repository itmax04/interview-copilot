import Foundation

/// Акустическая подготовка речи перед облачным распознаванием (COPILOT-28 R-01, переписано в COPILOT-29 R-01).
/// Whisper обучен на линейных лог-мел спектрограммах: любая посэмпловая нелинейность (бывший `tanh`-лимитер выше 0.75)
/// срезает верхушки гласных и рождает нечётные гармоники 1.5–3.5 кГц в полосе согласных — модель «слышит» фантомные ф/т/х.
/// Поэтому обработка строго линейна:
/// 1) биквадратный ФВЧ Баттерворта 70 Гц (только инфразвуковой гул и DC-смещение);
/// 2) линейная нормализация пика к `targetPeak = 0.88`, не более +24 дБ;
/// 3) если в клипе одиночный взрывной щелчок/вздох (пик намного выше 95-го перцентиля пиков окон по 20 мс), — плавная
///    оконная огибающая усиления (атака 5 мс с упреждением, релиз 80 мс): она линейно масштабирует амплитуду окна,
///    не меняя форму волны, поэтому паразитных гармоник нет, а тихая речь вокруг щелчка всё равно поднимается.
public enum SpeechClarityProcessor {
    public static let targetPeak: Float = 0.88
    /// +24 дБ.
    public static let maxGain: Float = 15.848932
    public static let highPassHz: Float = 70
    public static let windowMs = 20
    public static let attackMs: Float = 5
    public static let releaseMs: Float = 80
    /// Пик клипа выше `burstRatio × p95` пиков окон — одиночный щелчок: включается огибающая вместо одного усиления.
    public static let burstRatio: Float = 2.0

    /// Прежний ФВЧ первого порядка 80 Гц (оставлен для совместимости и сравнений).
    public static func highPass80Hz(_ samples: [Float], sampleRate: Float = 16_000) -> [Float] {
        guard !samples.isEmpty else { return [] }
        let rc: Float = 1.0 / (2.0 * .pi * 80.0)
        let dt: Float = 1.0 / max(1_000, sampleRate)
        let alpha: Float = rc / (rc + dt)
        var out = [Float](repeating: 0, count: samples.count)
        var prevIn = samples[0]
        var prevOut: Float = 0
        for i in 0..<samples.count {
            let x = samples[i]
            let y = alpha * (prevOut + x - prevIn)
            out[i] = y
            prevIn = x
            prevOut = y
        }
        return out
    }

    /// Биквадратный ФВЧ Баттерворта 2-го порядка (RBJ cookbook, Q = 1/√2). Линейный фильтр: гармоник не добавляет.
    public static func highPassBiquad(_ samples: [Float], cutoff: Float = highPassHz, sampleRate: Float = 16_000) -> [Float] {
        guard !samples.isEmpty else { return [] }
        let w0 = 2 * Double.pi * Double(cutoff) / Double(max(1_000, sampleRate))
        let cosW = cos(w0)
        let alpha = sin(w0) / (2 * 0.7071067811865476)
        let a0 = 1 + alpha
        let b0 = (1 + cosW) / 2 / a0
        let b1 = -(1 + cosW) / a0
        let b2 = b0
        let a1 = -2 * cosW / a0
        let a2 = (1 - alpha) / a0
        // Прогрев нечётным отражением начала (как `filtfilt`): без переходного всплеска на первых миллисекундах,
        // который иначе завышал бы пик клипа и занижал усиление всей фразы.
        let pad = min(samples.count - 1, Int(max(1_000, sampleRate) * 0.03))
        let x0 = Double(samples[0])
        var x1 = x0, x2 = x0, y1 = 0.0, y2 = 0.0
        var out = [Float](repeating: 0, count: samples.count)
        for i in (-pad)..<samples.count {
            let xn = i >= 0 ? Double(samples[i]) : 2 * x0 - Double(samples[-i])
            let yn = b0 * xn + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
            if i >= 0 { out[i] = Float(yn) }
            x2 = x1; x1 = xn
            y2 = y1; y1 = yn
        }
        return out
    }

    /// Пики окон по `windowMs`.
    static func windowPeaks(_ samples: [Float], window: Int) -> [Float] {
        guard window > 0, !samples.isEmpty else { return [] }
        var peaks: [Float] = []
        peaks.reserveCapacity(samples.count / window + 1)
        var i = 0
        while i < samples.count {
            let end = min(samples.count, i + window)
            var p: Float = 0
            for j in i..<end { p = max(p, abs(samples[j])) }
            peaks.append(p)
            i = end
        }
        return peaks
    }

    /// Покадровое усиление для клипа: константа (чисто линейная нормализация) или огибающая вокруг одиночного щелчка.
    /// Каждое значение ≤ того, что держит пик своего окна ≤ `targetPeak`, поэтому клиппинга нет.
    public static func gainCurve(_ filtered: [Float], sampleRate: Float = 16_000) -> [Float] {
        let n = filtered.count
        guard n > 0 else { return [] }
        let window = max(1, Int(sampleRate) * windowMs / 1000)
        let peaks = windowPeaks(filtered, window: window)
        let globalPeak = peaks.max() ?? 0
        guard globalPeak > 1e-6 else { return [Float](repeating: 1, count: n) }
        let active = peaks.filter { $0 >= 0.0015 }.sorted()
        let ref: Float = active.count >= 8 ? active[min(active.count - 1, Int(Double(active.count - 1) * 0.95))] : globalPeak
        if globalPeak <= burstRatio * ref || ref <= 1e-6 {
            // Обычный клип: одно усиление на весь клип — форма волны не меняется вовсе.
            let g = min(maxGain, targetPeak / globalPeak)
            return [Float](repeating: g, count: n)
        }
        // Одиночный щелчок/вздох: целевое усиление окна — не выше базового (речь → 0.88) и не выше, чем держит пик окна.
        let base = min(maxGain, targetPeak / ref)
        var target = [Float](repeating: base, count: n)
        for (k, p) in peaks.enumerated() where p > 0 {
            let g = min(base, targetPeak / p)
            if g < base {
                let lo = k * window, hi = min(n, lo + window)
                for i in lo..<hi { target[i] = g }
            }
        }
        // Релиз (вперёд): усиление снижается мгновенно, восстанавливается с постоянной 80 мс.
        let rel = Float(exp(-1.0 / (Double(releaseMs) / 1000 * Double(sampleRate))))
        var g = target
        for i in 1..<n where g[i] > g[i - 1] {
            g[i] = min(target[i], g[i - 1] + (1 - rel) * (target[i] - g[i - 1]))
        }
        // Атака с упреждением (назад): к провалу усиление плавно опускается за ~5 мс ДО щелчка, без ступеньки.
        let att = Float(exp(-1.0 / (Double(attackMs) / 1000 * Double(sampleRate))))
        if n >= 2 {
            for i in stride(from: n - 2, through: 0, by: -1) where g[i] > g[i + 1] {
                g[i] = min(g[i], g[i + 1] + (1 - att) * (g[i] - g[i + 1]))
            }
        }
        return g
    }

    public static func enhance(_ samples: [Float], sampleRate: Float = 16_000) -> [Float] {
        guard !samples.isEmpty, EnergyVAD.rmsDB(samples[...]) >= WhisperEngine.silenceDB else { return samples }
        let filtered = highPassBiquad(samples, cutoff: highPassHz, sampleRate: sampleRate)
        let gains = gainCurve(filtered, sampleRate: sampleRate)
        var out = [Float](repeating: 0, count: filtered.count)
        for i in 0..<filtered.count { out[i] = filtered[i] * gains[i] }
        return out
    }
}

/// Кодирование 16 кГц моно PCM Float32 в 16-бит little-endian PCM и WAV в памяти (без записи на диск, COPILOT-27 R-05 / COPILOT-28 R-01).
public enum PCM16WAVEncoder {
    public static func pcm16LE(_ samples: [Float], normalize: Bool = false) -> Data {
        let source = normalize ? SpeechClarityProcessor.enhance(samples) : samples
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

/// Облачный Whisper на Groq (`whisper-large-v3` с мгновенным резервом `whisper-large-v3-turbo`) с авто-ротацией всех сохранённых ключей Groq
/// и прозрачным откатом на локальный движок (Parakeet v3 + Whisper turbo) без потери фразы (COPILOT-27 R-05 / COPILOT-28 R-02).
/// Промежуточные `partial` (`reducedContext == true`) исполняются локально за ~60 мс, не расходуя RPM-квоту Groq.
public final class GroqWhisperRecognizer: SpeechRecognizer, @unchecked Sendable {
    public static let endpoint = URL(string: "https://api.groq.com/openai/v1/audio/transcriptions")!
    public static let defaultModel = "whisper-large-v3"
    public static let turboFallbackModel = "whisper-large-v3-turbo"
    /// Groq `/audio/transcriptions` жёстко отклоняет `prompt > 224` Whisper BPE-токенов с HTTP 400.
    /// В кириллице 1 символ = 2 байта UTF-8; лимит 420 байт UTF-8 гарантирует < 195 токенов Whisper и 0 ошибок 400 (COPILOT-29 R-05).
    public static let maxPromptUTF8Bytes = 420

    public static func clipPromptToWhisperBudget(_ raw: String, maxUTF8Bytes: Int = maxPromptUTF8Bytes) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        if trimmed.utf8.count <= maxUTF8Bytes { return trimmed }
        // COPILOT-29 R-05: связный prompt режется по границе предложения, а не посреди перечня.
        var sentenceCut = ""
        var sentenceBytes = 0
        // Конец предложения — «.?!…» перед пробелом: «Node.js», «3.5» и «т.д.» внутри предложения не режутся.
        var sentences: [String] = []
        var current = ""
        var letters = Array(trimmed)
        letters.append(" ")
        for i in 0..<(letters.count - 1) {
            current.append(letters[i])
            if ".?!…".contains(letters[i]), letters[i + 1].isWhitespace {
                sentences.append(current)
                current = ""
            }
        }
        if !current.trimmingCharacters(in: .whitespaces).isEmpty { sentences.append(current) }
        for sentence in sentences {
            let clean = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty else { continue }
            let piece = (sentenceCut.isEmpty ? "" : " ") + clean + (".?!…".contains(clean.last!) ? "" : ".")
            if sentenceBytes + piece.utf8.count > maxUTF8Bytes { break }
            sentenceCut += piece
            sentenceBytes += piece.utf8.count
        }
        if sentenceBytes >= maxUTF8Bytes / 2 { return sentenceCut }
        var result = ""
        var usedBytes = 0
        let parts = trimmed.components(separatedBy: ", ")
        if parts.count > 1 {
            for part in parts {
                let clean = part.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !clean.isEmpty else { continue }
                let sep = result.isEmpty ? "" : ", "
                let addBytes = sep.utf8.count + clean.utf8.count
                if usedBytes + addBytes > maxUTF8Bytes { break }
                result += sep + clean
                usedBytes += addBytes
            }
            if !result.isEmpty { return result }
        }
        var out = ""
        for word in trimmed.split(whereSeparator: \.isWhitespace) {
            let sep = out.isEmpty ? "" : " "
            let addBytes = sep.utf8.count + word.utf8.count
            if usedBytes + addBytes > maxUTF8Bytes { break }
            out += sep + word
            usedBytes += addBytes
        }
        if !out.isEmpty { return out }
        var chars = ""
        for ch in trimmed {
            let b = String(ch).utf8.count
            if usedBytes + b > maxUTF8Bytes { break }
            chars.append(ch)
            usedBytes += b
        }
        return chars
    }

    /// Ответ `/audio/transcriptions` с `response_format = verbose_json` (COPILOT-29 R-06): текст и метрики уверенности сегментов.
    public struct WhisperResult: Sendable, Equatable {
        public var text: String
        /// Среднее `avg_logprob` сегментов, взвешенное длительностью; nil — сервер не вернул сегменты (обычный `json`).
        public var avgLogprob: Double?
        public var maxCompressionRatio: Double?
        public var maxNoSpeechProb: Double?
        /// `no_speech_prob`, взвешенный длительностью: тихий хвостовой сегмент не делает весь клип «неуверенным».
        public var meanNoSpeechProb: Double?

        public init(text: String, avgLogprob: Double? = nil, maxCompressionRatio: Double? = nil, maxNoSpeechProb: Double? = nil,
                    meanNoSpeechProb: Double? = nil) {
            self.text = text
            self.avgLogprob = avgLogprob
            self.maxCompressionRatio = maxCompressionRatio
            self.maxNoSpeechProb = maxNoSpeechProb
            self.meanNoSpeechProb = meanNoSpeechProb
        }

        /// Пороги «не уверен»: средний логарифм вероятности токена ниже −0.45, повторяющийся текст (сжатие > 2.4)
        /// или сегмент, который модель сама считает тишиной (> 0.6) — обычные признаки галлюцинации на невнятной речи.
        public static let lowLogprob = -0.45
        public static let highCompression = 2.4
        public static let highNoSpeech = 0.6

        public var isLowConfidence: Bool {
            if let lp = avgLogprob, lp < Self.lowLogprob { return true }
            if let cr = maxCompressionRatio, cr > Self.highCompression { return true }
            if let ns = meanNoSpeechProb ?? maxNoSpeechProb, ns > Self.highNoSpeech { return true }
            return false
        }

        /// COPILOT-30 R-04: `no_speech_prob` для общей проверки `noSpeechProbability < 0.8` в `StreamingTranscriber`
        /// (раньше облачный итог всегда сообщал 0). Средний по длительности, иначе максимальный, иначе 0.
        public var noSpeechForGuard: Float { Float(meanNoSpeechProb ?? maxNoSpeechProb ?? 0) }

        /// Сравнение двух расшифровок одного звука: выше средний логарифм вероятности — лучше.
        public var score: Double { avgLogprob ?? (isLowConfidence ? -1 : 0) }
    }

    /// Разбор ответа Groq: `verbose_json` (сегменты) или обычный `json` (`{"text": …}`).
    public static func parseResponse(_ data: Data) -> WhisperResult? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let text = json["text"] as? String else { return nil }
        var result = WhisperResult(text: text)
        guard let segments = json["segments"] as? [[String: Any]], !segments.isEmpty else { return result }
        var weighted = 0.0, totalWeight = 0.0, nsWeighted = 0.0, nsWeight = 0.0
        var maxCR: Double?, maxNS: Double?
        func number(_ v: Any?) -> Double? { (v as? NSNumber)?.doubleValue }
        for seg in segments {
            let start = number(seg["start"]) ?? 0
            let w = max(0.05, (number(seg["end"]) ?? start) - start)
            if let lp = number(seg["avg_logprob"]) {
                weighted += lp * w
                totalWeight += w
            }
            if let cr = number(seg["compression_ratio"]) { maxCR = max(maxCR ?? cr, cr) }
            if let ns = number(seg["no_speech_prob"]) {
                maxNS = max(maxNS ?? ns, ns)
                nsWeighted += ns * w
                nsWeight += w
            }
        }
        result.avgLogprob = totalWeight > 0 ? weighted / totalWeight : nil
        result.maxCompressionRatio = maxCR
        result.maxNoSpeechProb = maxNS
        result.meanNoSpeechProb = nsWeight > 0 ? nsWeighted / nsWeight : nil
        return result
    }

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
        // Облачный whisper-large-v3 / turbo помечается isCloud == true: повторный локальный 5-битный Whisper ему не нужен.
        if first.isCloud || first.averageTokenProbability >= 0.985 { return false }
        return fallback.revisionNeeded(first, language: language)
    }

    public func revise(_ samples: [Float], language: String?, prompt: String?) throws -> Transcription? {
        try fallback.revise(samples, language: language, prompt: prompt)
    }

    /// COPILOT-31 R-01: строка лога `groq_prompt` — только числа отправленного prompt (после обрезки под бюджет Groq).
    public static func promptLogLine(call: String, prompt: String?) -> String {
        let trimmed = prompt?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let sent = trimmed.isEmpty ? nil : clipPromptToWhisperBudget(trimmed)
        return "groq_prompt call=\(call) " + PromptFingerprint(sent).logFields
    }

    /// COPILOT-31 R-03 (решение по eval `stt-prompt`): первый запрос — с банком (лучший WER и термины, вставок слов банка
    /// не больше, чем без prompt), а повтор неуверенной расшифровки — только с контекстом (предыдущий вопрос, предмет):
    /// смещение банка снято, а короткое продолжение «А друга?» не теряет предыдущий вопрос. nil — повтор без prompt.
    public static func lowConfidenceRetryPrompt(sent: String?) -> String? {
        guard let sent = sent?.trimmingCharacters(in: .whitespacesAndNewlines), !sent.isEmpty,
              let context = PromptBiasGuard.contextOnly(sent), context != sent else { return nil }
        return context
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
            Log.metrics.notice("\(Self.promptLogLine(call: "first", prompt: prompt), privacy: .public)")
            var outcome = callGroqSync(wav: wav, key: entry.key, language: language, prompt: prompt, model: Self.defaultModel)
            var usedModel = Self.defaultModel
            var sentPrompt = prompt
            if case .httpError(let status) = outcome, status == 429 || status == 503 {
                // На Groq у whisper-large-v3 и whisper-large-v3-turbo раздельные модельные корзины RPM/ASH: пробуем turbo на том же ключе.
                Log.metrics.notice("\(Self.promptLogLine(call: "turbo_429", prompt: prompt), privacy: .public)")
                if let backupOutcome = callGroqSync(wav: wav, key: entry.key, language: language, prompt: prompt, model: Self.turboFallbackModel) {
                    if case .success = backupOutcome {
                        outcome = backupOutcome
                        usedModel = Self.turboFallbackModel
                    }
                }
            } else if case .httpError(400) = outcome {
                // HTTP 400 — валидация запроса (например, редкая токенизация prompt), а не квота ключа:
                // мгновенно повторяем на том же ключе без prompt, не перебирая остальные ключи и не падая в 2.2-секундный локальный Whisper.
                let hadPrompt = !(prompt?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
                if hadPrompt { Log.metrics.notice("\(Self.promptLogLine(call: "retry_400", prompt: nil), privacy: .public)") }
                if hadPrompt, let retryNoPrompt = callGroqSync(wav: wav, key: entry.key, language: language, prompt: nil, model: usedModel) {
                    if case .success = retryNoPrompt {
                        outcome = retryNoPrompt
                        sentPrompt = nil
                    } else {
                        Log.stt.notice("groq_whisper slot=\(entry.slot) http=400 persisted without prompt, aborting slot loop")
                        break
                    }
                } else {
                    Log.stt.notice("groq_whisper slot=\(entry.slot) http=400 without prompt, aborting slot loop")
                    break
                }
            }
            if let outcome {
                switch outcome {
                case .success(let first):
                    health.reportSuccess(slotID)
                    var best = first
                    var retryKind = "none"
                    // COPILOT-29 R-06: страховка только для неуверенных расшифровок (avg_logprob < −0.45 и т.п.) — один повтор
                    // на том же ключе: без prompt (смещение от подсказки — главный источник галлюцинаций на бормотании), а если
                    // prompt не было — на второй модели. Берётся вариант с лучшим avg_logprob. На уверенных клипах 0 мс.
                    // Без prompt и уже на turbo после 429 повторять негде: основная модель только что ответила 429.
                    let altAvailable = !(sentPrompt?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
                        || usedModel == Self.defaultModel
                    if first.isLowConfidence, altAvailable {
                        let hadPrompt = !(sentPrompt?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
                        let altModel = hadPrompt ? usedModel : (usedModel == Self.defaultModel ? Self.turboFallbackModel : Self.defaultModel)
                        let retryPrompt = hadPrompt ? Self.lowConfidenceRetryPrompt(sent: sentPrompt) : sentPrompt
                        retryKind = hadPrompt ? (retryPrompt == nil ? "noprompt" : "context") : "altmodel"
                        Log.metrics.notice("\(Self.promptLogLine(call: "retry_\(retryKind)", prompt: retryPrompt), privacy: .public)")
                        if case .success(let alt)? = callGroqSync(wav: wav, key: entry.key, language: language,
                                                                   prompt: retryPrompt, model: altModel),
                           !alt.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, alt.score > first.score {
                            best = alt
                            usedModel = altModel
                            retryKind += "_won"
                        }
                        Log.metrics.notice("groq_whisper low_confidence avg_logprob=\(first.avgLogprob ?? 0, format: .fixed(precision: 2)) compression=\(first.maxCompressionRatio ?? 0, format: .fixed(precision: 2)) no_speech=\(first.maxNoSpeechProb ?? 0, format: .fixed(precision: 2)) retry=\(retryKind, privacy: .public)")
                    }
                    let rawText = best.text
                    let cleaned = WhisperEngine.clean(rawText)
                    let elapsedMs = Date().timeIntervalSince(started) * 1000
                    let resolvedLang = language ?? ParakeetEngine.language(of: cleaned)
                    Log.metrics.notice("cloud_stt provider=groq_whisper model=\(usedModel, privacy: .public) slot=\(entry.slot) audio_ms=\(Int(audioSeconds * 1000)) stt_ms=\(Int(elapsedMs))")
                    onCloudUsed?(true)
                    return Transcription(
                        text: cleaned,
                        language: resolvedLang,
                        languageProbabilities: [:],
                        audioSeconds: audioSeconds,
                        elapsedMs: elapsedMs,
                        noSpeechProbability: cleaned.isEmpty ? 1 : best.noSpeechForGuard,
                        averageTokenProbability: 0.99,
                        isCloud: true,
                        isLowConfidence: first.isLowConfidence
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
        case success(WhisperResult)
        case httpError(Int)
        case networkError
    }

    private func callGroqSync(wav: Data, key: String, language: String?, prompt: String?, model: String = defaultModel) -> CallOutcome? {
        let request = Self.makeMultipartRequest(wav: wav, key: key, language: language, prompt: prompt, model: model, timeout: timeoutSeconds)
        let sema = DispatchSemaphore(value: 0)
        final class Box: @unchecked Sendable { var value: CallOutcome = .networkError }
        let box = Box()
        let transport = self.transport
        Task.detached(priority: .userInitiated) {
            do {
                let (data, http) = try await transport.data(for: request)
                if (200..<300).contains(http.statusCode), let parsed = GroqWhisperRecognizer.parseResponse(data) {
                    box.value = .success(parsed)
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
        // COPILOT-29 R-06: verbose_json — те же задержки, плюс avg_logprob / compression_ratio / no_speech_prob сегментов.
        addField("response_format", "verbose_json")
        addField("temperature", "0")
        if let language, ["uk", "ru", "en"].contains(language.lowercased()) {
            addField("language", language.lowercased())
        }
        if let prompt, !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let safePrompt = clipPromptToWhisperBudget(prompt)
            if !safePrompt.isEmpty {
                addField("prompt", safePrompt)
            }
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
