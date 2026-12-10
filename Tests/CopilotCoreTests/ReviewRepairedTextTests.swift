import Foundation
import Testing
@testable import CopilotCore

@Suite("COPILOT-43: the review reads the repaired question")
struct ReviewRepairedTextTests {
    private let start = Date(timeIntervalSince1970: 1_792_400_000)

    private func record(_ lines: [String]) -> SessionRecord {
        var r = SessionRecord(id: "s", startedAt: start, source: "Zoom")
        for (i, text) in lines.enumerated() {
            r.utterances.append(.init(id: i + 1, text: text, language: "uk", at: start.addingTimeInterval(Double(i + 1) * 10)))
        }
        return r
    }

    /// Summary and «Спросить ИИ» share `transcriptText`.
    private func requests(_ r: SessionRecord) -> [String] {
        [ReviewPrompt.summaryRequest(r, redactPII: false).messages[0].text,
         ReviewPrompt.askRequest(r, question: "Які теми?", redactPII: false).messages[0].text]
    }

    @Test func repairedQuestionReplacesTheRecognisedText() {
        var r = record(["Що ви знаєте про захист відпотоку?"])
        r.restoreQuestion("Що ви знаєте про захист від потоку?", utterances: [1])
        for text in requests(r) {
            #expect(text.contains("Interviewer: Що ви знаєте про захист від потоку?"))
            #expect(!text.contains("відпотоку"))
        }
        // The recognised words stay in the history.
        #expect(r.timeline.first?.text == "Що ви знаєте про захист відпотоку?")
    }

    @Test func aQuestionOfSeveralPhrasesIsReadOnce() {
        var r = record(["Окреме речення.", "Що ви знаєте про захист", "відпотоку?"])
        r.restoreQuestion("Що ви знаєте про захист від потоку?", utterances: [2, 3])
        let text = ReviewPrompt.transcriptText(r, redactPII: false)
        #expect(text == "[0:10] Interviewer: Окреме речення.\n[0:20] Interviewer: Що ви знаєте про захист від потоку?")
    }

    @Test func aLaterRecognitionPassKeepsTheRepairedText() {
        var r = record(["захист відпотоку?"])
        r.restoreQuestion("захист від потоку?", utterances: [1])
        r.utterances[0].text = "Захист відпотоку?"
        #expect(ReviewPrompt.transcriptText(r, redactPII: false) == "[0:10] Interviewer: захист від потоку?")
        // Nothing repaired — the later (more precise) recognition is what the review reads.
        var same = record(["захист потоків?"])
        same.restoreQuestion("захист потоків?", utterances: [1])
        same.utterances[0].text = "Захист потоків?"
        #expect(ReviewPrompt.transcriptText(same, redactPII: false) == "[0:10] Interviewer: Захист потоків?")
    }

    @Test func repairedTextSurvivesSavingAndOldFilesStillLoad() throws {
        var r = record(["відпотоку?"])
        r.restoreQuestion("від потоку?", utterances: [1])
        let saved = try JSONDecoder().decode(SessionRecord.self, from: JSONEncoder().encode(r))
        #expect(saved == r)
        let old = try JSONDecoder().decode(SessionRecord.Utterance.self,
                                           from: Data(#"{"id":1,"text":"відпотоку?","language":"uk","at":0}"#.utf8))
        #expect(old.restored == nil)
    }
}

extension ReviewRepairedTextTests {
    /// The app's order: every turn is marked before the check, then the delivered question is marked.
    @Test func aContinuedQuestionReplacesTheWholeChain() {
        var r = record(["Що ви знаєте про захист"])
        var chains = QuestionLines()
        chains.apply(&r, question: "Що ви знаєте про захист", turnID: 7, utterances: [1], continuation: false)
        r.utterances.append(.init(id: 2, text: "відпотоку?", language: "uk", at: start.addingTimeInterval(20)))
        chains.apply(&r, question: "від потоку?", turnID: 7, utterances: [2], continuation: false)   // before the check
        // Not answered yet: each line is repaired on its own.
        #expect(ReviewPrompt.transcriptText(r, redactPII: false).hasSuffix("[0:20] Interviewer: від потоку?"))
        chains.apply(&r, question: "Що ви знаєте про захист від потоку?", turnID: 7, utterances: [2], continuation: true)
        #expect(ReviewPrompt.transcriptText(r, redactPII: false) == "[0:10] Interviewer: Що ви знаєте про захист від потоку?")
    }
}
