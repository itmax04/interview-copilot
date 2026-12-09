import Foundation

/// Общие правила приватных папок с данными владельца (COPILOT-17 R-09 `question-audio/`, COPILOT-19 R-02 `stt-bakeoff/`):
/// папка 700, файлы 600, всё исключено из резервных копий.
public enum StoreDirectory {
    /// Создаёт папку (с промежуточными), выставляет 700 и исключение из резервных копий.
    public static func ensure(_ directory: URL) throws {
        let fm = FileManager.default
        if !fm.fileExists(atPath: directory.path) {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        excludeFromBackup(directory)
    }

    /// Пишет файл сразу с правами 600 (без окна с правами по умолчанию) и исключает его из резервных копий.
    public static func write(_ data: Data, to url: URL) throws {
        guard FileManager.default.createFile(atPath: url.path, contents: data, attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        excludeFromBackup(url)
    }

    /// Удаляет папку целиком, включая нечитаемые файлы и вложенные папки.
    /// COPILOT-37 R-09: если папка осталась на диске — ошибка, «Удалить всё» сообщает о частичном отказе.
    public static func deleteAll(_ directory: URL) throws {
        let fm = FileManager.default
        guard fm.fileExists(atPath: directory.path) else { return }
        // Нечитаемую вложенную папку нельзя обойти, пока у неё нет прав: возвращаем 700 перед удалением.
        if let walker = fm.enumerator(at: directory, includingPropertiesForKeys: [.isDirectoryKey]) {
            for case let url as URL in walker where (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
            }
        }
        do { try fm.removeItem(at: directory) } catch {
            // Пустая папка без данных, которую нельзя убрать из родителя, — не остаток; файлы внутри — остаток.
            if hasContents(directory) { throw error }
        }
        if hasContents(directory) { throw CocoaError(.fileWriteNoPermission, userInfo: [NSFilePathErrorKey: directory.path]) }
    }

    /// В папке есть хоть один файл (в том числе нечитаемый) — для «Удалить всё» при пустом списке сессий.
    public static func hasContents(_ directory: URL) -> Bool {
        guard FileManager.default.fileExists(atPath: directory.path) else { return false }
        guard let items = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else { return true }
        return items.contains { $0 != ".DS_Store" }
    }

    private static func excludeFromBackup(_ url: URL) {
        var u = url
        var values = URLResourceValues(); values.isExcludedFromBackup = true
        try? u.setResourceValues(values)
    }
}
