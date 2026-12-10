import Foundation

/// Сессия — R-19: реплики, ходы, ответ, источник, модель, задержки, токены. Аудио не сохраняется (R-04).
public struct SessionRecord: Codable, Equatable, Sendable, Identifiable {
    public struct Utterance: Codable, Equatable, Sendable {
        public var id: Int
        public var text: String
        public var language: String
        public var at: Date
        /// COPILOT-43: what the review reads instead of `text` — the question as the hint got it (repaired / check-restored);
        /// "" — the line is part of the question stored on an earlier line; nil — `text` as it is.
        public var restored: String?

        public init(id: Int, text: String, language: String, at: Date) {
            self.id = id
            self.text = text
            self.language = language
            self.at = at
        }
    }

    /// COPILOT-43: `ids` are the phrases the question was built from. The first line gets the whole question, the rest are
    /// marked as part of it; `text` stays as recognised (the history shows it). An unchanged question leaves no mark, so a
    /// later, more precise recognition pass still reaches the review.
    public mutating func restoreQuestion(_ question: String, utterances ids: [Int]) {
        let lines = ids.compactMap { id in utterances.lastIndex { $0.id == id } }
        guard let first = lines.first, !question.isEmpty else { return }
        let unchanged = question == lines.map { utterances[$0].text }.joined(separator: " ")
        for i in lines { utterances[i].restored = unchanged ? nil : (i == first ? question : "") }
    }

    public struct TurnRecord: Codable, Equatable, Sendable {
        public var id: Int
        public var question: String
        public var answer: String
        /// "bank" или провайдер (gemini / deepseek / anthropic).
        public var source: String
        public var model: String?
        public var cardID: String?
        public var forced: Bool
        public var cardShownMs: Double?
        public var firstTokenMs: Double?
        public var inputTokens: Int?
        public var outputTokens: Int?
        public var at: Date
        /// Код уточнения (`short`/`detail`/`example`/`custom`) для записей-уточнений; у подсказок и старых файлов — nil (COPILOT-24 R-07).
        public var refine: String?

        public init(id: Int, question: String, answer: String, source: String, model: String?, cardID: String?, forced: Bool,
                    cardShownMs: Double?, firstTokenMs: Double?, inputTokens: Int?, outputTokens: Int?, at: Date, refine: String? = nil) {
            self.refine = refine
            self.id = id; self.question = question; self.answer = answer; self.source = source; self.model = model
            self.cardID = cardID; self.forced = forced; self.cardShownMs = cardShownMs; self.firstTokenMs = firstTokenMs
            self.inputTokens = inputTokens; self.outputTokens = outputTokens; self.at = at
        }
    }

    public var id: String
    public var startedAt: Date
    public var endedAt: Date?
    public var source: String?
    public var utterances: [Utterance] = []
    public var turns: [TurnRecord] = []
    /// Обмены интервью с ответами владельца (COPILOT-06; решение владельца — сохранять в историю, срок R-18).
    public var exchanges: [SessionExchange] = []
    /// Настройки сессии из мастера (COPILOT-09); у сессий до 09 — nil.
    public var config: SessionConfig?
    /// Ваши фразы с временем — расшифровка по говорящим (COPILOT-09 R-14); у сессий до 09 — пусто.
    public var ownerUtterances: [Utterance] = []
    /// Когда владелец выключал свой микрофон в Copilot (COPILOT-18 D7): только время; у прежних сессий — пусто.
    public var micMutedIntervals: [MicMutedInterval] = []
    /// Когда сессия стояла на паузе (COPILOT-21 D5): только время; у прежних сессий — пусто.
    public var pausedIntervals: [PausedInterval] = []
    /// Разбор после End (COPILOT-09 R-13).
    public var review: SessionReview?
    /// Предложения переноса в профиль после ИИ-собеседования (COPILOT-20 R-13); у прежних сессий — nil.
    public var carryover: SessionCarryover?
    /// COPILOT-37 R-13: во время звонка был выбран «Без профиля» — поздний разбор не добавляет резюме и вакансию,
    /// даже если глобальный выбор потом вернули. nil — у сессий до 37 (решает текущая настройка).
    public var profileDisabled: Bool?

    /// Можно ли передать профиль в разбор этой сессии: решение, принятое во время звонка, важнее текущего меню.
    public func allowsProfileInReview(currentUseProfile: Bool) -> Bool {
        guard config?.type != .regular else { return false }
        if let profileDisabled { return !profileDisabled && currentUseProfile }
        return currentUseProfile
    }

    public init(id: String, startedAt: Date, source: String?) {
        self.id = id
        self.startedAt = startedAt
        self.source = source
    }

    enum CodingKeys: String, CodingKey { case id, startedAt, endedAt, source, utterances, turns, exchanges, config, ownerUtterances, micMutedIntervals, pausedIntervals, review, carryover, profileDisabled }

    // Старые файлы истории без новых полей читаются (COPILOT-06).
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        startedAt = try c.decode(Date.self, forKey: .startedAt)
        endedAt = try c.decodeIfPresent(Date.self, forKey: .endedAt)
        source = try c.decodeIfPresent(String.self, forKey: .source)
        utterances = try c.decodeIfPresent([Utterance].self, forKey: .utterances) ?? []
        turns = try c.decodeIfPresent([TurnRecord].self, forKey: .turns) ?? []
        exchanges = try c.decodeIfPresent([SessionExchange].self, forKey: .exchanges) ?? []
        config = try? c.decodeIfPresent(SessionConfig.self, forKey: .config)
        ownerUtterances = (try? c.decodeIfPresent([Utterance].self, forKey: .ownerUtterances)) ?? []
        micMutedIntervals = (try? c.decodeIfPresent([MicMutedInterval].self, forKey: .micMutedIntervals)) ?? []
        pausedIntervals = (try? c.decodeIfPresent([PausedInterval].self, forKey: .pausedIntervals)) ?? []
        // Поврежденный разбор не мешает открыть расшифровку (AC-07).
        review = try? c.decodeIfPresent(SessionReview.self, forKey: .review)
        // То же для переноса в профиль: повреждённый блок пропадает, расшифровка открывается.
        carryover = try? c.decodeIfPresent(SessionCarryover.self, forKey: .carryover)
        profileDisabled = try? c.decodeIfPresent(Bool.self, forKey: .profileDisabled)
    }
}

/// Хранилище истории: `…/sessions/<дата-время>.json`, удаление одной/всех, автоудаление старше срока (R-19, AC-12).
public final class SessionStore: @unchecked Sendable {
    public let directory: URL
    private let lock = NSLock()
    private var nextSuffix: [String: Int] = [:]

    public init(directory: URL) {
        self.directory = directory
    }

    static let fileFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd'T'HH-mm-ss"
        return f
    }()

    static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }()

    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    public func newSession(source: String?, at date: Date = Date()) -> SessionRecord {
        let base = Self.fileFormatter.string(from: date)
        return lock.withLock {
            // Keep issued IDs reserved while asynchronous reviews can still refer to them.
            var n = nextSuffix[base] ?? 1
            var id: String
            repeat {
                id = n == 1 ? base : base + "-" + String(n)
                n += 1
            } while FileManager.default.fileExists(atPath: url(for: id).path)
            nextSuffix[base] = n
            return SessionRecord(id: id, startedAt: date, source: source)
        }
    }

    private func validID(_ id: String) -> Bool {
        !id.isEmpty && !id.contains("/") && !id.utf8.contains(0)
    }

    func url(for id: String) -> URL { directory.appendingPathComponent("\(id).json") }

    public func save(_ session: SessionRecord) throws {
        guard validID(session.id) else { throw CocoaError(.fileWriteInvalidFileName) }
        try lock.withLock {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
            let file = url(for: session.id)
            try Self.encoder.encode(session).write(to: file, options: [.atomic, .completeFileProtection])
            // Расшифровки и ответы — личные данные: файл только для владельца (как отпечаток голоса, COPILOT-07).
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        }
    }

    /// Файлы, сохранённые до COPILOT-07 с правами 644, — только для владельца.
    public func restrictPermissions() {
        lock.withLock {
            guard FileManager.default.fileExists(atPath: directory.path) else { return }
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
            let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
            for f in files where f.pathExtension == "json" {
                try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: f.path)
            }
        }
    }

    /// Список сессий, новые сверху.
    public func list() -> [SessionRecord] {
        lock.withLock {
            let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
            return files.filter { $0.pathExtension == "json" }
                .compactMap { file -> SessionRecord? in
                    guard let record = try? Self.decoder.decode(SessionRecord.self, from: Data(contentsOf: file)),
                          record.id == file.deletingPathExtension().lastPathComponent else { return nil }
                    return record
                }
                .sorted { $0.startedAt > $1.startedAt }
        }
    }

    public func load(_ id: String) -> SessionRecord? {
        guard validID(id) else { return nil }
        return lock.withLock {
            guard let record = try? Self.decoder.decode(SessionRecord.self, from: Data(contentsOf: url(for: id))),
                  record.id == id else { return nil }
            return record
        }
    }

    public func delete(_ id: String) throws {
        guard validID(id) else { throw CocoaError(.fileWriteInvalidFileName) }
        try lock.withLock {
            let u = url(for: id)
            if FileManager.default.fileExists(atPath: u.path) { try FileManager.default.removeItem(at: u) }
        }
    }

    /// Есть ли на диске файлы сессий, в том числе нечитаемые (COPILOT-37 R-09: «Удалить всё» доступно и при пустом списке).
    public var hasFiles: Bool {
        lock.withLock {
            guard FileManager.default.fileExists(atPath: directory.path) else { return false }
            guard let files = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else { return true }
            return files.contains { $0.hasSuffix(".json") }
        }
    }

    /// Вся история: удаляются все файлы сессий, в том числе те, что не читаются (поврежденные или старого формата) —
    /// «Удалить всю историю» не должно оставлять расшифровки на диске (COPILOT-12).
    public func deleteAll() throws {
        try lock.withLock {
            let files: [URL]
            do { files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) }
            catch let error as CocoaError where error.code == .fileReadNoSuchFile { return }
            for f in files where f.pathExtension == "json" { try FileManager.default.removeItem(at: f) }
        }
    }

    /// Время начала сессии из имени файла (`yyyy-MM-dd'T'HH-mm-ss` с необязательным суффиксом); nil — имя другого вида.
    public static func startDate(fromFileName name: String) -> Date? {
        fileFormatter.date(from: String(name.prefix(19)))
    }

    /// Запас на смену часового пояса и перевод часов: имя файла пишется по местному времени.
    static let nameDateMargin: TimeInterval = 26 * 3600

    /// Удалить сессии старше `days` дней. Возвращает число удалённых.
    ///
    /// Сессия, начатая (по имени файла) заведомо позже порога, не читается вовсе: раньше каждый старт сессии разбирал
    /// на главном потоке JSON всей истории. Файл, который не читается (повреждён, старый формат), удаляется по времени
    /// изменения: раньше он переживал срок хранения навсегда, а в нём расшифровка (R-19).
    @discardableResult
    public func purge(olderThan days: Int, now: Date = Date(), keeping keep: String? = nil) -> Int {
        let cutoff = now.addingTimeInterval(-Double(days) * 86_400)
        return lock.withLock {
            let files = (try? FileManager.default.contentsOfDirectory(at: directory,
                                                                      includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
            var removed = 0
            for file in files where file.pathExtension == "json" && file.deletingPathExtension().lastPathComponent != keep {
                let named = Self.startDate(fromFileName: file.deletingPathExtension().lastPathComponent)
                if let named, named >= cutoff.addingTimeInterval(Self.nameDateMargin) { continue }
                let last: Date
                if let session = try? Self.decoder.decode(SessionRecord.self, from: Data(contentsOf: file)) {
                    last = session.endedAt ?? session.startedAt
                } else {
                    let modified = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
                    guard let latest = [named, modified].compactMap({ $0 }).max() else { continue }
                    last = latest
                }
                if last < cutoff, (try? FileManager.default.removeItem(at: file)) != nil { removed += 1 }
            }
            return removed
        }
    }
}

/// COPILOT-43: the phrases of each turn's chain, so a continued question replaces all of its lines.
public struct QuestionLines: Sendable {
    private var chains: [Int: [Int]] = [:]

    public init() {}

    /// `continuation` — `question` is the whole chain's; otherwise it covers only `ids`.
    public mutating func apply(_ record: inout SessionRecord, question: String, turnID: Int, utterances ids: [Int],
                               continuation: Bool) {
        guard !ids.isEmpty else { return }
        let all = (chains[turnID] ?? []).filter { !ids.contains($0) } + ids
        chains[turnID] = all
        record.restoreQuestion(question, utterances: continuation ? all : ids)
    }
}
