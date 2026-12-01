import Foundation

/// Доступность голосового ввода вопроса (COPILOT-23 R-01): чистая функция, чтобы правило проверялось без UI.
public enum VoiceQuestionAvailability: Equatable, Sendable {
    /// Кнопка не рисуется, хоткей ничего не делает.
    case hidden
    /// Кнопка видна, но недоступна (пауза, ошибка, нет разрешения, модели ещё грузятся).
    case disabled
    case available

    /// - Parameters:
    ///   - sessionActive: идёт сессия.
    ///   - type: тип сессии (`.mock` — собеседник это само приложение).
    ///   - testCall: тестовый звонок или `--test-call`.
    ///   - testSource: источник заменён на время проверки (владелец ничего не выбирал).
    ///   - source: реально выбранный источник; «Микрофон Mac» — канал «звонка» это микрофон владельца (D2); `.none` — звонка нет.
    ///   - listening: фаза слушания — звонок реально слушается (не пауза, не ошибка, не загрузка).
    public static func evaluate(sessionActive: Bool, type: SessionType, testCall: Bool, testSource: Bool,
                                source: ResolvedAudioSource, listening: Bool) -> VoiceQuestionAvailability {
        guard sessionActive, type != .mock, !testCall, !testSource else { return .hidden }
        if source == .microphone { return .hidden }
        return listening && source != .none ? .available : .disabled
    }
}

/// Запись речи собеседника по команде владельца (COPILOT-23 D3–D5, R-03, R-04, R-06).
/// Чистый автомат со временем «снаружи» (мс): собирает номера фраз звонка, прошедших фильтры, с фразы, звучавшей в момент
/// нажатия (или со следующей). Звук и распознавание — в приложении.
public struct VoiceQuestionCollector: Sendable, Equatable {
    public static let maxDurationMs: Double = 60_000
    /// Сколько ждать итог фразы, которая закончилась, но текст ещё не пришёл (R-06).
    public static let tailWaitMs: Double = 1_500

    public struct Result: Sendable, Equatable {
        /// Фразы с итоговым текстом, по порядку номеров.
        public var utterances: [Int]
        /// Тексты фраз через пробел — запасной вариант, если повторное распознавание не вышло (R-08).
        public var fallbackText: String
        public var isEmpty: Bool { utterances.isEmpty }
    }

    private enum Phrase: Equatable {
        case sounding
        case ended
        case final(String)
        case dropped
    }

    public enum Phase: Equatable, Sendable { case idle, recording, stopping }

    public private(set) var phase: Phase = .idle
    private var startedAt: Double = 0
    private var stopRequestedAt: Double = 0
    /// Первая фраза записи; nil — ждём начала следующей (звонок молчал в момент нажатия).
    private var firstUtterance: Int?
    private var phrases: [Int: Phrase] = [:]

    public init() {}

    public var isRecording: Bool { phase != .idle }

    /// Нажатие. `soundingUtterance` — номер фразы, которая звучит сейчас (nil — звонок молчит); номера ≤ 0 не бывают звонком.
    public mutating func start(at t: Double, soundingUtterance: Int?) {
        phase = .recording
        startedAt = t
        phrases = [:]
        if let u = soundingUtterance, u > 0 {
            firstUtterance = u
            phrases[u] = .sounding
        } else {
            firstUtterance = nil
        }
    }

    public mutating func speechStarted(utterance u: Int) {
        guard isRecording, u > 0 else { return }
        if firstUtterance == nil { firstUtterance = u }
        guard let first = firstUtterance, u >= first else { return }
        phrases[u] = .sounding
    }

    public mutating func speechEnded(utterance u: Int) {
        guard isRecording, case .sounding? = phrases[u] else { return }
        phrases[u] = .ended
    }

    /// Фраза прошла фильтры и получила текст.
    public mutating func final(utterance u: Int, text: String) {
        guard isRecording, u > 0, let first = firstUtterance, u >= first else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        phrases[u] = trimmed.isEmpty ? .dropped : .final(trimmed)
    }

    /// Шум, чужой голос, отфильтрованный язык: фраза в вопрос не входит.
    public mutating func discarded(utterance u: Int) {
        guard isRecording, phrases[u] != nil else { return }
        phrases[u] = .dropped
    }

    /// 60 с прошли — запись надо остановить как ■ (R-04).
    public func timedOut(at t: Double) -> Bool {
        phase == .recording && t - startedAt >= Self.maxDurationMs
    }

    /// Остановка (■, ↑, повторный хоткей, таймаут). Дальше вызывать `finish(at:)`.
    public mutating func requestStop(at t: Double) {
        guard phase == .recording else { return }
        phase = .stopping
        stopRequestedAt = t
    }

    /// Фразы, закончившиеся, но ещё без текста: их ждём не дольше `tailWaitMs`. Звучащая фраза не входит (R-06).
    private var awaited: Bool { phrases.values.contains(.ended) }

    /// Результат, когда он готов: не осталось ждущих итога фраз или время ожидания вышло. nil — подождать.
    public mutating func finish(at t: Double) -> Result? {
        guard phase == .stopping else { return nil }
        if awaited, t - stopRequestedAt < Self.tailWaitMs { return nil }
        let ids = phrases.compactMap { id, p -> Int? in if case .final = p { return id } else { return nil } }.sorted()
        let text = ids.compactMap { id -> String? in if case .final(let s)? = phrases[id] { return s } else { return nil } }
            .joined(separator: " ")
        phase = .idle
        phrases = [:]
        firstUtterance = nil
        return Result(utterances: ids, fallbackText: text)
    }

    /// Esc, пауза, Clear, конец сессии: запись отброшена, ничего не отправляется (R-07, R-11).
    public mutating func cancel() {
        phase = .idle
        phrases = [:]
        firstUtterance = nil
    }
}
