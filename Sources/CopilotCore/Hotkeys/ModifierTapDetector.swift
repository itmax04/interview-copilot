import Foundation

/// Одиночное нажатие модификатора (правый ⌥ «тапом», COPILOT-26 R-07). Чистая машина состояний без AppKit:
/// время передаётся снаружи, поэтому тесты детерминированы.
///
/// Тап засчитывается, если: нажат и отпущен только нужный модификатор, за время не дольше `maxTapMs`,
/// и между нажатием и отпусканием не было ни другой клавиши, ни другого модификатора, ни щелчка мыши
/// (иначе это ⌥+буква, ⌥+клик или ⌥ как часть сочетания).
public struct ModifierTapDetector: Sendable {
    public static let defaultMaxTapMs: Double = 300
    /// Два тапа ближе этого срока считаются одним (дребезг, привычка нажимать дважды; COPILOT-26 R-07, AC-06).
    public static let debounceMs: Double = 350

    public let keyCode: UInt16
    public let maxTapMs: Double
    /// Момент нажатия, пока тап ещё возможен; `nil` — модификатор не нажат или тап отменён.
    private var downAt: TimeInterval?
    /// Момент последнего засчитанного тапа (для подавления двойного).
    private var lastTapAt: TimeInterval?

    public init(keyCode: UInt16, maxTapMs: Double = ModifierTapDetector.defaultMaxTapMs) {
        self.keyCode = keyCode
        self.maxTapMs = maxTapMs
    }

    /// Изменение флагов модификатора. Возвращает `true` ровно в момент завершения тапа.
    public mutating func modifierChanged(keyCode: UInt16, isDown: Bool, at time: TimeInterval) -> Bool {
        guard keyCode == self.keyCode else {
            // Другой модификатор (например левый ⌥ или ⇧) — тап отменяется.
            cancel()
            return false
        }
        if isDown {
            // Повтор «нажато» без отпускания не сбрасывает начало тапа.
            if downAt == nil { downAt = time }
            return false
        }
        guard let start = downAt else { return false }
        downAt = nil
        guard (time - start) * 1000 <= maxTapMs else { return false }
        if let last = lastTapAt, (time - last) * 1000 < Self.debounceMs { return false }
        lastTapAt = time
        return true
    }

    /// Любая другая клавиша, щелчок или прокрутка во время нажатого модификатора: это сочетание, а не тап.
    public mutating func otherInput() {
        cancel()
    }

    public var isPending: Bool { downAt != nil }

    private mutating func cancel() {
        downAt = nil
    }
}
