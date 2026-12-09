import Foundation

/// Какая по счёту это часть хода: по первой фразе. Повторный вызов для той же части даёт тот же номер.
public struct QuestionAudioParts: Sendable {
    private var firsts: [Int: [Int]] = [:]
    public init() {}
    public mutating func part(turn: Int, firstUtterance: Int) -> Int {
        var list = firsts[turn] ?? []
        if let i = list.firstIndex(of: firstUtterance) { return i }
        list.append(firstUtterance)
        firsts[turn] = list
        if firsts.count > 20, let oldest = firsts.keys.min() { firsts.removeValue(forKey: oldest) }
        return list.count - 1
    }
    public mutating func reset() { firsts = [:] }
}

/// COPILOT-37 N2: после удаления текущей сессии (или «Удалить всё») запись аудио этой сессии останавливается:
/// уже поставленные в очередь записи не выполняются и не воскрешают удалённое. Читается из фоновой очереди.
public final class QuestionAudioGate: @unchecked Sendable {
    private let lock = NSLock()
    private var stopped = false
    public init() {}
    public var isOpen: Bool { lock.withLock { !stopped } }
    public func stop() { lock.withLock { stopped = true } }
    public func reopen() { lock.withLock { stopped = false } }
}

/// COPILOT-37 R-08: сохраняется только звук другой стороны (как обещает раздел Privacy). В режиме «Микрофон»
/// канал вопросов — микрофон Mac, в нём голос владельца, поэтому ни аудио вопросов, ни отброшенный шум не пишутся.
public enum QuestionAudioPolicy {
    public static func mayStore(enabled: Bool, source: ResolvedAudioSource, synthetic: Bool) -> Bool {
        guard enabled, !synthetic else { return false }
        switch source {
        case .app, .allSystem: return true
        case .microphone, .none: return false
        }
    }
}

/// COPILOT-17 R-09/R-10: необязательное локальное сохранение звука вопросов собеседника (по умолчанию выключено).
/// Файлы: `<папка>/<начало сессии>-<ход>.wav` (16 кГц, 16 бит, моно) и `….json` только с числами —
/// ни текста вопроса, ни имён в файлах нет. Папка 700, файлы 600, исключены из резервных копий.
public final class QuestionAudioStore: @unchecked Sendable {
    /// Содержимое sidecar: только числа и коды (тест проверяет набор ключей).
    public struct Sidecar: Codable, Equatable, Sendable {
        public var durationSeconds: Double
        public var sampleRate: Int
        public var language: String
        public var channel: String
        public var decodeMs: Int
        public var whisperDecodeMs: Int?
        public var whisperTextDiffered: Bool?
        public init(durationSeconds: Double, sampleRate: Int = 16_000, language: String, channel: String = "call",
                    decodeMs: Int, whisperDecodeMs: Int? = nil, whisperTextDiffered: Bool? = nil) {
            self.durationSeconds = durationSeconds; self.sampleRate = sampleRate; self.language = language
            self.channel = channel; self.decodeMs = decodeMs
            self.whisperDecodeMs = whisperDecodeMs; self.whisperTextDiffered = whisperTextDiffered
        }
    }

    public let directory: URL
    /// Общая на все экземпляры: очистка и сохранение из разных мест не гоняются друг с другом.
    private static let sharedLock = NSLock()
    private var lock: NSLock { Self.sharedLock }
    private let now: @Sendable () -> Date

    public init(directory: URL = AppPaths.questionAudio, now: @escaping @Sendable () -> Date = { Date() }) {
        self.directory = directory
        self.now = now
    }

    private static let nameFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd'T'HH-mm-ss"
        return f
    }()

    /// Имя файла без расширения. Вторая и следующие части склеенного хода (COPILOT-22 R-12, F-4) получают номер части
    /// (`…-<ход>-2`), поэтому не затирают звук первой; в имени только числа.
    public static func baseName(sessionStart: Date, turn: Int, part: Int = 0) -> String {
        let base = "\(nameFormatter.string(from: sessionStart))-\(turn)"
        return part > 0 ? "\(base)-\(part + 1)" : base
    }

    /// Записывает WAV и sidecar; возвращает размер в байтах или nil при ошибке (ошибка не пробрасывается).
    @discardableResult
    public func save(samples: [Float], turn: Int, part: Int = 0, sessionStart: Date, sidecar: Sidecar) -> Int? {
        lock.withLock {
            do {
                try ensureDirectory()
                let base = Self.baseName(sessionStart: sessionStart, turn: turn, part: part)
                let wav = Self.wav(from: samples, sampleRate: sidecar.sampleRate)
                let wavURL = directory.appendingPathComponent(base + ".wav")
                try write(wav, to: wavURL)
                let enc = JSONEncoder()
                enc.outputFormatting = [.sortedKeys]
                try write(try enc.encode(sidecar), to: directory.appendingPathComponent(base + ".json"))
                return wav.count
            } catch {
                return nil
            }
        }
    }

    /// COPILOT-32 R-12: sidecar отброшенного сегмента (шум, отброшенный конвейером, или мусорный итог) — только числа и
    /// коды, без текста. `classifierLabels` — метки классификатора звуков, когда он есть (P-04), иначе отсутствует.
    public struct DiscardedSidecar: Codable, Equatable, Sendable {
        public var kind = "discarded"
        public var reason: String
        public var durationSeconds: Double
        public var sampleRate: Int
        public var dBFS: Double
        public var sileroMax: Double?
        public var classifierLabels: [String]?
        public var channel: String
        public init(reason: String, durationSeconds: Double, sampleRate: Int = 16_000, dBFS: Double,
                    sileroMax: Double? = nil, classifierLabels: [String]? = nil, channel: String = "call") {
            self.reason = reason; self.durationSeconds = durationSeconds; self.sampleRate = sampleRate; self.dBFS = dBFS
            self.sileroMax = sileroMax; self.classifierLabels = classifierLabels; self.channel = channel
        }
    }

    /// Имя отброшенного сегмента: `<начало сессии>-d<номер фразы>` — только числа.
    public static func discardedBaseName(sessionStart: Date, utterance: Int) -> String {
        "\(nameFormatter.string(from: sessionStart))-d\(utterance)"
    }

    /// Записывает WAV и sidecar отброшенного сегмента в ту же папку (тот же срок хранения и удаление).
    @discardableResult
    public func saveDiscarded(samples: [Float], utterance: Int, sessionStart: Date, sidecar: DiscardedSidecar) -> Int? {
        lock.withLock {
            do {
                try ensureDirectory()
                let base = Self.discardedBaseName(sessionStart: sessionStart, utterance: utterance)
                let wav = Self.wav(from: samples, sampleRate: sidecar.sampleRate)
                try write(wav, to: directory.appendingPathComponent(base + ".wav"))
                let enc = JSONEncoder()
                enc.outputFormatting = [.sortedKeys]
                try write(try enc.encode(sidecar), to: directory.appendingPathComponent(base + ".json"))
                return wav.count
            } catch {
                return nil
            }
        }
    }

    /// Удаляет файлы старше `days` суток (по дате изменения). Возвращает число удалённых файлов.
    @discardableResult
    public func purge(olderThanDays days: Int) -> Int {
        lock.withLock {
            let cutoff = now().addingTimeInterval(-Double(days) * 86_400)
            var removed = 0
            for f in files() {
                let date = (try? f.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                if date < cutoff, (try? FileManager.default.removeItem(at: f)) != nil { removed += 1 }
            }
            return removed
        }
    }

    /// Вся папка, включая нечитаемые файлы. COPILOT-37 R-09: ошибка, если папка осталась.
    public func deleteAll() throws {
        try lock.withLock {
            try StoreDirectory.deleteAll(directory)
        }
    }

    /// Есть ли что удалять (файлы, в том числе нечитаемые).
    public var hasContents: Bool { lock.withLock { StoreDirectory.hasContents(directory) } }

    /// COPILOT-37 R-10: аудио одной сессии — WAV и sidecar вопросов (`<начало>-<ход>[-<часть>]`) и отброшенного шума
    /// (`<начало>-d<фраза>`). Время начала в имени файла берётся при старте сессии и может отставать от записи
    /// истории на секунду, поэтому проверяются обе секунды. Возвращает число удалённых файлов.
    @discardableResult
    public func delete(sessionStart: Date) throws -> Int {
        try lock.withLock {
            let prefixes = [sessionStart, sessionStart.addingTimeInterval(-1)].map { Self.nameFormatter.string(from: $0) + "-" }
            var removed = 0
            for f in files() {
                let name = f.lastPathComponent
                guard let prefix = prefixes.first(where: name.hasPrefix) else { continue }
                let rest = name.dropFirst(prefix.count).split(separator: ".").first.map(String.init) ?? ""
                guard Self.isSessionSuffix(rest) else { continue }
                try FileManager.default.removeItem(at: f)
                removed += 1
            }
            return removed
        }
    }

    /// `12`, `12-2` (часть склеенного хода) или `d7` — только числа после времени начала.
    static func isSessionSuffix(_ s: String) -> Bool {
        let body = s.hasPrefix("d") ? String(s.dropFirst()) : s
        let parts = body.split(separator: "-", omittingEmptySubsequences: false)
        guard !body.isEmpty, parts.count <= (s.hasPrefix("d") ? 1 : 2) else { return false }
        return parts.allSatisfy { !$0.isEmpty && $0.allSatisfy(\.isASCII) && $0.allSatisfy(\.isNumber) }
    }

    /// Число записей (WAV) и общий размер всех файлов папки.
    public func stats() -> (count: Int, bytes: Int) {
        lock.withLock {
            let all = files()
            let bytes = all.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
            return (all.filter { $0.pathExtension == "wav" }.count, bytes)
        }
    }

    private func files() -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey])) ?? []
    }

    private func ensureDirectory() throws { try StoreDirectory.ensure(directory) }

    private func write(_ data: Data, to url: URL) throws { try StoreDirectory.write(data, to: url) }

    /// 16-бит PCM WAV, моно.
    static func wav(from samples: [Float], sampleRate: Int) -> Data {
        var d = Data()
        func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        let dataBytes = UInt32(samples.count * 2)
        d.append(contentsOf: Array("RIFF".utf8)); u32(36 + dataBytes)
        d.append(contentsOf: Array("WAVE".utf8)); d.append(contentsOf: Array("fmt ".utf8))
        u32(16); u16(1); u16(1); u32(UInt32(sampleRate)); u32(UInt32(sampleRate * 2)); u16(2); u16(16)
        d.append(contentsOf: Array("data".utf8)); u32(dataBytes)
        for s in samples { u16(UInt16(bitPattern: Int16((max(-1, min(1, s)) * 32767).rounded()))) }
        return d
    }
}
