import Foundation

/// Отрезок сессии на паузе (COPILOT-21 D5): звук в это время не слушался и не распознавался.
/// Только время — без текста и звука. `end == nil` — пауза длится до сих пор (или сессия оборвалась).
public struct PausedInterval: Codable, Equatable, Sendable {
    public var start: Date
    public var end: Date?

    public init(start: Date, end: Date? = nil) {
        self.start = start
        self.end = end
    }

    /// Применить переключение: `paused == true` открывает отрезок (если последний ещё не открыт), `false` закрывает открытый.
    /// Повтор того же состояния ничего не меняет.
    public static func apply(paused: Bool, at now: Date, to intervals: inout [PausedInterval]) {
        if paused {
            guard intervals.last?.end != nil || intervals.isEmpty else { return }
            intervals.append(PausedInterval(start: now))
        } else if let last = intervals.indices.last, intervals[last].end == nil {
            intervals[last].end = max(now, intervals[last].start)
        }
    }

    /// Конец сессии: открытый отрезок закрывается временем окончания.
    public static func close(_ intervals: inout [PausedInterval], at now: Date) {
        apply(paused: false, at: now, to: &intervals)
    }

    /// Попадает ли момент в один из отрезков (включая границы; открытый отрезок идёт без конца).
    public static func contains(_ date: Date, in intervals: [PausedInterval]) -> Bool {
        intervals.contains { date >= $0.start && date <= ($0.end ?? .distantFuture) }
    }
}
