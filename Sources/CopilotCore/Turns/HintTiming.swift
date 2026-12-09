import Foundation

/// COPILOT-33 R-01: one numbers-only line per hint, splitting «speech end → first token» into stages.
/// All stamps are monotonic ms (`TurnController.now()`); a missing stage counts as zero, out-of-order stamps are clamped,
/// so the stages always add up to `totalMs`.
public struct HintTiming: Equatable, Sendable {
    public var turn: Int
    public var path: String
    public var verdict: String
    public var pauseMs: Int
    public var redecodeMs: Int
    public var checkMs: Int
    public var queueMs: Int
    public var firstTokenMs: Int
    public var totalMs: Int
    public var provider: String
    public var model: String
    public var speculative: Bool

    public init(turn t: Turn, requestSentAt: Double, firstTokenAt: Double, provider: String, model: String, speculative: Bool) {
        let raw = [t.speechEndedAt, t.firedAt, t.redecodedAt ?? t.firedAt, t.checkedAt ?? t.redecodedAt ?? t.firedAt,
                   requestSentAt, firstTokenAt]
        var points: [Int] = []
        for v in raw {
            let p = Int(v.rounded())
            points.append(max(p, points.last ?? p))
        }
        turn = t.id
        pauseMs = points[1] - points[0]
        redecodeMs = points[2] - points[1]
        checkMs = points[3] - points[2]
        queueMs = points[4] - points[3]
        firstTokenMs = points[5] - points[4]
        totalMs = points[5] - points[0]
        path = Self.path(for: t, speculative: speculative)
        verdict = t.checkOutcome ?? "-"
        self.provider = provider.isEmpty ? "?" : provider
        self.model = model.isEmpty ? "?" : model
        self.speculative = speculative
    }

    public static func path(for t: Turn, speculative: Bool) -> String {
        if t.manual { return "manual" }
        if t.forced { return "forced" }
        if speculative { return "draft" }
        if t.isContinuation { return "glued" }
        if t.checkOutcome == "auto_after_wait" { return "auto_after_wait" }
        return "auto"
    }

    /// Only the hint (one per answered turn); strong-model and screenshot answers are owner requests, not latency.
    public static func logs(purpose: LLMPurpose) -> Bool { purpose == .hint }

    public var logLine: String {
        "hint_timing turn=\(turn) path=\(path) verdict=\(verdict) pause_ms=\(pauseMs) redecode_ms=\(redecodeMs) check_ms=\(checkMs) queue_ms=\(queueMs) first_token_ms=\(firstTokenMs) total_ms=\(totalMs) provider=\(provider) model=\(model) speculative=\(speculative ? 1 : 0)"
    }
}

/// COPILOT-33 R-02: per-stage p50/p90/max from a unified-log export. Uses `hint_timing` lines when present; older logs
/// fall back to `turn_end`, `redecode`, `question_check` and `first_token kind=hint`.
public struct LatencyReport: Equatable, Sendable {
    public enum Source: String, Sendable { case timing, legacy, empty }
    public struct Stats: Equatable, Sendable {
        public var count: Int, p50: Int, p90: Int, max: Int
        public init(count: Int, p50: Int, p90: Int, max: Int) {
            self.count = count; self.p50 = p50; self.p90 = p90; self.max = max
        }
    }

    public static let stages = ["pause_ms", "redecode_ms", "check_ms", "queue_ms", "first_token_ms", "total_ms"]

    public var source: Source = .empty
    public var turns = 0
    public var stats: [String: Stats] = [:]
    public var paths: [String: Int] = [:]
    public var models: [String: Int] = [:]
    public var rateLimits = 0
    /// COPILOT-33 R-10 (AC-08): checks started on the streaming partial, finals that met one, and finals that reused it.
    public var precheckStarts = 0
    public var prechecks = 0
    public var precheckReused = 0
    /// COPILOT-37 R-23: of `precheckReused`, finals one word away from the partial whose `question` verdict was kept.
    public var precheckNear = 0
    /// COPILOT-34 R-06: `turn_glued` lines by reason (`tail|unfinished|window`; none when the line has no reason).
    public var glued: [String: Int] = [:]
    /// COPILOT-34 R-06: `turn_unglued` lines by reason (`new_question|answered|fragments`).
    public var unglued: [String: Int] = [:]
    /// COPILOT-35 R-03: `hint_citation` lines — hints, citation numbers in them, and those absent from the sources.
    public var citationHints = 0
    public var citationsCited = 0
    public var citationsUnsupported = 0
    /// COPILOT-36 R-09: `hint_level` lines — hints per level, and those flagged ⚠ «не из материалов» per level.
    public var levelHints: [String: Int] = [:]
    public var levelFlagged: [String: Int] = [:]

    /// `key=value` pairs after `event ` in a log line; nil if the event is not in the line.
    static func fields(_ line: Substring, event: String) -> [String: String]? {
        guard let r = line.range(of: "] \(event) ") ?? line.range(of: "\(event) ", options: .anchored) else { return nil }
        var out: [String: String] = [:]
        for token in line[r.upperBound...].split(separator: " ") {
            guard let eq = token.firstIndex(of: "=") else { continue }
            out[String(token[..<eq])] = String(token[token.index(after: eq)...])
        }
        return out
    }

    static func stats(_ values: [Int]) -> Stats? {
        guard !values.isEmpty else { return nil }
        let s = values.sorted()
        func rank(_ q: Double) -> Int { s[Swift.max(0, Int((q * Double(s.count)).rounded(.up)) - 1)] }
        return Stats(count: s.count, p50: rank(0.5), p90: rank(0.9), max: s.last!)
    }

    /// Hint-provider 429s (`provider … failed: …`, localized or not); the question check's own 429 is not counted.
    static func isRateLimit(_ line: Substring) -> Bool {
        guard !line.contains("question_check") else { return false }
        return line.contains("(429)") || line.contains("HTTP 429") || line.contains("лимит запросов")
            || line.localizedCaseInsensitiveContains("rate limit")
    }

    public static func parse(_ text: String) -> LatencyReport {
        var r = LatencyReport()
        var timing: [String: [Int]] = [:]
        var legacy: [String: [Int]] = [:]
        var legacyTurns = 0
        for line in text.split(whereSeparator: \.isNewline) {
            if let f = fields(line, event: "hint_timing") {
                r.turns += 1
                for k in stages { if let v = f[k].flatMap(Int.init) { timing[k, default: []].append(v) } }
                r.paths[f["path"] ?? "?", default: 0] += 1
                r.models[f["model"] ?? "?", default: 0] += 1
                continue
            }
            if isRateLimit(line) { r.rateLimits += 1 }
            if let f = fields(line, event: "hint_citation") {
                r.citationHints += 1
                r.citationsCited += f["cited"].flatMap(Int.init) ?? 0
                r.citationsUnsupported += f["unsupported"].flatMap(Int.init) ?? 0
                continue
            }
            if let f = fields(line, event: "hint_level") {
                let level = f["level"] ?? "?"
                r.levelHints[level, default: 0] += 1
                if f["no_materials"] == "1" { r.levelFlagged[level, default: 0] += 1 }
                continue
            }
            if let f = fields(line, event: "turn_glued") { r.glued[f["reason"] ?? "-", default: 0] += 1; continue }
            if let f = fields(line, event: "turn_unglued") { r.unglued[f["reason"] ?? "-", default: 0] += 1; continue }
            if fields(line, event: "precheck_start") != nil { r.precheckStarts += 1; continue }
            if let f = fields(line, event: "precheck") {
                r.prechecks += 1
                if f["reused"] == "1" || f["reused"] == "2" { r.precheckReused += 1 }
                if f["reused"] == "2" { r.precheckNear += 1 }
                continue
            }
            if let f = fields(line, event: "turn_end"), let s = f["speech_end_ms"].flatMap(Int.init), let e = f["fired_ms"].flatMap(Int.init) {
                legacy["pause_ms", default: []].append(e - s)
            } else if let f = fields(line, event: "redecode"), let v = f["decode_ms"].flatMap(Int.init) {
                legacy["redecode_ms", default: []].append(v)
            } else if let f = fields(line, event: "question_check"), f["verdict"] != "auto_after_wait", let v = f["ms"].flatMap(Int.init) {
                legacy["check_ms", default: []].append(v)
            } else if let f = fields(line, event: "first_token"), f["kind"] == "hint", let v = f["ms_from_speech_end"].flatMap(Int.init) {
                legacy["total_ms", default: []].append(v)
                legacyTurns += 1
                r.models[f["provider"] ?? "?", default: 0] += 1
            }
        }
        if r.turns > 0 {
            r.source = .timing
            for (k, v) in timing { r.stats[k] = stats(v) }
        } else if legacyTurns > 0 {
            r.source = .legacy
            r.turns = legacyTurns
            for (k, v) in legacy { r.stats[k] = stats(v) }
        } else {
            r.models = [:]
        }
        return r
    }

    public func render() -> String {
        var lines = ["latency source=\(source.rawValue) turns=\(turns) rate_limits=\(rateLimits)"]
        for k in Self.stages {
            if let s = stats[k] {
                lines.append("\(k): n=\(s.count) p50=\(s.p50) p90=\(s.p90) max=\(s.max)")
            } else {
                lines.append("\(k): n=0")
            }
        }
        if !paths.isEmpty { lines.append("paths: " + paths.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: " ")) }
        if !models.isEmpty {
            let label = source == .legacy ? "providers" : "models"
            lines.append("\(label): " + models.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: " "))
        }
        if precheckStarts > 0 || prechecks > 0 {
            let rate = prechecks > 0 ? Int((Double(precheckReused) * 100 / Double(prechecks)).rounded()) : 0
            let near = precheckNear > 0 ? " near=\(precheckNear)" : ""
            lines.append("precheck: starts=\(precheckStarts) finals=\(prechecks) reused=\(precheckReused) (\(rate)%)\(near)")
        }
        if !glued.isEmpty || !unglued.isEmpty {
            func part(_ d: [String: Int]) -> String { d.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: " ") }
            lines.append("glue: glued=\(glued.values.reduce(0, +)) [\(part(glued))] unglued=\(unglued.values.reduce(0, +)) [\(part(unglued))]")
        }
        if citationHints > 0 {
            lines.append("citations: hints=\(citationHints) cited=\(citationsCited) unsupported=\(citationsUnsupported)")
        }
        if !levelHints.isEmpty {
            let levels = levelHints.keys.sorted().map { "\($0)=\(levelHints[$0] ?? 0) ⚠\(levelFlagged[$0] ?? 0)" }.joined(separator: " ")
            lines.append("levels: \(levels)")
        }
        return lines.joined(separator: "\n")
    }
}
