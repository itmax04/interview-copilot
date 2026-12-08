import Foundation

/// Папки данных приложения — ADR-0001 п. 8: `~/Library/Application Support/InterviewCopilot/`.
public enum AppPaths {
    public static var root: URL {
        if let override = ProcessInfo.processInfo.environment["INTERVIEWCOPILOT_HOME"] {
            return URL(fileURLWithPath: override, isDirectory: true)
        }
        if isTestProcess { return testRoot }
        return realRoot
    }

    /// Настоящая папка приложения — только для чтения моделей в тестах (`models`).
    static var realRoot: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("InterviewCopilot", isDirectory: true)
    }

    /// COPILOT-32 (потеря данных): процесс тестов (`swift test`, XCTest) никогда не видит настоящую папку данных —
    /// иначе очистка в тестах стирает записи владельца. Swift Testing не даёт общей настройки до всех тестов,
    /// поэтому защита здесь, а не в тестовой цели.
    static let isTestProcess: Bool = {
        let env = ProcessInfo.processInfo.environment
        if env["XCTestConfigurationFilePath"] != nil || env["XCTestBundlePath"] != nil || env["XCTestSessionIdentifier"] != nil { return true }
        let name = ProcessInfo.processInfo.processName
        if name == "xctest" || name == "swiftpm-testing-helper" || name.hasSuffix("PackageTests") { return true }
        if Bundle.main.bundlePath.hasSuffix(".xctest") { return true }
        return Bundle.allBundles.contains { $0.bundlePath.hasSuffix(".xctest") }
    }()

    /// Временная папка данных процесса тестов: своя на каждый запуск.
    static let testRoot: URL = FileManager.default.temporaryDirectory
        .appendingPathComponent("InterviewCopilot-tests-\(ProcessInfo.processInfo.processIdentifier)-\(UUID().uuidString)", isDirectory: true)

    public static var models: URL {
        if let override = ProcessInfo.processInfo.environment["INTERVIEWCOPILOT_MODELS_DIR"] {
            return URL(fileURLWithPath: override, isDirectory: true)
        }
        // Тесты только читают модели (сотни МБ): берут их из настоящей папки, если она не подменена INTERVIEWCOPILOT_HOME.
        if isTestProcess, ProcessInfo.processInfo.environment["INTERVIEWCOPILOT_HOME"] == nil {
            return realRoot.appendingPathComponent("models", isDirectory: true)
        }
        return root.appendingPathComponent("models", isDirectory: true)
    }

    public static var parakeetModels: URL { models.appendingPathComponent("parakeet-tdt-0.6b-v3", isDirectory: true) }

    /// Старая единственная папка профиля (до COPILOT-08): переносится в `profiles/` при запуске.
    public static var profile: URL { root.appendingPathComponent("profile", isDirectory: true) }
    /// Профили владельца (COPILOT-08 R-01): `profiles/<id>/`.
    public static var profiles: URL { root.appendingPathComponent("profiles", isDirectory: true) }
    /// Общие инструкции для всех профилей и режима «Без профиля» (COPILOT-08 R-04).
    public static var generalInstructions: URL { root.appendingPathComponent("instructions.md") }
    public static var sessions: URL { root.appendingPathComponent("sessions", isDirectory: true) }
    /// COPILOT-17 R-09: звук вопросов, только если владелец включил сохранение.
    public static var questionAudio: URL { root.appendingPathComponent("question-audio", isDirectory: true) }
    /// COPILOT-19 R-02: клипы, эталонные тексты и результаты сравнения STT (только на этом Mac, вне репозитория).
    public static var sttBakeoff: URL { root.appendingPathComponent("stt-bakeoff", isDirectory: true) }
    public static var cache: URL { root.appendingPathComponent("cache", isDirectory: true) }

    public static func model(_ file: String) -> URL { models.appendingPathComponent(file) }
}
