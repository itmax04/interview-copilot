import AppKit
import CopilotCore
import IOKit.hid

/// Клавиша ответа — спайк COPILOT-26 P-03: `NSEvent` глобальный и локальный мониторы ловят одиночный тап правого ⌥.
/// Пока ни к чему не привязан: `onTap` передаёт только факт тапа. Работает только при флаге `--answer-key-spike`.
/// Глобальный монитор требует разрешения «Мониторинг ввода» (Input Monitoring); его выдаёт владелец вручную, приложение
/// его не запрашивает и не меняет (`IOHIDCheckAccess` только читает состояние). Текст речи и клавиши в логи не попадают.
@MainActor
final class AnswerKeyMonitor {
    static let rightOptionKeyCode: UInt16 = 61

    /// Значения, которые переходят из обработчика мониторов в главный поток (`NSEvent` не `Sendable`).
    private enum Input: Sendable {
        case modifier(keyCode: UInt16, optionDown: Bool, time: TimeInterval)
        case other(time: TimeInterval)
    }

    private var detector = ModifierTapDetector(keyCode: AnswerKeyMonitor.rightOptionKeyCode)
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private let onTap: @MainActor () -> Void

    init(onTap: @escaping @MainActor () -> Void) {
        self.onTap = onTap
    }

    /// Состояние разрешения «Мониторинг ввода» без запроса: `granted` / `denied` / `unknown`.
    static var inputMonitoringState: String {
        switch IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) {
        case kIOHIDAccessTypeGranted: "granted"
        case kIOHIDAccessTypeDenied: "denied"
        default: "unknown"
        }
    }

    func install() {
        guard globalMonitor == nil, localMonitor == nil else { return }
        Log.app.info("answer_key_monitor install input_monitoring=\(Self.inputMonitoringState, privacy: .public)")
        let mask: NSEvent.EventTypeMask = [.flagsChanged, .keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel]
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
            guard let input = Self.input(from: event) else { return }
            Task { @MainActor in self?.handle(input, source: "global") }
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            if let input = Self.input(from: event) { self?.handle(input, source: "local") }
            return event
        }
    }

    func remove() {
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        globalMonitor = nil
        localMonitor = nil
        detector = ModifierTapDetector(keyCode: Self.rightOptionKeyCode)
        Log.app.info("answer_key_monitor removed")
    }

    private static func input(from event: NSEvent) -> Input? {
        if event.type == .flagsChanged {
            return .modifier(keyCode: event.keyCode, optionDown: event.modifierFlags.contains(.option), time: event.timestamp)
        }
        // Любая клавиша, щелчок или прокрутка отменяют тап: это сочетание, а не одиночный ⌥.
        return .other(time: event.timestamp)
    }

    private func handle(_ input: Input, source: String) {
        switch input {
        case let .modifier(keyCode, optionDown, time):
            if detector.modifierChanged(keyCode: keyCode, isDown: optionDown, at: time) {
                Log.app.info("answer_key_tap source=\(source, privacy: .public)")
                onTap()
            }
        case .other:
            detector.otherInput()
        }
    }
}
