import AppKit
import Testing
@testable import Zeus
import ZeusCore

@MainActor
@Suite("Approval arming and fast answer cancel", .serialized)
struct ApprovalArmingAndCancelTests {
    @Test func aYesPressedTwiceDoesNotApproveTheNextCard() async {
        _ = NSApplication.shared
        let controller = NotchController()
        defer { controller.show(.closed) }
        controller.approvalArmingDelay = .seconds(30)
        let verdict = Task { @MainActor in
            await controller.requestApproval(agent: "Claude", project: "zeus", tool: "Bash", command: "ls", risk: .low,
                                             timeout: .seconds(30))
        }
        while controller.model.approval == nil { await Task.yield() }
        controller.model.approval?.resolve(.allow)
        #expect(controller.model.approval != nil, "the new card is still there")
        controller.model.approval?.resolve(.deny)
        #expect(await verdict.value == .deny)
    }
}

private final class NeverAnswers: BrainProvider, @unchecked Sendable {
    let id: ProviderID = .codexCLI
    let capabilities: ProviderCapabilities = [.streaming]
    private let lock = NSLock()
    private var open: [AsyncThrowingStream<BrainEvent, Error>.Continuation] = []
    func healthCheck() async -> ProviderHealth { .ready(version: "scripted") }
    func cancel(turn: UUID) async {}
    func send(_ request: BrainRequest) -> AsyncThrowingStream<BrainEvent, Error> {
        AsyncThrowingStream { continuation in lock.withLock { open.append(continuation) } }
    }
}

extension ApprovalArmingAndCancelTests {
    @Test(.timeLimit(.minutes(1))) func cancellingAFastAnswerThrowsInsteadOfHanging() async {
        let race = FastRaceRun(
            tiers: [FastRaceRun.Tier(id: "codex", provider: NeverAnswers())],
            request: BrainRequest(transcript: "hello", systemPrompt: "test", firstTextBudget: 30),
            deepTier: nil, deepReason: nil,
            callbacks: FastRaceRun.Callbacks(filler: {}, tierFailed: { _, _ in }, firstText: { _, _ in }, deliverDeep: { _ in }))
        let run = Task { @MainActor () -> Bool in
            do { try await race.run { _ in }; return false } catch { return error is CancellationError }
        }
        try? await Task.sleep(for: .milliseconds(100))
        race.cancel()
        let outcome = await withTaskGroup(of: Bool?.self) { group in
            group.addTask { await run.value }
            group.addTask { try? await Task.sleep(for: .seconds(5)); return nil }
            let first = await group.next() ?? nil
            run.cancel()
            group.cancelAll()
            return first
        }
        #expect(outcome == true, "cancel() ends run() with CancellationError")
    }

    @Test(.timeLimit(.minutes(1))) func cancellingStopsTextAlreadyWaitingToBeShown() async {
        let race = FastRaceRun(
            tiers: [FastRaceRun.Tier(id: "codex", provider: Burst())],
            request: BrainRequest(transcript: "hello", systemPrompt: "test", firstTextBudget: 30),
            deepTier: nil, deepReason: nil,
            callbacks: FastRaceRun.Callbacks(filler: {}, tierFailed: { _, _ in }, firstText: { _, _ in }, deliverDeep: { _ in }))
        var shown = 0
        do {
            try await race.run { _ in
                shown += 1
                Thread.sleep(forTimeInterval: 0.3) // let the rest queue up behind this piece
                race.cancel()
            }
        } catch {}
        #expect(shown == 1)
    }
}

private struct Burst: BrainProvider {
    let id: ProviderID = .codexCLI
    let capabilities: ProviderCapabilities = [.streaming]
    func healthCheck() async -> ProviderHealth { .ready(version: "scripted") }
    func cancel(turn: UUID) async {}
    func send(_ request: BrainRequest) -> AsyncThrowingStream<BrainEvent, Error> {
        AsyncThrowingStream { continuation in
            for piece in ["one ", "two ", "three "] { continuation.yield(.textDelta(piece)) }
            continuation.finish()
        }
    }
}
