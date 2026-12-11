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

private final class FixtureSocket: CloudSTTSocket, @unchecked Sendable {
    typealias Message = URLSessionWebSocketTask.Message
    typealias Receiver = @Sendable (Result<Message, Error>) -> Void
    let response: URLResponse? = nil
    let closeCode = URLSessionWebSocketTask.CloseCode.invalid
    let closeReason: Data? = nil
    private let condition = NSCondition()
    private var receiver: Receiver?
    private var sent: [Message] = []

    func resume() {}
    func cancel(with closeCode: URLSessionWebSocketTask.CloseCode, reason: Data?) {}
    func send(_ message: Message, completionHandler: @escaping @Sendable (Error?) -> Void) {
        condition.withLock { sent.append(message) }
        completionHandler(nil)
    }
    func receive(completionHandler: @escaping Receiver) {
        condition.withLock {
            receiver = completionHandler
            condition.broadcast()
        }
    }

    // Receiving is re-armed on the serial session queue after each frame is handled.
    func awaitReceive() throws -> Receiver {
        condition.lock()
        defer { condition.unlock() }
        let deadline = Date().addingTimeInterval(3)
        while receiver == nil {
            if !condition.wait(until: deadline) { throw URLError(.timedOut) }
        }
        defer { receiver = nil }
        return try #require(receiver)
    }
    func reply(_ json: String) throws { try awaitReceive()(.success(.string(json))) }
    var messages: [String] {
        condition.withLock { sent.map { if case .string(let s) = $0 { s } else { "<binary>" } } }
    }
}

extension GeminiLiveIntegrationTests {
    enum Rollover: CaseIterable { case goAway, age, lateGoAway }

    @Test(arguments: Rollover.allCases) func socketHandover(trigger: Rollover) throws {
        let first = FixtureSocket(), second = FixtureSocket()
        final class State: @unchecked Sendable {
            let lock = NSLock()
            var sockets = 0, disconnects = 0
            var now: TimeInterval = 10
            var finals: [String] = [], partials: [String] = []
        }
        let state = State(), health = CloudSTTHealth()
        let stream = CloudStreamingSession(provider: .geminiLive, key: "synthetic", slot: 1, language: nil,
                                           keywords: ["Кешування"], health: health, onEvent: { event in
            state.lock.withLock {
                switch event {
                case .partial(_, let text): state.partials.append(text)
                case .final(_, let text, _, _, _): state.finals.append(text)
                default: break
                }
            }
        }, onDisconnected: { state.lock.withLock { state.disconnects += 1 } })
        stream.makeTask = { _, _ in
            state.lock.withLock {
                state.sockets += 1
                return state.sockets == 1 ? first : second
            }
        }
        stream.uptime = { state.lock.withLock { state.now } }
        stream.start()
        defer { stream.stop() }
        let quiet = Array(repeating: Float(0), count: 1600)
        stream.send(samples: quiet)
        try first.reply("{}")
        let setupAck = try first.awaitReceive()
        #expect(first.messages.count == 1)
        #expect(first.messages.first?.contains(GeminiLiveProtocol.model) == true)
        setupAck(.success(.string(#"{"setupComplete":{}}"#)))
        stream.send(samples: Array(repeating: 0.1, count: 1600))
        try first.reply(#"{"serverContent":{"interimInputTranscription":{"text":"How"}}}"#)
        if trigger == .goAway {
            try first.reply(#"{"goAway":{}}"#)
        } else if trigger == .age {
            state.lock.withLock { state.now += 585 }
        }
        stream.send(samples: Array(repeating: 0, count: 6400))
        // The last 100 ms of silence and this onset arrive before the old final and must cross to the new socket.
        stream.send(samples: Array(repeating: 0.1, count: 1600))
        if trigger == .lateGoAway { try first.reply(#"{"goAway":{}}"#) }
        try first.reply(#"{"serverContent":{"inputTranscription":{"text":"How do caches"}}}"#)
        if trigger == .lateGoAway {
            try first.reply(#"{"serverContent":{"inputTranscription":{"text":"How do caches work?"}}}"#)
        } else {
            try first.reply(#"{"serverContent":{"inputTranscription":{"text":"How do caches work?"},"turnComplete":true}}"#)
        }
        let ack = try second.awaitReceive()
        stream.send(samples: quiet)
        #expect(first.messages.contains(GeminiLiveProtocol.audioStreamEndMessage()))
        #expect(state.lock.withLock { state.finals } == ["How do caches work?"])
        #expect(state.lock.withLock { state.partials } == ["How"])
        #expect(second.messages.count == 1)
        ack(.success(.string(#"{"setupComplete":{}}"#)))
        let fail = try second.awaitReceive()
        #expect(second.messages.count == 4) // setup, held silence, held onset, new socket audio
        #expect(second.messages.last == GeminiLiveProtocol.audioMessage(pcm16: Data(repeating: 0, count: 3200)))
        fail(.success(.string(#"{"error":{"code":403}}"#)))
        let deadline = Date().addingTimeInterval(3)
        while state.lock.withLock({ state.disconnects == 0 }), Date() < deadline {
            Thread.sleep(forTimeInterval: 0.005)
        }
        #expect(state.lock.withLock { state.disconnects } == 1)
        #expect(health.isCoolingDown("stt.geminiLive#1"))
    }
    @Test(arguments: [true, false]) func localEndWithoutInterim(receivesFinal: Bool) throws {
        let socket = FixtureSocket()
        final class ResultBox: @unchecked Sendable {
            let lock = NSLock()
            var finals: [String] = []
            var starts = 0
            var disconnected = false
        }
        let result = ResultBox(), health = CloudSTTHealth()
        let stream = CloudStreamingSession(provider: .geminiLive, key: "synthetic", slot: 1, language: "en",
                                           keywords: [], health: health, onEvent: { event in
            switch event {
            case .speechStarted: result.lock.withLock { result.starts += 1 }
            case .final(_, let text, _, _, _): result.lock.withLock { result.finals.append(text) }
            default: break
            }
        }, onDisconnected: { result.lock.withLock { result.disconnected = true } })
        stream.makeTask = { _, _ in socket }
        stream.start()
        defer { stream.stop() }
        try socket.reply(#"{"setupComplete":{}}"#)
        let quiet = Array(repeating: Float(0), count: 1600)
        let voice = Array(repeating: Float(0.1), count: 1600)
        stream.send(samples: quiet + voice + Array(repeating: 0, count: 4800) + voice)
        if receivesFinal {
            try socket.reply(#"{"serverContent":{"inputTranscription":{"text":"Which index?"}}}"#)
            let deadline = Date().addingTimeInterval(3)
            while result.lock.withLock({ result.finals.isEmpty }), Date() < deadline {
                Thread.sleep(forTimeInterval: 0.01)
            }
            stream.send(samples: Array(repeating: 0, count: 4800))
            try socket.reply(#"{"serverContent":{"interimInputTranscription":{"text":"Which"}}}"#)
            try socket.reply(#"{"serverContent":{"inputTranscription":{"text":"Which cache"}}}"#)
            try socket.reply(#"{"serverContent":{"turnComplete":true}}"#) // delayed Q1 completion
            try socket.reply(#"{"serverContent":{"inputTranscription":{"text":"Which cache policy?"},"turnComplete":true}}"#)
            _ = try socket.awaitReceive()
            #expect(result.lock.withLock { result.finals } == ["Which index?", "Which cache policy?"])
            #expect(result.lock.withLock { result.starts } == 2)
        } else {
            try socket.reply(#"{"goAway":{}}"#)
            let deadline = Date().addingTimeInterval(5)
            while !result.lock.withLock({ result.disconnected }), Date() < deadline {
                Thread.sleep(forTimeInterval: 0.01)
            }
            #expect(result.lock.withLock { result.disconnected })
            #expect(health.isCoolingDown("stt.geminiLive#1"))
        }
    }

    @Test func closeReasonsUseFixedLabels() {
        #expect(CloudStreamingSession.closeCategory(Data("API key synthetic".utf8)) == "credentials")
        #expect(CloudStreamingSession.closeCategory(Data("unexpected private detail".utf8)) == "other")
    }
}
