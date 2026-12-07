import Foundation

/// События цепочки для UI и учёта (R-09, R-10, R-20).
public enum ChainEvent: Sendable, Equatable {
    /// Начата попытка у провайдера.
    case attempt(ProviderID, model: String)
    /// Фактическая модель ответа (метка «Gemini · generated», S-03/S-04).
    case model(ProviderID, String)
    /// Первый токен; `afterMs` — от начала запроса цепочки (метрика AC-03 считается от конца хода снаружи).
    case firstToken(ProviderID, afterMs: Double)
    case text(String)
    /// Предыдущий частичный текст отброшен: ответ начинается заново у другого провайдера.
    case restart(ProviderID)
    /// Провайдер не ответил; `invalidKey` — показать «ключ недействителен» в настройках (R-09).
    case providerFailed(ProviderID, LLMError)
    /// Тот же отказ с номером ключа (несколько ключей одного провайдера): «ключ недействителен» — у этого ключа, а не у всех.
    case keyFailed(ProviderID, slot: Int, LLMError)
    case usage(ProviderID, model: String, TokenUsage)
    case finished(ProviderID, model: String)
    /// Ни один провайдер не ответил (S-04: «Модели недоступны: <причина>»).
    case exhausted(reason: String)
}

/// Память о недавно отказавших моделях: модель, не ответившая вовремя или вернувшая 429/5xx, пропускается
/// несколько минут, чтобы каждый ход не терял 4 с на её таймауте (живой созвон H-4: gemini-3.8-flash раз за разом
/// не отвечала за 4 с, первые слова приходили через 4,8 с вместо ≤ 2,5 с).
public final class ProviderHealth: @unchecked Sendable {
    public static let shared = ProviderHealth()
    private let lock = NSLock()
    private var until: [String: Date] = [:]
    public var cooldown: TimeInterval = 300
    /// Ключ с лимитом (429) без подсказки провайдера, когда пробовать снова.
    public var rateLimitCooldown: TimeInterval = 60

    public init() {}

    static func key(_ p: ProviderID, _ model: String) -> String { "\(p.rawValue)/\(model)" }
    static func key(_ p: ProviderID, _ model: String, slot: Int) -> String { "\(p.rawValue)/\(model)#\(slot)" }

    /// Модель «остывает» целиком (таймаут, 5xx, сеть) или только этот ключ (429 — лимит аккаунта): другой ключ того же
    /// провайдера в это время пробуется первым.
    public func isCoolingDown(_ p: ProviderID, _ model: String, slot: Int = 1, now: Date = Date()) -> Bool {
        lock.withLock {
            (until[Self.key(p, model)] ?? .distantPast) > now || (until[Self.key(p, model, slot: slot)] ?? .distantPast) > now
        }
    }

    public func reportFailure(_ p: ProviderID, _ model: String, slot: Int = 1, _ error: LLMError, now: Date = Date()) {
        switch error {
        case .http(429, let message):
            // До сброса лимита по подсказке провайдера (минутный — секунды, дневной — часы), иначе минута.
            let wait = RetryHint.seconds(inText: message).map { min(max($0, 3), 24 * 3600) } ?? rateLimitCooldown
            lock.withLock { until[Self.key(p, model, slot: slot)] = now.addingTimeInterval(wait) }
        case .http(let s, _) where s == 401 || s == 403:
            // Отозванный ключ — не первым полчаса (иначе каждый вопрос тратит на него запрос); модель и другие ключи живы.
            // Новый ключ в настройках сбрасывает остывание (`reset`).
            lock.withLock { until[Self.key(p, model, slot: slot)] = now.addingTimeInterval(1800) }
        case .firstTokenTimeout, .network:
            lock.withLock { until[Self.key(p, model)] = now.addingTimeInterval(cooldown) }
        case .http(let s, _) where s >= 500:
            lock.withLock { until[Self.key(p, model)] = now.addingTimeInterval(cooldown) }
        default:
            return
        }
    }

    /// Через сколько секунд лимит ключа (429) сбросится; 0 — ключ можно пробовать. Остывание модели целиком
    /// (таймаут, 5xx) не в счет: такая модель медленная или упала, но ждать ее сброса нечего.
    public func keyReadyIn(_ p: ProviderID, _ model: String, slot: Int = 1, now: Date = Date()) -> TimeInterval {
        lock.withLock { max(0, (until[Self.key(p, model, slot: slot)] ?? .distantPast).timeIntervalSince(now)) }
    }

    public func reportSuccess(_ p: ProviderID, _ model: String, slot: Int = 1) {
        lock.withLock {
            until[Self.key(p, model)] = nil
            until[Self.key(p, model, slot: slot)] = nil
        }
    }

    public func reset() { lock.withLock { until.removeAll() } }
}

/// Цепочка провайдеров с автопереходом — R-09.
/// Порядок из настроек, провайдеры без ключа пропускаются; переход при 429/5xx, сетевой ошибке, отказе модели,
/// неверном ключе (400/401/403 — без повтора у того же провайдера) и если первый токен не пришёл за `firstTokenTimeout`.
public struct ProviderChain: Sendable {
    public struct Step: Sendable {
        public var provider: LLMProvider
        public var model: String
        public var key: String?
        /// Номер ключа у провайдера (1 — основной): лимит 429 и «ключ недействителен» — у ключа, а не у провайдера.
        public var keySlot: Int
        /// Нижняя граница таймаута первого токена для этой модели. Gemini с промптом профиля отвечает за 2,4–3,8 с (замер
        /// живого теста COPILOT-11): таймаут 4 с отрезал ее на каждом втором запросе и «остужал» на 5 минут.
        public var minFirstTokenTimeout: Double = 0

        public init(provider: LLMProvider, model: String, key: String?, keySlot: Int = 1, minFirstTokenTimeout: Double = 0) {
            self.provider = provider
            self.model = model
            self.key = key
            self.keySlot = keySlot
            self.minFirstTokenTimeout = minFirstTokenTimeout
        }

        /// Ключ шага для «недействителен — больше не пробуем»: тот же ключ и с запасной моделью.
        var keyID: String { "\(provider.id.rawValue)#\(keySlot)" }
    }

    public var steps: [Step]
    public var firstTokenTimeout: Double
    public var health: ProviderHealth?
    /// Параллельный запуск (R-36): если текущая попытка молчит `hedgeAfter` с, следующая стартует, не дожидаясь таймаута;
    /// показывается та, что первой прислала текст. nil или 0 — строго по очереди.
    public var hedgeAfter: Double?
    /// Последний шанс (COPILOT-11, COPILOT-27 R-10): когда все попытки отказали, цепочка ждет сброс ближайшего лимита ключа
    /// не дольше `lastResortMaxWait` с (4 с вместо прежних 25 с, чтобы карточка не зависала на звонке). Нужна `health`.
    public var lastResortMaxWait: Double = 4
    public var lastResortTimeout: Double { max(firstTokenTimeout * 3, 12) }

    public init(steps: [Step], firstTokenTimeout: Double = 4, health: ProviderHealth? = nil, hedgeAfter: Double? = nil) {
        self.steps = steps
        self.firstTokenTimeout = firstTokenTimeout
        self.health = health
        self.hedgeAfter = hedgeAfter
    }

    /// Шаги с ключом; недавно отказавшие модели — в конец очереди (не выкидываем: вдруг остальные тоже не отвечают).
    func orderedUsableSteps(for request: LLMRequest? = nil) -> [Step] {
        var usable = steps.filter { $0.key?.isEmpty == false }
        // Запрос со снимком не отправляем провайдеру, который изображения не принимает (Groq): это лишняя попытка и отказ.
        if let request, request.messages.contains(where: { !$0.images.isEmpty }) {
            let capable = usable.filter { $0.provider.acceptsImages }
            if !capable.isEmpty { usable = capable }
        }
        if let health {
            let fresh = usable.filter { !health.isCoolingDown($0.provider.id, $0.model, slot: $0.keySlot) }
            let cooling = usable.filter { health.isCoolingDown($0.provider.id, $0.model, slot: $0.keySlot) }
            usable = fresh + cooling
        }
        return usable
    }

    /// Запуск. Отмена задачи-потребителя (новый ход, R-10) прерывает текущий запрос.
    public func run(_ request: LLMRequest) -> AsyncStream<ChainEvent> {
        if let hedgeAfter, hedgeAfter > 0 { return runHedged(request, hedgeAfter: hedgeAfter) }
        return AsyncStream { continuation in
            let task = Task {
                let start = DispatchTime.now().uptimeNanoseconds
                var reasons: [String] = []
                let usable = orderedUsableSteps(for: request)
                if usable.isEmpty {
                    continuation.yield(.exhausted(reason: L10n.t("нет ключей")))
                    continuation.finish()
                    return
                }
                var attemptIndex = 0
                var invalidKey = Set<String>()
                var cancelledByCaller = false
                for step in usable {
                    if Task.isCancelled { break }
                    let pid = step.provider.id
                    // 400/401/403 — с этим ключом больше не пробуем, в том числе запасную модель (R-09); другой ключ — да.
                    if invalidKey.contains(step.keyID) { continue }
                    continuation.yield(.attempt(pid, model: step.model))
                    if attemptIndex > 0 { continuation.yield(.restart(pid)) }
                    attemptIndex += 1
                    do {
                        try await Self.runStep(step, request: request, timeout: max(firstTokenTimeout, step.minFirstTokenTimeout),
                                               start: start, continuation: continuation)
                        health?.reportSuccess(pid, step.model, slot: step.keySlot)
                        continuation.finish()
                        return
                    } catch let error as LLMError {
                        if error == .cancelled || Task.isCancelled { cancelledByCaller = true; break }
                        var detail = ""
                        if case .http(_, let m) = error { detail = m }
                        Log.llm.error("provider \(pid.rawValue, privacy: .public) model=\(step.model, privacy: .public) key=\(step.keySlot) failed: \(error.description, privacy: .public) \(String(detail.prefix(200)), privacy: .public)")
                        continuation.yield(.providerFailed(pid, error))
                        continuation.yield(.keyFailed(pid, slot: step.keySlot, error))
                        health?.reportFailure(pid, step.model, slot: step.keySlot, error)
                        reasons.append("\(pid.displayName)\(step.keySlot > 1 ? L10n.f(" (ключ %lld)", step.keySlot) : "") \(step.model): \(error.description)")
                        if error.isInvalidKey { invalidKey.insert(step.keyID) }
                        guard error.triggersFallback else { cancelledByCaller = true; break }
                    } catch {
                        if Task.isCancelled { break }
                        let e = LLMError.network(error.localizedDescription)
                        continuation.yield(.providerFailed(pid, e))
                        reasons.append("\(pid.displayName) \(step.model): \(e.description)")
                    }
                }
                if !Task.isCancelled, !cancelledByCaller {
                    if await lastResort(request, usable: usable, invalidKey: invalidKey, start: start, continuation: continuation) {
                        continuation.finish()
                        return
                    }
                }
                if !Task.isCancelled {
                    continuation.yield(.exhausted(reason: reasons.joined(separator: "; ")))
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Последний шанс (COPILOT-11). Живой тест: лимиты минутных токенов (TPM) всех ключей Groq исчерпаны на 1–40 с,
    /// обе модели Gemini не уложились в 4 с — цепочка сдавалась, и владельцу приходилось переключать модель вручную.
    /// Теперь: шаги, у которых лимит ключа сбросится не позже чем через `lastResortMaxWait` с, ждут сброса; медленные
    /// модели (таймаут, 5xx) пробуются сразу, но терпеливо. Первым идет тот, кто готов раньше. Один проход, общий потолок.
    /// `true` — ответ получен и цепочка завершена.
    func lastResort(_ request: LLMRequest, usable: [Step], invalidKey: Set<String>, start: UInt64,
                    continuation: AsyncStream<ChainEvent>.Continuation) async -> Bool {
        guard let health, lastResortMaxWait > 0 else { return false }
        // Ждать меньше трех секунд — все равно что готов сейчас: порядок цепочки (Groq раньше Gemini) важнее.
        let candidates = usable.filter { !invalidKey.contains($0.keyID) }.enumerated().compactMap { index, step -> (Int, Double, Step)? in
            let wait = health.keyReadyIn(step.provider.id, step.model, slot: step.keySlot)
            return wait > lastResortMaxWait ? nil : (index, wait <= 3 ? 0 : wait, step)
        }.sorted { ($0.1, $0.0) < ($1.1, $1.0) }
        guard !candidates.isEmpty else { return false }
        let deadline = DispatchTime.now().uptimeNanoseconds + UInt64((lastResortMaxWait + lastResortTimeout * 2) * 1e9)
        Log.llm.notice("last resort: \(candidates.count) steps, first wait=\(candidates[0].1, format: .fixed(precision: 1))s")
        for (_, _, step) in candidates {
            if Task.isCancelled || DispatchTime.now().uptimeNanoseconds > deadline { return false }
            let pid = step.provider.id
            let wait = health.keyReadyIn(pid, step.model, slot: step.keySlot)
            if wait > 0 { try? await Task.sleep(for: .seconds(wait + 0.3)) }
            if Task.isCancelled { return false }
            continuation.yield(.attempt(pid, model: step.model))
            continuation.yield(.restart(pid))
            do {
                try await Self.runStep(step, request: request, timeout: lastResortTimeout, start: start, continuation: continuation)
                health.reportSuccess(pid, step.model, slot: step.keySlot)
                return true
            } catch let error as LLMError {
                if error == .cancelled || Task.isCancelled { return false }
                Log.llm.error("last resort \(pid.rawValue, privacy: .public) model=\(step.model, privacy: .public) key=\(step.keySlot) failed: \(error.description, privacy: .public)")
                health.reportFailure(pid, step.model, slot: step.keySlot, error)
            } catch {
                if Task.isCancelled { return false }
            }
        }
        return false
    }

    /// Один провайдер; бросает ошибку, если нужен переход. Таймаут первого токена — гонка с часами.
    static func runStep(_ step: Step, request: LLMRequest, timeout: Double, start: UInt64,
                        continuation: AsyncStream<ChainEvent>.Continuation) async throws {
        let pid = step.provider.id
        let stream = step.provider.stream(request, model: step.model, key: step.key ?? "")
        let gotFirst = FirstTokenFlag()
        let stepStart = DispatchTime.now().uptimeNanoseconds

        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask {
                var model = step.model
                var usage: TokenUsage?
                for try await event in stream {
                    switch event {
                    case .model(let m):
                        model = m
                        continuation.yield(.model(pid, m))
                    case .text(let t):
                        if gotFirst.set() {
                            let ms = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
                            continuation.yield(.firstToken(pid, afterMs: ms))
                        }
                        continuation.yield(.text(t))
                    case .usage(let u):
                        usage = u
                    case .done:
                        break
                    }
                }
                if let usage { continuation.yield(.usage(pid, model: model, usage)) }
                if !gotFirst.isSet { throw LLMError.badResponse(L10n.t("пустой ответ")) }
                continuation.yield(.finished(pid, model: model))
            }
            group.addTask {
                // Сторож первого токена (R-09: 4 с).
                while true {
                    try await Task.sleep(for: .milliseconds(50))
                    if gotFirst.isSet { return }
                    if Double(DispatchTime.now().uptimeNanoseconds - stepStart) / 1e9 >= timeout {
                        throw LLMError.firstTokenTimeout
                    }
                }
            }
            do {
                // Ждём завершения потока; сторож завершится сам после первого токена.
                for try await _ in group {}
            } catch {
                group.cancelAll()
                throw error
            }
        }
    }
}

final class FirstTokenFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    var isSet: Bool { lock.withLock { value } }
    /// true, если флаг установлен этим вызовом.
    func set() -> Bool {
        lock.withLock {
            if value { return false }
            value = true
            return true
        }
    }
}

/// Сборка цепочки из настроек: порядок, ID моделей, ключи; при достигнутом бюджете платные провайдеры
/// выключены (R-18 Budget), Gemini Free продолжает работать.
public enum ChainFactory {
    public static func providers(transport: StreamingTransport = URLSessionStreamingTransport()) -> [ProviderID: LLMProvider] {
        [.gemini: GeminiProvider(transport: transport), .deepseek: DeepSeekProvider(transport: transport),
         .anthropic: AnthropicProvider(transport: transport),
         .groq: OpenAICompatibleProvider(.groq, transport: transport), .cerebras: OpenAICompatibleProvider(.cerebras, transport: transport),
         .custom: OpenAICompatibleProvider(.custom, transport: transport)]
    }

    /// Свой API в цепочке, только если заданы адрес (HTTPS или localhost) и модель (R-06).
    public static func customConfigured(_ settings: AppSettings) -> Bool {
        ProviderEndpoints.customBaseURL(settings.customBaseURL) != nil
            && !settings.modelIDs.custom.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public static func isPaid(_ p: ProviderID, settings: AppSettings) -> Bool {
        switch p {
        // Groq — бесплатный тариф; Cerebras — пробные кредиты (R-36): месячный бюджет их не выключает.
        // Свой API (COPILOT-04 R-06): цен приложение не знает — бюджет его не выключает, расход владелец видит у провайдера.
        case .groq, .cerebras, .custom: false
        case .gemini: !settings.geminiFreeTier
        case .deepseek, .anthropic: true
        }
    }

    /// Gemini отвечает первым токеном за 2,4–3,8 с (замер COPILOT-11), поэтому таймаут 4 с для нее слишком тугой.
    public static let geminiMinFirstTokenTimeout = 7.0

    public static func chain(settings: AppSettings, secrets: SecretStore,
                             providers: [ProviderID: LLMProvider]) -> ProviderChain {
        var steps: [ProviderChain.Step] = []
        CustomEndpoint.shared.update(from: settings)
        // Какие ключи есть — одним запросом к Связке ключей; значения читаются только у них.
        let accounts = secrets.accounts()
        for p in settings.chain {
            guard let provider = providers[p] else { continue }
            if p == .custom, !customConfigured(settings) { continue }
            if settings.paidProvidersSuspended && isPaid(p, settings: settings) { continue }
            // Несколько ключей одного провайдера — подряд: кончился лимит (429) у первого — сразу следующий ключ,
            // потом следующий провайдер.
            // Без ключа — шаг с пустым ключом, как раньше: цепочка пропустит его при запуске.
            let found = secrets.keys(p, in: accounts)
            let keys: [(slot: Int, key: String?)] = found.isEmpty ? [(1, nil)] : found.map { ($0.slot, $0.key) }
            let floor = p == .gemini ? geminiMinFirstTokenTimeout : 0
            for k in keys {
                steps.append(ProviderChain.Step(provider: provider, model: settings.modelIDs.effective(p), key: k.key, keySlot: k.slot,
                                                minFirstTokenTimeout: floor))
            }
            // Запасная модель Groq со своим отдельным лимитом TPM на том же бесплатном ключе (COPILOT-27 R-10).
            let groqBackup = settings.modelIDs.groqBackup.trimmingCharacters(in: .whitespacesAndNewlines)
            if p == .groq, !groqBackup.isEmpty, groqBackup != settings.modelIDs.effective(.groq) {
                for k in keys {
                    steps.append(ProviderChain.Step(provider: provider, model: groqBackup, key: k.key, keySlot: k.slot,
                                                    minFirstTokenTimeout: floor))
                }
            }
            // Запасная модель Gemini сразу после основной: при перегрузке основной ответ всё равно бесплатный.
            let backup = settings.modelIDs.geminiBackup.trimmingCharacters(in: .whitespaces)
            if p == .gemini, !backup.isEmpty, backup != settings.modelIDs.effective(.gemini) {
                for k in keys {
                    steps.append(ProviderChain.Step(provider: provider, model: backup, key: k.key, keySlot: k.slot,
                                                    minFirstTokenTimeout: floor))
                }
            }
        }
        return ProviderChain(steps: steps, firstTokenTimeout: settings.firstTokenTimeout, health: .shared,
                             hedgeAfter: settings.hedgeAfter)
    }

    /// Сильная модель (S-05, S-06): только она, без цепочки. Без ключа — nil (кнопка неактивна).
    public static func strong(settings: AppSettings, secrets: SecretStore, providers: [ProviderID: LLMProvider],
                              fallbackToGemini: Bool) -> ProviderChain? {
        var order = [settings.strongProvider]
        if fallbackToGemini && settings.strongProvider != .gemini { order.append(.gemini) }
        var steps: [ProviderChain.Step] = []
        CustomEndpoint.shared.update(from: settings)
        let accounts = secrets.accounts()
        for p in order {
            guard let provider = providers[p] else { continue }
            let keys = secrets.keys(p, in: accounts)
            if keys.isEmpty { continue }
            if p == .custom, !customConfigured(settings) { continue }
            if settings.paidProvidersSuspended && isPaid(p, settings: settings) { continue }
            for k in keys {
                steps.append(ProviderChain.Step(provider: provider, model: settings.modelIDs.effective(p), key: k.key, keySlot: k.slot))
            }
            let backup = settings.modelIDs.geminiBackup.trimmingCharacters(in: .whitespaces)
            if p == .gemini, fallbackToGemini, !backup.isEmpty, backup != settings.modelIDs.effective(.gemini) {
                for k in keys { steps.append(ProviderChain.Step(provider: provider, model: backup, key: k.key, keySlot: k.slot)) }
            }
        }
        guard let first = steps.first else { return nil }
        // Скриншот без ключа Anthropic уходит в Gemini (S-06); ручной вызов — только сильная модель (S-05), но все ее ключи.
        let manual = steps.filter { $0.provider.id == first.provider.id }
        return ProviderChain(steps: fallbackToGemini ? steps : manual, firstTokenTimeout: max(settings.firstTokenTimeout, 8))
    }
}

// MARK: - Параллельный запуск (R-36)

extension ProviderChain {
    private enum Signal: Sendable {
        case model(Int, String)
        case text(Int, String)
        case usage(Int, TokenUsage)
        case done(Int)
        case failed(Int, LLMError)
        case hedge(Int)
        case timeout(Int)
    }

    /// Попытки стартуют по очереди; следующая — сразу при ошибке или через `hedgeAfter` молчания текущей.
    /// Одновременно не больше двух попыток. Победитель — первая с текстом; остальные отменяются, их текст не показывается.
    /// Если победитель оборвался посреди ответа — `.restart` и следующая попытка.
    func runHedged(_ request: LLMRequest, hedgeAfter: Double) -> AsyncStream<ChainEvent> {
        AsyncStream { continuation in
            let task = Task {
                let start = DispatchTime.now().uptimeNanoseconds
                let usable = orderedUsableSteps(for: request)
                if usable.isEmpty {
                    continuation.yield(.exhausted(reason: L10n.t("нет ключей")))
                    continuation.finish()
                    return
                }
                let (inbox, post) = AsyncStream<Signal>.makeStream()
                var tasks: [Int: Task<Void, Never>] = [:]
                var models: [Int: String] = [:]
                var usages: [Int: TokenUsage] = [:]
                var started = Set<Int>()
                var winner: Int?
                var hadWinner = false
                var reasons: [String] = []
                var invalidKey = Set<String>()

                /// Следующая не начатая попытка по порядку цепочки. `avoiding` — параллельный запуск (hedge): только другой
                /// провайдер. Второй ключ того же провайдера не быстрее первого, зато тратит и его минутный лимит токенов
                /// (живой тест: параллельные запросы быстро выбирали TPM у всех ключей Groq).
                func launch(avoiding provider: ProviderID? = nil) {
                    guard let i = usable.indices.first(where: {
                        !started.contains($0) && !invalidKey.contains(usable[$0].keyID)
                            && (provider == nil || usable[$0].provider.id != provider)
                    }) else { return }
                    started.insert(i)
                    let step = usable[i]
                    models[i] = step.model
                    let timeout = max(firstTokenTimeout, step.minFirstTokenTimeout)
                    tasks[i] = Task {
                        let timers = Task {
                            try? await Task.sleep(for: .seconds(hedgeAfter))
                            if !Task.isCancelled { post.yield(.hedge(i)) }
                            try? await Task.sleep(for: .seconds(max(0, timeout - hedgeAfter)))
                            if !Task.isCancelled { post.yield(.timeout(i)) }
                        }
                        defer { timers.cancel() }
                        do {
                            for try await event in step.provider.stream(request, model: step.model, key: step.key ?? "") {
                                if Task.isCancelled { return }
                                switch event {
                                case .model(let m): post.yield(.model(i, m))
                                case .text(let t):
                                    timers.cancel()
                                    post.yield(.text(i, t))
                                case .usage(let u): post.yield(.usage(i, u))
                                case .done: break
                                }
                            }
                            if !Task.isCancelled { post.yield(.done(i)) }
                        } catch let e as LLMError {
                            if !Task.isCancelled { post.yield(.failed(i, e)) }
                        } catch {
                            if !Task.isCancelled { post.yield(.failed(i, .network(error.localizedDescription))) }
                        }
                    }
                }

                func fail(_ i: Int, _ error: LLMError) {
                    tasks[i]?.cancel()
                    tasks[i] = nil
                    let step = usable[i]
                    let pid = step.provider.id
                    var detail = ""
                    if case .http(_, let m) = error { detail = m }
                    Log.llm.error("provider \(pid.rawValue, privacy: .public) model=\(step.model, privacy: .public) key=\(step.keySlot) failed: \(error.description, privacy: .public) \(String(detail.prefix(200)), privacy: .public)")
                    continuation.yield(.providerFailed(pid, error))
                    continuation.yield(.keyFailed(pid, slot: step.keySlot, error))
                    health?.reportFailure(pid, step.model, slot: step.keySlot, error)
                    reasons.append("\(pid.displayName)\(step.keySlot > 1 ? L10n.f(" (ключ %lld)", step.keySlot) : "") \(step.model): \(error.description)")
                    if error.isInvalidKey { invalidKey.insert(step.keyID) }
                }

                launch()
                for await signal in inbox {
                    if Task.isCancelled { break }
                    switch signal {
                    case .model(let i, let m):
                        models[i] = m
                        if winner == i { continuation.yield(.model(usable[i].provider.id, m)) }
                    case .text(let i, let t):
                        if winner == nil, tasks[i] != nil {
                            winner = i
                            for (j, other) in tasks where j != i { other.cancel(); tasks[j] = nil }
                            let pid = usable[i].provider.id
                            continuation.yield(.attempt(pid, model: usable[i].model))
                            if hadWinner { continuation.yield(.restart(pid)) }
                            hadWinner = true
                            continuation.yield(.model(pid, models[i] ?? usable[i].model))
                            let ms = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
                            continuation.yield(.firstToken(pid, afterMs: ms))
                        }
                        if winner == i { continuation.yield(.text(t)) }
                    case .usage(let i, let u):
                        usages[i] = u
                    case .done(let i):
                        if winner == i {
                            let pid = usable[i].provider.id
                            let model = models[i] ?? usable[i].model
                            if let u = usages[i] { continuation.yield(.usage(pid, model: model, u)) }
                            health?.reportSuccess(pid, usable[i].model, slot: usable[i].keySlot)
                            continuation.yield(.finished(pid, model: model))
                            for (_, t) in tasks { t.cancel() }
                            continuation.finish()
                            return
                        } else if winner == nil, tasks[i] != nil {
                            fail(i, .badResponse(L10n.t("пустой ответ")))
                        }
                    case .failed(let i, let e):
                        guard tasks[i] != nil else { break }
                        if winner == i { winner = nil }
                        fail(i, e)
                        if !e.triggersFallback {
                            // Как в последовательном режиме: потребитель должен узнать, что ответа не будет,
                            // иначе панель остаётся в «Готовлю подсказку…» (COPILOT-07).
                            for (_, t) in tasks { t.cancel() }
                            if !Task.isCancelled { continuation.yield(.exhausted(reason: reasons.joined(separator: "; "))) }
                            continuation.finish()
                            return
                        }
                        if winner == nil, tasks.count == 1 { launch() }
                    case .hedge(let i):
                        // Текущая попытка молчит — запускаем следующую параллельно (не больше двух сразу).
                        if winner == nil, tasks[i] != nil, tasks.count < 2 { launch(avoiding: usable[i].provider.id) }
                    case .timeout(let i):
                        if winner == nil, tasks[i] != nil {
                            fail(i, .firstTokenTimeout)
                            if tasks.count == 1 { launch() }
                        }
                    }
                    if winner == nil, tasks.isEmpty {
                        launch()
                        if tasks.isEmpty {
                            // Все попытки отказали: последний шанс — подождать сброс лимита ключа и попробовать терпеливо.
                            if !Task.isCancelled,
                               await lastResort(request, usable: usable, invalidKey: invalidKey, start: start, continuation: continuation) {
                                continuation.finish()
                                return
                            }
                            if !Task.isCancelled { continuation.yield(.exhausted(reason: reasons.joined(separator: "; "))) }
                            continuation.finish()
                            return
                        }
                    }
                }
                for (_, t) in tasks { t.cancel() }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
