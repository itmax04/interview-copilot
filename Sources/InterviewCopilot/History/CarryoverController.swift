import CopilotCore
import Foundation
import Observation

/// Перенос ответов ИИ-собеседования в профиль — COPILOT-20 R-02, R-06, R-10…R-12, R-16. Генерация идёт в фоне порциями
/// (как разбор) и пишет только предложения в запись сессии; в профиль пишет лишь `accept` — одно нажатие на одно предложение.
///
/// Запись в файл профиля — одна синхронная секция на главном акторе (чтение текущего файла → правка → запись, без `await`
/// между ними). Окно «Профиль» сохраняет файлы через тот же `BankController` на том же акторе, поэтому фоновая запись не
/// может вклиниться в его чтение-запись одного и того же файла (риск «гонки» из P-02 закрыт структурно, не замком).
@MainActor
@Observable
final class CarryoverController {
    /// Растёт при каждом изменении сохранённого переноса — окно перечитывает запись.
    private(set) var version = 0
    /// Сессии, у которых идёт генерация или пересчёт дублей.
    private(set) var running: Set<String> = []

    /// Профили для выбора целевого.
    var profiles: [ProfileInfo] { bank.profiles }

    /// Идущая сессия (живая) — разбор и перенос по ней не запускаются.
    var activeSessionID: () -> String? = { nil }
    /// Идёт ли какая-нибудь сессия: бесплатной квоты хватает на одну подсказку в минуту (F-15, R-12).
    var sessionLive: () -> Bool = { false }

    private let store: SessionStore
    private let model: AppModel
    private let bank: BankController
    private let providers: [ProviderID: LLMProvider]

    init(store: SessionStore, model: AppModel, bank: BankController, providers: [ProviderID: LLMProvider] = ChainFactory.providers()) {
        self.store = store
        self.model = model
        self.bank = bank
        self.providers = providers
    }

    /// Почему запуск сейчас невозможен; nil — можно. Для подсказки у кнопки (R-12) и журнала.
    enum Blocked: String {
        case live, nosession, unavailable, running
    }

    func blocked(_ id: String) -> Blocked? {
        if sessionLive() || activeSessionID() != nil { return .live }
        if running.contains(id) { return .running }
        guard let record = store.load(id) else { return .nosession }
        return CarryoverSelection.isAvailable(record) ? nil : .unavailable
    }

    // MARK: Запись сессии

    private func update(_ id: String, _ change: (inout SessionCarryover, SessionRecord) -> Void) -> SessionRecord? {
        guard var record = store.load(id) else { return nil }
        var carryover = record.carryover ?? SessionCarryover()
        change(&carryover, record)
        carryover.updatedAt = Date()
        record.carryover = carryover
        do { try store.save(record) } catch {
            Log.app.error("carryover save failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
        version += 1
        return record
    }

    private func chain(for record: SessionRecord) async -> ProviderChain {
        var settings = model.settings
        if let c = record.config { settings.chain = c.chain(from: settings.chain) }
        let secrets = model.secrets, providers = providers
        return await Task.detached { ChainFactory.chain(settings: settings, secrets: secrets, providers: providers) }.value
    }

    private func target(for record: SessionRecord) -> String? {
        CarryoverSelection.defaultTarget(sessionProfileID: record.config?.profileID, existing: bank.profiles.map(\.id), active: bank.activeID)
    }

    /// Профиль для запроса и проверки: целевой, с вакансией сессии; без профиля, если в настройках он выключен.
    private func profile(_ id: String?, record: SessionRecord) -> Profile? {
        guard model.settings.useProfile, record.profileDisabled != true,   // COPILOT-37 R-13: «Без профиля» во время звонка
              let id, bank.profiles.contains(where: { $0.id == id }) else { return nil }
        let loaded = bank.library.load(id)
        return record.config.map { $0.applyingJob(to: loaded) } ?? loaded
    }

    // MARK: Генерация (R-12)

    /// «Предложить для профиля» и «Повторить»: выполняет невыполненные шаги, после каждого сохраняет запись.
    func start(_ id: String) {
        if let reason = blocked(id) {
            Log.app.info("carryover_blocked reason=\(reason.rawValue, privacy: .public)")
            return
        }
        guard let record = store.load(id) else { return }
        running.insert(id)
        let redact = model.settings.piiFilterEnabled
        let threshold = model.settings.bankThreshold
        let general = bank.generalInstructions
        Task {
            defer { running.remove(id); version += 1 }
            let chain = await chain(for: record)
            let targetID = record.carryover?.targetProfileID.flatMap { t in bank.profiles.contains { $0.id == t } ? t : nil }
                ?? target(for: record)
            let profile = profile(targetID, record: record)
            guard var current = update(id, { c, r in
                c.targetProfileID = targetID
                c.status = .running(done: CarryoverPlanner.steps(r).count - CarryoverPlanner.pending(r).count, total: CarryoverPlanner.steps(r).count)
            }), let review = current.review else { return }
            let total = CarryoverPlanner.steps(current).count
            let context = CarryoverValidator.Context(exchanges: current.reviewableExchanges, profile: profile, general: general)
            let exchanges = Dictionary(uniqueKeysWithValues: current.exchanges.map { ($0.id, $0) })

            for (number, step) in CarryoverPlanner.pending(current).enumerated() {
                // Квота: сессия началась, пока шла генерация, — остановиться, сделанное сохранено, «Повторить» продолжит.
                if sessionLive() {
                    _ = update(id) { c, _ in c.status = .failed(L("Идёт сессия — повторите после её окончания")) }
                    Log.app.info("carryover_blocked reason=live")
                    return
                }
                let started = Date()
                let proposals: [CarryoverProposal]
                let dropped: Int
                let name: String
                let items: Int
                switch step.kind {
                case .bank(let ids):
                    name = "bank"
                    items = ids.count
                    let batch = ids.compactMap { exchanges[$0] }
                    let request = CarryoverPrompt.bankRequest(batch, review: review, profile: profile, redactPII: redact)
                    switch await ChainText.collect(chain, request) {
                    case .success(let text):
                        let drafts = CarryoverPrompt.parseBank(text, requested: ids)
                        guard !drafts.isEmpty else {
                            _ = update(id) { c, _ in c.status = .failed(L("Модель ответила не в формате переноса — повторите")) }
                            Log.app.error("carryover_generate step=bank unparsable")
                            return
                        }
                        let outcome = CarryoverValidator.bank(drafts, context: context)
                        proposals = outcome.proposals
                        dropped = outcome.dropped
                    case .failure(let e):
                        _ = update(id) { c, _ in c.status = .failed(e.description) }
                        return
                    }
                case .factsStyle:
                    name = "facts"
                    items = current.reviewableExchanges.count
                    let request = CarryoverPrompt.factsStyleRequest(exchanges: current.reviewableExchanges, review: review, profile: profile,
                                                                    general: general, redactPII: redact)
                    switch await ChainText.collect(chain, request) {
                    case .success(let text):
                        guard let draft = CarryoverPrompt.parseFactsStyle(text) else {
                            _ = update(id) { c, _ in c.status = .failed(L("Модель ответила не в формате переноса — повторите")) }
                            Log.app.error("carryover_generate step=facts unparsable")
                            return
                        }
                        let outcome = CarryoverValidator.factsStyle(draft, context: context)
                        proposals = outcome.proposals
                        dropped = outcome.dropped
                    case .failure(let e):
                        _ = update(id) { c, _ in c.status = .failed(e.description) }
                        return
                    }
                }
                guard let saved = update(id, { c, _ in
                    c.complete(step, adding: proposals, model: nil)
                    c.status = .running(done: c.completedSteps.count, total: total)
                }) else { return }
                current = saved
                Log.app.info("carryover_generate step=\(name, privacy: .public) batch=\(number + 1) items=\(items) kept=\(proposals.count) dropped=\(dropped) ms=\(Int(Date().timeIntervalSince(started) * 1000))")
            }

            // Дубли и «дополнение или новая» — после всех шагов, по карточкам целевого профиля (R-06).
            let pending = current.carryover?.proposals ?? []
            let resolution = await bank.carryoverResolution(pending, profileID: targetID, threshold: threshold)
            guard update(id, { c, _ in
                c.proposals.removeAll { resolution.duplicates.contains($0.id) }
                c.retarget(to: targetID, resolution: resolution)
                c.status = .done
            }) != nil else { return }
            Log.app.info("carryover_generate done proposals=\(pending.count - resolution.duplicates.count) merges=\(resolution.merges.count) duplicates=\(resolution.duplicates.count) dedupe=\(!resolution.unavailable)")
        }
    }

    /// Смена целевого профиля: у ожидающих предложений банка пересчитывается решение, принятые остаются (R-10).
    func setTarget(_ id: String, profileID: String) {
        guard bank.profiles.contains(where: { $0.id == profileID }), !running.contains(id), let record = store.load(id),
              let carryover = record.carryover, carryover.targetProfileID != profileID else { return }
        running.insert(id)
        let threshold = model.settings.bankThreshold
        Task {
            defer { running.remove(id); version += 1 }
            let resolution = await bank.carryoverResolution(carryover.proposals, profileID: profileID, threshold: threshold)
            _ = update(id) { c, _ in
                c.proposals.removeAll { resolution.duplicates.contains($0.id) }
                c.retarget(to: profileID, resolution: resolution)
            }
        }
    }

    // MARK: Предложения по одному (R-09)

    /// Правка полей ожидающего предложения.
    func edit(_ id: String, proposal: String, fields: CarryoverProposal.Fields) {
        guard !running.contains(id) else { return }
        _ = update(id) { c, _ in c.edit(proposal, fields: fields) }
    }

    func reject(_ id: String, proposal: String) { guard !running.contains(id) else { return }; _ = update(id) { c, _ in c.reject(proposal) } }

    func restore(_ id: String, proposal: String) { guard !running.contains(id) else { return }; _ = update(id) { c, _ in c.restore(proposal) } }

    /// «Принять»: запись одного предложения выбранным действием в целевой профиль. Возвращает текст ошибки (он же
    /// остаётся у предложения); nil — записано. Ничего не пишется, если «Принять» заблокировано (заглушки, длина).
    @discardableResult
    func accept(_ id: String, proposal proposalID: String, action: CarryoverApplyAction) -> String? {
        guard !running.contains(id) else {
            Log.app.info("carryover_blocked reason=running")
            return L("Идёт проверка дублей — подождите")
        }
        // Повторное нажатие: уже записано, ошибка не нужна.
        if store.load(id)?.carryover?.proposal(proposalID)?.state == .accepted { return nil }
        guard let record = store.load(id), let carryover = record.carryover, let proposal = carryover.proposal(proposalID),
              carryover.canAccept(proposalID, action: action) else {
            Log.app.info("carryover_blocked reason=guard")
            return L("Это предложение сейчас нельзя принять")
        }
        guard let profileID = carryover.targetProfileID, bank.profiles.contains(where: { $0.id == profileID }) else {
            let message = L("Профиль, в который переносим, не найден")
            _ = update(id) { c, _ in c.markFailed(proposalID, message: message) }
            return message
        }
        let source = CarryoverWriter.Source(sessionID: id, date: record.startedAt)
        // Без `await` между чтением файла и записью: см. описание типа.
        let outcome: CarryoverWriter.Outcome
        do {
            outcome = try CarryoverWriter.apply(proposal, action: action, to: profileID, source: source, library: bank.library)
        } catch {
            let message = "\(error)"
            _ = update(id) { c, _ in c.markFailed(proposalID, message: message) }
            Log.app.error("carryover_apply kind=\(proposal.kind.rawValue, privacy: .public) failed")
            return message
        }
        bank.profileFilesChanged(profileID, questions: proposal.kind == .bank, doc: proposal.kind == .fact ? .facts : proposal.kind == .style ? .instructions : nil)
        _ = update(id) { c, _ in c.markAccepted(proposalID, action: action, profileID: profileID) }
        let merge = proposal.kind != .bank ? "none" : action == .addPhrasings ? "phrasing" : action == .replaceAnswer ? "answer" : "none"
        Log.app.info("carryover_apply kind=\(proposal.kind.rawValue, privacy: .public) merge=\(merge, privacy: .public) unchanged=\(outcome == .unchanged)")
        return nil
    }
}
