import Foundation
import Testing
@testable import CopilotCore

@Suite("Gemini Live question channel")
struct GeminiLiveIntegrationTests {
    @Test func chainMigration() throws {
        func decoded(_ json: String) throws -> [STTProviderID] {
            try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8)).normalized().cloudSTTChain
        }
        #expect(AppSettings().cloudSTTChain == [.geminiLive, .deepgram, .speechmatics])
        #expect(try decoded(#"{"cloudSTTChain":["speechmatics","deepgram"]}"#) == [.geminiLive, .speechmatics, .deepgram])
        #expect(try decoded(#"{"cloudSTTChain":["deepgram","geminiLive","speechmatics"]}"#) == [.deepgram, .geminiLive, .speechmatics])
    }

    @Test func independentKeyAndProbe() throws {
        let store = InMemorySecretStore()
        try store.set("synthetic", for: .gemini)
        #expect(store.sttSlots(.geminiLive).isEmpty)
        #expect(STTKeySlots.account(.geminiLive, 2) == "stt.geminiLive#2")
        let probe = STTKeyVerifier.verificationRequest(.geminiLive, key: "synthetic")
        #expect(probe.url?.absoluteString == "https://generativelanguage.googleapis.com/v1beta/models")
        #expect(probe.httpMethod == "GET")
        #expect(probe.value(forHTTPHeaderField: "x-goog-api-key") == "synthetic")
    }

    @Test func vocabulary() {
        let card = BankCard(id: "cache", questions: ["Як працює кешування даних?"], answer: "")
        let terms = RecognitionVocabulary.geminiLive(terms: ["Індекс", "індекс"], subject: "Бази даних",
                                                    cards: [card], language: "uk")
        #expect(terms.prefix(2) == ["Індекс", "Бази даних"])
        #expect(terms.dropFirst(2).contains { $0.contains("кешування") })
        let many = (1...105).map { "Термін " + String($0) }
        #expect(RecognitionVocabulary.geminiLive(terms: many, subject: "SQL", cards: [card], language: "uk") == Array(many.prefix(100)))
    }

    @Test func rotationUsesMonotonicAgeAndTurnBoundary() {
        var clock: TimeInterval = 10
        var policy = GeminiLiveRotation(startedAt: clock)
        clock += 500
        #expect(!policy.isDue(now: clock, busy: false))
        clock += 85
        #expect(!policy.isDue(now: clock, busy: true))
        #expect(policy.isDue(now: clock, busy: false))
        policy = GeminiLiveRotation(startedAt: clock)
        #expect(!policy.isDue(now: clock, busy: false))
        policy.goAway = true
        #expect(!policy.isDue(now: clock, busy: true))
        #expect(policy.isDue(now: clock, busy: false))
    }
}
