import Foundation
import Testing
@testable import CopilotCore

/// COPILOT-32 R-17, R-18 (AC-09): term bank `terms.md`, session terms, one merged term list, owner terms in `TermDictionary`.
/// Synthetic data only.
@Suite struct TermBankTests {
    private func tempProfile(terms: String?) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("termbank-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try "name: Test\n".write(to: dir.appendingPathComponent("profile.yaml"), atomically: true, encoding: .utf8)
        if let terms { try terms.write(to: dir.appendingPathComponent("terms.md"), atomically: true, encoding: .utf8) }
        return dir
    }

    @Test func termsFileLoadsIntoProfile() throws {
        let dir = try tempProfile(terms: "# Термины\n\nсудочинство — свадочинство, судочинства\n- Kubernetes\n* CQRS\n\n")
        defer { try? FileManager.default.removeItem(at: dir) }
        let profile = ProfileStore.load(from: dir)
        #expect(profile.terms == ["судочинство — свадочинство, судочинства", "Kubernetes", "CQRS"])
    }

    @Test func missingTermsFileGivesEmptyList() throws {
        let dir = try tempProfile(terms: nil)
        defer { try? FileManager.default.removeItem(at: dir) }
        #expect(ProfileStore.load(from: dir).terms.isEmpty)
    }

    @Test func termsIsAProfileDocument() {
        #expect(ProfileDocument.terms.fileName == "terms.md")
        #expect(ProfileDocument.allCases.contains(.terms))
    }

    @Test func parseSplitsSessionFieldAndKeepsVariantLines() {
        #expect(TermBank.parse("Kafka, gRPC; CQRS\nOutbox") == ["Kafka", "gRPC", "CQRS", "Outbox"])
        #expect(TermBank.parse("судочинство — свадочинство, судочинства") == ["судочинство — свадочинство, судочинства"])
        #expect(TermBank.parse("  \n# heading\n- Saga\n") == ["Saga"])
    }

    @Test func headAndVariants() {
        #expect(TermBank.head(of: "судочинство — свадочинство, судочинства") == "судочинство")
        #expect(TermBank.variants(of: "судочинство — свадочинство, судочинства") == ["свадочинство", "судочинства"])
        #expect(TermBank.head(of: "Kubernetes") == "Kubernetes")
        #expect(TermBank.variants(of: "Kubernetes").isEmpty)
    }

    @Test func mergedListPutsProfileThenSessionThenAutoWithoutDuplicates() {
        let merged = RecognitionVocabulary.mergedTerms(profileTerms: ["Saga", "судочинство — свадочинство"],
                                                       sessionTerms: ["Outbox", "saga"],
                                                       autoKeywords: ["Kafka", "SAGA", "судочинство", "outbox", "CQRS"])
        #expect(merged == ["Saga", "судочинство — свадочинство", "Outbox", "Kafka", "CQRS"])
    }

    @Test func keywordsStartWithOwnerTerms() {
        let cards = [BankCard(id: "q-1", questions: ["Что такое Kafka?"], answer: "Kafka — брокер сообщений.")]
        let kw = RecognitionVocabulary.keywords(cards: cards, ownerTerms: ["Outbox", "судочинство — свадочинство"], language: "ru")
        #expect(Array(kw.prefix(2)) == ["Outbox", "судочинство"])
        #expect(kw.contains("Kafka"))
    }

    @Test func whisperPromptIgnoresOwnerTerms() {
        // R-20: the Whisper prompt stays as today until the P-03 measurement.
        let cards = [BankCard(id: "q-1", questions: ["Что такое Kafka?"], answer: "Kafka — брокер.")]
        let before = RecognitionVocabulary.prompt(cards: cards, language: "ru")
        #expect(!before.contains("Outbox"))
    }

    @Test func termDictionaryIncludesOwnerTerms() {
        let profile = Profile(name: "T", resume: "Swift", terms: ["Transactional", "Outbox — аутбокс"])
        let dict = TermDictionary.forProfile(profile, cards: [], sessionTerms: ["Saga", "Choreography"])
        #expect(dict.words.contains("transactional"))
        #expect(dict.words.contains("outbox"))
        #expect(dict.words.contains("saga"))
        #expect(dict.words.contains("choreography"))
        #expect(dict.words.contains("swift"))
        let phrase = "Transactional outbox saga choreography"
        #expect(LanguageGate(setting: .uk).check(phrase, channel: .call) != .keep)
        #expect(LanguageGate(setting: .uk, terms: dict).check(phrase, channel: .call) == .keep)
    }

    @Test func sessionTermsLiveInSessionConfigAndVocabulary() throws {
        var config = SessionConfig()
        config.terms = "Saga, Outbox"
        let data = try JSONEncoder().encode(config)
        #expect(try JSONDecoder().decode(SessionConfig.self, from: data).terms == "Saga, Outbox")
        // Old files without the field still load.
        let old = try JSONDecoder().decode(SessionConfig.self, from: Data(#"{"subject":"Право"}"#.utf8))
        #expect(old.terms.isEmpty)
        #expect(config.defaultsForNext().terms == "Saga, Outbox")

        let vocab = LiveSessionVocabulary()
        vocab.reset(subject: "Право", terms: ["Saga", "Outbox"])
        #expect(vocab.snapshot().terms == ["Saga", "Outbox"])
        vocab.reset(subject: "")
        #expect(vocab.snapshot().terms.isEmpty)
    }

    @Test func exampleProfileHasSyntheticTerms() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let profile = ProfileStore.load(from: root.appendingPathComponent("profile.example"))
        #expect(!profile.terms.isEmpty)
    }
}
