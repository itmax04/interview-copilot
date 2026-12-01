import Foundation
import Testing
@testable import CopilotCore

/// COPILOT-22 R-12 (F-4, F-5): per-part Whisper pass and question audio of a glued turn. Synthetic data only.
@Suite("Glued turn side data")
struct GluedPartsSideDataTests {
    // MARK: question audio file names (F-4)

    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private func tmp() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent("gp-\(UUID().uuidString)", isDirectory: true) }

    @Test("Part numbers follow the first utterance; repeating a part gives the same number")
    func partNumbers() {
        var p = QuestionAudioParts()
        #expect(p.part(turn: 5, firstUtterance: 10) == 0)
        #expect(p.part(turn: 5, firstUtterance: 14) == 1)
        #expect(p.part(turn: 5, firstUtterance: 10) == 0)
        #expect(p.part(turn: 5, firstUtterance: 14) == 1)
        #expect(p.part(turn: 5, firstUtterance: 19) == 2)
        #expect(p.part(turn: 6, firstUtterance: 22) == 0)
        p.reset()
        #expect(p.part(turn: 5, firstUtterance: 14) == 0)
    }

    @Test("File names: part 0 unchanged, later parts get a numeric suffix and no text")
    func baseNames() {
        let first = QuestionAudioStore.baseName(sessionStart: start, turn: 7)
        let second = QuestionAudioStore.baseName(sessionStart: start, turn: 7, part: 1)
        let third = QuestionAudioStore.baseName(sessionStart: start, turn: 7, part: 2)
        #expect(first.hasSuffix("-7") && second == first + "-2" && third == first + "-3")
        #expect(Set([first, second, third]).count == 3)
        #expect(second.allSatisfy { $0.isNumber || $0 == "-" || $0 == "T" })
    }

    @Test("The second part of a glued turn never overwrites the first part's audio")
    func secondPartDoesNotOverwrite() throws {
        let dir = tmp(); defer { try? FileManager.default.removeItem(at: dir) }
        let store = QuestionAudioStore(directory: dir)
        let side = QuestionAudioStore.Sidecar(durationSeconds: 1, language: "uk", decodeMs: 80)
        let a = [Float](repeating: 0.25, count: 16_000), b = [Float](repeating: -0.25, count: 8_000)
        #expect(store.save(samples: a, turn: 3, part: 0, sessionStart: start, sidecar: side) == 44 + 32_000)
        #expect(store.save(samples: b, turn: 3, part: 1, sessionStart: start, sidecar: side) == 44 + 16_000)
        let names = try FileManager.default.contentsOfDirectory(atPath: dir.path).sorted()
        #expect(names.count == 4)
        let wavs = names.filter { $0.hasSuffix(".wav") }
        #expect(wavs.count == 2 && store.stats().count == 2)
        let sizes = try wavs.map { try Data(contentsOf: dir.appendingPathComponent($0)).count }.sorted()
        #expect(sizes == [44 + 16_000, 44 + 32_000])
        for w in wavs { #expect(names.contains(String(w.dropLast(4)) + ".json")) }   // each clip keeps its sidecar (bake-off collect)
    }

    // MARK: history pass keyed by part (F-5)

    final class Recorder: @unchecked Sendable {
        let lock = NSLock()
        var applied: [(turn: Int, utterances: [Int], old: String)] = []
        let gate = DispatchSemaphore(value: 0)
        func scheduler() -> HistoryPassScheduler {
            HistoryPassScheduler(maxAge: 8, isBusy: { false }, run: { [self] job in
                if job.oldText == "part one" { gate.wait() }       // the first part's pass finishes last
                return Transcription(text: job.oldText + " (w)", language: "uk", languageProbabilities: [:],
                                     audioSeconds: job.audio.seconds, elapsedMs: 1, noSpeechProbability: 0)
            }, apply: { [self] job, _ in lock.withLock { applied.append((job.turn, job.utterances, job.oldText)) } })
        }
    }

    private func audio(_ u: [Int]) -> QuestionAudio { QuestionAudio(samples: [Float](repeating: 0.1, count: 16_000), source: .joined, utterances: u) }

    @Test("Two parts of one turn id keep their own utterances in the result, in any order")
    func partsKeepOwnUtterances() async {
        let r = Recorder()
        let s = r.scheduler()
        s.submit(turn: 4, utterances: [1, 2], audio: audio([1, 2]), language: "uk", oldText: "part one")
        try? await Task.sleep(nanoseconds: 50_000_000)             // part one is in flight
        s.submit(turn: 4, utterances: [3], audio: audio([3]), language: "uk", oldText: "part two")
        r.gate.signal()
        let end = Date().addingTimeInterval(3)
        while Date() < end, r.lock.withLock({ r.applied.count }) < 2 { try? await Task.sleep(nanoseconds: 5_000_000) }
        let got = r.lock.withLock { r.applied }
        #expect(got.count == 2)
        #expect(got.allSatisfy { $0.turn == 4 })
        #expect(Set(got.map { $0.utterances }) == [[1, 2], [3]])
        #expect(got.first { $0.utterances == [3] }?.old == "part two")
    }

    // MARK: ticket root revised per part

    @Test("A part's Whisper text is replaced inside the glued ticket root; the other part is untouched")
    func ticketRootPartial() {
        var h = AnswerHistory()
        let joined = "Розкажіть про договір купівлі продажу і про його істотні умови"
        let r = h.begin(question: joined, turnID: 1, kind: .hint)
        var t: ActiveTopic? = ActiveTopic(rootExchangeID: 1, rootEntryID: r.entry, rootQuestion: joined)
        let out2 = TicketRootUpdate.apply(turn: 1, oldText: "про його істотні умови", newText: "про його істотні умови?", audioSeconds: 3, topic: &t, history: &h)
        #expect(out2 != nil)
        #expect(t?.rootQuestion == "Розкажіть про договір купівлі продажу і про його істотні умови?")
        #expect(t?.rootRefined == false)
        let out1 = TicketRootUpdate.apply(turn: 1, oldText: "Розкажіть про договір купівлі продажу", newText: "Розкажіть про договір купівлі-продажу", audioSeconds: 3, topic: &t, history: &h)
        #expect(out1 != nil)
        #expect(t?.rootQuestion == "Розкажіть про договір купівлі-продажу і про його істотні умови?")
        #expect(h.entry(r.entry)?.question == t?.rootQuestion)
        // a part that is not in the root changes nothing
        #expect(TicketRootUpdate.apply(turn: 1, oldText: "щось інше", newText: "ще інше", audioSeconds: 3, topic: &t, history: &h) == nil)
    }
}
