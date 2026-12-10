import Foundation

/// Проверка вопроса перед ответом — COPILOT-32 R-01…R-09, R-19 (как «Checking → Question detected» у ParakeetAI).
/// Автоматический ход собеседника сначала проверяет маленькая быстрая модель Groq: вопрос (и его чистый текст),
/// начало фразы, которое продолжится, или не вопрос. Любой сбой — «fail-open»: ход отвечается как раньше (R-04),
/// потому что потерянный вопрос хуже лишней строки.

public enum QuestionVerdict: String, Sendable, Equatable {
    case question
    case incomplete
    case notQuestion = "not_question"
}

public struct QuestionCheckResult: Sendable, Equatable {
    public var verdict: QuestionVerdict
    /// Чистый текст вопроса (только для `question`).
    public var clean: String

    public init(verdict: QuestionVerdict, clean: String) {
        self.verdict = verdict
        self.clean = clean
    }
}

public enum QuestionCheckFailure: String, Sendable, Equatable {
    case timeout
    case rateLimited = "rate_limited"
    case http
    case parse
    case noKey = "no_key"
}

public struct QuestionCheckOutcome: Sendable, Equatable {
    public enum Result: Sendable, Equatable {
        case verdict(QuestionCheckResult)
        case failOpen(QuestionCheckFailure)
    }
    public var result: Result
    public var model: String
    public var ms: Int
    /// COPILOT-42 R-02: English words of `clean` the input never had (the raw text was answered instead).
    public var novelTerms: Int

    public init(result: Result, model: String, ms: Int, novelTerms: Int = 0) {
        self.result = result
        self.model = model
        self.ms = ms
        self.novelTerms = novelTerms
    }
}

/// Вход проверки (R-01, R-19).
public struct QuestionCheckInput: Sendable, Equatable {
    /// Текст с последнего отвеченного вопроса (R-03).
    public var pending: String
    /// Новый текст хода (у склеенного продолжения — только новая часть).
    public var turnText: String
    /// Отвеченный вопрос, к которому приклеено продолжение — только как контекст.
    public var answeredContext: String?
    public var subject: String
    /// Единый список терминов: владельца первыми (R-18); в запрос уходит не больше `QuestionCheck.cappedTerms`.
    public var terms: [String]

    public init(pending: String, turnText: String, answeredContext: String?, subject: String, terms: [String]) {
        self.pending = pending
        self.turnText = turnText
        self.answeredContext = answeredContext
        self.subject = subject
        self.terms = terms
    }
}

/// Предмет и термины сессии на момент проверки.
public struct QuestionCheckContext: Sendable, Equatable {
    public var subject: String
    public var terms: [String]

    public init(subject: String, terms: [String]) {
        self.subject = subject
        self.terms = terms
    }
}

/// Состояние плашки над подсказкой (R-07); nil — плашки нет.
public enum QuestionCheckStatus: Sendable, Equatable {
    case checking
    case question
    case incomplete
    case notQuestion
}

public enum QuestionCheck {
    /// R-06: проверка добавляет к ходу не больше 1,2 с.
    public static let budget: TimeInterval = 1.2
    public static let maxTokens = 200
    /// gpt-oss тратит часть вывода на рассуждение даже при `reasoning_effort: low`.
    public static let maxTokensReasoning = 512
    /// R-19: не больше 80 терминов и 1200 символов.
    public static let maxTerms = 80
    public static let maxTermChars = 1200

    public static let systemPrompt = """
    You check live speech-to-text transcripts of a job interview or an exam call before an assistant answers them. \
    The text is what the OTHER person (the interviewer or examiner) said; it may contain ASR errors, filler words, \
    coughs and sound words, repeated lead-ins and fragments.
    Return ONLY a JSON object with the keys in this order: {"misheard": [{"heard": "<words as heard>", "meant": \
    "<restored words>"}], "verdict": "question" | "incomplete" | "not_question", "clean": "<text>"}.
    First restore the text. Speech recognition breaks words at wrong word boundaries and swaps similar-sounding words, \
    so a phrase can be made of real words that make no sense together. Read every such word or phrase by sound and list \
    it in "misheard" with what was most likely said ([] when every word makes sense). Then decide "verdict" and write \
    "clean" on the restored text: a phrase that sounded like a fragment can be a whole question once restored.
    Examples of "misheard": «Розкажіть про на слідування в ООП» -> [{"heard": "на слідування", "meant": "наслідування"}]; \
    «Как вы пишете мокрые объекты в тестах?» -> [{"heard": "мокрые объекты", "meant": "мок-объекты"}]; \
    "How do you set up a cue for jobs?" -> [{"heard": "cue", "meant": "queue"}].
    Restore a word only to an ordinary word of the language that sounds the same, or to a term that is already written \
    in the pending phrases, the new text, the answered question or the term list (in any spelling or script, e.g. a \
    Latin-sounding phrase heard for a Cyrillic term written in the pending phrases). Never restore to a term that \
    appears nowhere in the input, even a likely one: then keep the words as heard. \
    Keep a word as heard only when it makes sense in the question or no sound-alike reading exists. Never write a word \
    or a term that does not exist.
    Pending phrases and new text that repeat the same question heard differently are one question: write that question \
    once, with the restored words, without the misheard lead-ins. \
    A short sentence that starts with other real words that sound like «Що таке» / «Что такое» and then names only a \
    term or a topic is that question: «Що таке <term>?».
    - "question": the speaker asks something or gives a task, a topic or an exam ticket to talk about. A bare topic \
    or ticket title (e.g. "Бюджетна система України") counts as a question. "clean" is the question as one sentence \
    (or a few), merged from the pending phrases and the new text, without filler words, sound words, ASR junk and \
    repeated lead-ins; in the language of the original; with the restored words from "misheard"; terms kept (no \
    translation, no new facts, no answer).
    A polite request or a statement that asks the candidate to speak ("Хотелось бы услышать про ваш опыт с ...", \
    "Розкажіть трохи про себе", "I'd like to hear how you ...") is a "question" even with no question mark: \
    ASR often drops it.
    A short follow-up question that ends with a question mark («А чому?», «А третій?», "And the other one?") is \
    complete: it refers to what was said before and is a "question" even with nothing to restore; "clean" is the question.
    - "incomplete": a lead-in or a fragment that is likely to be continued ("Расскажите про...", "А якщо..."). \
    A fragment about a topic from the term list is "incomplete", not "not_question". \
    A statement of interest that names only a generic object and no topic («Мені цікавить ваш досвід.», «Нас интересует \
    ваш опыт», "I'm interested in your experience") is "incomplete": the topic usually follows after a pause. A request to \
    tell («Розкажіть про ваш досвід», "Tell me about yourself") is still a "question". "clean" is "".
    - "not_question": ONLY junk, coughs, sound words, ASR artifacts, acknowledgements ("ага", "добре, дякую"), \
    greetings and small talk about the call itself ("мене чути?"), or 3 words or fewer without a request. "clean" is "".
    An utterance of more than 3 words addressed to the candidate (it mentions "you"/"вы"/"ви", the candidate's \
    experience, a topic, a task, or asks to tell, explain, describe or compare) is never "not_question": \
    it is "question", or "incomplete" if it is cut off.
    Remember: missing a real question is worse than answering junk: when in doubt between "question" and anything else, \
    answer "question".
    If a word in the text sounds like a term from the term list and fits the context, write the term from the list \
    in "clean" (e.g. "свадочинство" -> "судочинство"), but never insert a term that was not said.
    The "answered question" is context only: if the new text continues it, "clean" is the whole merged question.
    New text that starts mid-sentence («з налаштуванням CI, зокрема як ви запускали тести паралельно») but says what is \
    asked is a "question", not "incomplete": "clean" is the whole question, merged with the pending phrases. New text that \
    adds a topic or a detail to the answered question is a "question" too, with the whole merged question in "clean".
    """

    /// COPILOT-40 R-04: smokes may measure another check model (`INTERVIEWCOPILOT_CHECK_MODEL`); the app keeps `groqCheck`.
    public static func smokeModel(settings: String, environment: [String: String]) -> String {
        let override = environment["INTERVIEWCOPILOT_CHECK_MODEL"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return override.isEmpty ? settings : override
    }

    /// Термины для запроса: по порядку, не больше 80 и 1200 символов вместе (R-19).
    public static func cappedTerms(_ terms: [String]) -> [String] {
        var out: [String] = []
        var chars = 0
        for term in terms {
            let t = term.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !t.isEmpty else { continue }
            let added = t.count + (out.isEmpty ? 0 : 2)
            if out.count >= maxTerms || chars + added > maxTermChars { break }
            out.append(t)
            chars += added
        }
        return out
    }

    public static func userMessage(_ input: QuestionCheckInput) -> String {
        var lines: [String] = []
        let subject = input.subject.trimmingCharacters(in: .whitespacesAndNewlines)
        if !subject.isEmpty { lines.append("Subject: \(subject)") }
        let terms = cappedTerms(input.terms)
        if !terms.isEmpty { lines.append("Term list: \(terms.joined(separator: ", "))") }
        if let answered = input.answeredContext?.trimmingCharacters(in: .whitespacesAndNewlines), !answered.isEmpty {
            lines.append("Answered question (context only): \(answered)")
        }
        let pending = input.pending.trimmingCharacters(in: .whitespacesAndNewlines)
        if !pending.isEmpty { lines.append("Pending phrases (not answered yet): \(pending)") }
        lines.append("New text: \(input.turnText.trimmingCharacters(in: .whitespacesAndNewlines))")
        return lines.joined(separator: "\n")
    }

    static func usesReasoning(_ model: String) -> Bool { model.contains("gpt-oss") }

    public static func body(model: String, input: QuestionCheckInput) -> [String: Any] {
        var body: [String: Any] = [
            "model": model,
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": userMessage(input)],
            ],
            "temperature": 0.0,
            "response_format": ["type": "json_object"],
            "stream": false,
        ]
        if usesReasoning(model) {
            body["reasoning_effort"] = "low"
            body["include_reasoning"] = false
            body["max_tokens"] = maxTokensReasoning
        } else {
            body["max_tokens"] = maxTokens
        }
        return body
    }

    /// Разбор ответа модели. nil — не разобрать (fail-open `parse`); пустой `clean` у вопроса — тоже nil (R-04).
    public static func parse(_ content: String) -> QuestionCheckResult? {
        guard let open = content.firstIndex(of: "{"), let close = content.lastIndex(of: "}"), open < close,
              let object = try? JSONSerialization.jsonObject(with: Data(content[open...close].utf8)) as? [String: Any],
              let raw = object["verdict"] as? String,
              let verdict = QuestionVerdict(rawValue: raw.trimmingCharacters(in: .whitespaces).lowercased())
        else { return nil }
        let clean = (object["clean"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if verdict == .question, clean.isEmpty { return nil }
        guard verdict == .question else { return QuestionCheckResult(verdict: verdict, clean: "") }
        return QuestionCheckResult(verdict: verdict, clean: restore(clean, misheard: object["misheard"]))
    }

    /// COPILOT-40 R-02: the model lists a misheard phrase but sometimes still copies it into `clean` — write the restored
    /// words there (whole words, any case, any whitespace between words). Malformed pairs are skipped. All pairs match
    /// the original `clean` in one pass (longest heard first), so a restored word is never rewritten by a later pair.
    static func restore(_ clean: String, misheard: Any?) -> String {
        guard let pairs = misheard as? [[String: Any]] else { return clean }
        var meantByHeard: [String: String] = [:]
        var heards: [[Substring]] = []
        for pair in pairs {
            guard let heard = (pair["heard"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  let meant = (pair["meant"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !heard.isEmpty, !meant.isEmpty, heard.lowercased() != meant.lowercased()
            else { continue }
            let words = heard.split(whereSeparator: \.isWhitespace)
            let key = words.joined(separator: " ").lowercased()
            guard meantByHeard[key] == nil else { continue }
            meantByHeard[key] = meant
            heards.append(words)
        }
        guard !heards.isEmpty else { return clean }
        let alternatives = heards.sorted { $0.joined(separator: " ").count > $1.joined(separator: " ").count }
            .map { $0.map { NSRegularExpression.escapedPattern(for: String($0)) }.joined(separator: #"\s+"#) }
        guard let regex = try? NSRegularExpression(
            pattern: #"(?<![\p{L}\p{N}])(?:"# + alternatives.joined(separator: "|") + #")(?![\p{L}\p{N}])"#,
            options: [.caseInsensitive])
        else { return clean }
        let source = clean as NSString
        var out = ""
        var last = 0
        for match in regex.matches(in: clean, range: NSRange(location: 0, length: source.length)) {
            let found = source.substring(with: match.range)
            let key = found.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased()
            guard let meant = meantByHeard[key] else { continue }
            out += source.substring(with: NSRange(location: last, length: match.range.location - last)) + meant
            last = match.range.location + match.range.length
        }
        return out + source.substring(from: last)
    }

    /// COPILOT-42 R-02: Latin-script words (4+ letters) of `clean` that sound like no word of the input — the model wrote
    /// a term nobody said (live: «Cash One» → «cache invalidation»). «Sound like» is a rough consonant skeleton shared by
    /// Latin and Cyrillic («кафка» ~ Kafka, «докер» ~ Docker): lenient on purpose, it only has to catch a new term.
    public static func novelLatinWords(in clean: String, input: QuestionCheckInput) -> [String] {
        let sources = [input.pending, input.turnText, input.answeredContext ?? "", input.subject] + input.terms
        var known = Set<String>()
        for text in sources {
            // Also 2–3 neighbours joined: recognition splits a term («web socket» → WebSocket).
            let words = GluedWords.letterRuns(text)
            for start in words.indices {
                for end in start..<min(start + 3, words.count) { known.formUnion(skeletons(words[start...end].joined())) }
            }
        }
        var out: [String] = []
        for word in GluedWords.letterRuns(clean) where word.count >= 4 && word.allSatisfy(isLatinLetter) {
            guard skeleton(word).count >= 2, known.isDisjoint(with: skeletons(word)), !out.contains(word) else { continue }
            out.append(word)
        }
        return out
    }

    /// COPILOT-42 R-02: a `question` whose `clean` has a novel term is answered on the raw merged text (as on fail-open).
    public static func guarded(_ result: QuestionCheckResult, input: QuestionCheckInput) -> (result: QuestionCheckResult, novel: Int) {
        guard result.verdict == .question else { return (result, 0) }
        let novel = novelLatinWords(in: result.clean, input: input).count
        guard novel > 0 else { return (result, 0) }
        let pending = input.pending.trimmingCharacters(in: .whitespacesAndNewlines)
        let text = input.turnText.trimmingCharacters(in: .whitespacesAndNewlines)
        return (QuestionCheckResult(verdict: .question, clean: pending.isEmpty ? text : pending + " " + text), novel)
    }

    static func isLatinLetter(_ c: Character) -> Bool { c.isASCII && c.isLetter }

    /// Skeletons of the spellings a Latin word can be said as: «ch» as к / х, soft «g», silent «g» in «ign», «sch» as сх.
    static func skeletons(_ word: String) -> Set<String> {
        let w = word.lowercased()
        var spellings = [w, w.replacingOccurrences(of: "ch", with: "k"), w.replacingOccurrences(of: "ch", with: "g"),
                         w.replacingOccurrences(of: "sch", with: "sg"), w.replacingOccurrences(of: "ign", with: "in")]
        spellings.append(w.replacingOccurrences(of: "g(?=[eiy])", with: "j", options: .regularExpression))
        return Set(spellings.map { skeleton($0) })
    }

    /// The first three consonant classes of a word, Latin or Cyrillic (vowels dropped): «кафка» and "Kafka" → "KFK".
    static func skeleton(_ word: String) -> String {
        // A doubled consonant sounds once («commit» ~ «комит»); «cc» stays (two sounds in «access»).
        var w = word.lowercased().replacingOccurrences(of: #"([bdfgklmnprstz])\1"#, with: "$1", options: .regularExpression)
        for (from, to) in [("sch", "s"), ("sh", "s"), ("ch", "s"), ("zh", "s"), ("kh", "g"), ("gh", "g"), ("th", "t"),
                           ("ph", "f"), ("ck", "k"), ("x", "ks"), ("дж", "ж")] {
            w = w.replacingOccurrences(of: from, with: to)
        }
        let chars = Array(w)
        var out = ""
        for (i, c) in chars.enumerated() {
            let cls: Character?
            switch c {
            case "b", "б": cls = "B"
            case "p", "п": cls = "P"
            case "v", "w", "в": cls = "V"
            case "f", "ф": cls = "F"
            case "g", "h", "г", "ґ", "х": cls = "G"
            case "k", "q", "к": cls = "K"
            case "c": cls = i + 1 < chars.count && "eiy".contains(chars[i + 1]) ? "S" : "K"
            case "d", "д": cls = "D"
            case "t", "т": cls = "T"
            case "s", "z", "j", "с", "з", "ж", "ш", "щ", "ч", "ц": cls = "S"
            case "l", "л": cls = "L"
            case "m", "м": cls = "M"
            case "n", "н": cls = "N"
            case "r", "р": cls = "R"
            default: cls = nil
            }
            if let cls { out.append(cls) }
            if out.count == 3 { break }
        }
        return out
    }

    /// R-06: черновик забирается только ходом с вердиктом «вопрос» (или fail-open) и только если его текст —
    /// чистый или сырой текст этого же хода.
    public static func draftAdoptable(draftText: String, turn: Turn) -> Bool {
        // COPILOT-41 F-1: a draft has no « (?)» marks; after a repair only a draft on the repaired text matches.
        if !turn.suspectWords.isEmpty { return false }
        if turn.glueRepaired { return draftText == turn.question }
        return draftText == turn.text || (turn.cleanQuestion.map { $0 == draftText } ?? false)
    }
}

/// Проверка как зависимость: настоящая — `QuestionChecker`, в тестах — заглушка.
public protocol QuestionChecking: Sendable {
    func check(_ input: QuestionCheckInput) async -> QuestionCheckOutcome
}

/// Запрос к Groq (OpenAI-совместимый `chat/completions`, без потока) с бюджетом 1,2 с и паузой после 429 (R-05, R-06).
public final class QuestionChecker: QuestionChecking, @unchecked Sendable {
    private let transport: HTTPTransport
    private let keys: @Sendable () -> [String]
    public let model: String
    private let budget: TimeInterval
    private let now: @Sendable () -> Date
    private let lock = NSLock()
    /// До этого момента проверка пропускается: Groq ответил 429 (R-05).
    private var coolUntil: Date?

    public init(transport: HTTPTransport = URLSessionTransport(), keys: @escaping @Sendable () -> [String], model: String,
                budget: TimeInterval = QuestionCheck.budget, now: @escaping @Sendable () -> Date = { Date() }) {
        self.transport = transport
        self.keys = keys
        self.model = model
        self.budget = budget
        self.now = now
    }

    public func check(_ input: QuestionCheckInput) async -> QuestionCheckOutcome {
        let started = Date()
        func done(_ r: QuestionCheckOutcome.Result) -> QuestionCheckOutcome {
            QuestionCheckOutcome(result: r, model: model, ms: Int(Date().timeIntervalSince(started) * 1000))
        }
        if let until = lock.withLock({ coolUntil }), now() < until { return done(.failOpen(.rateLimited)) }
        guard let key = keys().first(where: { !$0.isEmpty }) else { return done(.failOpen(.noKey)) }

        var req = URLRequest(url: ProviderEndpoints.groqBase.appendingPathComponent("chat/completions"))
        req.httpMethod = "POST"
        req.timeoutInterval = budget
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        ProviderEndpoints.authorize(&req, provider: .groq, key: key)
        req.httpBody = try? JSONSerialization.data(withJSONObject: QuestionCheck.body(model: model, input: input))

        let transport = transport
        let request = req
        let response = await Self.race(budget: budget) { () -> (Data, HTTPURLResponse)? in
            try? await transport.data(for: request)
        }
        guard case .finished(let value) = response else { return done(.failOpen(.timeout)) }
        guard let (data, http) = value else {
            Log.metrics.notice("question_check_http status=0 model=\(self.model, privacy: .public)")
            return done(.failOpen(.http))
        }
        if http.statusCode == 429 {
            let text = String(data: data, encoding: .utf8) ?? ""
            let seconds = RetryHint.seconds(header: http.value(forHTTPHeaderField: "retry-after"), body: text) ?? 10
            let until = now().addingTimeInterval(seconds)
            lock.withLock { coolUntil = until }
            return done(.failOpen(.rateLimited))
        }
        guard (200..<300).contains(http.statusCode) else {
            // H-03 retest: the status (number only, never the body) tells a retired model (404/400) from auth (401).
            Log.metrics.notice("question_check_http status=\(http.statusCode) model=\(self.model, privacy: .public)")
            return done(.failOpen(.http))
        }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = object["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let content = message["content"] as? String,
              let result = QuestionCheck.parse(content)
        else { return done(.failOpen(.parse)) }
        // COPILOT-42 R-02: a term nobody said is not passed on — the raw text is answered instead.
        let checked = QuestionCheck.guarded(result, input: input)
        var outcome = done(.verdict(checked.result))
        outcome.novelTerms = checked.novel
        return outcome
    }

    enum RaceResult<T: Sendable>: Sendable {
        case finished(T)
        case timedOut
    }

    /// Работа или таймаут — что раньше. Не ждёт отменённую работу: ответ через `budget` даже при зависшем транспорте.
    static func race<T: Sendable>(budget: TimeInterval, _ work: @escaping @Sendable () async -> T) async -> RaceResult<T> {
        let gate = OnceBox<RaceResult<T>>()
        return await withCheckedContinuation { continuation in
            let job = Task {
                let value = await work()
                if gate.claim() { continuation.resume(returning: .finished(value)) }
            }
            Task {
                try? await Task.sleep(nanoseconds: UInt64(budget * 1_000_000_000))
                if gate.claim() {
                    job.cancel()
                    continuation.resume(returning: .timedOut)
                }
            }
        }
    }
}

/// Одноразовый флаг: продолжение возобновляется ровно один раз.
final class OnceBox<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var claimed = false
    func claim() -> Bool { lock.withLock { if claimed { return false }; claimed = true; return true } }
}

/// Текст с последнего отвеченного вопроса (R-03): фразы старше 90 с и сверх 600 символов отбрасываются (старые первыми).
public struct PendingQuestionText: Sendable, Equatable {
    public static let maxAge: TimeInterval = 90
    public static let maxChars = 600
    /// P-07 (owner decision 2026-12-08): «Жду продолжения» без нового хода собеседника столько секунд — ожидающий
    /// текст отвечается сам (fail-open), как вопрос.
    public static let autoAnswerAfter: TimeInterval = 4

    private var phrases: [(text: String, at: Date)] = []

    public init() {}

    public static func == (a: Self, b: Self) -> Bool {
        a.phrases.map(\.text) == b.phrases.map(\.text) && a.phrases.map(\.at) == b.phrases.map(\.at)
    }

    public mutating func append(_ text: String, at date: Date) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        phrases.append((t, date))
    }

    public mutating func clear() { phrases.removeAll() }

    public mutating func text(at now: Date) -> String {
        phrases.removeAll { now.timeIntervalSince($0.at) > Self.maxAge }
        while phrases.count > 1, phrases.map(\.text).joined(separator: " ").count > Self.maxChars { phrases.removeFirst() }
        let joined = phrases.map(\.text).joined(separator: " ")
        // Одна фраза длиннее лимита: оставляем её конец.
        return joined.count > Self.maxChars ? String(joined.suffix(Self.maxChars)) : joined
    }

    public var isEmpty: Bool { phrases.isEmpty }
}

/// Проверка в потоке ходов (R-01…R-03, R-07…R-09): решает, какой ход отвечать и каким текстом.
@MainActor
public final class QuestionGate {
    public var onAnswer: (Turn) -> Void = { _ in }
    public var onStatus: (QuestionCheckStatus?) -> Void = { _ in }
    /// Вердикт «не отвечать»: начатый черновик отменяется (R-02, R-06).
    public var onNoAnswer: () -> Void = {}
    /// COPILOT-33 R-10: start the check on the streaming partial before the cloud final (flag `checkOnPartial`, default off).
    /// The verdict is reused only when the final has exactly the same words (so the heading is always the final text's);
    /// anything else is checked again on the final.
    public var checkOnPartial = false
    /// COPILOT-41 R-05: the glued-word detector for the check input and the delivered question; nil — text as heard.
    public var repair: ((String) -> GluedWordsResult)?
    private struct Precheck {
        let words: [String]
        let pending: String
        let task: Task<QuestionCheckOutcome, Never>
    }
    private var precheckState: Precheck?

    static func normalizedWords(_ text: String) -> [String] {
        text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    /// R-23: same length (≥ 4 words) and exactly one word replaced — a recognition fix, not a different phrase.
    static func differByOneWord(_ a: [String], _ b: [String]) -> Bool {
        guard a.count == b.count, a.count >= 4 else { return false }
        return zip(a, b).filter { $0 != $1 }.count == 1
    }

    /// The partial text of a closing phrase: ≥ 3 words, same text twice is one check, no-op when off or without a checker.
    public func precheck(partial: String) {
        guard checkOnPartial, let checker else { return }
        let partial = repair?(partial).text ?? partial   // COPILOT-41: same words as the repaired final
        let words = Self.normalizedWords(partial)
        guard words.count >= 3, precheckState?.words != words else { return }
        precheckState?.task.cancel()
        let ctx = context()
        let pendingText = pending.text(at: now())
        let input = QuestionCheckInput(pending: pendingText, turnText: partial, answeredContext: nil,
                                       subject: ctx.subject, terms: ctx.terms)
        precheckState = Precheck(words: words, pending: pendingText, task: Task { await checker.check(input) })
    }

    /// New speech or a pause reset: an unused partial check is dropped.
    public func cancelPrecheck() {
        precheckState?.task.cancel()
        precheckState = nil
    }

    /// COPILOT-33 R-01: monotonic ms clock for `Turn.checkedAt` (same clock as `TurnController.now()`).
    public var stamp: () -> Double = { Double(DispatchTime.now().uptimeNanoseconds) / 1e6 }

    public var checker: QuestionChecking?
    private let context: () -> QuestionCheckContext
    private let now: () -> Date
    private var pending = PendingQuestionText()
    /// Отвеченные ходы: id → чистый текст (контекст для склеенного продолжения).
    private var answered: [Int: String] = [:]
    private var token = 0
    /// Текст хода, чья проверка ещё идёт: если придёт следующий ход, он станет частью ожидающего текста.
    private var inFlight: String?
    /// H-02 audit 2 F-2: the in-flight text is a tail glued to this answered turn id (nil — not a tail of an answered question).
    private var inFlightChain: Int?
    /// H-02 audit 2 F-2: `pending` holds tails of this answered turn id; a turn that does not continue it drops them.
    private var tailChain: Int?
    private let sleep: @Sendable (TimeInterval) async -> Void
    /// P-07: ожидание после `incomplete`; ответ — только если за это время ничего не изменилось (тот же `waitToken`).
    public private(set) var autoAnswerWait: Task<Void, Never>?
    private var waitToken = 0
    /// COPILOT-34 R-04/R-07: limit auto-answers per chain and on fragments (off == the COPILOT-32 behaviour).
    public var separateQuestions = true
    /// COPILOT-34 R-04: no auto-answer when the pending text has fewer words in total.
    public var autoAnswerMinWords = 4
    /// COPILOT-34 R-04: turn ids (chains) that already got an `auto_after_wait` answer.
    private var autoAnsweredChains: Set<Int> = []
    /// COPILOT-38 R-04: this many unanswered words are a question in progress, not a fragment — the auto-answer is armed
    /// even when the last phrase is short or judged `not_question`, and even in a chain that already auto-answered
    /// (then it answers the refined question). The 2026-12-09 call lost a 25-word question this way.
    public static let substantivePendingWords = 8
    /// COPILOT-38 R-05: the last answered question; a pending text made only of its words is a repeat, not a new question.
    private var lastAnswered: String?
    /// COPILOT-37 R-23: ms of interviewer silence now (nil while the interviewer speaks). Set — the auto-answer waits for
    /// `autoAnswerAfter` of silence counted from the end of speech (the end-of-phrase pause and the check already count);
    /// nil — the old fixed wait from the verdict.
    public var silenceMs: (() -> Double?)?
    /// COPILOT-37 R-23: while the interviewer speaks at the auto-answer time, look again after this many seconds.
    public static let speakingRecheck: TimeInterval = 0.5
    /// COPILOT-37 R-23: the auto-answer never waits longer than this in total (the old wait was a fixed 4 s).
    public static let maxAutoAnswerWait: TimeInterval = 12

    public init(checker: QuestionChecking?, context: @escaping () -> QuestionCheckContext, now: @escaping () -> Date = { Date() },
                sleep: (@Sendable (TimeInterval) async -> Void)? = nil) {
        self.checker = checker
        self.context = context
        self.now = now
        // COPILOT-33: the real sleep is built here, not in a default argument. A closure in a default argument (a literal
        // or an implicit thunk) is emitted into every client module as a weak copy; the copies disagreed on their async
        // context size (0x40 in CopilotCore, 0x30 in clients), the linker paired one copy's code with another's size, and
        // the 16-byte overrun corrupted the task allocator (`freed pointer was not the last allocation`).
        self.sleep = sleep ?? { try? await Task.sleep(nanoseconds: UInt64($0 * 1_000_000_000)) }
    }

    static func words(_ text: String) -> Int { text.split(whereSeparator: { $0.isWhitespace }).count }

    /// P-08 (owner decision 2026-12-08): `not_question` на стольких словах хода и больше тоже ждёт 4 с и отвечается
    /// сам, как `incomplete` — в живом звонке 3 из 3 таких вердиктов были настоящими вопросами из 6–9 слов.
    public static let notQuestionAutoAnswerMinWords = 5

    public var pendingText: String { pending.text(at: now()) }

    /// Clear, пауза, новая сессия (сдвиг `generation`): ожидающий текст и незавершённая проверка забываются.
    public func reset() {
        cancelAutoAnswer()
        cancelPrecheck()
        token += 1
        inFlight = nil
        inFlightChain = nil
        tailChain = nil
        pending.clear()
        answered.removeAll()
        autoAnsweredChains.removeAll()
        lastAnswered = nil
    }

    public func submit(_ turn: Turn) async {
        // P-07: любой новый ход отменяет автоответ — дальше решает его проверка (или он сам, если ручной).
        cancelAutoAnswer()
        // R-09: ручной ход — владелец попросил ответ.
        if turn.manual || turn.forced {
            deliver(turn, clean: nil, outcome: nil)
            return
        }
        guard let checker else {
            Log.metrics.notice("question_check turn=\(turn.id) verdict=fail_open reason=no_key model=- ms=0 pending_words=0 clean_words=0")
            // No gate at all (no key): the hint model's «—» stays the only filter, so no `mustAnswer`.
            deliver(turn, clean: nil, outcome: "fail_open", noCheck: true)
            return
        }
        // H-02 audit 2 F-2: tails glued to an already answered question belong to that chain only. A turn that does not
        // continue that chain drops them (and a superseded tail check), so a new topic is checked without the old one.
        let continuesTailChain = turn.isContinuation && turn.id == tailChain
        if let chain = tailChain, !continuesTailChain {
            let dropped = QuestionGate.words(pending.text(at: now()))
            Log.metrics.notice("pending_dropped turn=\(turn.id) chain=\(chain) words=\(dropped)")
            pending.clear()
            tailChain = nil
        }
        if let previous = inFlight, inFlightChain == nil || inFlightChain == turn.id && turn.isContinuation {
            pending.append(previous, at: now())
            if let c = inFlightChain { tailChain = c }
        }
        inFlight = nil
        inFlightChain = nil
        token += 1
        let mine = token

        let answeredContext = turn.isContinuation ? answered[turn.id] : nil
        let heard = turn.isContinuation ? turn.newPartText : turn.text
        // COPILOT-41 R-05: the check reads the repaired words; COPILOT-42 R-04: and the repair leaves a counts-only line.
        let newText: String
        if let repair {
            let start = DispatchTime.now().uptimeNanoseconds
            let r = repair(heard)
            newText = r.text
            if !r.repairs.isEmpty || !r.suspects.isEmpty {
                let ms = Int((DispatchTime.now().uptimeNanoseconds - start) / 1_000_000)
                Log.metrics.notice("\(GluedWords.logLine(turn: turn.id, stage: .check, result: r, ms: ms), privacy: .public)")
            }
        } else {
            newText = heard
        }
        let ctx = context()
        let input = QuestionCheckInput(pending: pending.text(at: now()), turnText: newText, answeredContext: answeredContext,
                                       subject: ctx.subject, terms: ctx.terms)
        inFlight = newText
        inFlightChain = answeredContext == nil ? nil : turn.id
        onStatus(.checking)
        let finalWords = Self.normalizedWords(newText)
        let usable = precheckState.flatMap { p in
            checkOnPartial && answeredContext == nil && p.pending == input.pending ? p : nil
        }
        let exact = usable.map { $0.words == finalWords } ?? false
        // R-23: the cloud final often fixes one word of the streaming partial; that partial's `question` verdict still holds.
        let near = !exact && usable.map { Self.differByOneWord($0.words, finalWords) } ?? false
        let partialWords = precheckState?.words.count
        // Review P-06: a partial check the final cannot reuse is cancelled, not left to spend a Groq call.
        if !exact && !near { precheckState?.task.cancel() }
        precheckState = nil
        var outcome: QuestionCheckOutcome
        var reused = 0
        if exact, let usable {
            outcome = await usable.task.value
            reused = 1
            // COPILOT-42 R-02: a guarded partial verdict carries the partial's raw text — the final's replaces it.
            if outcome.novelTerms > 0, case .verdict(var r) = outcome.result, r.verdict == .question {
                r.clean = input.pending.isEmpty ? newText : input.pending + " " + newText
                outcome.result = .verdict(r)
            }
        } else if near, let usable {
            outcome = await usable.task.value
            if case .verdict(var r) = outcome.result, r.verdict == .question {
                // The heading is always the final's text (R-10): the partial's cleaned wording is not reused.
                r.clean = input.pending.isEmpty ? newText : input.pending + " " + newText
                outcome.result = .verdict(r)
                reused = 2
            } else if mine == token {
                outcome = await checker.check(input)   // «not a question» on other words is not trusted
            }
        } else {
            outcome = await checker.check(input)
        }
        if let partialWords {
            // COPILOT-33 R-10: numbers only — how often the partial check could be reused (AC-08 evidence).
            // R-23: `reused=2` — one word differs and the partial's `question` verdict was kept.
            Log.metrics.notice("precheck turn=\(turn.id) reused=\(reused) partial_words=\(partialWords) final_words=\(finalWords.count)")
        }
        guard mine == token else { return }   // пришёл следующий ход или Clear
        inFlight = nil
        inFlightChain = nil

        let pendingWords = QuestionGate.words(input.pending + " " + newText)
        switch outcome.result {
        case .failOpen(let reason):
            Log.metrics.notice("question_check turn=\(turn.id) verdict=fail_open reason=\(reason.rawValue, privacy: .public) model=\(outcome.model, privacy: .public) ms=\(outcome.ms) pending_words=\(pendingWords) clean_words=0")
            onStatus(nil)
            // Review P-06: the pending lead-in (or a turn whose check was superseded) is answered with the new text,
            // never dropped. A continuation of an answered question keeps its glue heading.
            let merged = answeredContext == nil && !input.pending.isEmpty ? input.pending + " " + newText : nil
            deliver(asAnswered(turn, context: answeredContext), clean: merged, outcome: "fail_open", mustAnswer: true)
        case .verdict(let r):
            if outcome.novelTerms > 0 {
                Log.metrics.notice("question_check_guard turn=\(turn.id) novel=\(outcome.novelTerms)")   // COPILOT-42 R-02
            }
            Log.metrics.notice("question_check turn=\(turn.id) verdict=\(r.verdict.rawValue, privacy: .public) reason=- model=\(outcome.model, privacy: .public) ms=\(outcome.ms) pending_words=\(pendingWords) clean_words=\(QuestionGate.words(r.clean))")
            switch r.verdict {
            case .question:
                onStatus(.question)
                // COPILOT-42 R-02: a guarded continuation keeps its glue heading (as on fail-open), not the raw tail alone.
                let dropped = outcome.novelTerms > 0 && answeredContext != nil
                deliver(asAnswered(turn, context: answeredContext), clean: dropped ? nil : r.clean, outcome: "question")
            case .incomplete, .notQuestion:
                pending.append(newText, at: now())
                // F-2: a tail of an answered question waits only for its own chain's continuation.
                if answeredContext != nil { tailChain = turn.id }
                onStatus(r.verdict == .incomplete ? .incomplete : .notQuestion)
                onNoAnswer()
                // P-08 (option 2): a long `not_question` may be a real question judged wrong — same 4 s safety net.
                // COPILOT-38 R-04: so is a short last phrase on top of a long unanswered text.
                if r.verdict == .incomplete || QuestionGate.words(newText) >= Self.notQuestionAutoAnswerMinWords
                    || QuestionGate.words(pending.text(at: now())) >= Self.substantivePendingWords {
                    armAutoAnswer(turn, answeredContext: answeredContext)
                }
            }
        }
    }

    private func cancelAutoAnswer() {
        waitToken += 1
        autoAnswerWait?.cancel()
        autoAnswerWait = nil
    }

    /// P-07: `incomplete` и 4 с (было 6 с; владелец 2026-12-08) без нового хода — ожидающий текст отвечается как вопрос (fail-open: лучше ответить
    /// на начало фразы, чем потерять вопрос). Продолжение уже отвеченного вопроса сохраняет склеенный заголовок, как fail-open.
    private func armAutoAnswer(_ turn: Turn, answeredContext: String?) {
        cancelAutoAnswer()
        if separateQuestions {
            // R-04: once per chain (a continuation keeps the turn id) and never on a fragment pile under N words in total.
            // COPILOT-38 R-04: a substantive new text in an answered chain is the refined question — answered again.
            let words = Self.words(pending.text(at: now()))
            guard words >= autoAnswerMinWords,
                  !autoAnsweredChains.contains(turn.id) || words >= Self.substantivePendingWords else { return }
            // COPILOT-38 R-05: a repeat of the answered question («Мені цікавить ваш досвід» again) is not answered twice;
            // it stays pending, so a continuation is checked together with it.
            if isRepeatOfLastAnswer(pending.text(at: now())) {
                Log.metrics.notice("auto_answer_skipped turn=\(turn.id) reason=repeat words=\(words)")
                return
            }
        }
        let mine = waitToken
        let wait = PendingQuestionText.autoAnswerAfter
        let sleep = sleep
        // No silence reading at the verdict (speaking, or no speech end known): the old fixed wait, never longer.
        let first = remainingWait(full: wait)
        autoAnswerWait = Task { @MainActor [weak self] in
            var next = first ?? wait
            var waited: TimeInterval = 0
            while true {
                await sleep(next)
                waited += next
                guard let self, mine == self.waitToken, !Task.isCancelled else { return }
                // R-23: not yet `wait` of silence (or the interviewer speaks again) — wait the rest; a new turn cancels.
                // Capped at `maxAutoAnswerWait`: a silence clock that never reports silence must not hold the answer forever.
                let rest = self.silenceMs == nil || first == nil ? 0 : self.remainingWait(full: wait) ?? Self.speakingRecheck
                if rest <= 0 || waited >= Self.maxAutoAnswerWait { break }
                next = rest
            }
            guard let self else { return }
            self.autoAnswerWait = nil
            self.waitToken += 1   // один раз
            self.autoAnsweredChains.insert(turn.id)
            let text = self.pending.text(at: self.now())
            guard !text.isEmpty else { return }
            Log.metrics.notice("question_check turn=\(turn.id) verdict=auto_after_wait reason=- model=- ms=\(Int(waited * 1000)) pending_words=\(QuestionGate.words(text)) clean_words=\(QuestionGate.words(answeredContext == nil ? text : turn.text))")
            self.onStatus(.question)
            self.deliver(self.asAnswered(turn, context: answeredContext), clean: answeredContext == nil ? text : nil, outcome: "auto_after_wait",
                         mustAnswer: true)
        }
    }

    /// COPILOT-38 R-05: every word of `text` is a word of the last answered question.
    func isRepeatOfLastAnswer(_ text: String) -> Bool {
        guard let lastAnswered else { return false }
        let words = Set(Self.normalizedWords(text))
        return !words.isEmpty && words.isSubset(of: Set(Self.normalizedWords(lastAnswered)))
    }

    /// R-23: seconds of the auto-answer wait still left (0 — done); nil while the interviewer speaks. Without `silenceMs`
    /// the whole wait is left (the pre-37 behaviour).
    private func remainingWait(full: TimeInterval) -> TimeInterval? {
        guard let silenceMs else { return full }
        guard let ms = silenceMs() else { return nil }
        return max(0, full - ms / 1000)
    }

    /// Продолжение неотвеченного хода — новый вопрос, а не пересборка подсказки (R-03: склейки нет — нечего склеивать).
    private func asAnswered(_ turn: Turn, context: String?) -> Turn {
        guard turn.isContinuation, context == nil else { return turn }
        var t = turn
        t.isContinuation = false
        t.previousText = ""
        return t
    }

    /// COPILOT-41 R-05: glued words repaired in the delivered question (the check may have copied them); suspects for the
    /// hint. Also called by the app for manual / forced turns, which are answered without `submit`.
    public func repaired(_ turn: Turn) -> Turn {
        guard let repair else { return turn }
        var t = turn
        let start = DispatchTime.now().uptimeNanoseconds
        let delivered = t.cleanQuestion ?? t.text
        let r = repair(delivered)
        t.glueRepaired = r.text != delivered
        if t.glueRepaired { t.cleanQuestion = r.text }
        t.suspectWords = r.suspects
        if !r.repairs.isEmpty || !r.suspects.isEmpty {
            let ms = Int((DispatchTime.now().uptimeNanoseconds - start) / 1_000_000)
            Log.metrics.notice("\(GluedWords.logLine(turn: t.id, stage: .deliver, result: r, ms: ms), privacy: .public)")
        }
        return t
    }

    /// `mustAnswer` (H-02 audit 2 F-1): the gate decided to answer without a `question` verdict — the hint model must not veto it.
    private func deliver(_ turn: Turn, clean: String?, outcome: String?, mustAnswer: Bool = false, noCheck: Bool = false) {
        var t = turn
        t.noCheck = noCheck
        t.cleanQuestion = clean
        t = repaired(t)
        t.mustAnswer = mustAnswer
        // COPILOT-33 R-01: stamp the check for `hint_timing` (manual / forced turns had no check).
        t.checkOutcome = outcome
        t.checkedAt = outcome == nil ? nil : stamp()
        pending.clear()
        tailChain = nil
        answered[t.id] = t.question
        lastAnswered = t.question
        onAnswer(t)
    }
}

/// COPILOT-33 R-10: decides when the streaming partial of a closing phrase is handed to `QuestionGate.precheck`.
/// Text = finals already pending + the partial; offered once per distinct text, only after `minSilenceMs` of silence.
public struct PrecheckTrigger: Sendable {
    public var minSilenceMs: Double
    private var last: String?

    public init(minSilenceMs: Double = 600) { self.minSilenceMs = minSilenceMs }

    public mutating func next(pending: String, partial: String, silenceMs: Double?) -> String? {
        let partial = partial.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !partial.isEmpty, let silenceMs, silenceMs >= minSilenceMs else { return nil }
        let text = [pending.trimmingCharacters(in: .whitespacesAndNewlines), partial].filter { !$0.isEmpty }.joined(separator: " ")
        guard text != last else { return nil }
        last = text
        return text
    }

    public mutating func reset() { last = nil }
}

public extension Turn {
    /// COPILOT-38 R-03 (COPILOT-34 R-02 as written): only a `question` verdict (or an owner's request, or no check at all —
    /// review F-1) means the question was complete. After `auto_after_wait` or a failed check (fail-open) the interviewer
    /// may still be finishing it: the continuation glues and rebuilds the same hint.
    var closesGlue: Bool { noCheck || checkOutcome == nil || checkOutcome == "question" }
}
