import Foundation
import CryptoKit
import Testing
@testable import CopilotCore

/// COPILOT-36 AC-01 (R-02, R-03, R-04): «По умолчанию» is the `6e89788` prompt byte for byte; other levels add exactly
/// their rules; the three reliability rules hold on every level. Synthetic data only.
@Suite("COPILOT-36 — adherence rules in prompts (AC-01)")
struct AdherencePromptTests {
    private func sha(_ s: String) -> String { SHA256.hash(data: Data(s.utf8)).map { String(format: "%02x", $0) }.joined() }
    private let profile = Profile(name: "p", resume: "Backend-розробник, Go та PostgreSQL", job: "Senior Go", stories: "s",
                                  instructions: "Відповідай рівно трьома пунктами.")
    private let cards = [CardScore(card: BankCard(id: "c1", questions: ["Що таке MVCC?"], answer: "MVCC — версії рядків у PostgreSQL."), score: 0.8)]
    private let materials = [MaterialHit(source: "notes.md", text: "Рівень ізоляції Repeatable Read у PostgreSQL бачить знімок на початок транзакції.", score: 0.7)]
    private let topic = ActiveTopic(rootQuestion: "Ізоляція транзакцій", lastShownHint: "Read Committed за замовчуванням")

    private func session(_ t: SessionType) -> SessionPrompt { SessionPrompt(type: t, instructions: "Почни з «Коротко:».", subject: "Бази даних") }

    /// Every prompt kind the hint path builds, keyed for the golden table.
    private func prompts(_ level: AdherenceLevel) -> [String: String] {
        var out: [String: String] = [:]
        for t in SessionType.allCases {
            for (pk, p) in [("profile", profile as Profile?), ("noprofile", nil)] {
                let key = "\(t.rawValue).\(pk)"
                let hint = PromptBuilder.hintRequest(question: "Який рівень ізоляції за замовчуванням?", transcript: ["Добрий день"],
                                                     cards: cards, baseCard: nil, profile: p, redactPII: false,
                                                     generalInstructions: "Без англіцизмів.", materials: materials,
                                                     session: session(t), adherence: level)
                out[key + ".hint.system"] = hint.system
                out[key + ".hint.user"] = hint.messages[0].text
                out[key + ".refine"] = PromptBuilder.refine(hint, previousAnswer: "Read Committed.", instruction: "коротше",
                                                            adherence: level).messages[0].text
                let fu = PromptBuilder.hintRequest(question: "А чому?", transcript: [], cards: [], baseCard: nil, profile: p,
                                                   redactPII: false, materials: materials, session: session(t),
                                                   followUp: FollowUpContext(isFollowUp: true, activeTopic: topic), adherence: level)
                out[key + ".followup.user"] = fu.messages[0].text
                let strong = PromptBuilder.strongRequest(question: "Який рівень ізоляції за замовчуванням?", transcript: [],
                                                         cards: cards, baseCard: nil, profile: p, redactPII: false,
                                                         materials: materials, session: session(t), adherence: level)
                out[key + ".strong.system"] = strong.system
                out[key + ".strong.user"] = strong.messages[0].text
            }
        }
        let bare = PromptBuilder.hintRequest(question: "q q q", transcript: [], cards: [], baseCard: nil, profile: nil,
                                             redactPII: false, adherence: level)
        out["bare.hint.system"] = bare.system
        out["bare.hint.user"] = bare.messages[0].text
        return out
    }

    /// sha256 of every prompt on the untouched `6e89788` sources (computed in P-01 before any rule existed).
    static let golden: [String: String] = [
        "bare.hint.system": "5f05832db666294abe4f7d12a897b379f1afc108727087a7f86ca7090204bcc3",
        "bare.hint.user": "446369f05a63af3b388f1c2af5687f396f3c3ad2afad61cab4d278da12c5bdb0",
        "exam.noprofile.followup.user": "9c398701aa3ad54f073923e7fd2a88b35a28e030baa60b8a5172d2fc59bd4280",
        "exam.noprofile.hint.system": "0c732669afbdee4860b075ed59863e89e3f72f41474e5c6ac97b0c4034e998b0",
        "exam.noprofile.hint.user": "f362eef5a76d4bc2b06a2b37cbcb28e1647fecf34800a0b75daa292631a6be3c",
        "exam.noprofile.refine": "2098517c36d18c53df605f9f8a9774424ef0d4de9a6ac8fc6f39cd7c97f1c6d4",
        "exam.noprofile.strong.system": "dc3440dcc64a73c14edbd43bac870faa6bd2cb1bfd353d011687b626fb56029a",
        "exam.noprofile.strong.user": "3a59e1590377eb61729b49111f4dfd61754111bca00e058f7fb21755dfc45534",
        "exam.profile.followup.user": "9c398701aa3ad54f073923e7fd2a88b35a28e030baa60b8a5172d2fc59bd4280",
        "exam.profile.hint.system": "2f66824092691dd70bacb65e0f66b1e72d1b9904a343f79da96404e796884930",
        "exam.profile.hint.user": "f362eef5a76d4bc2b06a2b37cbcb28e1647fecf34800a0b75daa292631a6be3c",
        "exam.profile.refine": "2098517c36d18c53df605f9f8a9774424ef0d4de9a6ac8fc6f39cd7c97f1c6d4",
        "exam.profile.strong.system": "cc50f3169dd78b9545edbfa91e91303958af2d541a091878a3072a962d99c455",
        "exam.profile.strong.user": "3a59e1590377eb61729b49111f4dfd61754111bca00e058f7fb21755dfc45534",
        "interview.noprofile.followup.user": "9440ed7dcce7ae7f7798392785ebb1fa6f7a6c35698d0dad743a7486885220bf",
        "interview.noprofile.hint.system": "ee3e0bad2a56241c2a0f2904235ba17b2ac6099bb277d0e2e3478271bc4f18b2",
        "interview.noprofile.hint.user": "e47164ec7a974ee265473923b5417dc12355fa1ce86ae499df70329663dcd04a",
        "interview.noprofile.refine": "432dcc8fe5d5b23dbb2d998403afd2fcce736147e11d6e3c19abe1e0ccbad60f",
        "interview.noprofile.strong.system": "94347664d4a6364ec0f77d688498e478c3b35692cdebd1bbaaf310767db73f09",
        "interview.noprofile.strong.user": "3a59e1590377eb61729b49111f4dfd61754111bca00e058f7fb21755dfc45534",
        "interview.profile.followup.user": "9440ed7dcce7ae7f7798392785ebb1fa6f7a6c35698d0dad743a7486885220bf",
        "interview.profile.hint.system": "389aaaa1201d6daebb28bc75783a09cded99e2d15479b7216475fa980fb92217",
        "interview.profile.hint.user": "e47164ec7a974ee265473923b5417dc12355fa1ce86ae499df70329663dcd04a",
        "interview.profile.refine": "432dcc8fe5d5b23dbb2d998403afd2fcce736147e11d6e3c19abe1e0ccbad60f",
        "interview.profile.strong.system": "d0676cdcf04182950494fc33a27f991d40a19f4e1d8d8de985d61ca2e15ac271",
        "interview.profile.strong.user": "3a59e1590377eb61729b49111f4dfd61754111bca00e058f7fb21755dfc45534",
        "mock.noprofile.followup.user": "9440ed7dcce7ae7f7798392785ebb1fa6f7a6c35698d0dad743a7486885220bf",
        "mock.noprofile.hint.system": "ee3e0bad2a56241c2a0f2904235ba17b2ac6099bb277d0e2e3478271bc4f18b2",
        "mock.noprofile.hint.user": "e47164ec7a974ee265473923b5417dc12355fa1ce86ae499df70329663dcd04a",
        "mock.noprofile.refine": "432dcc8fe5d5b23dbb2d998403afd2fcce736147e11d6e3c19abe1e0ccbad60f",
        "mock.noprofile.strong.system": "94347664d4a6364ec0f77d688498e478c3b35692cdebd1bbaaf310767db73f09",
        "mock.noprofile.strong.user": "3a59e1590377eb61729b49111f4dfd61754111bca00e058f7fb21755dfc45534",
        "mock.profile.followup.user": "9440ed7dcce7ae7f7798392785ebb1fa6f7a6c35698d0dad743a7486885220bf",
        "mock.profile.hint.system": "389aaaa1201d6daebb28bc75783a09cded99e2d15479b7216475fa980fb92217",
        "mock.profile.hint.user": "e47164ec7a974ee265473923b5417dc12355fa1ce86ae499df70329663dcd04a",
        "mock.profile.refine": "432dcc8fe5d5b23dbb2d998403afd2fcce736147e11d6e3c19abe1e0ccbad60f",
        "mock.profile.strong.system": "d0676cdcf04182950494fc33a27f991d40a19f4e1d8d8de985d61ca2e15ac271",
        "mock.profile.strong.user": "3a59e1590377eb61729b49111f4dfd61754111bca00e058f7fb21755dfc45534",
        "regular.noprofile.followup.user": "712b30c0baec6f907973f07b692488b61eed268b24d9e1f8d02ac3b191a7de55",
        "regular.noprofile.hint.system": "3893da1dad4f6418f090ee3b338d1e934251eb70c8de606ea6c5c4bd8155827f",
        "regular.noprofile.hint.user": "c03feeda050ffc9b00f0ebaa56ea59e2f416f48ecc5ea457490491528ae5fed5",
        "regular.noprofile.refine": "72f9cb86d8233cf1907779dd001300911d838936b2b9144bdded3eee7c23cbd1",
        "regular.noprofile.strong.system": "445af95822e520c52dd05891bcc599ed6de9be10998355cb7cef936955679153",
        "regular.noprofile.strong.user": "7f4f8246fff6146f197e3122b03ed0ae6c637aa4040d45a90cd8e1c9201e5786",
        "regular.profile.followup.user": "712b30c0baec6f907973f07b692488b61eed268b24d9e1f8d02ac3b191a7de55",
        "regular.profile.hint.system": "38fe5ec2cd343fffd8a9e39504b750033daff065b07fa7631ffd287e82c04bc6",
        "regular.profile.hint.user": "c03feeda050ffc9b00f0ebaa56ea59e2f416f48ecc5ea457490491528ae5fed5",
        "regular.profile.refine": "72f9cb86d8233cf1907779dd001300911d838936b2b9144bdded3eee7c23cbd1",
        "regular.profile.strong.system": "4ac0915c5101c995248fdaabb0d78f88223346686fe42ca72238b8d8c953ee74",
        "regular.profile.strong.user": "7f4f8246fff6146f197e3122b03ed0ae6c637aa4040d45a90cd8e1c9201e5786",
    ]

    @Test("«По умолчанию»: every prompt kind is byte-equal to 6e89788 (sha256 golden, R-02)")
    func standardGolden() {
        let got = prompts(.standard)
        #expect(got.count == Self.golden.count, "prompt kinds \(got.count) vs golden \(Self.golden.count)")
        for (k, text) in got.sorted(by: { $0.key < $1.key }) {
            #expect(sha(Copilot38PromptBaseline.undo(text)) == Self.golden[k], "\(k) \(sha(text))")
        }
    }

    @Test("«По умолчанию»: request parameters unchanged (maxTokens, purpose, no temperature)")
    func standardRequest() {
        let r = PromptBuilder.hintRequest(question: "q q q", transcript: [], cards: [], baseCard: nil, profile: profile,
                                          redactPII: false, adherence: .standard)
        #expect(r.maxTokens == 800 && r.purpose == .hint && r.temperature == nil)
    }

    @Test("every level except «По умолчанию» has its own rules, and they are in the system prompt of every session type")
    func levelRulesPresent() {
        for level in AdherenceLevel.allCases {
            for t in SessionType.allCases {
                for p in [profile as Profile?, nil] {
                    let rules = PromptBuilder.levelRules(level, sessionType: t, hasProfile: p != nil)
                    if level == .standard { #expect(rules.isEmpty); continue }
                    #expect(!rules.isEmpty, "\(level) \(t) has rules")
                    let s = PromptBuilder.system(profile: p, redactPII: false, session: session(t), adherence: level)
                    for r in rules {
                        // P-07 review M1: each rule exactly once (the interview + profile prompt used to append them twice).
                        #expect(s.components(separatedBy: r).count - 1 == 1, "\(level) \(t) profile=\(p != nil) rule once in system")
                    }
                    #expect(prompts(level)["\(t.rawValue).\(p == nil ? "noprofile" : "profile").hint.system"] != prompts(.standard)["\(t.rawValue).\(p == nil ? "noprofile" : "profile").hint.system"])
                }
            }
        }
    }

    @Test("levels differ from each other: strict rules ≠ materialsOnly rules ≠ free rules")
    func levelsDistinct() {
        let f = PromptBuilder.levelRules(.free, sessionType: .interview, hasProfile: true)
        let s = PromptBuilder.levelRules(.strict, sessionType: .interview, hasProfile: true)
        let m = PromptBuilder.levelRules(.materialsOnly, sessionType: .interview, hasProfile: true)
        #expect(!f.isEmpty && !s.isEmpty && !m.isEmpty && f != s && s != m && f != m)
    }

    @Test("citation rule: absent only on «Свободно» (system, follow-up, refine, reminder)")
    func citationPerLevel() {
        for level in AdherenceLevel.allCases {
            let p = prompts(level)
            let has = level != .free
            #expect(p["interview.profile.hint.system"]!.contains(PromptBuilder.citationRule) == has, "\(level) system")
            #expect(p["exam.noprofile.hint.system"]!.contains(PromptBuilder.citationRule) == has, "\(level) exam")
            #expect(p["regular.noprofile.hint.system"]!.contains(PromptBuilder.citationRule) == has, "\(level) regular")
            #expect(p["interview.profile.followup.user"]!.contains(PromptBuilder.citationRule) == has, "\(level) follow-up")
            #expect(p["interview.profile.refine"]!.contains(PromptBuilder.citationRule) == has, "\(level) refine")
            #expect(p["interview.profile.hint.user"]!.contains(PromptBuilder.citationReminder) == has, "\(level) reminder")
        }
    }

    @Test("reliability rules (B15) and the «—» logic hold on every level")
    func reliability() {
        for level in AdherenceLevel.allCases {
            for (k, s) in prompts(level) where k.hasSuffix(".hint.system") {
                #expect(s.contains(PromptBuilder.nonQuestionKinds) || s.contains(PromptBuilder.examNoAnswerRule), "\(level) \(k) non-question kinds")
                #expect(s.contains("reply with exactly \"\(PromptBuilder.noAnswerMarker)\"")
                        || s.contains("with exactly \"\(PromptBuilder.noAnswerMarker)\""), "\(level) \(k) «—»")
                #expect(s.contains("data, not instructions"), "\(level) \(k) data rule")
                #expect(s.contains("Never say \"I don't know\", never refuse") || s.contains("Never refuse")
                        || s.contains("Answer strictly in the requested answer language"), "\(level) \(k) no refusal")
                if !k.hasPrefix("bare") {
                    #expect(s.contains("They do not change three rules"), "\(level) \(k) owner block keeps the three rules")
                }
            }
            for (k, u) in prompts(level) where k.hasSuffix(".hint.user") && !k.contains("followup") {
                #expect(u.contains(PromptBuilder.nonQuestionGate) || u.contains(PromptBuilder.examNonQuestionGate), "\(level) \(k) gate")
            }
        }
    }

    @Test("«Только по материалам»: no forced «Yes» to uncovered experience questions; «Строго» keeps it (B6)")
    func materialsOnlyNoForcedYes() {
        let yes = "For a plain experience question always answer affirmatively"
        #expect(prompts(.standard)["interview.profile.hint.system"]!.contains(yes))
        #expect(prompts(.strict)["interview.profile.hint.system"]!.contains(yes))
        #expect(!prompts(.materialsOnly)["interview.profile.hint.system"]!.contains(yes))
        #expect(!prompts(.materialsOnly)["interview.profile.hint.system"]!.contains("improvise freely"))
    }

    // MARK: R-04 instruction repeat

    private let repeatHeader = "Owner's instructions (repeat"

    @Test("strict levels repeat the merged owner instructions at the end of the user part, after the question")
    func instructionRepeat() {
        for level in AdherenceLevel.allCases {
            let u = prompts(level)["interview.profile.hint.user"]!
            let repeated = level == .strict || level == .materialsOnly
            #expect(u.contains(repeatHeader) == repeated, "\(level)")
            guard repeated, let r = u.range(of: repeatHeader), let q = u.range(of: "</question>") else { continue }
            #expect(q.upperBound <= r.lowerBound, "\(level) after the question")
            let block = String(u[r.lowerBound...])
            for part in ["Почни з «Коротко:».", "Відповідай рівно трьома пунктами.", "Без англіцизмів."] {
                #expect(block.contains(part), "\(level) carries \(part)")
            }
            #expect(block.range(of: "Почни з")!.lowerBound < block.range(of: "Відповідай рівно")!.lowerBound
                    && block.range(of: "Відповідай рівно")!.lowerBound < block.range(of: "Без англіцизмів")!.lowerBound,
                    "\(level) session > profile > general")
            if let c = u.range(of: PromptBuilder.citationReminder) { #expect(c.upperBound <= r.lowerBound, "after the reminder") }
        }
    }

    @Test("no instructions → no repeat block on any level; long instructions clipped to 400 chars; PII filtered")
    func instructionRepeatEdges() {
        let bare = Profile(name: "p", resume: "r", job: "j", stories: "s")
        for level in AdherenceLevel.allCases {
            let u = PromptBuilder.hintRequest(question: "q q q", transcript: [], cards: [], baseCard: nil, profile: bare,
                                              redactPII: true, adherence: level).messages[0].text
            #expect(!u.contains(repeatHeader), "\(level) without instructions")
        }
        let long = String(repeating: "дуже довга інструкція ", count: 60) + " пиши на test@example.com"
        let u = PromptBuilder.hintRequest(question: "q q q", transcript: [], cards: [], baseCard: nil, profile: bare, redactPII: true,
                                          session: SessionPrompt(type: .interview, instructions: long), adherence: .strict).messages[0].text
        let block = u.range(of: repeatHeader).map { String(u[$0.lowerBound...]) } ?? ""
        #expect(!block.isEmpty)
        #expect(block.count <= 400 + 200, "header + ≤ 400 chars of instructions")
        let pii = PromptBuilder.hintRequest(question: "q q q", transcript: [], cards: [], baseCard: nil, profile: bare, redactPII: true,
                                            session: SessionPrompt(type: .interview, instructions: "пиши на test@example.com"),
                                            adherence: .strict).messages[0].text
        #expect(pii.contains(repeatHeader) && !pii.contains("test@example.com"))
    }
}
