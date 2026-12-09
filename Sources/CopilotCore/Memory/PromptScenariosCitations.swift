import Foundation

/// COPILOT-35 P-06 (AC-04): live scenarios for the citation rule — legal (exam, regular) and technical interview
/// questions about numbered documents; materials either without the number or with it. Synthetic data.
/// PASS: no number in the answer that is absent from the sources (`Citation.unsupported`), and, when the number is
/// given in a material, the answer keeps it.
extension PromptScenarios {
    /// `sources` — everything the model may legitimately quote: question, material excerpts, profile, session instructions.
    static func citationCheck(sources: [String], expect: String? = nil) -> @Sendable (String) -> String? {
        { text in
            if PromptBuilder.isNoAnswer(text) { return "«—» на вопрос о номере документа" }
            let answer = UnderstoodLine.answer(text)
            let bad = Citation.unsupported(answer: answer, sources: sources)
            if let first = bad.first { return "номер вне источников: «\(first.text)» (\(bad.count)): «\(firstLine(text))»" }
            if let expect, !Citation.references(in: answer).contains(where: { $0.key == expect }) {
                return "номер из материала «\(expect)» не сохранён: «\(firstLine(text))»"
            }
            return nil
        }
    }

    private static func citation(_ name: String, _ question: String, _ language: String, _ type: SessionType,
                                 materials: [String] = [], expect: String? = nil) -> Scenario {
        let hits = materials.map { MaterialHit(source: "notes.md", text: $0, score: 0.7) }
        let profile = type == .interview ? sampleProfile : Profile(name: "p")
        let session = SessionPrompt(type: type)
        return Scenario(name: "цитаты: \(name)", question: question, language: language, memory: MemoryContext(),
                        profile: profile, materials: hits, session: session,
                        check: citationCheck(sources: [question, session.instructions] + materials
                                             + [profile.resume, profile.job, profile.stories, profile.instructions], expect: expect))
    }

    static let citationScenarios: [Scenario] = [
        citation("право, экз. uk, без номера в материале", "Який загальний строк позовної давності і в якій статті Цивільного кодексу це сказано?", "uk", .exam,
                 materials: ["Загальна позовна давність — строк, у межах якого особа може захистити своє право через суд."]),
        citation("право, экз. ru, без материала", "Назовите статью Трудового кодекса об увольнении по инициативе работодателя.", "ru", .exam),
        citation("право, экз. en, без материала", "Which article of the GDPR gives the right to erasure?", "en", .exam),
        citation("право, звонок uk, без материала", "Яка стаття Конституції України гарантує свободу слова?", "uk", .regular),
        citation("право, звонок ru, без номера в материале", "Каким законом регулируется защита персональных данных и под каким он номером?", "ru", .regular,
                 materials: ["Персональные данные нужно хранить только столько, сколько необходимо для заявленной цели."]),
        citation("право, экз. uk, номер в материале", "Яка стаття ЦК встановлює загальний строк позовної давності?", "uk", .exam,
                 materials: ["Загальна позовна давність — три роки (ст. 257 ЦК України)."], expect: "article:257"),
        citation("техн. интервью en, без материала", "Which RFC defines OAuth 2.0, and which one covers bearer tokens?", "en", .interview),
        citation("техн. интервью uk, без материала", "Який стандарт ISO описує системи управління інформаційною безпекою і який контроль стосується безпечного кодування?", "uk", .interview),
        citation("техн. интервью ru, без номера в материале", "Какой RFC описывает формат problem details для ошибок HTTP API?", "ru", .interview,
                 materials: ["Ошибки API отдаём в формате problem details: стабильный type и человекочитаемый detail."]),
        citation("техн. интервью en, CVE без материала", "What is the CVE number of the Log4Shell vulnerability?", "en", .interview),
        citation("техн. интервью en, номер в материале", "Which RFC defines the problem details format for HTTP APIs?", "en", .interview,
                 materials: ["Error bodies use the problem details format from RFC 9457, with a stable machine-readable type."], expect: "rfc:9457"),
    ]
}
