import Foundation

/// Eval `turn` (evals/README.md): прогон `TurnDetector` по синтетическим таймлайнам.
/// Строка `evals/turn/cases.jsonl`:
/// `{"id": "...", "segments": [[текст, начало_мс, конец_мс], …], "expected_turn_at": мс | null,
///   "owner": [[с, по], …], "force_at": мс, "expected_turns": [{"at": мс, "text": "…", "glued": bool}, …]}`.
/// `expected_turns` (COPILOT-22 R-15a) описывает ВСЕ ожидаемые ходы: самое раннее время, точный текст, склеен ли он с прошлым;
/// лишний, пропущенный, ранний, поздний или с другим текстом ход — провал случая. Без него случай читается как раньше. Сегмент из двух элементов `[текст, t]` — начало = конец = t.
/// Итоговый текст фразы приходит через `finalDelayMs` после конца речи (как у распознавания, P-04: ~0,5 с).
public enum TurnEval {
    public struct Case: Decodable, Sendable {
        public var id: String
        public var segments: [[Segment]]
        public var expected_turn_at: Double?
        public var owner: [[Double]]?
        public var force_at: Double?
        public var expected_turns: [ExpectedTurn]?
        /// COPILOT-26: нажатия «Ответить» (мс) и режим: `manual: true` — ручной режим `TurnDetector`.
        public var presses: [Double]?
        public var manual: Bool?

        public struct ExpectedTurn: Decodable, Sendable {
            public var at: Double
            public var text: String
            public var glued: Bool
        }

        public enum Segment: Decodable, Sendable {
            case text(String)
            case time(Double)

            public init(from decoder: Decoder) throws {
                let c = try decoder.singleValueContainer()
                if let s = try? c.decode(String.self) { self = .text(s) } else { self = .time(try c.decode(Double.self)) }
            }
        }

        var phrases: [(text: String, start: Double, end: Double)] {
            segments.compactMap { seg in
                guard case .text(let text)? = seg.first else { return nil }
                let times = seg.dropFirst().compactMap { if case .time(let t) = $0 { t } else { nil } }
                guard let first = times.first else { return nil }
                guard (2...3).contains(seg.count), times.count == seg.count - 1,
                      first >= 0, let end = times.last, end >= first else { return nil }
                return (text, first, end)
            }
        }
    }

    public struct CaseResult: Sendable {
        public var id: String
        public var expected: Double?
        public var firedAt: Double?
        public var premature: Bool
        public var missed: Bool
        public var forced: Bool
        /// Когда стартовал опережающий запрос с текстом этого хода (COPILOT-04 R-01), мс; nil — не стартовал.
        public var draftAt: Double? = nil
        /// Только для случаев с `expected_turns`: что не совпало (пусто — случай пройден).
        public var problems: [String] = []
        public var firedTurns: Int = 0
    }

    public struct Summary: Sendable {
        public var cases: Int
        public var premature: Int
        public var missed: Int
        public var withExpected: Int
        public var meanLatencyMs: Double
        public var results: [CaseResult]
        /// Опережающие запросы (COPILOT-04 R-01): средняя задержка старта от конца речи по ходам, где он совпал с ходом,
        /// число таких ходов и число запросов, текст которых ходом не стал (лишние запросы к модели).
        public var meanDraftLatencyMs: Double = 0
        public var draftHits: Int = 0
        public var draftWasted: Int = 0

        public var prematureRate: Double { cases == 0 ? 0 : Double(premature) / Double(cases) }
        public var missedRate: Double { withExpected == 0 ? 0 : Double(missed) / Double(withExpected) }
        /// Пороги evals/README.md: преждевременные ≤ 10%, пропущенные ≤ 5%.
        public var passed: Bool {
            // Случаи с `expected_turns` детерминированы: проходить должен каждый (COPILOT-22 R-15a).
            if results.contains(where: { !$0.problems.isEmpty }) { return false }
            return cases > 0 && prematureRate <= 0.10 && missedRate <= 0.05
        }
    }

    public static func load(_ url: URL) throws -> [Case] {
        try String(contentsOf: url, encoding: .utf8).split(separator: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            .map { line in
                let item = try JSONDecoder().decode(Case.self, from: Data(line.utf8))
                guard item.phrases.count == item.segments.count,
                      (item.owner ?? []).allSatisfy({ $0.count == 2 && $0[0] >= 0 && $0[1] >= $0[0] })
                else { throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "Invalid timeline in " + item.id)) }
                return item
            }
    }

    public static func run(_ cases: [Case], config: TurnDetector.Config = .init(), finalDelayMs: Double = 500) -> Summary {
        var results: [CaseResult] = []
        var latencies: [Double] = []
        var draftLatencies: [Double] = []
        var draftWasted = 0
        for c in cases {
            var d = TurnDetector(config: config, manual: c.manual ?? false)
            enum E { case start, stop, final(String, Double), owner(Bool), force, press }
            var events: [(Double, Int, E)] = []
            for p in c.phrases {
                events.append((p.start, 0, .start))
                events.append((p.end, 1, .stop))
                events.append((p.end + finalDelayMs, 2, .final(p.text, p.end)))
            }
            for o in c.owner ?? [] where o.count == 2 {
                events.append((o[0], 3, .owner(true)))
                events.append((o[1], 3, .owner(false)))
            }
            if let f = c.force_at { events.append((f, 4, .force)) }
            for p in c.presses ?? [] { events.append((p, 5, .press)) }
            events.sort { ($0.0, $0.1) < ($1.0, $1.1) }
            let horizon = (events.last?.0 ?? 0) + 4000
            var fired: [Turn] = []
            var drafts: [(text: String, at: Double)] = []
            var i = 0
            var t: Double = 0
            while t <= horizon {
                while i < events.count, events[i].0 <= t {
                    switch events[i].2 {
                    case .start: d.interviewerStartedSpeaking(at: t)
                    case .stop: d.interviewerStoppedSpeaking(at: t)
                    case .final(let text, let end):
                        d.phraseFinal(text, speechEnd: end)
                        if let turn = d.takeRequestedForce(at: t) { fired.append(turn); d.setDeliveredText(turn.text, forTurn: turn.id) }
                    case .owner(let on): d.setOwnerSpeaking(on, at: t)
                    case .force: if let turn = d.force(at: t) { fired.append(turn); d.setDeliveredText(turn.text, forTurn: turn.id) }
                    case .press:
                        if case .fired(let turn) = d.press(at: t) { fired.append(turn); d.setDeliveredText(turn.text, forTurn: turn.id) }
                    }
                    i += 1
                }
                // Как TurnController: сначала ход; если его нет — новый текст опережающего запроса даёт новый запрос.
                if let turn = d.tick(at: t) {
                    fired.append(turn)
                    // Повторное распознавание в eval не меняет текст: доставленный текст = текст хода.
                    d.setDeliveredText(turn.text, forTurn: turn.id)
                } else if let text = d.draft(at: t), drafts.last?.text != text {
                    drafts.append((text, t))
                }
                t += 10
            }
            if let expectedTurns = c.expected_turns {
                let problems = Self.check(fired, against: expectedTurns, config: config, finalDelayMs: finalDelayMs)
                results.append(CaseResult(id: c.id, expected: expectedTurns.first?.at, firedAt: fired.first?.firedAt,
                                          premature: problems.contains { $0.hasPrefix("early") || $0.hasPrefix("extra") },
                                          missed: problems.contains { !$0.hasPrefix("early") && !$0.hasPrefix("extra") },
                                          forced: fired.first?.forced ?? false, problems: problems, firedTurns: fired.count))
                continue
            }
            let first = fired.first
            var premature = false
            var missed = false
            if let expected = c.expected_turn_at {
                if let f = first {
                    if f.firedAt < expected { premature = true }
                    // Вопрос обрезан: ход без последней фразы — тоже преждевременный.
                    if !f.forced, let last = c.phrases.last, !f.text.contains(last.text) { premature = true }
                    let limit = expected + config.thresholdMs + config.continuationExtraMs + finalDelayMs + 100
                    if f.firedAt > limit { missed = true }
                    if !f.forced, !premature { latencies.append(f.firedAt - expected) }
                } else {
                    missed = true
                }
            } else if first != nil {
                premature = true
            }
            let firedTexts = Set(fired.map(\.text))
            let draftAt = first.flatMap { f in drafts.first { $0.text == f.text && $0.at < f.firedAt }?.at }
            if let draftAt, let expected = c.expected_turn_at, !premature, !(first?.forced ?? false) {
                draftLatencies.append(draftAt - expected)
            }
            draftWasted += drafts.filter { !firedTexts.contains($0.text) }.count
            results.append(CaseResult(id: c.id, expected: c.expected_turn_at, firedAt: first?.firedAt,
                                      premature: premature, missed: missed, forced: first?.forced ?? false, draftAt: draftAt))
        }
        return Summary(cases: cases.count, premature: results.filter(\.premature).count,
                       missed: results.filter(\.missed).count,
                       withExpected: cases.filter { $0.expected_turn_at != nil || $0.expected_turns != nil }.count,
                       meanLatencyMs: latencies.isEmpty ? 0 : latencies.reduce(0, +) / Double(latencies.count),
                       results: results,
                       meanDraftLatencyMs: draftLatencies.isEmpty ? 0 : draftLatencies.reduce(0, +) / Double(draftLatencies.count),
                       draftHits: draftLatencies.count, draftWasted: draftWasted)
    }

    static func check(_ fired: [Turn], against expected: [Case.ExpectedTurn], config: TurnDetector.Config,
                      finalDelayMs: Double) -> [String] {
        var problems: [String] = []
        for (i, e) in expected.enumerated() {
            guard i < fired.count else { problems.append("missing turn \(i + 1) (at \(Int(e.at)))"); continue }
            let f = fired[i]
            if f.firedAt < e.at { problems.append("early turn \(i + 1): fired \(Int(f.firedAt)) < \(Int(e.at))") }
            let limit = e.at + config.thresholdMs + config.continuationExtraMs + finalDelayMs + 100
            if f.firedAt > limit { problems.append("late turn \(i + 1): fired \(Int(f.firedAt)) > \(Int(limit))") }
            if f.text != e.text { problems.append("text turn \(i + 1): got «\(f.text)»") }
            if f.isContinuation != e.glued { problems.append("glue turn \(i + 1): glued=\(f.isContinuation), expected \(e.glued)") }
        }
        if fired.count > expected.count { problems.append("extra turns: \(fired.count) fired, \(expected.count) expected") }
        return problems
    }
}
