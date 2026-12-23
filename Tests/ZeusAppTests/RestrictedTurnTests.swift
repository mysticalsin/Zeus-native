import Foundation
import Testing
import ZeusCore
@testable import Zeus

@MainActor
private final class SilentSpeaker: LineSpeaking {
    var isSpeaking: Bool { false }
    var engineDescription: String { "fake" }
    func stop() {}
    func speak(_ text: String, onStart: (@MainActor () -> Void)?) { onStart?() }
}

private final class RecordingProvider: BrainProvider, @unchecked Sendable {
    let id: ProviderID = .codexCLI
    let capabilities: ProviderCapabilities = [.streaming]
    private let lock = NSLock()
    private var seen: [BrainRequest] = []
    var requests: [BrainRequest] { lock.withLock { seen } }
    func healthCheck() async -> ProviderHealth { .ready(version: "scripted") }
    func cancel(turn: UUID) async {}
    func send(_ request: BrainRequest) -> AsyncThrowingStream<BrainEvent, Error> {
        lock.withLock { seen.append(request) }
        return AsyncThrowingStream { continuation in
            continuation.yield(.textDelta("Scripted answer."))
            continuation.yield(.done(nil))
            continuation.finish()
        }
    }
}

/// `zeus ask` while "Allow command-line control" is off: a short list of things it may do, and nothing else.
@MainActor
@Suite("Restricted command-line turns", .serialized)
struct RestrictedTurnTests {
    private struct Fixture {
        let host: VoiceTurnController
        let provider: RecordingProvider
        let root: URL
        var memoryURL: URL { root.appendingPathComponent("user-memory.json") }
    }

    private func fixture() throws -> Fixture {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("zeus-restricted-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let provider = RecordingProvider()
        let host = VoiceTurnController(buddy: BuddyController(), notch: NotchController(), brain: ClaudeCLIProvider(),
                                       speaker: SilentSpeaker(), drawConsent: { false }, seeScreen: { false },
                                       screenPermission: { false })
        host.seams = .silent()
        host.onFinishChimePlayed = {}
        host.engineCandidatesOverride = { [(.codex, "codex", provider)] }
        host.memoryPersistence = UserMemoryPersistence(url: root.appendingPathComponent("user-memory.json"))
        host.agentStore = AgentStore(root: root.appendingPathComponent("agents", isDirectory: true))
        return Fixture(host: host, provider: provider, root: root)
    }

    private func ask(_ host: VoiceTurnController, _ text: String, restricted: Bool) async -> TurnResult {
        await CLIAccess.$turnRestricted.withValue(restricted) {
            await host.textTurn(text, turn: UUID(), deep: false, speak: false)
        }
    }

    private func isRefused(_ result: TurnResult) -> Bool { result.spoken == VoiceTurnController.restrictedNote }

    @Test func aRestrictedTurnWritesNoMemoryAndNoAgentNote() async throws {
        let f = try fixture()
        defer { try? FileManager.default.removeItem(at: f.root); f.host.buddy.stop() }
        for phrase in ["remember that my door code is 4411", "forget that", "Scout, remember that the launch is Friday"] {
            #expect(isRefused(await ask(f.host, phrase, restricted: true)), "\(phrase)")
        }
        #expect(!FileManager.default.fileExists(atPath: f.memoryURL.path))
        #expect(!FileManager.default.fileExists(atPath: f.root.appendingPathComponent("agents").path))
        #expect(f.provider.requests.isEmpty, "a refused ask never reaches a model")
    }

    @Test func aRestrictedTurnReadsNoStoredData() async throws {
        let f = try fixture()
        defer { try? FileManager.default.removeItem(at: f.root); f.host.buddy.stop() }
        for phrase in ["search my second brain for salary", "how many to-dos do I have", "stop watching",
                       "ask Scout to read me the notes", "find my notes about salary", "open Safari"] {
            #expect(isRefused(await ask(f.host, phrase, restricted: true)), "\(phrase)")
        }
        #expect(f.provider.requests.isEmpty)
    }

    @Test func aRestrictedQuestionCarriesNoHistoryNoMemoryAndLeavesNoTrace() async throws {
        let f = try fixture()
        defer { try? FileManager.default.removeItem(at: f.root); f.host.buddy.stop() }
        var store = UserMemoryStore()
        _ = store.rememberRule("always call me Captain Zebra")
        try f.host.memoryPersistence.save(store)

        _ = await ask(f.host, "why is the sky blue", restricted: false)
        let owner = try #require(f.provider.requests.first)
        #expect(owner.systemPrompt.contains("Zebra"), "the owner's own turn still gets the memory block")

        _ = await ask(f.host, "why is grass green", restricted: true)
        let outside = try #require(f.provider.requests.last)
        #expect(f.provider.requests.count == 2)
        #expect(outside.history.isEmpty)
        #expect(!outside.systemPrompt.contains("Zebra"))
        #expect(outside.axSummary == nil)
        #expect(outside.activeTab == nil)
        #expect(outside.screenshots.isEmpty)
        #expect(outside.isolated, "a kept CLI conversation must not serve this turn")

        _ = await ask(f.host, "why is snow white", restricted: false)
        let later = try #require(f.provider.requests.last)
        #expect(later.history.map(\.user) == ["why is the sky blue"])
        #expect(!later.isolated)
    }

    @Test func aRestrictedTurnStillTellsTheTime() async throws {
        let f = try fixture()
        defer { try? FileManager.default.removeItem(at: f.root); f.host.buddy.stop() }
        let result = await ask(f.host, "what time is it", restricted: true)
        #expect(!isRefused(result))
        #expect(!result.spoken.isEmpty)
        #expect(f.provider.requests.isEmpty)
    }
}
