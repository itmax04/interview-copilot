import Foundation

/// Протокол Gemini Transcribe Live 1 (COPILOT-44 R-01): Gemini Live API WebSocket `BidiGenerateContent`, только
/// распознавание входного звука. Чистые функции — покрыты тестами; имена полей взяты из документации
/// (aistudio.google.com/docs/live-api/live-transcribe, 2026-12-10) и сверяются с живым API в прогоне `stt-cloud`.
public enum GeminiLiveProtocol {
    public static let model = "gemini-transcribe-live-1"
    public static let endpoint = URL(string:
        "wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent")!
    /// Предел словаря по документации; Google советует до ~100 терминов для лучшего результата.
    public static let maxVocabulary = 1_000
    /// Длительность одной непрерывной сессии по документации.
    public static let sessionLimitSeconds: TimeInterval = 600

    public enum Frame: Equatable, Sendable {
        case setupComplete
        case interim(String)
        case final(String)
        case turnComplete
        case goAway
        case error(String)
        case other
    }

    /// Ключ — в заголовке, не в URL: адрес попадает в логи и отчёты об ошибках чаще, чем заголовки.
    public static func makeRequest(key: String, timeout: TimeInterval = 10) -> URLRequest {
        var request = URLRequest(url: endpoint)
        request.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        request.timeoutInterval = timeout
        return request
    }

    public static func languageCode(_ language: String?) -> String? {
        switch language?.lowercased() {
        case "uk": "uk-UA"
        case "ru": "ru-RU"
        case "en": "en-US"
        default: nil
        }
    }

    public static func vocabulary(_ terms: [String], limit: Int = maxVocabulary) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for term in terms {
            let clean = term.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty, seen.insert(clean.lowercased()).inserted else { continue }
            out.append(clean)
            if out.count == min(limit, maxVocabulary) { break }
        }
        return out
    }

    public static func setupMessage(language: String?, vocabulary terms: [String]) -> String {
        var transcription: [String: Any] = [:]
        if let code = languageCode(language) { transcription["languageCodes"] = [code] }
        let list = vocabulary(terms)
        if !list.isEmpty { transcription["customVocabulary"] = list }
        return encode([
            "setup": [
                "model": "models/\(model)",
                "generationConfig": ["responseModalities": ["TEXT"]],
                "inputAudioTranscription": transcription,
            ] as [String: Any],
        ])
    }

    public static func audioMessage(pcm16: Data) -> String {
        encode(["realtimeInput": ["audio": ["data": pcm16.base64EncodedString(), "mimeType": "audio/pcm;rate=16000"]]])
    }

    /// Гибридный VAD: конец аудио сразу завершает реплику, серверный VAD остаётся запасным.
    public static func audioStreamEndMessage() -> String {
        encode(["realtimeInput": ["audioStreamEnd": true]])
    }

    /// Один кадр сервера может нести несколько событий (окончательный текст и конец реплики).
    /// Принимает и camelCase (JSON API), и snake_case (написание SDK).
    public static func parse(_ data: Data) -> [Frame] {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [.other] }
        func field(_ dict: [String: Any], _ camel: String, _ snake: String) -> Any? { dict[camel] ?? dict[snake] }
        func text(_ value: Any?) -> String? {
            guard let dict = value as? [String: Any],
                  let t = (dict["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
            return t
        }
        var frames: [Frame] = []
        if field(json, "setupComplete", "setup_complete") != nil { frames.append(.setupComplete) }
        if let content = field(json, "serverContent", "server_content") as? [String: Any] {
            if let t = text(field(content, "interimInputTranscription", "interim_input_transcription")) { frames.append(.interim(t)) }
            if let t = text(field(content, "inputTranscription", "input_transcription")) { frames.append(.final(t)) }
            if (field(content, "turnComplete", "turn_complete") as? Bool) == true { frames.append(.turnComplete) }
        }
        if field(json, "goAway", "go_away") != nil { frames.append(.goAway) }
        if let error = json["error"] as? [String: Any] {
            let code = (error["code"] as? Int).map(String.init) ?? "?"
            frames.append(.error("\(code) \(error["status"] as? String ?? "ERROR")"))
        }
        return frames.isEmpty ? [.other] : frames
    }

    private static func encode(_ object: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]),
              let s = String(data: data, encoding: .utf8) else { return "{}" }
        return s
    }
}
