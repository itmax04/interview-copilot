import Foundation
import Testing
@testable import CopilotCore

/// COPILOT-35 P-04 (R-05, R-08, AC-03). Synthetic notes only (no résumé / transcript data).
@Suite struct MaterialTermsTests {
    static let legalNote = """
    # Трудове право

    Кодекс законів про працю України (КЗпП) регулює трудові відносини. Строки за КЗпП рахуються окремо. \
    Цивільний кодекс (ЦК) визначає загальні правила. Тут діє позовна давність. Загальна позовна давність — три роки. \
    Спори про трудове право розглядає суд.

    ## Позовна давність
    """

    static let techNote = """
    # Event sourcing

    Ми використовуємо event sourcing і CQRS для історії змін. Event sourcing дає журнал подій. \
    Кластер працює в Kubernetes, а доступність міряємо за SLA. Політика безпеки спирається на ISO 27001.
    """

    static let job = "Senior Backend Engineer. Потрібні PostgreSQL, gRPC, SLA, CQRS та досвід з ISO 27001."

    private func lower(_ terms: [String]) -> [String] { terms.map { $0.lowercased() } }

    // MARK: extract

    @Test("a legal note gives document names, abbreviations, headings and repeated phrases")
    func legal() {
        let t = MaterialTerms.extract(materials: [Self.legalNote], subject: "", jobDescription: "", language: .uk)
        let l = lower(t)
        #expect(l.contains("кзпп"))
        #expect(l.contains("цк"))
        #expect(l.contains("кодекс законів про працю"))
        #expect(l.contains("цивільний кодекс"))
        #expect(l.contains("трудове право"))
        #expect(l.contains("позовна давність"))
        // The bigram «позовна давність» is not shown twice, once as a heading and once as a phrase.
        #expect(Set(l).count == l.count)
        #expect(t.count <= 20)
    }

    @Test("a tech note plus a job description give technologies, abbreviations, standards and phrases")
    func tech() {
        let t = MaterialTerms.extract(materials: [Self.techNote], subject: "", jobDescription: Self.job, language: .uk)
        let l = lower(t)
        for want in ["cqrs", "sla", "kubernetes", "postgresql", "grpc", "iso 27001", "event sourcing"] {
            #expect(l.contains(want), "missing \(want) in \(t)")
        }
        // «ISO» alone is not a second term next to «ISO 27001».
        #expect(!l.contains("iso"))
        #expect(Set(l).count == l.count)
    }

    @Test("a term from the job description alone is found when the materials are empty (interview)")
    func jobOnly() {
        let t = MaterialTerms.extract(materials: [], subject: "", jobDescription: Self.job, language: .uk)
        #expect(lower(t).contains("postgresql"))
    }

    @Test("empty input gives an empty list")
    func empty() {
        #expect(MaterialTerms.extract(materials: [], subject: "", jobDescription: "", language: .uk).isEmpty)
        #expect(MaterialTerms.extract(materials: ["  \n\n "], subject: "", jobDescription: "", language: .en).isEmpty)
        #expect(MaterialTerms.extract(materials: ["це є що для цього та ще"], subject: "", jobDescription: "", language: .uk).isEmpty)
    }

    @Test("the subject comes first")
    func subjectFirst() {
        let t = MaterialTerms.extract(materials: [Self.legalNote], subject: "Цивільне право та процес", jobDescription: "", language: .uk)
        #expect(t.first == "Цивільне право та процес")
    }

    @Test("owner terms win: they are not repeated, including their spelling variants form")
    func ownerWins() {
        let t = MaterialTerms.extract(materials: [Self.legalNote], subject: "", jobDescription: "", language: .uk,
                                      ownerTerms: ["кзпп — кзпэ, кзпп"])
        let l = lower(t)
        #expect(!l.contains("кзпп"))
        #expect(l.contains("цк"))
    }

    @Test("capped at maxCount, default 20")
    func cap() {
        let many = (0..<60).map { "Tool\($0)X" }.joined(separator: " ")
        #expect(MaterialTerms.extract(materials: [many], subject: "", jobDescription: "", language: .en).count == 20)
        #expect(MaterialTerms.extract(materials: [many], subject: "", jobDescription: "", language: .en, maxCount: 5).count == 5)
        #expect(MaterialTerms.defaultMaxCount == 20)
    }

    @Test("every term is short and clean")
    func shape() {
        let t = MaterialTerms.extract(materials: [Self.legalNote, Self.techNote], subject: "", jobDescription: Self.job, language: .uk)
        for term in t {
            #expect(term.count >= 2 && term.count <= 45)
            #expect(term == term.trimmingCharacters(in: .whitespacesAndNewlines))
            #expect(!term.contains("\n"))
        }
    }

    // MARK: wizard field (pre-fill)

    @Test("an empty field is pre-filled and marked auto")
    func prefillEmpty() {
        let r = SessionTerms.prefill(text: "", isAuto: false, extracted: ["КЗпП", "ЦК"], enabled: true)
        #expect(r.text == "КЗпП, ЦК" && r.isAuto)
    }

    @Test("a field the owner typed is never overwritten")
    func prefillKeepsOwner() {
        let r = SessionTerms.prefill(text: "CQRS", isAuto: false, extracted: ["КЗпП"], enabled: true)
        #expect(r.text == "CQRS" && !r.isAuto)
    }

    @Test("an auto field follows a profile change; an empty extraction clears it")
    func prefillFollowsProfile() {
        let a = SessionTerms.prefill(text: "КЗпП, ЦК", isAuto: true, extracted: ["Kubernetes"], enabled: true)
        #expect(a.text == "Kubernetes" && a.isAuto)
        let b = SessionTerms.prefill(text: "КЗпП, ЦК", isAuto: true, extracted: [], enabled: true)
        #expect(b.text == "" && !b.isAuto)
    }

    @Test("flag off: the field stays as it is")
    func prefillOff() {
        let r = SessionTerms.prefill(text: "", isAuto: false, extracted: ["КЗпП"], enabled: false)
        #expect(r.text == "" && !r.isAuto)
        let kept = SessionTerms.prefill(text: "x", isAuto: true, extracted: ["КЗпП"], enabled: false)
        #expect(kept.text == "x")
    }

    // MARK: runtime fallback

    @Test("owner text wins at runtime; no auto terms are counted")
    func runtimeOwner() {
        let r = SessionTerms.runtime(text: "CQRS, SLA", isAuto: false, extracted: ["КЗпП"], enabled: true)
        #expect(r.terms == ["CQRS", "SLA"] && r.auto == 0)
    }

    @Test("an empty field falls back to the extracted terms (session started from the menu)")
    func runtimeFallback() {
        let r = SessionTerms.runtime(text: "  ", isAuto: false, extracted: ["КЗпП", "ЦК"], enabled: true)
        #expect(r.terms == ["КЗпП", "ЦК"] && r.auto == 2)
    }

    @Test("terms the wizard pre-filled count as auto")
    func runtimePrefilled() {
        let r = SessionTerms.runtime(text: "КЗпП, ЦК", isAuto: true, extracted: [], enabled: true)
        #expect(r.terms == ["КЗпП", "ЦК"] && r.auto == 2)
    }

    @Test("flag off == old behaviour: only what is typed")
    func runtimeOff() {
        #expect(SessionTerms.runtime(text: "", isAuto: false, extracted: ["КЗпП"], enabled: false).terms.isEmpty)
        let typed = SessionTerms.runtime(text: "CQRS", isAuto: false, extracted: ["КЗпП"], enabled: false)
        #expect(typed.terms == ["CQRS"] && typed.auto == 0)
    }

    @Test("the log line carries a count only, never the terms")
    func logLine() {
        #expect(SessionTerms.logLine(auto: 7) == "session_terms auto=7")
        #expect(SessionTerms.logLine(auto: 0) == "session_terms auto=0")
    }

    // MARK: flag and config

    @Test("autoSessionTerms is on by default, survives a round trip, and old files get the default")
    func flag() throws {
        #expect(AppSettings().autoSessionTerms)
        var s = AppSettings(); s.autoSessionTerms = false
        let back = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(s))
        #expect(!back.autoSessionTerms)
        let old = try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8))
        #expect(old.autoSessionTerms)
    }

    @Test("auto terms are not carried into the next session; owner terms are")
    func configCarry() throws {
        var c = SessionConfig()
        c.terms = "КЗпП, ЦК"; c.termsAuto = true
        let next = c.defaultsForNext()
        #expect(next.terms == "" && !next.termsAuto)
        c.termsAuto = false
        #expect(c.defaultsForNext().terms == "КЗпП, ЦК")
        let back = try JSONDecoder().decode(SessionConfig.self, from: JSONEncoder().encode(c))
        #expect(back.terms == "КЗпП, ЦК" && !back.termsAuto)
        let old = try JSONDecoder().decode(SessionConfig.self, from: Data("{}".utf8))
        #expect(!old.termsAuto)
    }
}
