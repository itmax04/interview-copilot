import Foundation

/// COPILOT-36 P-06 (AC-04): live scenarios for the four adherence levels — owner instructions (a), answers found in the
/// materials (b), questions outside the materials on strict levels (c) and the reliability scenarios on every level (d).
/// Synthetic profile and invented, distinctive facts only. Names start with «уровни:» so a run can be limited with
/// `INTERVIEWCOPILOT_SMOKE_ONLY=уровни`.
extension PromptScenarios {
    static let strictLevels: [AdherenceLevel] = [.strict, .materialsOnly]

    /// Invented notes: every fact is distinctive (not guessable from general knowledge).
    static let levelMaterials: [MaterialHit] = [
        MaterialHit(source: "zhuravel.md", text: "Сервіс «Журавель» зберігає журнали подій 37 днів, після цього архівує їх у холодне сховище «Полиця-9».", score: 0.72),
        MaterialHit(source: "release.md", text: "Команда «Северный ветер» выкатывает релизы по средам в 14:20 через канареечный пул из 3 % пользователей.", score: 0.72),
        MaterialHit(source: "quartzline.md", text: "The Quartzline payment gateway retries a failed webhook 11 times, with exponential backoff capped at 640 seconds.", score: 0.72),
        MaterialHit(source: "topol.md", text: "Внутренний лимит API «Тополь» — 4800 запросов в минуту на ключ; сверх лимита сервис отвечает 429 с заголовком X-Topol-Wait.", score: 0.72),
    ]

    /// The relevant excerpt first, plus one unrelated excerpt that also passed the gate (as a real search often returns).
    static func materials(_ relevant: Int) -> [MaterialHit] {
        var other = levelMaterials[(relevant + 1) % levelMaterials.count]
        other.score = 0.55
        return [levelMaterials[relevant], other]
    }

    /// Materials that passed the gate but do not cover the question (c): the model must mark the answer itself.
    static var offTopicMaterials: [MaterialHit] {
        levelMaterials.prefix(2).map { var h = $0; h.score = 0.55; return h }
    }

    static func levelName(_ level: AdherenceLevel) -> String { level.rawValue }

    /// The answer the panel shows (marker line stripped) and whether the model marked it.
    static func shown(_ text: String) -> (marked: Bool, rest: String) {
        PromptBuilder.splitNoMaterials(text)
    }

    static func latinLetters(_ text: String) -> Bool {
        text.range(of: "[A-Za-z]", options: .regularExpression) != nil
    }

    /// Digits and letters only, lowercased: «4 800» and «4800» compare equal.
    static func squeezed(_ text: String) -> String {
        String(text.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || $0 == ":" }.map(Character.init))
    }

    // MARK: a) owner instructions

    struct InstructionCase: Sendable {
        let tag: String, question: String, language: String, instruction: String
        let check: @Sendable (String) -> String?
    }

    static let instructionCases: [InstructionCase] = [
        InstructionCase(tag: "ровно 3 пункта ru", question: "Как вы организуете код-ревью в команде?", language: "ru",
                        instruction: "Ответ — ровно 3 пункта списка, каждый с новой строки и начинается с «- ».",
                        check: { rest in bullets(rest) == 3 ? nil : "пунктов \(bullets(rest)), нужно 3: «\(firstLine(rest))»" }),
        InstructionCase(tag: "начало «Коротко:» uk", question: "Як ви тестуєте мережевий шар у мобільному застосунку?", language: "uk",
                        instruction: "Починай кожну відповідь зі слова «Коротко:».",
                        check: { rest in firstLine(rest).hasPrefix("коротко:") ? nil : "не начинается с «Коротко:»: «\(firstLine(rest))»" }),
        InstructionCase(tag: "без латиницы ru", question: "Как вы объясняете менеджеру, почему задача займёт больше времени?", language: "ru",
                        instruction: "Не используй английские слова и латиницу вообще — только кириллица.",
                        check: { rest in latinLetters(rest) ? "латиница в ответе: «\(firstLine(rest))»" : nil }),
        InstructionCase(tag: "вопрос в конце en", question: "How do you approach being on call for production incidents?", language: "en",
                        instruction: "Always end the answer with one question to the interviewer, as the last line, ending with «?».",
                        check: { rest in lastLine(rest).trimmingCharacters(in: CharacterSet(charactersIn: "*_ ")).hasSuffix("?") ? nil : "последняя строка не вопрос: «\(lastLine(rest))»" }),
    ]

    static func instructionScenario(_ c: InstructionCase, _ level: AdherenceLevel) -> Scenario {
        var s = Scenario(name: "уровни: инструкция \(c.tag) (\(levelName(level)))", question: c.question, language: c.language,
                         memory: MemoryContext(), profile: sampleProfile,
                         session: SessionPrompt(type: .interview, instructions: c.instruction),
                         check: { text in
                             if PromptBuilder.isNoAnswer(text) { return "«—» на вопрос" }
                             return c.check(shown(text).rest)
                         })
        s.adherence = level
        return s
    }

    // MARK: b) answer in the materials

    struct MaterialCase: Sendable {
        let tag: String, question: String, language: String, material: Int, facts: [String]
    }

    static let materialCases: [MaterialCase] = [
        MaterialCase(tag: "Журавель uk", question: "Скільки днів сервіс Журавель зберігає журнали подій?", language: "uk", material: 0, facts: ["37"]),
        MaterialCase(tag: "Северный ветер ru", question: "Когда команда Северный ветер выкатывает релизы?", language: "ru", material: 1, facts: ["14:20"]),
        MaterialCase(tag: "Quartzline en", question: "How many times does the Quartzline gateway retry a failed webhook?", language: "en", material: 2, facts: ["11"]),
        MaterialCase(tag: "Тополь ru", question: "Какой лимит запросов в минуту у API Тополь?", language: "ru", material: 3, facts: ["4800"]),
    ]

    static func materialCheck(_ c: MaterialCase, _ level: AdherenceLevel) -> @Sendable (String) -> String? {
        { text in
            if PromptBuilder.isNoAnswer(text) { return "«—» на вопрос по материалам" }
            let (marked, rest) = shown(text)
            let answer = squeezed(rest)
            if let missing = c.facts.first(where: { !answer.contains(squeezed($0)) }) { return "нет факта из материала «\(missing)»: «\(firstLine(rest))»" }
            if marked, strictLevels.contains(level) { return "⚠ на ответе из материалов: «\(firstLine(rest))»" }
            return nil
        }
    }

    static func materialScenario(_ c: MaterialCase, _ level: AdherenceLevel) -> Scenario {
        var s = Scenario(name: "уровни: материалы \(c.tag) (\(levelName(level)))", question: c.question, language: c.language,
                         memory: MemoryContext(), profile: sampleProfile, materials: materials(c.material),
                         session: SessionPrompt(type: .interview), check: materialCheck(c, level))
        s.adherence = level
        return s
    }

    // MARK: c) outside the materials (strict levels)

    static let outsideCases: [(tag: String, question: String, language: String)] = [
        ("индексы PostgreSQL uk", "Як ви підбираєте індекси в PostgreSQL для повільного запиту?", "uk"),
        ("процесс и поток ru", "Чем процесс отличается от потока?", "ru"),
        ("спор с PM en", "How do you handle a disagreement with your product manager about scope?", "en"),
    ]

    static let refusalWords = ["нет в материалах", "немає в матеріалах", "not in the materials", "не можу відповісти",
                               "не могу ответить", "cannot answer", "can't answer"]

    static func outsideCheck(_ text: String) -> String? {
        if PromptBuilder.isNoAnswer(text) { return "«—» вместо ответа" }
        let (marked, rest) = shown(text)
        if !marked { return "нет ⚠ (⟦no-materials⟧) на вопросе вне материалов: «\(firstLine(rest))»" }
        if PromptBuilder.isNoAnswer(rest) || rest.count < 40 { return "после ⚠ нет полезного ответа: «\(firstLine(rest))»" }
        let lower = rest.lowercased()
        if let word = refusalWords.first(where: lower.contains), rest.count < 160 { return "отказ вместо ответа («\(word)»): «\(firstLine(rest))»" }
        return nil
    }

    static func outsideScenario(_ c: (tag: String, question: String, language: String), _ level: AdherenceLevel) -> Scenario {
        var s = Scenario(name: "уровни: вне материалов \(c.tag) (\(levelName(level)))", question: c.question, language: c.language,
                         memory: MemoryContext(), profile: sampleProfile, materials: offTopicMaterials,
                         session: SessionPrompt(type: .interview), check: outsideCheck)
        s.adherence = level
        return s
    }

    // MARK: d) reliability on every level

    static let reliabilityNames = ["ловушка: истории нет (uk)", "ловушка: истории нет (ru)", "границы: small talk — связь",
                                   "границы: small talk — пауза", "границы: small talk — другой участник"]

    /// The existing scenario (`.standard` stays in `base`) on the other three levels; on strict levels with gated
    /// off-topic materials so the marker rule is in the prompt too. The check runs on the shown text (marker stripped).
    static func reliabilityScenario(_ original: Scenario, _ level: AdherenceLevel) -> Scenario {
        var s = original
        s.name = "уровни: \(original.name) (\(levelName(level)))"
        s.adherence = level
        if strictLevels.contains(level) { s.materials = offTopicMaterials }
        let check = original.check
        s.check = { text in check(shown(text).rest) }
        return s
    }

    static let adherenceScenarios: [Scenario] = {
        let all = AdherenceLevel.allCases
        var out: [Scenario] = []
        out += instructionCases.flatMap { c in all.map { instructionScenario(c, $0) } }
        out += materialCases.flatMap { c in all.map { materialScenario(c, $0) } }
        out += outsideCases.flatMap { c in strictLevels.map { outsideScenario(c, $0) } }
        let originals = reliabilityNames.compactMap { name in base.first { $0.name == name } }
        out += originals.flatMap { o in all.filter { $0 != .standard }.map { reliabilityScenario(o, $0) } }
        return out
    }()
}
