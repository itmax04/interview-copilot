import Foundation
import Testing
@testable import CopilotCore

/// COPILOT-33 R-07: the Groq backup model must not be a retired ID (llama-3.3-70b-versatile and qwen/qwen3.6-27b were
/// shut down by Groq; checked against console.groq.com/docs/deprecations on 2026-12-09). Synthetic data only.
@Suite struct GroqBackupMigrationTests {
    private func decode(_ json: String) throws -> ModelIDs {
        try JSONDecoder().decode(ModelIDs.self, from: Data(json.utf8))
    }

    @Test func defaultBackupIsNotRetiredAndNotThePrimary() {
        let d = ModelIDs()
        #expect(!ModelIDs.retiredGroqBackup.contains(d.groqBackup))
        #expect(d.groqBackup != d.groq)
        #expect(d.groqBackup == "openai/gpt-oss-20b")
    }

    @Test func savedRetiredBackupsAreMigrated() throws {
        for retired in ["llama-3.3-70b-versatile", "llama-3.1-8b-instant", "qwen/qwen3.6-27b", " llama-3.3-70b-versatile "] {
            #expect(try decode(#"{"groqBackup":"\#(retired)"}"#).groqBackup == ModelIDs().groqBackup)
        }
    }

    @Test func ownerChoiceAndEmptyAreKept() throws {
        #expect(try decode(#"{"groqBackup":"qwen/qwen3.8-27b"}"#).groqBackup == "qwen/qwen3.8-27b")
        #expect(try decode(#"{"groqBackup":""}"#).groqBackup == "")   // empty = backup off
    }
}
