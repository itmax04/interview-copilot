import Foundation

/// Снимок → подготовка цепочки → отправка (COPILOT-09 R-15) с привязкой к эпохе сессии — COPILOT-37 R-05.
/// Захват и подготовка асинхронны: End, пауза или старт новой сессии меняют эпоху, и задача из прошлой эпохи
/// не вызывает `send` (и не показывает ошибку), даже если её захват закончился позже.
@MainActor
public final class ScreenshotRunner<Chain: Sendable> {
    public private(set) var epoch = 0
    private var task: Task<Void, Never>?

    public init() {}

    public var isRunning: Bool { task != nil }

    /// Новый снимок отменяет предыдущий в той же эпохе.
    /// - `allowed`: проверка на главном акторе после каждого асинхронного шага (пауза).
    /// - `send` вызывается не больше одного раза и только в эпохе запуска.
    public func start(capture: @escaping @Sendable () async throws -> Data,
                      prepare: @escaping @Sendable () async -> Chain?,
                      allowed: @escaping @MainActor () -> Bool,
                      send: @escaping @MainActor (Data, Chain?) -> Void,
                      failed: @escaping @MainActor (any Error) -> Void) {
        task?.cancel()
        let started = epoch
        task = Task { @MainActor [weak self] in
            @MainActor func live() -> Bool { !Task.isCancelled && self?.epoch == started && allowed() }
            do {
                let jpeg = try await capture()
                guard live() else { return }
                let chain = await prepare()
                guard live() else { return }
                send(jpeg, chain)
            } catch {
                guard !Task.isCancelled, self?.epoch == started else { return }
                failed(error)
            }
        }
    }

    /// End, старт сессии, пауза: текущая задача больше ничего не отправит.
    public func cancel() {
        epoch &+= 1
        task?.cancel()
        task = nil
    }
}
