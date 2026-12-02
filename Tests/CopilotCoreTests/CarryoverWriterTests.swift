import Foundation
import Testing
@testable import CopilotCore

private final class WordEmbedder: TextEmbedder, @unchecked Sendable {
    let identifier = "fake-writer"
    func embed(_ texts: [String]) throws -> [[Float]] {
        texts.map { text in
            var v = [Float](repeating: 0, count: 64)
            for scalar in text.lowercased().unicodeScalars { v[Int(scalar.value) % 64] += 1 }
            return v.normalized()
        }
    }
}

@Suite("CarryoverWriter — COPILOT-20 P-02: R-10, R-11, R-14")
struct CarryoverWriterTests {
    let source = CarryoverWriter.Source(sessionID: "2026-12-02T10-00-00", date: Date(timeIntervalSince1970: 1_796_000_000))
    let answer = "Я вёл миграцию платежей и согласовал график с командой."

    func library() throws -> (ProfileLibrary, ProfileInfo, URL) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("carryover-lib-\(UUID().uuidString)")
        let lib = ProfileLibrary(root: root)
        return (lib, try lib.create(name: "Синтетический"), root)
    }

    func perms(_ url: URL) -> Int {
        ((try? FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions]) as? NSNumber)?.intValue ?? -1
    }

    func bank(_ id: String = "b1", questions: [String] = ["Расскажите о миграции"], answer: String? = nil) -> CarryoverProposal {
        CarryoverProposal(id: id, kind: .bank, exchangeID: 1, fields: .init(questions: questions, answer: answer ?? self.answer))
    }

    func line(_ kind: CarryoverKind, _ text: String) -> CarryoverProposal {
        CarryoverProposal(id: "l", kind: kind, exchangeID: 0, fields: .init(text: text))
    }

    // MARK: cards

    @Test func newCardGetsIdTagStatusAndUnpreparedFlag() throws {
        let (lib, p, root) = try library()
        defer { try? FileManager.default.removeItem(at: root) }
        try lib.writeQuestions([BankCard(id: "q-1", questions: ["Старый вопрос"], answer: "Старый ответ", status: .own)], of: p.id)
        var prop = bank()
        let out = try CarryoverWriter.apply(prop, action: .newCard, to: p.id, source: source, library: lib)
        #expect(out == .cardAdded("q-2"))
        let cards = try QuestionBankParser.load(lib.questionsURL(p.id))
        #expect(cards.count == 2 && cards[0].id == "q-1" && cards[0].answer == "Старый ответ")
        #expect(cards[1] == BankCard(id: "q-2", questions: ["Расскажите о миграции"], answer: answer, tags: [source.tag],
                                     status: .approved, prepared: false))
        #expect(source.tag == "mock:2026-12-01" || source.tag.hasPrefix("mock:2026-"))
        #expect(perms(lib.questionsURL(p.id)) == 0o600)
        // An edited draft is the owner's own answer.
        prop.fields.answer = "Другой ответ владельца, достаточно длинный."
        _ = try CarryoverWriter.apply(prop, action: .newCard, to: p.id, source: source, library: lib)
        #expect(try QuestionBankParser.load(lib.questionsURL(p.id)).last?.status == .own)
    }

    @Test func newCardIntoEmptyAndMissingFile() throws {
        let (lib, p, root) = try library()
        defer { try? FileManager.default.removeItem(at: root) }
        _ = try CarryoverWriter.apply(bank(), action: .newCard, to: p.id, source: source, library: lib)
        #expect(try QuestionBankParser.load(lib.questionsURL(p.id)).map(\.id) == ["q-1"])
        try FileManager.default.removeItem(at: lib.questionsURL(p.id))
        _ = try CarryoverWriter.apply(bank(), action: .newCard, to: p.id, source: source, library: lib)
        #expect(try QuestionBankParser.load(lib.questionsURL(p.id)).count == 1)
    }

    @Test func repeatedAcceptAfterCrashDoesNotDuplicateCard() throws {
        let (lib, p, root) = try library()
        defer { try? FileManager.default.removeItem(at: root) }
        _ = try CarryoverWriter.apply(bank(), action: .newCard, to: p.id, source: source, library: lib)
        let again = try CarryoverWriter.apply(bank(), action: .newCard, to: p.id, source: source, library: lib)
        #expect(again == .unchanged)
        #expect(try QuestionBankParser.load(lib.questionsURL(p.id)).count == 1)
    }

    @Test func mergeAddsPhrasingsAndKeepsAnswer() throws {
        let (lib, p, root) = try library()
        defer { try? FileManager.default.removeItem(at: root) }
        try lib.writeQuestions([BankCard(id: "about", questions: ["Расскажите о себе"], answer: "Мой ответ", tags: ["STAR"], status: .own)], of: p.id)
        var prop = bank(questions: ["Расскажите о себе", "Кто вы и чем занимаетесь?", "  расскажите о себе  "], answer: "Новый ответ, который не должен попасть")
        prop.merge = CarryoverMergeInfo(cardID: "about", score: 0.9, oldAnswer: "Мой ответ", oldStatus: .own)
        let out = try CarryoverWriter.apply(prop, action: .addPhrasings, to: p.id, source: source, library: lib)
        #expect(out == .phrasingsAdded("about"))
        let card = try #require(try QuestionBankParser.load(lib.questionsURL(p.id)).first)
        #expect(card.questions == ["Расскажите о себе", "Кто вы и чем занимаетесь?"])
        #expect(card.answer == "Мой ответ" && card.status == .own)
        #expect(card.tags == ["STAR", source.tag])
        // Second press changes nothing.
        #expect(try CarryoverWriter.apply(prop, action: .addPhrasings, to: p.id, source: source, library: lib) == .unchanged)
    }

    @Test func replaceAnswerIsExplicitAndMarksStatus() throws {
        let (lib, p, root) = try library()
        defer { try? FileManager.default.removeItem(at: root) }
        try lib.writeQuestions([BankCard(id: "about", questions: ["Расскажите о себе"], answer: "Мой ответ", status: .own, prepared: true)], of: p.id)
        var prop = bank(questions: ["Расскажите о себе"])
        prop.merge = CarryoverMergeInfo(cardID: "about", score: 0.9, oldAnswer: "Мой ответ", oldStatus: .own)
        #expect(try CarryoverWriter.apply(prop, action: .replaceAnswer, to: p.id, source: source, library: lib) == .answerReplaced("about"))
        let card = try #require(try QuestionBankParser.load(lib.questionsURL(p.id)).first)
        #expect(card.answer == answer && card.status == .approved && card.prepared && card.tags == [source.tag])
    }

    @Test func mergeIntoCardWithChangedAnswerFailsWithoutWriting() throws {
        // A stale merge decision (another profile's card with the same id, or the owner edited the card) must not write.
        let (lib, p, root) = try library()
        defer { try? FileManager.default.removeItem(at: root) }
        try lib.writeQuestions([BankCard(id: "q-3", questions: ["Другой вопрос"], answer: "Чужой ответ владельца", status: .own)], of: p.id)
        var prop = bank(questions: ["Расскажите о себе"])
        prop.merge = CarryoverMergeInfo(cardID: "q-3", score: 0.9, oldAnswer: "Ответ из другого профиля", oldStatus: .own)
        let before = try Data(contentsOf: lib.questionsURL(p.id))
        for action in [CarryoverApplyAction.replaceAnswer, .addPhrasings] {
            #expect(throws: CarryoverWriter.Failure.cardChanged("q-3")) {
                try CarryoverWriter.apply(prop, action: action, to: p.id, source: source, library: lib)
            }
        }
        #expect(try Data(contentsOf: lib.questionsURL(p.id)) == before)
    }

    @Test func unreadableFactsFileIsNotOverwritten() throws {
        let (lib, p, root) = try library()
        defer { try? FileManager.default.removeItem(at: root) }
        let url = lib.directory(p.id).appendingPathComponent(ProfileDocument.facts.fileName)
        let bytes = Data([0xFF, 0xFE, 0x41, 0x00, 0xC3, 0x28])   // not valid UTF-8
        try bytes.write(to: url)
        #expect(throws: CarryoverWriter.Failure.self) {
            try CarryoverWriter.apply(line(.fact, "Новый факт"), action: .append, to: p.id, source: source, library: lib)
        }
        #expect(try Data(contentsOf: url) == bytes)
    }

    @Test func mergeIntoDeletedCardFailsWithoutWriting() throws {
        let (lib, p, root) = try library()
        defer { try? FileManager.default.removeItem(at: root) }
        let before = try String(contentsOf: lib.questionsURL(p.id), encoding: .utf8)
        var prop = bank()
        prop.merge = CarryoverMergeInfo(cardID: "gone", score: 0.9, oldAnswer: "x", oldStatus: .own)
        #expect(throws: CarryoverWriter.Failure.cardMissing("gone")) {
            try CarryoverWriter.apply(prop, action: .replaceAnswer, to: p.id, source: source, library: lib)
        }
        #expect(try String(contentsOf: lib.questionsURL(p.id), encoding: .utf8) == before)
    }

    @Test func unparsableFileIsNeverOverwritten() throws {
        let (lib, p, root) = try library()
        defer { try? FileManager.default.removeItem(at: root) }
        let broken = "- id: Bad_Id\n  questions: [q]\n  answer: x\n# комментарий владельца\n"
        try broken.write(to: lib.questionsURL(p.id), atomically: true, encoding: .utf8)
        do {
            _ = try CarryoverWriter.apply(bank(), action: .newCard, to: p.id, source: source, library: lib)
            Issue.record("expected failure")
        } catch let failure as CarryoverWriter.Failure {
            guard case .unparsable = failure else { Issue.record("wrong failure \(failure)"); return }
            #expect(!failure.description.isEmpty)
        }
        #expect(try String(contentsOf: lib.questionsURL(p.id), encoding: .utf8) == broken)
    }

    @Test func wrongActionAndEmptyContentAreRefused() throws {
        let (lib, p, root) = try library()
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(throws: CarryoverWriter.Failure.notAllowed) {
            try CarryoverWriter.apply(bank(), action: .replaceAnswer, to: p.id, source: source, library: lib)
        }
        #expect(throws: CarryoverWriter.Failure.nothingToWrite) {
            try CarryoverWriter.apply(bank(answer: "  "), action: .newCard, to: p.id, source: source, library: lib)
        }
        #expect(throws: CarryoverWriter.Failure.nothingToWrite) {
            try CarryoverWriter.apply(line(.fact, "  \n "), action: .append, to: p.id, source: source, library: lib)
        }
    }

    @Test func deletedProfileIsNotRecreated() throws {
        let (lib, p, root) = try library()
        defer { try? FileManager.default.removeItem(at: root) }
        try lib.delete(p.id)
        #expect(throws: (any Error).self) {
            try CarryoverWriter.apply(bank(), action: .newCard, to: p.id, source: source, library: lib)
        }
        #expect(!FileManager.default.fileExists(atPath: lib.directory(p.id).path))
    }

    @Test func writingToAnotherProfileLeavesTheFirstAlone() throws {
        let (lib, a, root) = try library()
        defer { try? FileManager.default.removeItem(at: root) }
        let b = try lib.create(name: "Второй")
        let beforeA = try String(contentsOf: lib.questionsURL(a.id), encoding: .utf8)
        _ = try CarryoverWriter.apply(bank(), action: .newCard, to: b.id, source: source, library: lib)
        #expect(try String(contentsOf: lib.questionsURL(a.id), encoding: .utf8) == beforeA)
        #expect(try QuestionBankParser.load(lib.questionsURL(b.id)).count == 1)
    }

    @Test func writtenCardIsFoundByTheMatcher() throws {
        let (lib, p, root) = try library()
        defer { try? FileManager.default.removeItem(at: root) }
        _ = try CarryoverWriter.apply(bank(questions: ["Расскажите о миграции платежей", "Как вы мигрировали платежи?"]),
                                      action: .newCard, to: p.id, source: source, library: lib)
        let builder = BankIndexBuilder(embedder: WordEmbedder(), cacheDirectory: nil)
        let index = try builder.build(try QuestionBankParser.load(lib.questionsURL(p.id)))
        let match = index.match(try builder.embedQuery("Как вы мигрировали платежи?"), threshold: 0.74)
        #expect(match.matched?.card.answer == answer)
        #expect(match.matched?.card.tags == [source.tag])
    }

    // MARK: facts and style

    @Test func factBlockIsCreatedWithMarkerAndExtendedPerSession() throws {
        let (lib, p, root) = try library()
        defer { try? FileManager.default.removeItem(at: root) }
        try lib.write("# Факты\n- Я живу в городе N\n", .facts, of: p.id)
        #expect(try CarryoverWriter.apply(line(.fact, "Вёл команду из 5 человек"), action: .append, to: p.id, source: source, library: lib) == .lineAdded)
        _ = try CarryoverWriter.apply(line(.fact, "Знаю Swift\nи Kotlin"), action: .append, to: p.id, source: source, library: lib)
        let text = lib.read(.facts, of: p.id)
        let heading = "## Из ИИ-собеседования \(source.dateString) [mock:\(source.sessionID)]"
        #expect(text == "# Факты\n- Я живу в городе N\n\n\(heading)\n- Вёл команду из 5 человек\n- Знаю Swift и Kotlin\n")
        #expect(perms(lib.directory(p.id).appendingPathComponent("stories.md")) == 0o600)
        // Same line again (any case, with the dash) adds nothing.
        #expect(try CarryoverWriter.apply(line(.fact, "- вёл команду из 5 человек"), action: .append, to: p.id, source: source, library: lib) == .unchanged)
        #expect(lib.read(.facts, of: p.id) == text)
    }

    @Test func secondSessionGetsItsOwnBlockAndTextAfterTheBlockIsKept() throws {
        let (lib, p, root) = try library()
        defer { try? FileManager.default.removeItem(at: root) }
        let other = CarryoverWriter.Source(sessionID: "2026-12-05T09-00-00", date: Date(timeIntervalSince1970: 1_796_400_000))
        _ = try CarryoverWriter.apply(line(.fact, "Первый"), action: .append, to: p.id, source: source, library: lib)
        // The owner wrote more under the block by hand.
        try (lib.read(.facts, of: p.id) + "\n## Мои заметки\nтекст владельца\n").write(to: lib.directory(p.id).appendingPathComponent("stories.md"), atomically: true, encoding: .utf8)
        _ = try CarryoverWriter.apply(line(.fact, "Второй"), action: .append, to: p.id, source: source, library: lib)
        _ = try CarryoverWriter.apply(line(.fact, "Третий"), action: .append, to: p.id, source: other, library: lib)
        let text = lib.read(.facts, of: p.id)
        let first = "## Из ИИ-собеседования \(source.dateString) [mock:\(source.sessionID)]\n- Первый\n- Второй\n\n## Мои заметки\nтекст владельца\n"
        #expect(text.contains(first))
        #expect(text.hasSuffix("[mock:\(other.sessionID)]\n- Третий\n"))
        #expect(text.components(separatedBy: "[mock:\(source.sessionID)]").count == 2)
    }

    @Test func styleGoesToInstructionsOnly() throws {
        let (lib, p, root) = try library()
        defer { try? FileManager.default.removeItem(at: root) }
        _ = try CarryoverWriter.apply(line(.style, "Отвечай короче"), action: .append, to: p.id, source: source, library: lib)
        #expect(lib.read(.instructions, of: p.id).hasSuffix("[mock:\(source.sessionID)]\n- Отвечай короче\n"))
        #expect(lib.read(.facts, of: p.id).isEmpty)
        #expect(lib.read(.instructions, of: p.id).hasPrefix("## Из ИИ-собеседования"))
    }

    @Test func appendLineIsPureAndHandlesNoTrailingNewline() {
        let r = CarryoverWriter.appendLine("Строка", to: "без перевода строки", source: source)
        #expect(r.text == "без перевода строки\n\n## Из ИИ-собеседования \(source.dateString) [mock:\(source.sessionID)]\n- Строка\n")
        #expect(CarryoverWriter.appendLine("  ", to: "x", source: source).text == nil)
    }

    // MARK: ProfileLibrary.writeQuestions

    @Test func writeQuestionsUsesTheBankWriterAtomicallyWith600() throws {
        let (lib, p, root) = try library()
        defer { try? FileManager.default.removeItem(at: root) }
        let cards = [BankCard(id: "a", questions: ["Q?"], answer: "Многострочный\nответ", tags: ["mock:2026-12-02"], status: .approved)]
        try lib.writeQuestions(cards, of: p.id)
        #expect(try QuestionBankParser.load(lib.questionsURL(p.id)) == cards)
        #expect(perms(lib.questionsURL(p.id)) == 0o600)
    }
}
