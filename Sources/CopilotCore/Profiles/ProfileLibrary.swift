import Foundation
import Yams

/// Профиль в списке (COPILOT-08 R-01): `id` — имя папки, `name` — из `profile.yaml`.
public struct ProfileInfo: Equatable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

/// Текстовые разделы профиля, которые владелец загружает файлом или пишет сам.
public enum ProfileDocument: String, CaseIterable, Sendable, Identifiable {
    case resume, facts, job, instructions
    /// Банк терминов (COPILOT-32 R-17).
    case terms

    public var id: String { rawValue }

    public var fileName: String {
        switch self {
        case .resume: "resume.md"
        case .facts: "stories.md"
        case .job: "job.md"
        case .instructions: "instructions.md"
        case .terms: TermBank.fileName
        }
    }

    public var title: String {
        switch self {
        case .resume: L10n.t("Резюме")
        case .facts: L10n.t("Факты о себе")
        case .job: L10n.t("Вакансия")
        case .instructions: L10n.t("Инструкции профиля")
        case .terms: L10n.t("Термины")
        }
    }
}

/// Что стало со старой папкой `profile/` (до COPILOT-08).
public enum LegacyProfileMigration: Equatable, Sendable {
    case none
    /// Папка совпадала с вымышленным примером — удалена (решение владельца Q12).
    case removedExample
    /// Папка с данными владельца перенесена в профиль.
    case moved(ProfileInfo)
}

/// Профили владельца на диске — COPILOT-08 R-01: `profiles/<id>/` с правами 700/600, только локально.
public final class ProfileLibrary: @unchecked Sendable {
    public let root: URL
    private let lock = NSLock()
    private let fm = FileManager.default

    public init(root: URL = AppPaths.profiles) {
        self.root = root
    }

    public static var defaultName: String { L10n.t("Мой профиль") }
    /// Шапка нового `questions.yaml`: пустой список — тоже правильная база.
    static let emptyQuestions = "# Вопросы профиля (COPILOT-08 R-07). Формат: - id: …, questions: [...], answer: |\n[]\n"

    public func directory(_ id: String) -> URL { root.appendingPathComponent(id, isDirectory: true) }
    public func questionsURL(_ id: String) -> URL { directory(id).appendingPathComponent("questions.yaml") }
    public func sourcesDirectory(_ id: String) -> URL { directory(id).appendingPathComponent("sources", isDirectory: true) }

    /// Профили по имени.
    public func list() -> [ProfileInfo] {
        lock.withLock {
            let dirs = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
            return dirs.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
                .filter { !$0.lastPathComponent.hasPrefix(".") }   // COPILOT-37 F2: `.migrating-…` — не профиль
                .filter { fm.fileExists(atPath: $0.appendingPathComponent("profile.yaml").path) }
                .map { ProfileInfo(id: $0.lastPathComponent, name: Self.readName(in: $0) ?? $0.lastPathComponent) }
                .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }
    }

    public func exists(_ id: String) -> Bool { list().contains { $0.id == id } }

    @discardableResult
    public func create(name: String) throws -> ProfileInfo {
        let name = Self.cleanName(name)
        return try lock.withLock {
            try ensureRoot()
            let base = Self.slug(name)
            var id = base
            var n = 2
            while fm.fileExists(atPath: directory(id).path) {
                id = "\(base)-\(n)"
                n += 1
            }
            try fm.createDirectory(at: directory(id), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try writeYAML(name: name, language: nil, in: directory(id))
            for doc in ProfileDocument.allCases { try writeFile("", to: directory(id).appendingPathComponent(doc.fileName)) }
            try writeFile(Self.emptyQuestions, to: questionsURL(id))
            return ProfileInfo(id: id, name: name)
        }
    }

    public func rename(_ id: String, to name: String) throws {
        let dir = directory(id)
        let language = ProfileStore.load(from: dir).defaultLanguage
        try lock.withLock { try writeYAML(name: Self.cleanName(name), language: language, in: dir) }
    }

    public func delete(_ id: String) throws {
        try lock.withLock {
            let dir = directory(id)
            if fm.fileExists(atPath: dir.path) { try fm.removeItem(at: dir) }
        }
    }

    public func load(_ id: String) -> Profile { ProfileStore.load(from: directory(id)) }

    public func read(_ doc: ProfileDocument, of id: String) -> String {
        (try? String(contentsOf: directory(id).appendingPathComponent(doc.fileName), encoding: .utf8)) ?? ""
    }

    public func write(_ text: String, _ doc: ProfileDocument, of id: String) throws {
        try lock.withLock { try writeFile(text, to: directory(id).appendingPathComponent(doc.fileName)) }
    }

    /// База вопросов профиля `id` (COPILOT-20 R-10): тот же писатель, что у окна «Профиль», атомарно, права 600.
    /// Профиль, которого нет (удалён, пока шла работа), не воссоздаётся.
    public func writeQuestions(_ cards: [BankCard], of id: String) throws {
        try lock.withLock {
            guard fm.fileExists(atPath: directory(id).appendingPathComponent("profile.yaml").path) else {
                throw CocoaError(.fileNoSuchFile)
            }
            try writeFile(QuestionBankWriter.yaml(cards), to: questionsURL(id))
        }
    }

    /// Загрузка файла в раздел (R-02): текст извлекается и сохраняется в `.md`, исходник — в `sources/`. Возвращает текст.
    @discardableResult
    public func importFile(_ url: URL, as doc: ProfileDocument, into id: String) throws -> String {
        let text = try DocumentText.extract(from: url)
        try lock.withLock {
            let sources = sourcesDirectory(id)
            try fm.createDirectory(at: sources, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let copy = sources.appendingPathComponent("\(doc.rawValue).\(url.pathExtension.lowercased())")
            // Запись с заменой, без удаления заранее: если загружают сам сохранённый исходник, прежний код сначала
            // удалял его, а потом не мог прочитать — файл пропадал (COPILOT-13).
            try Data(contentsOf: url).write(to: copy, options: .atomic)
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: copy.path)
            try writeFile(text, to: directory(id).appendingPathComponent(doc.fileName))
        }
        return text
    }

    // MARK: Материалы (R-06)

    public func materialsDirectory(_ id: String) -> URL { directory(id).appendingPathComponent("materials", isDirectory: true) }
    /// Кэш векторов фрагментов — внутри профиля: удаляется вместе с ним.
    public func materialsCacheURL(_ id: String) -> URL { directory(id).appendingPathComponent("materials-index.plist") }

    public func listMaterials(_ id: String) -> [MaterialFile] {
        let dir = materialsDirectory(id)
        let files = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "md" && !$0.lastPathComponent.hasPrefix(".") }
            .map { url in
                MaterialFile(name: url.deletingPathExtension().lastPathComponent,
                             characters: ((try? String(contentsOf: url, encoding: .utf8)) ?? "").count)
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    public func readMaterial(_ name: String, of id: String) -> String {
        (try? String(contentsOf: materialsDirectory(id).appendingPathComponent(name + ".md"), encoding: .utf8)) ?? ""
    }

    /// Все материалы профиля: (имя файла, текст) — для индекса.
    public func materialTexts(_ id: String) -> [(source: String, text: String)] {
        listMaterials(id).map { ($0.name, readMaterial($0.name, of: id)) }
    }

    /// Добавить файл (R-06): текст — `materials/<имя>.md`, исходник — `materials/sources/<имя>`. Тот же файл — заменяется.
    @discardableResult
    public func addMaterial(_ url: URL, into id: String) throws -> MaterialFile {
        let text = try DocumentText.extract(from: url)
        let name = url.lastPathComponent
        try lock.withLock {
            let dir = materialsDirectory(id)
            let sources = dir.appendingPathComponent("sources", isDirectory: true)
            try fm.createDirectory(at: sources, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let copy = sources.appendingPathComponent(name)
            try Data(contentsOf: url).write(to: copy, options: .atomic)   // с заменой; тот же файл остаётся на месте
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: copy.path)
            try writeFile(text, to: dir.appendingPathComponent(name + ".md"))
        }
        return MaterialFile(name: name, characters: text.count)
    }

    public func removeMaterial(_ name: String, from id: String) throws {
        try lock.withLock {
            let dir = materialsDirectory(id)
            for url in [dir.appendingPathComponent(name + ".md"), dir.appendingPathComponent("sources").appendingPathComponent(name)]
            where fm.fileExists(atPath: url.path) {
                try fm.removeItem(at: url)
            }
        }
    }

    // MARK: Общие инструкции

    public static func readGeneralInstructions(at url: URL = AppPaths.generalInstructions) -> String {
        (try? String(contentsOf: url, encoding: .utf8)) ?? ""
    }

    public static func writeGeneralInstructions(_ text: String, at url: URL = AppPaths.generalInstructions) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    // MARK: Старая папка `profile/`

    /// Старая папка: совпадает с примером (все файлы примера на месте и не изменены, лишних нет) — удаляется;
    /// иначе переносится в новый профиль. После этого старой папки нет.
    /// COPILOT-37 R-07: ошибка чтения старой папки прерывает миграцию и оставляет её на месте (повтор при следующем запуске);
    /// папка удаляется только когда в ней не осталось ничего, кроме `.DS_Store`.
    /// COPILOT-37 F2: профиль собирается в скрытой папке `root/.migrating-<uuid>` и получает своё имя одним
    /// переименованием, когда всё перенесено. Ошибка посередине возвращает файлы в старую папку (профиль не появляется);
    /// после сбоя процесса остатки такой папки возвращаются в старую при следующем запуске.
    public func migrateLegacy(_ legacy: URL, example: URL?) throws -> LegacyProfileMigration {
        try restoreStaleStaging(into: legacy)
        guard fm.fileExists(atPath: legacy.path) else { return .none }
        let files = try fm.contentsOfDirectory(at: legacy, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent != ".DS_Store" }
        if let example, try Self.isUnchangedExample(legacy, example: example) {
            try fm.removeItem(at: legacy)
            return .removedExample
        }
        let loaded = ProfileStore.load(from: legacy).name
        let name = Self.cleanName(loaded == "Profile" ? Self.defaultName : loaded)
        try ensureRoot()
        let staging = root.appendingPathComponent(Self.stagingPrefix + UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        var moved: [String] = []
        do {
            for file in files {
                try moveFile(file, staging.appendingPathComponent(file.lastPathComponent))
                moved.append(file.lastPathComponent)
            }
            // Чего не было в старой папке — как у нового профиля (`create`).
            if !fm.fileExists(atPath: staging.appendingPathComponent("profile.yaml").path) {
                try writeYAML(name: name, language: nil, in: staging)
            }
            for file in ProfileDocument.allCases.map(\.fileName) + ["questions.yaml"]
            where !fm.fileExists(atPath: staging.appendingPathComponent(file).path) {
                try writeFile(file == "questions.yaml" ? Self.emptyQuestions : "", to: staging.appendingPathComponent(file))
            }
            Self.secureTree(at: staging, fm: fm)
        } catch {
            for file in moved {
                try? fm.moveItem(at: staging.appendingPathComponent(file), to: legacy.appendingPathComponent(file))
            }
            try? fm.removeItem(at: staging)
            throw error
        }
        let info: ProfileInfo = try lock.withLock {
            let base = Self.slug(name)
            var id = base
            var n = 2
            while fm.fileExists(atPath: directory(id).path) {
                id = "\(base)-\(n)"
                n += 1
            }
            try fm.moveItem(at: staging, to: directory(id))
            return ProfileInfo(id: id, name: name)
        }
        let left = try fm.contentsOfDirectory(atPath: legacy.path).filter { $0 != ".DS_Store" }
        guard left.isEmpty else { throw CocoaError(.fileWriteFileExists, userInfo: [NSFilePathErrorKey: legacy.path]) }
        try fm.removeItem(at: legacy)
        return .moved(info)
    }

    static let stagingPrefix = ".migrating-"
    /// Перенос одного файла; тесты подменяют, чтобы проверить сбой посередине.
    var moveFile: (URL, URL) throws -> Void = { try FileManager.default.moveItem(at: $0, to: $1) }

    /// Сбой процесса посередине переноса: файлы из `.migrating-…` возвращаются в старую папку (если там нет файла
    /// с тем же именем), пустая папка убирается — следующий перенос начинается с полного набора.
    private func restoreStaleStaging(into legacy: URL) throws {
        let stale = ((try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.lastPathComponent.hasPrefix(Self.stagingPrefix) }
        for dir in stale {
            for file in try fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
                let target = legacy.appendingPathComponent(file.lastPathComponent)
                guard !fm.fileExists(atPath: target.path) else { continue }
                try fm.createDirectory(at: legacy, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
                try fm.moveItem(at: file, to: target)
            }
            // Файл с тем же именем в старой папке — остаток не стирается, остаётся в скрытой папке.
            if try fm.contentsOfDirectory(atPath: dir.path).isEmpty { try fm.removeItem(at: dir) }
        }
    }

    /// COPILOT-37 R-12: папки — 0700 (нужен бит прохода), файлы — 0600; рекурсивно для перенесённых каталогов (`sources/`, `materials/`).
    static func secureTree(at url: URL, fm: FileManager) {
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { return }
        try? fm.setAttributes([.posixPermissions: isDir.boolValue ? 0o700 : 0o600], ofItemAtPath: url.path)
        guard isDir.boolValue else { return }
        for child in (try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? [] {
            secureTree(at: child, fm: fm)
        }
    }

    /// Ошибка чтения любой из папок — исключение (COPILOT-37 R-07): пустой список при сбое не должен выглядеть как «пример».
    static func isUnchangedExample(_ dir: URL, example: URL) throws -> Bool {
        let fm = FileManager.default
        let ignored: Set<String> = [".DS_Store"]
        let mine = Set(try fm.contentsOfDirectory(atPath: dir.path).filter { !ignored.contains($0) })
        let theirs = Set(((try? fm.contentsOfDirectory(atPath: example.path)) ?? []).filter { !ignored.contains($0) })
        guard !theirs.isEmpty, mine.isSubset(of: theirs) else { return false }
        return mine.allSatisfy { f in
            fm.contentsEqual(atPath: dir.appendingPathComponent(f).path, andPath: example.appendingPathComponent(f).path)
        }
    }

    // MARK: Внутреннее

    private func ensureRoot() throws {
        try fm.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }

    private func writeFile(_ text: String, to url: URL) throws {
        try Data(text.utf8).write(to: url, options: .atomic)
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    private func writeYAML(name: String, language: String?, in dir: URL) throws {
        var map: [String: String] = ["name": name]
        if let language { map["default_language"] = language }
        try writeFile(try Yams.dump(object: map), to: dir.appendingPathComponent("profile.yaml"))
    }

    static func readName(in dir: URL) -> String? {
        guard let text = try? String(contentsOf: dir.appendingPathComponent("profile.yaml"), encoding: .utf8),
              let yaml = try? Yams.load(yaml: text) as? [String: Any], let name = yaml["name"] as? String, !name.isEmpty else { return nil }
        return name
    }

    static func cleanName(_ name: String) -> String {
        let t = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? defaultName : String(t.prefix(80))
    }

    /// Имя папки: латиница, цифры и дефис; кириллица транслитерируется, иначе — «profile».
    static func slug(_ name: String) -> String {
        let latin = name.applyingTransform(.toLatin, reverse: false)?.applyingTransform(.stripDiacritics, reverse: false) ?? name
        var out = ""
        for ch in latin.lowercased() {
            if ch.isASCII, ch.isLetter || ch.isNumber { out.append(ch) } else if out.last != "-" { out.append("-") }
        }
        let trimmed = String(out.trimmingCharacters(in: CharacterSet(charactersIn: "-")).prefix(40))
        return trimmed.isEmpty ? "profile" : trimmed
    }
}
