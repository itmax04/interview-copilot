import Foundation
import Testing
@testable import CopilotCore

/// COPILOT-37 R-05: снимок, начатый до End, не уходит подменному провайдеру — в том числе при немедленном старте новой сессии.
@Suite("Снимок экрана и End — COPILOT-37 R-05")
@MainActor
struct ScreenshotRunnerTests {
    /// Отложенный захват: продолжается только после `release()`.
    final class Gate: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<Void, Never>?
        private var opened = false
        func wait() async {
            await withCheckedContinuation { c in
                lock.lock()
                if opened { lock.unlock(); c.resume(); return }
                continuation = c
                lock.unlock()
            }
        }
        func release() {
            lock.lock(); opened = true; let c = continuation; continuation = nil; lock.unlock()
            c?.resume()
        }
    }

    final class Provider { var requests: [Data] = []; var failures = 0 }

    nonisolated static let jpeg = Data([0xFF, 0xD8, 0x01, 0xFF, 0xD9])   // синтетическое «изображение»

    func run(_ runner: ScreenshotRunner<String>, provider: Provider, captureGate: Gate? = nil, prepareGate: Gate? = nil,
             image: Data = jpeg) {
        runner.start(
            capture: { await captureGate?.wait(); return image },
            prepare: { await prepareGate?.wait(); return "fake-chain" },
            allowed: { true },
            send: { data, _ in provider.requests.append(data) },
            failed: { _ in provider.failures += 1 })
    }

    func settle() async { for _ in 0..<20 { await Task.yield() }; try? await Task.sleep(for: .milliseconds(20)) }

    @Test func normalRunSendsOnce() async {
        let runner = ScreenshotRunner<String>(), provider = Provider()
        run(runner, provider: provider)
        await settle()
        #expect(provider.requests == [Self.jpeg])
    }

    @Test func endDuringCaptureSendsNothing() async {
        let runner = ScreenshotRunner<String>(), provider = Provider(), gate = Gate()
        run(runner, provider: provider, captureGate: gate)
        await settle()
        runner.cancel()          // End
        gate.release()           // захват завершился уже после End
        await settle()
        #expect(provider.requests.isEmpty && provider.failures == 0)
    }

    @Test func endDuringChainPreparationSendsNothing() async {
        let runner = ScreenshotRunner<String>(), provider = Provider(), gate = Gate()
        run(runner, provider: provider, prepareGate: gate)
        await settle()
        runner.cancel()
        gate.release()
        await settle()
        #expect(provider.requests.isEmpty)
    }

    /// End и сразу новая сессия: старая задача не отправляет, новая — отправляет только свой снимок.
    @Test func immediateNewSessionGetsOnlyItsOwnShot() async {
        let runner = ScreenshotRunner<String>(), provider = Provider(), oldGate = Gate()
        run(runner, provider: provider, captureGate: oldGate, image: Data([1]))
        await settle()
        runner.cancel()          // End
        runner.cancel()          // старт новой сессии
        run(runner, provider: provider, image: Data([2]))
        oldGate.release()
        await settle()
        #expect(provider.requests == [Data([2])])
    }

    @Test func captureErrorAfterEndIsSilent() async {
        struct Boom: Error {}
        let runner = ScreenshotRunner<String>(), provider = Provider(), gate = Gate()
        runner.start(capture: { await gate.wait(); throw Boom() }, prepare: { "x" }, allowed: { true },
                     send: { d, _ in provider.requests.append(d) }, failed: { _ in provider.failures += 1 })
        await settle()
        runner.cancel()
        gate.release()
        await settle()
        #expect(provider.failures == 0 && provider.requests.isEmpty)
    }

    @Test func pauseCheckBlocksSend() async {
        let runner = ScreenshotRunner<String>(), provider = Provider()
        runner.start(capture: { Self.jpeg }, prepare: { "x" }, allowed: { false },
                     send: { d, _ in provider.requests.append(d) }, failed: { _ in provider.failures += 1 })
        await settle()
        #expect(provider.requests.isEmpty)
    }
}
