import Foundation
import Testing
@testable import CopilotCore

/// Вектор по набору символов: одинаковый текст — сходство 1, разный — заметно меньше. Данные синтетические.
private final class FakeEmbedder: TextEmbedder, @unchecked Sendable {
    let identifier = "fake-carryover"
    func embed(_ texts: [String]) throws -> [[Float]] {
        texts.map { text in
            var v = [Float](repeating: 0, count: 64)
            for (i, scalar) in text.lowercased().unicodeScalars.enumerated() { v[Int(scalar.value) % 64] += 1; v[(i * 7) % 64] += 0.2 }
            return v.normalized()
        }
    }
}

private final class FailingEmbedder: TextEmbedder, @unchecked Sendable {
    let identifier = "failing"
    func embed(_ texts: [String]) throws -> [[Float]] { throw CocoaError(.fileReadUnknown) }
}

func carryoverRecord(type: SessionType = .mock, status: SessionReview.Status = .done, count: Int = 3,
                     better: (Int) -> String = { "Лучше сказать \($0)" }) -> SessionRecord {
    var r = SessionRecord(id: "2026-12-02T10-00-00", startedAt: Date(timeIntervalSince1970: 1_800_000_000), source: nil)
    var config = SessionConfig()
    config.type = type
    r.config = config
    var review = SessionReview()
    review.status = status
    review.updatedAt = r.startedAt     // iso8601 drops fractions: fixed dates keep round-trips exact
    for i in 1...max(count, 1) where count > 0 {
        r.exchanges.append(SessionExchange(id: i, question: "Вопрос \(i)?", answer: ["Ответ \(i)"], askedAt: r.startedAt))
        review.comments.append(ReviewComment(exchangeID: i, good: "g", missing: "m", better: better(i)))
    }
    r.review = review
    return r
}

@Suite("Carryover — COPILOT-20 P-02: selection, merge, state machine, record")
struct CarryoverTests {
    // MARK: availability and selection (R-01, R-04, Q4)

    @Test func availabilityOnlyForFinishedMockReview() {
        #expect(CarryoverSelection.isAvailable(carryoverRecord()))
        #expect(!CarryoverSelection.isAvailable(carryoverRecord(type: .interview)))
        #expect(!CarryoverSelection.isAvailable(carryoverRecord(status: .running(done: 1, total: 3))))
        #expect(!CarryoverSelection.isAvailable(carryoverRecord(status: .failed("x"))))
        var noReview = carryoverRecord()
        noReview.review = nil
        #expect(!CarryoverSelection.isAvailable(noReview))
        var noConfig = carryoverRecord()
        noConfig.config = nil
        #expect(!CarryoverSelection.isAvailable(noConfig))
        // Done review, but no exchange has a comment.
        var noComments = carryoverRecord()
        noComments.review?.comments = []
        #expect(!CarryoverSelection.isAvailable(noComments))
    }

    @Test func candidatesKeepSessionOrderAndSkipEmpty() {
        var r = carryoverRecord(count: 5) { $0 == 2 ? "  " : "Лучше \($0)" }
        r.exchanges[3].answer = []            // no spoken answer → not reviewable
        #expect(CarryoverSelection.candidates(r).map(\.id) == [1, 3, 5])
    }

    @Test func candidatesAreCappedAtTen() {
        let r = carryoverRecord(count: 14)
        let picked = CarryoverSelection.candidates(r)
        #expect(picked.map(\.id) == Array(1...10))
    }

    @Test func batchesHoldAtMostSix() {
        let r = carryoverRecord(count: 10)
        let batches = CarryoverSelection.batches(CarryoverSelection.candidates(r))
        #expect(batches.map(\.count) == [6, 4])
        #expect(CarryoverSelection.batches([]).isEmpty)
    }

    @Test func defaultTarget() {
        #expect(CarryoverSelection.defaultTarget(sessionProfileID: "a", existing: ["a", "b"], active: "b") == "a")
        #expect(CarryoverSelection.defaultTarget(sessionProfileID: "gone", existing: ["a", "b"], active: "b") == "b")
        #expect(CarryoverSelection.defaultTarget(sessionProfileID: nil, existing: ["a"], active: "zzz") == nil)
    }

    // MARK: rules (R-05)

    @Test func placeholdersInBothLanguagesAndLength() {
        #expect(CarryoverRules.hasPlaceholder("Сократил время на [цифра]%"))
        #expect(CarryoverRules.hasPlaceholder("Reduced it by [Number] percent"))
        #expect(!CarryoverRules.hasPlaceholder("Сократил время на 30%"))
        let ok = CarryoverProposal.Fields(questions: ["Q?"], answer: String(repeating: "а", count: 40))
        #expect(!CarryoverRules.needsEdit(kind: .bank, fields: ok))
        #expect(CarryoverRules.needsEdit(kind: .bank, fields: .init(questions: ["Q?"], answer: "коротко")))
        #expect(CarryoverRules.needsEdit(kind: .bank, fields: .init(questions: ["Q?"], answer: String(repeating: "а", count: 1_201))))
        #expect(CarryoverRules.needsEdit(kind: .bank, fields: .init(questions: ["Q [пример]?"], answer: ok.answer)))
        #expect(CarryoverRules.needsEdit(kind: .fact, fields: .init(text: "Вёл [результат]")))
        #expect(!CarryoverRules.needsEdit(kind: .style, fields: .init(text: "Отвечай короче")))
    }

    // MARK: merge decision (R-06)

    @Test func infoFromMatchAtThreshold() {
        let card = BankCard(id: "a", questions: ["Q"], answer: "Старый ответ", status: .own)
        let hit = BankMatch(matched: CardScore(card: card, score: 0.8), top: [CardScore(card: card, score: 0.8)])
        #expect(CarryoverMerge.info(for: hit) == CarryoverMergeInfo(cardID: "a", score: 0.8, oldAnswer: "Старый ответ", oldStatus: .own))
        #expect(CarryoverMerge.info(for: BankMatch(matched: nil, top: [CardScore(card: card, score: 0.5)])) == nil)
    }

    @Test func duplicateIndexesUseThresholdAndKeepFirst() {
        let a: [Float] = [1, 0], same: [Float] = [1, 0], other: [Float] = [0, 1]
        #expect(CarryoverMerge.duplicateIndexes([a, other, same], threshold: 0.74) == [2])
        #expect(CarryoverMerge.duplicateIndexes([a, other], threshold: 0.74).isEmpty)
    }

    func bankProposal(_ id: String, _ question: String) -> CarryoverProposal {
        CarryoverProposal(id: id, kind: .bank, exchangeID: 1,
                          fields: .init(questions: [question], answer: String(repeating: "а", count: 40)))
    }

    @Test func resolveFindsExistingCardAndInBatchDuplicates() {
        let cards = [
            BankCard(id: "about", questions: ["Расскажите о себе"], answer: "Старый ответ о себе", status: .own),
            BankCard(id: "no-answer", questions: ["Вопрос без ответа"], answer: ""),
        ]
        let proposals = [bankProposal("b1", "Расскажите о себе"), bankProposal("b2", "Расскажите о себе"),
                         bankProposal("b3", "Совсем другая тема: kubernetes и оркестрация")]
        let builder = BankIndexBuilder(embedder: FakeEmbedder(), cacheDirectory: nil)
        let res = CarryoverMerge.resolve(proposals, cards: cards, builder: builder, threshold: 0.9)
        #expect(!res.unavailable)
        #expect(res.merges["b1"]?.cardID == "about")
        #expect(res.merges["b1"]?.oldAnswer == "Старый ответ о себе")
        #expect(res.duplicates == ["b2"])
        #expect(res.merges["b2"] == nil && res.merges["b3"] == nil)
    }

    @Test func resolveWithoutEmbedderIsAllNewWithNotice() {
        let res = CarryoverMerge.resolve([bankProposal("b1", "Q")], cards: [], builder: nil, threshold: 0.74)
        #expect(res.unavailable && res.merges.isEmpty && res.duplicates.isEmpty)
        let failing = BankIndexBuilder(embedder: FailingEmbedder(), cacheDirectory: nil)
        let res2 = CarryoverMerge.resolve([bankProposal("b1", "Q")], cards: [BankCard(id: "a", questions: ["Q"], answer: "x")],
                                          builder: failing, threshold: 0.74)
        #expect(res2.unavailable && res2.merges.isEmpty)
    }

    @Test func resolveIgnoresDecidedProposals() {
        var accepted = bankProposal("b1", "Расскажите о себе")
        accepted.state = .accepted
        let cards = [BankCard(id: "about", questions: ["Расскажите о себе"], answer: "Ответ", status: .own)]
        let res = CarryoverMerge.resolve([accepted], cards: cards,
                                         builder: BankIndexBuilder(embedder: FakeEmbedder(), cacheDirectory: nil), threshold: 0.9)
        #expect(res.merges.isEmpty && res.duplicates.isEmpty)
    }

    // MARK: state machine (R-09, R-10)

    func carryover() -> SessionCarryover {
        var c = SessionCarryover()
        c.updatedAt = Date(timeIntervalSince1970: 1_800_000_000)
        c.proposals = [
            CarryoverProposal(id: "s1", kind: .style, exchangeID: 0, fields: .init(text: "Отвечай короче")),
            CarryoverProposal(id: "b1", kind: .bank, exchangeID: 1,
                              fields: .init(questions: ["Q1?"], answer: String(repeating: "а", count: 40))),
            CarryoverProposal(id: "f1", kind: .fact, exchangeID: 2, fields: .init(text: "Работал в команде из 5 человек")),
            CarryoverProposal(id: "b2", kind: .bank, exchangeID: 3,
                              fields: .init(questions: ["Q2?"], answer: "Сократил время на [цифра]%, это было важно")),
        ]
        return c
    }

    @Test func orderIsBankFactsStyle() {
        #expect(carryover().ordered.map(\.id) == ["b1", "b2", "f1", "s1"])
    }

    @Test func acceptIsPerItemAndBlockedByPlaceholder() {
        var c = carryover()
        #expect(c.proposal("b2")?.needsEdit == true)
        #expect(!c.canAccept("b2", action: .newCard))
        let r1 = c.markAccepted("b2", action: .newCard, profileID: "p")
        #expect(!r1)
        #expect(c.proposal("b2")?.state == .pending)
        // After the owner removes the placeholder, the guard opens and the text counts as edited.
        let r2 = c.edit("b2", fields: .init(questions: ["Q2?"], answer: "Сократил время на 30%, это было важно"))
        #expect(r2)
        #expect(c.proposal("b2")?.needsEdit == false && c.proposal("b2")?.isEdited == true)
        #expect(c.canAccept("b2", action: .newCard))
        let r3 = c.markAccepted("b2", action: .newCard, profileID: "p1")
        #expect(r3)
        #expect(c.proposal("b2")?.state == .accepted && c.proposal("b2")?.appliedProfileID == "p1")
        // Nothing else changed.
        #expect(c.proposals.filter { $0.state == .accepted }.map(\.id) == ["b2"])
        // An accepted item is final: no second accept, no edit, no reject, no restore.
        let r4 = c.markAccepted("b2", action: .newCard, profileID: "p2")
        #expect(!r4)
        let r5 = c.edit("b2", fields: .init())
        let r6 = c.reject("b2")
        let r7 = c.restore("b2")
        #expect(!r5 && !r6 && !r7)
        #expect(c.proposal("b2")?.appliedProfileID == "p1")
    }

    @Test func actionsMustMatchTheProposal() {
        var c = carryover()
        #expect(!c.canAccept("b1", action: .replaceAnswer))     // no merge → only new card
        #expect(!c.canAccept("b1", action: .append))
        #expect(!c.canAccept("f1", action: .newCard))
        #expect(c.canAccept("f1", action: .append) && c.canAccept("s1", action: .append))
        c.proposals[1].merge = CarryoverMergeInfo(cardID: "x", score: 0.9, oldAnswer: "старый", oldStatus: .own)
        #expect(!c.canAccept("b1", action: .newCard))            // a duplicate is never silently a new card
        #expect(c.canAccept("b1", action: .addPhrasings) && c.canAccept("b1", action: .replaceAnswer))
        #expect(!c.canAccept("missing", action: .append))
    }

    @Test func addPhrasingsIgnoresAnswerFlagsButNotQuestionPlaceholders() {
        var c = carryover()
        c.proposals[3].merge = CarryoverMergeInfo(cardID: "x", score: 0.9, oldAnswer: "старый", oldStatus: .approved)
        #expect(c.proposal("b2")?.needsEdit == true)
        #expect(c.canAccept("b2", action: .addPhrasings))       // answer is not written
        #expect(!c.canAccept("b2", action: .replaceAnswer))     // the answer would be
        c.edit("b2", fields: .init(questions: ["Q [пример]?"], answer: "Сократил время на 30%, это было важно"))
        #expect(!c.canAccept("b2", action: .addPhrasings))
    }

    @Test func failedWriteLeavesItPendingWithError() {
        var c = carryover()
        let r8 = c.markFailed("f1", message: "нет доступа")
        #expect(r8)
        #expect(c.proposal("f1")?.state == .pending && c.proposal("f1")?.error == "нет доступа")
        c.edit("f1", fields: .init(text: "Другая строка"))
        #expect(c.proposal("f1")?.error == nil)
        let r9 = c.markAccepted("f1", action: .append, profileID: "p")
        #expect(r9)
        let r10 = c.markFailed("f1", message: "поздно")
        #expect(!r10)
    }

    @Test func rejectAndRestore() {
        var c = carryover()
        let r11 = c.restore("s1")
        #expect(!r11) // pending cannot be "restored"
        let r12 = c.reject("s1")
        #expect(r12 && c.proposal("s1")?.state == .rejected)
        let r13 = c.markAccepted("s1", action: .append, profileID: "p")
        #expect(!c.canAccept("s1", action: .append) && !r13)
        let r14 = c.restore("s1")
        #expect(r14 && c.proposal("s1")?.state == .pending)
    }

    @Test func retargetRecomputesPendingOnly() {
        var c = carryover()
        c.targetProfileID = "old"
        let info = CarryoverMergeInfo(cardID: "old-card", score: 0.9, oldAnswer: "a", oldStatus: .own)
        c.proposals[1].merge = info                               // b1 pending, merged with the old profile
        c.proposals[3].merge = info
        c.edit("b2", fields: .init(questions: ["Q2?"], answer: String(repeating: "б", count: 30)))
        c.proposals[3].merge = info
        let r15 = c.markAccepted("b2", action: .addPhrasings, profileID: "old")
        #expect(r15)
        let newInfo = CarryoverMergeInfo(cardID: "new-card", score: 0.8, oldAnswer: "n", oldStatus: .approved)
        c.retarget(to: "new", resolution: .init(merges: ["b1": newInfo, "b2": newInfo], unavailable: true))
        #expect(c.targetProfileID == "new" && c.dedupeUnavailable)
        #expect(c.proposal("b1")?.merge == newInfo)               // pending: recomputed
        #expect(c.proposal("b2")?.merge == info)                  // accepted: untouched
        #expect(c.proposal("b2")?.appliedProfileID == "old")
        c.retarget(to: "third", resolution: .init())
        #expect(c.proposal("b1")?.merge == nil)                   // not found there → new card
        #expect(c.proposal("f1")?.merge == nil)
    }

    @Test func retargetAlsoRecomputesRejectedSoRestoreIsNotStale() {
        var c = carryover()
        c.targetProfileID = "old"
        let info = CarryoverMergeInfo(cardID: "q-3", score: 0.9, oldAnswer: "a", oldStatus: .own)
        c.proposals[1].merge = info
        let rejected = c.reject("b1")
        #expect(rejected)
        c.retarget(to: "new", resolution: .init())
        #expect(c.proposal("b1")?.merge == nil)                   // rejected: recomputed for the new profile
        let restored = c.restore("b1")
        #expect(restored)
        #expect(c.proposal("b1")?.merge == nil && c.proposal("b1")?.state == .pending)
    }

    @Test func interruptedRunReadsAsFailed() {
        var c = SessionCarryover()
        c.status = .running(done: 1, total: 3)
        #expect(c.effectiveStatus(running: true) == .running(done: 1, total: 3))
        if case .failed = c.effectiveStatus(running: false) {} else { Issue.record("expected failed") }
        c.status = .done
        #expect(c.effectiveStatus(running: false) == .done)
    }

    // MARK: record round-trip (R-13)

    @Test func recordRoundTripsWithCarryover() throws {
        var r = carryoverRecord()
        var c = carryover()
        c.status = .done
        c.targetProfileID = "p"
        c.model = "Groq · test"
        c.proposals[1].merge = CarryoverMergeInfo(cardID: "x", score: 0.81, oldAnswer: "старый", oldStatus: .draft)
        c.markAccepted("f1", action: .append, profileID: "p")
        r.carryover = c
        let data = try SessionStore.encoder.encode(r)
        let back = try SessionStore.decoder.decode(SessionRecord.self, from: data)
        #expect(back.carryover == c)
        #expect(back == r)
    }

    @Test func oldRecordWithoutCarryoverLoads() throws {
        var r = carryoverRecord()
        r.carryover = nil
        let data = try SessionStore.encoder.encode(r)
        let json = try #require(String(data: data, encoding: .utf8))
        #expect(!json.contains("carryover"))
        #expect(try SessionStore.decoder.decode(SessionRecord.self, from: data).carryover == nil)
    }

    @Test func corruptCarryoverDoesNotStopTheTranscript() throws {
        var r = carryoverRecord()
        r.carryover = carryover()
        let data = try SessionStore.encoder.encode(r)
        var object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["carryover"] = ["status": 42, "proposals": "oops"]
        let broken = try JSONSerialization.data(withJSONObject: object)
        let back = try SessionStore.decoder.decode(SessionRecord.self, from: broken)
        #expect(back.carryover == nil)
        #expect(back.exchanges == r.exchanges && back.review == r.review)
    }

    @Test func storeSavesAndLoadsCarryover() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("carryover-store-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = SessionStore(directory: dir)
        var r = carryoverRecord()
        r.carryover = carryover()
        try store.save(r)
        #expect(store.load(r.id)?.carryover == r.carryover)
    }
}
