import Foundation
import Testing
@testable import CopilotCore

/// COPILOT-19 R-04, AC-02. Данные синтетические (`profile.example/`).
@Suite struct VocabularyPromptTests {
    private var exampleDir: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("profile.example", isDirectory: true)
    }

    @Test func termsFromExampleProfile() {
        let prompt = VocabularyPrompt.build(directory: exampleDir)
        let parts = prompt.components(separatedBy: ", ")
        #expect(parts.contains("SwiftUI"))
        #expect(parts.contains("GitHub"))
        #expect(parts.contains("Swift"))
        // Служебные слова английских формулировок («Tell me about yourself») не попадают.
        #expect(!parts.map { $0.lowercased() }.contains("tell"))
        #expect(!parts.map { $0.lowercased() }.contains("me"))
        // Без повторов (без учёта регистра).
        #expect(Set(parts.map { $0.lowercased() }).count == parts.count)
    }

    @Test func mostFrequentFirst() {
        let p = VocabularyPrompt.build(texts: ["Нужен Kafka и Redis", "Опыт с Redis", "Redis, Docker и снова Redis"])
        #expect(p.hasPrefix("Redis"))
        #expect(p.contains("Kafka") && p.contains("Docker"))
    }

    @Test func capsAtTwoHundredCharacters() {
        let many = (0..<80).map { "TermNumber\($0)X" }.joined(separator: " ")
        let p = VocabularyPrompt.build(texts: [many])
        #expect(!p.isEmpty)
        #expect(p.count <= VocabularyPrompt.maxCharacters)
    }

    @Test func emptyProfileGivesEmptyPrompt() {
        #expect(VocabularyPrompt.build(profile: Profile(name: "x")) == "")
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent("nope-\(UUID().uuidString)")
        #expect(VocabularyPrompt.build(directory: missing) == "")
    }

    @Test func ordinaryRussianWordsAreNotTerms() {
        #expect(VocabularyPrompt.build(texts: ["Расскажите о себе и о своём опыте"]) == "")
    }
}
