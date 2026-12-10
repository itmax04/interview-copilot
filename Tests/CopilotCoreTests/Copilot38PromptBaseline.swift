@testable import CopilotCore

/// COPILOT-38 R-06/R-07 and COPILOT-39 R-01 changed the hint prompts on purpose. Older golden tests (sha256 of prompts before a task) keep their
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

    // Review F-4: literal copies of the COPILOT-38 additions, not the live constants — editing a rule later breaks the
    // goldens instead of being undone silently.
    static let titleSourceRule = """
        The **bold** title names what the current utterance asks — never a topic from <active_topic> or <interview_history> \
        unless it is a short follow-up; no topic named («Мені цікавить ваш досвід.») → a general title.
        """

    static let shortStatementNote = "but a statement of interest with a generic object is a new question with no topic yet "
        + "(«Мені цікавить ваш досвід.»): answer it in general and do not take a topic from <active_topic>; "

    static let phoneticAfter = """
        Phonetic & domain ASR reconstruction: <question> comes from live speech recognition of fast or slurred speech and may \
        contain phonetic substitutions or broken word boundaries (e.g. «звучне рішення та прагляд» → «Заочне рішення та його перегляд», \
        «ціна посту» → «Ціна позову», «апаріційне провачення» → «Апеляційне провадження», «стекомі купою» → «стеком і купою»); \
        infer the most likely intended real, established term in the session's discipline or notes, put the clean reconstructed \
        title in the **Bold Heading** on line 1, and answer it directly — NEVER invent non-existent terminology for a typo (a word that is still no real term is never explained as one: end \
        the heading with « (?)») and \
        NEVER output "didn't catch clearly" / "не розчув" disclaimers.
        """

    /// COPILOT-39 R-01: the misheard-question note after <question> (literal copy, same reason as F-4).
    static let misheardQuestionNote = """
        <question> is live ASR: a phrase that makes no sense there was misheard, even if its words are real — re-read it by \
        sound (glued or split words, sound-alikes) and answer what was most likely asked; never explain misheard words as a \
        term; unsure → end the title with « (?)».
        """

    static func undo(_ s: String) -> String {
        s.replacingOccurrences(of: " " + misheardQuestionNote, with: "")
            .replacingOccurrences(of: "\n- " + titleSourceRule, with: "")
            .replacingOccurrences(of: phoneticAfter, with: phoneticBefore)
            .replacingOccurrences(of: shortStatementNote, with: "")
    }
}
