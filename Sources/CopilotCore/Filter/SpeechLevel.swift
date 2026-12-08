import Foundation

/// COPILOT-31 R-05: уровень речи сессии — медиана dBFS последних 9 выданных итогов не короче 1 с (известен после 3).
/// По нему короткий тихий шум (шмыганье, шорох) отличается от речи этого же канала: нормализованный Silero их не
/// различает (живой тест COPILOT-30: шум до 1,00, настоящая тихая фраза 0,16).
public final class SpeechLevelTracker: @unchecked Sendable {
    public static let window = 9
    public static let minFinals = 3
    public static let minDurationMs = 1000

    private let lock = NSLock()
    private var recent: [Float] = []

    public init() {}

    public func record(dBFS: Float, durationMs: Int) {
        guard durationMs >= Self.minDurationMs, dBFS.isFinite else { return }
        lock.withLock {
            recent.append(dBFS)
            if recent.count > Self.window { recent.removeFirst(recent.count - Self.window) }
        }
    }

    /// Медиана окна; nil — итогов меньше трёх.
    public var level: Float? {
        let values = lock.withLock { recent }
        guard values.count >= Self.minFinals else { return nil }
        let sorted = values.sorted()
        let mid = sorted.count / 2
        return sorted.count % 2 == 1 ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2
    }

    public func reset() {
        lock.withLock { recent.removeAll() }
    }
}

public enum SpeechLevel {
    /// Короче этого — кандидат в «тихий короткий» шум (самая короткая тихая настоящая фраза ретеста — 2370 мс).
    public static let quietShortMaxMs = 2400
    /// Насколько тише уровня речи сессии (решение исполнителя: 20 дБ, не 18 — запас utt 52 был бы 0,5 дБ).
    public static let quietMarginDB: Float = 20

    /// Отрезок короче 2400 мс и на 20 дБ и более тише уровня речи сессии; уровень неизвестен — не тихий.
    public static func isQuietShort(durationMs: Int, energyDB: Float, sessionSpeechDB: Float?) -> Bool {
        guard let level = sessionSpeechDB else { return false }
        return durationMs < quietShortMaxMs && energyDB <= level - quietMarginDB
    }
}
