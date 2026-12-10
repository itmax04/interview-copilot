import Foundation

/// Eval проверки вопроса — COPILOT-32 AC-02: `evals/question-check/cases.jsonl` против живого Groq (`copilot-eval question-check`).
public enum QuestionCheckEval {
    public struct Case: Decodable, Sendable, Equatable {
        public var id: String
        public var language: String
        public var kind: String
        public var pending: String?
        public var answered: String?
        public var text: String
        public var subject: String?
        public var terms: [String]?
        /// `question` — настоящий вопрос; `not_answer` — мусор, обрывок или болтовня (`incomplete` / `not_question`).
        public var expect: String
        /// Части слов, которые должны остаться в `clean` (термины, R-19), без учёта регистра.
        public var mustContain: [String]?
        /// COPILOT-42 R-01: parts of words `clean` must not have (an invented term, a misheard lead-in), any case.
        public var mustNotContain: [String]?

        enum CodingKeys: String, CodingKey {
            case id, language, kind, pending, answered, text, subject, terms, expect
            case mustContain = "must_contain"
            case mustNotContain = "must_not_contain"
        }

        public var input: QuestionCheckInput {
            QuestionCheckInput(pending: pending ?? "", turnText: text, answeredContext: answered, subject: subject ?? "",
                               terms: terms ?? [])
        }
    }

    public struct Row: Sendable, Equatable {
        public var item: Case
        public var outcome: QuestionCheckOutcome

        public init(item: Case, outcome: QuestionCheckOutcome) {
            self.item = item
            self.outcome = outcome
        }

        public var verdict: QuestionVerdict? {
            if case .verdict(let r) = outcome.result { return r.verdict }
            return nil
        }

        public var clean: String {
            if case .verdict(let r) = outcome.result { return r.clean }
            return ""
        }

        /// Ответ был бы показан: вердикт «вопрос» или fail-open.
        public var answers: Bool { verdict == nil || verdict == .question }
    }

    public struct Summary: Sendable, Equatable {
        public var questions = 0, questionsDetected = 0
        public var junk = 0, junkRejected = 0
        public var termCases = 0, termsKept = 0
        /// COPILOT-42: cases with `must_not_contain`, and those whose `clean` had none of it; guard hits (novel terms).
        public var inventCases = 0, noInvented = 0, guarded = 0
        public var failOpen = 0
        public var p50Ms = 0, p90Ms = 0
        public var misses: [String] = []

        public var questionRate: Double { questions == 0 ? 1 : Double(questionsDetected) / Double(questions) }
        public var junkRate: Double { junk == 0 ? 1 : Double(junkRejected) / Double(junk) }
        /// AC-02: ≥ 98 % настоящих вопросов — «вопрос» (цель 100 %).
        public var passed: Bool { questionRate >= 0.98 }
    }

    public static func load(_ url: URL) throws -> [Case] {
        let text = try String(contentsOf: url, encoding: .utf8)
        return try text.split(whereSeparator: \.isNewline).map { line in
            try JSONDecoder().decode(Case.self, from: Data(line.utf8))
        }
    }

    public static func summarize(_ rows: [Row]) -> Summary {
        var s = Summary()
        for row in rows {
            if case .failOpen = row.outcome.result { s.failOpen += 1 }
            if row.outcome.novelTerms > 0 { s.guarded += 1 }
            if row.item.expect == "question" {
                s.questions += 1
                // fail-open тоже отвечает, но для метрики модели это не «вопрос»: считаем только вердикт.
                if row.verdict == .question { s.questionsDetected += 1 } else { s.misses.append(row.item.id) }
                if let must = row.item.mustContain, !must.isEmpty {
                    s.termCases += 1
                    let clean = row.clean.lowercased()
                    if must.allSatisfy({ clean.contains($0.lowercased()) }) { s.termsKept += 1 } else { s.misses.append(row.item.id + ":terms") }
                }
                if let mustNot = row.item.mustNotContain, !mustNot.isEmpty {
                    s.inventCases += 1
                    let clean = row.clean.lowercased()
                    if mustNot.contains(where: { clean.contains($0.lowercased()) }) { s.misses.append(row.item.id + ":invented") } else { s.noInvented += 1 }
                }
            } else {
                s.junk += 1
                if !row.answers { s.junkRejected += 1 } else { s.misses.append(row.item.id) }
            }
        }
        let ms = rows.compactMap { row -> Int? in
            if case .verdict = row.outcome.result { return row.outcome.ms }
            return nil
        }.sorted()
        if !ms.isEmpty {
            s.p50Ms = ms[(ms.count - 1) / 2]
            s.p90Ms = ms[min(ms.count - 1, Int((Double(ms.count) * 0.9).rounded(.up)) - 1)]
        }
        return s
    }
}
