import Foundation

/// Версия, номер сборки и коммит пакета — COPILOT-37 R-20: по одной строке видно, из какой ревизии собрано приложение.
/// `CFBundleVersion` = `<базовый>.<число коммитов>`, `ICGitCommit` — короткий SHA (с `-dirty` при незакоммиченных
/// изменениях); оба пишет `scripts/build-app.sh`. При запуске из `.build` коммита нет.
public struct AppBuildInfo: Equatable, Sendable {
    public var version: String
    public var build: String
    public var commit: String?

    public init(version: String, build: String, commit: String?) {
        self.version = version; self.build = build; self.commit = commit
    }

    public init(info: [String: Any]?) {
        version = info?["CFBundleShortVersionString"] as? String ?? "?"
        build = info?["CFBundleVersion"] as? String ?? "?"
        let c = (info?["ICGitCommit"] as? String)?.trimmingCharacters(in: .whitespaces)
        commit = (c?.isEmpty ?? true) ? nil : c
    }

    public static var current: AppBuildInfo { AppBuildInfo(info: Bundle.main.infoDictionary) }

    /// «0.15.1 (37.512, 1a707df6d915)».
    public var display: String {
        commit.map { "\(version) (\(build), \($0))" } ?? "\(version) (\(build))"
    }

    /// Строка журнала — только версия и идентификаторы сборки.
    public var logLine: String { "app_start version=\(version) build=\(build) commit=\(commit ?? "-")" }
}
