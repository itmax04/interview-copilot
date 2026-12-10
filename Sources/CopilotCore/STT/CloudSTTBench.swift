import Foundation

/// Статистика и правило решения замера облачного распознавания `copilot-eval stt-cloud` (COPILOT-44 R-02, R-04, R-05).
/// Только числа: тексты фраз сюда не попадают.
public enum CloudSTTBench {
    public struct Row: Sendable, Equatable {
        public var candidate, vocab, set, clip, language, condition: String
        public var referenceWords, errors, terms, termHits: Int
        public var isNoise, noiseText: Bool
        /// Конец отправленного аудио → последний окончательный текст; nil — текста нет или ошибка.
        public var latencyMs: Int?
        /// Код сбоя (`http_401`, `ws_1011`, `timeout`, …); nil — клип распознан.
        public var failure: String?

        public init(candidate: String, vocab: String, set: String, clip: String, language: String, condition: String,
                    referenceWords: Int, errors: Int, terms: Int, termHits: Int, isNoise: Bool, noiseText: Bool,
                    latencyMs: Int?, failure: String?) {
            self.candidate = candidate; self.vocab = vocab; self.set = set; self.clip = clip; self.language = language
            self.condition = condition; self.referenceWords = referenceWords; self.errors = errors; self.terms = terms
            self.termHits = termHits; self.isNoise = isNoise; self.noiseText = noiseText; self.latencyMs = latencyMs
            self.failure = failure
        }
    }

    public struct Summary: Sendable, Equatable {
        public var clips, failures, words, errors, terms, termHits, noiseClips, noiseText: Int
        public var p50Ms, p90Ms: Int?
        public var wer: Double { words > 0 ? Double(errors) / Double(words) : 0 }
        /// Провайдер работает, если сбоев не больше 10 % клипов.
        public var works: Bool { clips > 0 && failures * 10 <= clips }

        public init(clips: Int, failures: Int, words: Int, errors: Int, terms: Int, termHits: Int, noiseClips: Int,
                    noiseText: Int, p50Ms: Int?, p90Ms: Int?) {
            self.clips = clips; self.failures = failures; self.words = words; self.errors = errors; self.terms = terms
            self.termHits = termHits; self.noiseClips = noiseClips; self.noiseText = noiseText; self.p50Ms = p50Ms
            self.p90Ms = p90Ms
        }
    }

    public struct Decision: Sendable, Equatable {
        public var adopt: Bool
        /// Невыполненные условия R-05: `wer`, `terms`, `noise`, `latency`, `en`, `failures`.
        public var reasons: [String]
    }

    /// R-05 (зафиксировано до прогона): Gemini Live 1 становится первым звеном, только если на uk + ru со словарём сессии
    /// WER ниже базового на ≥ 15 % относительно, терминов не меньше, текста из шума не больше, p90 задержки не больше
    /// базового + 300 мс, en WER хуже не более чем на 10 % относительно и сбоев не больше 10 % клипов.
    public static let werGain = 0.15
    public static let latencyAllowanceMs = 300
    public static let enAllowance = 0.10

    public static func decide(candidate c: Summary, baseline b: Summary, candidateEN cEN: Summary, baselineEN bEN: Summary) -> Decision {
        var reasons: [String] = []
        if c.wer > b.wer * (1 - werGain) + 1e-12 { reasons.append("wer") }
        if c.termHits < b.termHits { reasons.append("terms") }
        if c.noiseText > b.noiseText { reasons.append("noise") }
        if let bp = b.p90Ms {
            if (c.p90Ms ?? .max) > bp + latencyAllowanceMs { reasons.append("latency") }
        }
        if cEN.wer > bEN.wer * (1 + enAllowance) + 1e-12 { reasons.append("en") }
        if !c.works { reasons.append("failures") }
        return Decision(adopt: reasons.isEmpty, reasons: reasons)
    }

    /// Базовое звено для сравнения: Deepgram, если он работает (он первый в цепочке), иначе Groq Whisper.
    public static func baseline(deepgram: Summary?, groq: Summary?) -> String? {
        if let deepgram, deepgram.works { return "deepgram" }
        if let groq, groq.works { return "groq" }
        return nil
    }

    public static func summarize(_ rows: [Row]) -> Summary {
        let ok = rows.filter { $0.failure == nil }
        let speech = ok.filter { !$0.isNoise }
        let noise = ok.filter(\.isNoise)
        let latencies = speech.compactMap(\.latencyMs)
        return Summary(clips: rows.count, failures: rows.count - ok.count,
                       words: speech.reduce(0) { $0 + $1.referenceWords }, errors: speech.reduce(0) { $0 + $1.errors },
                       terms: speech.reduce(0) { $0 + $1.terms }, termHits: speech.reduce(0) { $0 + $1.termHits },
                       noiseClips: noise.count, noiseText: noise.filter(\.noiseText).count,
                       p50Ms: percentile(latencies, 0.5), p90Ms: percentile(latencies, 0.9))
    }

    /// Ближайший ранг; nil для пустого списка.
    public static func percentile(_ values: [Int], _ p: Double) -> Int? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        return sorted[max(0, min(sorted.count - 1, Int((p * Double(sorted.count)).rounded(.up)) - 1))]
    }

    /// Окончательные тексты: сегменты склеиваются; если новый текст начинается со всего накопленного, он накопительный
    /// и заменяет буфер (так в документации описан режим SMART; обычный режим — сегменты).
    public static func mergeFinal(_ accumulated: [String], _ new: String) -> [String] {
        let old = WordErrorRate.words(accumulated.joined(separator: " "))
        let next = WordErrorRate.words(new)
        if !old.isEmpty, next.count >= old.count, Array(next.prefix(old.count)) == old { return [new] }
        return accumulated + [new]
    }
}
