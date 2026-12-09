@testable import CopilotCore

/// COPILOT-38 R-06/R-07 changed the hint prompts on purpose. Older golden tests (sha256 of prompts before a task) keep their
/// meaning by undoing exactly these additions first: any other change to a prompt still breaks them.
enum Copilot38PromptBaseline {
    static let phoneticBefore = """
        Phonetic & domain ASR reconstruction: <question> comes from live speech recognition of fast or slurred speech and may \
        contain phonetic substitutions or broken word boundaries (e.g. «звучне рішення та прагляд» → «Заочне рішення та його перегляд», \
        «ціна посту» → «Ціна позову», «апаріційне провачення» → «Апеляційне провадження», «застерічне» → «Зустрічне»); \
        infer the most likely intended real, established term in the session's discipline or notes, put the clean reconstructed \
        title in the **Bold Heading** on line 1, and answer it directly — NEVER invent non-existent terminology for a typo and \
        NEVER output "didn't catch clearly" / "не розчув" disclaimers.
        """

    static func undo(_ s: String) -> String {
        s.replacingOccurrences(of: "\n- " + PromptBuilder.titleSourceRule, with: "")
            .replacingOccurrences(of: PromptBuilder.phoneticReconstructionRule, with: phoneticBefore)
            .replacingOccurrences(of: PromptBuilder.shortStatementNote, with: "")
    }
}
