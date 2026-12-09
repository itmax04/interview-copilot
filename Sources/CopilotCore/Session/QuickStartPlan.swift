import Foundation

/// Быстрый старт (COPILOT-27 R-06) без молчаливых подмен — COPILOT-37 R-01, R-04.
public enum QuickStartPlan {
    /// Что делать с источником звука перед стартом.
    public enum SourceDecision: Equatable, Sendable {
        /// Источник доступен — стартовать с этой настройкой.
        case start(AudioSourceSetting)
        /// Выбран звук звонка / всего Mac, но разрешения Screen Capture нет: смена источника на микрофон —
        /// только по явному выбору владельца; до ответа захват не начинается.
        case needsMicrophoneConsent
    }

    public static func source(desired: QuickAudioMode, current: AudioSourceSetting, screenCaptureGranted: Bool) -> SourceDecision {
        if desired == .microphone { return .start(.microphone) }
        guard screenCaptureGranted else { return .needsMicrophoneConsent }
        return .start(desired.setting(preserving: current))
    }

    /// Конфигурация быстрого старта: из последних настроек мастера, с сохранённым выбором «Сохранять расшифровку»
    /// и «Разбор после End» (R-01: отказ от записи не отменяется быстрым стартом).
    public static func config(base: SessionConfig, type: SessionType, profileID: String?, subject: String,
                              language: RecognitionLanguage) -> SessionConfig {
        var c = base
        c.type = type
        c.profileID = profileID
        c.subject = subject.trimmingCharacters(in: .whitespacesAndNewlines)
        c.language = language
        return c
    }
}

/// COPILOT-37 F5: «Слушать микрофон» в окне «Нет доступа к звуку звонка» — только на этот звонок. Настройка источника
/// возвращается после End (или если сессия не началась); явная смена источника владельцем во время звонка — важнее.
public struct MicrophoneFallback: Equatable, Sendable {
    private var previous: AudioSourceSetting?
    public init() {}
    public var isActive: Bool { previous != nil }
    /// Владелец выбрал микрофон вместо звонка; `current` — настройка до этого.
    public mutating func begin(replacing current: AudioSourceSetting) {
        if previous == nil { previous = current }
    }
    /// Владелец сам сменил источник — его выбор остаётся.
    public mutating func ownerChangedSource() { previous = nil }
    /// Конец сессии: что вернуть в настройку (nil — ничего не менять).
    public mutating func end(current: AudioSourceSetting) -> AudioSourceSetting? {
        defer { previous = nil }
        guard let previous, current == .microphone else { return nil }
        return previous
    }
}

