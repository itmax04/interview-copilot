import Foundation

/// Тип сессии — COPILOT-09 R-06 (решение владельца Q5).
public enum SessionType: String, Codable, CaseIterable, Sendable, Identifiable {
    /// Собеседование: резюме, вакансия, материалы, вопросы профиля; ответ от лица кандидата.
    case interview
    /// Экзамен / зачёт: строгая опора на материалы и активную тему, без выдумывания, оптимизировано под перебивания и доп. вопросы.
    case exam
    /// Обычный звонок: «что сказать» по теме, инструкциям и материалам — без резюме и карточек (Q14).
    case regular
    /// ИИ-собеседование (COPILOT-03) — запуск из мастера.
    case mock

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .interview: L10n.t("Собеседование")
        case .exam: L10n.t("Экзамен")
        case .regular: L10n.t("Обычный звонок")
        case .mock: L10n.t("ИИ-собеседование")
        }
    }
}

/// Настройки сессии из мастера «Создать сессию» — COPILOT-09 R-01. Последние значения — по умолчанию для следующей.
public struct SessionConfig: Codable, Equatable, Sendable {
    public var type: SessionType = .interview
    public var profileID: String?
    /// Предмет, дисциплина или тема звонка/экзамена (COPILOT-28 R-04, необязательно): попадает в словарь STT и контекст реконструкции терминов LLM.
    public var subject = ""
    /// Термины на эту сессию (COPILOT-32 R-17): через запятую или с новой строки; в профиль не записываются.
    public var terms = ""
    /// COPILOT-35 R-05: `terms` were pre-filled from the materials (marked «из материалов»), not typed; not carried into the next session.
    public var termsAuto = false
    public var company = ""
    public var jobDescription = ""
    public var language: RecognitionLanguage = .uk
    /// Модель, с которой начинать цепочку (nil — порядок из настроек).
    public var firstProvider: ProviderID?
    /// Указания на эту сессию — важнее инструкций профиля и общих (Q7).
    public var instructions = ""
    /// Автоответ (COPILOT-27 R-07): включён по умолчанию («Auto Answer On» как в ParakeetAI).
    /// Хранится под ключом `autoAnswerV2`, чтобы новые сессии стартовали с включённым автоответом, сохраняя ручной выбор в будущем.
    public var autoGenerate = true
    /// Сохранять расшифровку и ответы в историю.
    public var saveTranscript = true
    /// Разбор после End (Q15).
    public var reviewAfterEnd = true
    /// План длительности, минут (0 — без плана); предупреждение за 5 минут (Q12).
    public var plannedMinutes = 0
    /// Настройки ответа только на эту сессию (R-12, «Сохранить»); nil — по умолчанию из настроек («По умолчанию»).
    public var style: AnswerStyle?
    /// COPILOT-36 R-01: adherence level only for this session; nil = from Settings.
    public var adherence: AdherenceLevel?

    public init() {}

    public static let planWarningMinutes = 5
    public static let plannedMinutesRange = 0...240

    /// Поля, которые не переносятся в следующую сессию: компания и вакансия — свои у каждого звонка (исследование 7.1:
    /// «повторное резюме не должно молча переносить вакансию чужой компании»), указания на сессию — тоже.
    public func defaultsForNext() -> SessionConfig {
        var c = self
        c.company = ""
        c.jobDescription = ""
        c.instructions = ""
        if c.termsAuto { c.terms = ""; c.termsAuto = false }
        c.style = nil
        c.plannedMinutes = min(max(c.plannedMinutes, Self.plannedMinutesRange.lowerBound), Self.plannedMinutesRange.upperBound)
        return c
    }

    /// Что не так с заполнением (шаг «Детали»); пусто — можно дальше.
    public func validationErrors(profileExists: Bool) -> [String] {
        var out: [String] = []
        if type == .interview, !profileExists { out.append(L10n.t("Выберите профиль или создайте новый")) }
        if !Self.plannedMinutesRange.contains(plannedMinutes) { out.append(L10n.t("План — от 0 до 240 минут")) }
        return out
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = SessionConfig()
        func v<T: Decodable>(_ k: CodingKeys, _ fallback: T) -> T { (try? c.decodeIfPresent(T.self, forKey: k)) ?? fallback }
        type = v(.type, d.type)
        profileID = v(.profileID, d.profileID)
        subject = v(.subject, d.subject)
        terms = v(.terms, d.terms)
        termsAuto = v(.termsAuto, d.termsAuto)
        company = v(.company, d.company)
        jobDescription = v(.jobDescription, d.jobDescription)
        language = v(.language, d.language)
        firstProvider = v(.firstProvider, d.firstProvider)
        instructions = v(.instructions, d.instructions)
        autoGenerate = v(.autoGenerate, d.autoGenerate)
        saveTranscript = v(.saveTranscript, d.saveTranscript)
        reviewAfterEnd = v(.reviewAfterEnd, d.reviewAfterEnd)
        plannedMinutes = v(.plannedMinutes, d.plannedMinutes)
        style = v(.style, d.style)
        adherence = try? c.decodeIfPresent(AdherenceLevel.self, forKey: .adherence)
    }

    enum CodingKeys: String, CodingKey {
        case type, profileID, subject, terms, termsAuto, company, jobDescription, language, firstProvider, instructions
        /// Raw key `autoAnswerV2` (COPILOT-27 R-07); legacy `autoGenerate` and `autoAnswer` keys are ignored so Auto Answer On is default.
        case autoGenerate = "autoAnswerV2"
        case saveTranscript, reviewAfterEnd, plannedMinutes, style, adherence
    }

    /// Профиль в промпте сессии: вакансия и компания из мастера — вместо вакансии профиля.
    public func applyingJob(to profile: Profile) -> Profile {
        var p = profile
        let company = company.trimmingCharacters(in: .whitespacesAndNewlines)
        let job = jobDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        if !job.isEmpty { p.job = job }
        if !company.isEmpty { p.job = "Компания: \(company)\n\n" + p.job }
        return p
    }

    /// Стиль, который увидит модель.
    public func effectiveStyle(default d: AnswerStyle) -> AnswerStyle { style ?? d }

    /// Цепочка сессии: выбранная модель — первой, остальные — в прежнем порядке.
    public func chain(from base: [ProviderID]) -> [ProviderID] {
        guard let first = firstProvider, base.contains(first) else { return base }
        return [first] + base.filter { $0 != first }
    }
}

/// Жизненный цикл сессии — COPILOT-09 R-02.
public enum SessionPhase: Equatable, Sendable {
    /// Сессии нет — приложение не слушает.
    case none
    case starting
    case active
    case ending
    case failed(String)
}

/// Таймер сессии и предупреждение по плану (R-02, Q12).
public struct SessionClock: Equatable, Sendable {
    public var startedAt: Date
    public var plannedMinutes: Int

    public init(startedAt: Date, plannedMinutes: Int) {
        self.startedAt = startedAt
        self.plannedMinutes = plannedMinutes
    }

    /// «12:47» или «1:02:05».
    public func elapsedText(now: Date = Date()) -> String {
        let s = max(0, Int(now.timeIntervalSince(startedAt)))
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%02d:%02d", m, sec)
    }

    /// Пора предупредить: до конца плана ≤ 5 минут (и план задан).
    public func shouldWarn(now: Date = Date()) -> Bool {
        guard plannedMinutes > 0 else { return false }
        let left = Double(plannedMinutes * 60) - now.timeIntervalSince(startedAt)
        return left <= Double(SessionConfig.planWarningMinutes * 60)
    }

    /// Минут до конца плана (отрицательное — план превышен); nil — плана нет.
    public func minutesLeft(now: Date = Date()) -> Int? {
        guard plannedMinutes > 0 else { return nil }
        return Int((Double(plannedMinutes * 60) - now.timeIntervalSince(startedAt)) / 60)
    }
}
