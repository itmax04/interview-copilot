import Foundation

/// COPILOT-32 R-13: стенд «шум → текст» и «потерянные вопросы». Размеченный набор (`evals/noise-bench/cases.json`):
/// открытые клипы шума (ESC-50, SHA256 закреплён), синтетические вопросы `say` на ru/uk/en и их смеси. Прогон через
/// настоящий путь распознавания — в `copilot-eval noise-bench`; здесь только чистые части: смешивание и подсчёт.
public enum NoiseBench {
    public struct NoiseClip: Codable, Sendable { public var id, label, sha256: String }
    public struct SpeechClip: Codable, Sendable { public var id, language, voice, text: String }
    /// Синтетический банк профиля для prompt Whisper: предмет, вопросы карточек и термины владельца (R-20).
    public struct BankSet: Codable, Sendable {
        public var subject: String
        public var questions: [String]
        public var ownerTerms: [String]
    }
    public enum Kind: String, Codable, Sendable { case noise, question, mixed }
    public enum Place: String, Codable, Sendable { case before, after, under }
    public struct Case: Codable, Sendable {
        public var id: String
        public var kind: Kind
        public var language: String
        public var speech: String?
        /// Уровень речи (RMS активной части), dBFS.
        public var speechDBFS: Float?
        public var noise: String?
        /// Усиление клипа шума относительно файла, дБ.
        public var noiseGainDB: Float?
        public var place: Place?
    }
    public struct Manifest: Codable, Sendable {
        public var noise: [NoiseClip]
        public var speech: [SpeechClip]
        public var bank: [String: BankSet]
        public var cases: [Case]
        public func speechClip(_ id: String?) -> SpeechClip? { speech.first { $0.id == id } }

        public static func load(_ url: URL) throws -> Manifest {
            try JSONDecoder().decode(Manifest.self, from: Data(contentsOf: url))
        }
    }

    // MARK: Смешивание

    static func rms(_ s: ArraySlice<Float>) -> Float {
        guard !s.isEmpty else { return 0 }
        return sqrt(s.reduce(0) { $0 + $1 * $1 } / Float(s.count))
    }

    /// Активная часть клипа: от первого до последнего окна 20 мс, которое не тише громкого окна более чем на 40 дБ.
    public static func activeRegion(_ samples: [Float], window: Int = 320, rangeDB: Float = 40) -> [Float] {
        guard samples.count > window else { return samples }
        let windows = stride(from: 0, to: samples.count, by: window).map { rms(samples[$0..<min($0 + window, samples.count)]) }
        guard let peak = windows.max(), peak > 0 else { return [] }
        let floor = peak * powf(10, -rangeDB / 20)
        guard let first = windows.firstIndex(where: { $0 >= floor }), let last = windows.lastIndex(where: { $0 >= floor }) else { return [] }
        return Array(samples[(first * window)..<min((last + 1) * window, samples.count)])
    }

    /// Клип с RMS активной части, равным `dBFS`.
    public static func scaled(_ samples: [Float], toDBFS dBFS: Float) -> [Float] {
        let level = rms(samples[...])
        guard level > 0 else { return samples }
        let k = powf(10, dBFS / 20) / level
        return samples.map { $0 * k }
    }

    public static func gained(_ samples: [Float], dB: Float) -> [Float] {
        let k = powf(10, dB / 20)
        return samples.map { $0 * k }
    }

    /// Звук случая: шум до / после вопроса через паузу `gap` или под вопросом (с его начала). Без зажима: клиппинг
    /// не нужен на синтетике, а значения > 1 WAV-кодер обрежет так же, как захват.
    public static func mix(speech: [Float]?, noise: [Float]?, place: Place?, gap: Int = 3_200) -> [Float] {
        switch (speech, noise) {
        case (nil, nil): return []
        case (let s?, nil): return s
        case (nil, let n?): return n
        case (let s?, let n?):
            switch place ?? .before {
            case .before: return n + [Float](repeating: 0, count: gap) + s
            case .after: return s + [Float](repeating: 0, count: gap) + n
            case .under:
                var out = s.count >= n.count ? s : s + [Float](repeating: 0, count: n.count - s.count)
                for i in 0..<n.count { out[i] += n[i] }
                return out
            }
        }
    }

    // MARK: Подсчёт

    /// Вопрос по сравнению с эталоном: `recall` — доля слов эталона в расшифровке; `extraWords` — слова расшифровки,
    /// которых нет в эталоне (мусор внутри вопроса). Потерян — меньше половины слов эталона; испорчен — не потерян,
    /// но с лишними словами или без части слов эталона.
    public struct Score: Equatable, Sendable {
        public var recall: Double
        public var extraWords: Int
        public var missingWords: Int
        public var lost: Bool { recall < 0.5 }
        public var damaged: Bool { !lost && (extraWords > 0 || missingWords > 0) }
    }

    public static func score(reference: String, hypothesis: String) -> Score {
        let ref = WordErrorRate.words(reference)
        let hyp = WordErrorRate.words(hypothesis)
        let refSet = Set(ref), hypSet = Set(hyp)
        let found = ref.filter(hypSet.contains).count
        let extra = hyp.filter { !refSet.contains($0) }.count
        return Score(recall: ref.isEmpty ? 1 : Double(found) / Double(ref.count), extraWords: extra, missingWords: ref.count - found)
    }

    /// Итог одного случая прогона.
    public struct Outcome: Sendable {
        public var caseID: String
        public var kind: Kind
        public var reference: String?
        public var partials: Int
        public var finals: [String]
        public var cloudCalls: Int
        public var discarded: Int
        /// `DiscardedAudio.reason` of every discarded segment (e.g. `disagree` for R-16).
        public var discardReasons: [String] = []
        public init(caseID: String, kind: Kind, reference: String?, partials: Int, finals: [String], cloudCalls: Int, discarded: Int) {
            self.caseID = caseID; self.kind = kind; self.reference = reference; self.partials = partials
            self.finals = finals; self.cloudCalls = cloudCalls; self.discarded = discarded
        }
        /// Ход: итоги случая подряд (детектор хода склеивает фразы с паузой короче порога).
        public var joined: String { finals.joined(separator: " ") }
        public var score: Score? { reference.map { NoiseBench.score(reference: $0, hypothesis: joined) } }
    }

    public struct Summary: Sendable, Equatable {
        /// Шум → текст: случаи только с шумом, где был показан partial / выдан итог; всего partial и итогов; облачные вызовы.
        public var noiseCases = 0, noiseWithPartial = 0, noiseWithFinal = 0, noisePartials = 0, noiseFinals = 0, noiseCloudCalls = 0
        /// Смеси: лишние слова, приклеенные к вопросу (шум, ставший словами хода).
        public var mixedCases = 0, gluedCases = 0, gluedWords = 0
        /// Вопросы (чистые и в смесях): потеряны / испорчены.
        public var questions = 0, lost = 0, damaged = 0
        public var cloudCalls = 0
        public var lostIDs: [String] = [], damagedIDs: [String] = [], noiseIDs: [String] = []
    }

    public static func summarize(_ outcomes: [Outcome]) -> Summary {
        var s = Summary()
        for o in outcomes {
            s.cloudCalls += o.cloudCalls
            switch o.kind {
            case .noise:
                s.noiseCases += 1
                s.noisePartials += o.partials
                s.noiseFinals += o.finals.count
                s.noiseCloudCalls += o.cloudCalls
                if o.partials > 0 { s.noiseWithPartial += 1 }
                if !o.finals.isEmpty { s.noiseWithFinal += 1; s.noiseIDs.append(o.caseID) }
            case .question, .mixed:
                guard let score = o.score else { continue }
                s.questions += 1
                if score.lost { s.lost += 1; s.lostIDs.append(o.caseID) }
                if score.damaged { s.damaged += 1; s.damagedIDs.append(o.caseID) }
                if o.kind == .mixed {
                    s.mixedCases += 1
                    if score.extraWords > 0 { s.gluedCases += 1; s.gluedWords += score.extraWords }
                }
            }
        }
        return s
    }

    /// Строка отчёта: обе метрики вместе (R-13).
    public static func report(_ s: Summary, policy: String) -> String {
        "noise-bench: policy=\(policy) noise→text: partial \(s.noiseWithPartial)/\(s.noiseCases) cases (\(s.noisePartials) partials), "
            + "final \(s.noiseWithFinal)/\(s.noiseCases) cases (\(s.noiseFinals) finals), glued into a question \(s.gluedCases)/\(s.mixedCases) "
            + "(\(s.gluedWords) words), cloud calls on noise \(s.noiseCloudCalls) | questions: lost \(s.lost)/\(s.questions), "
            + "damaged \(s.damaged)/\(s.questions) | cloud calls total \(s.cloudCalls)"
    }
}
