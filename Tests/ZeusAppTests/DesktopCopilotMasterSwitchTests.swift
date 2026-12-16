import AppKit
import CoreGraphics
import Foundation
import Testing
import ZeusCore
@testable import Zeus

/// Desktop Copilot master switch (audit findings S1 and S9). Lives in the `DesktopCopilotAppTests` suite so
/// every test that touches the shared agent and executor singletons runs serialized. Every test uses a
/// disposable UserDefaults suite, forces Accessibility off and serves a synthetic frame so nothing can scan
/// or capture the real desktop, and restores the shared singletons it touches.
extension DesktopCopilotAppTests {
    private struct Rig {
        let suiteName: String
        let defaults: UserDefaults
        let settings: DesktopCopilotSettings
        let priorSettings: DesktopCopilotSettings
        let httpCalls: CallCounter
    }

    private final class CallCounter: @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0
        var value: Int { lock.withLock { count } }
        func bump() { lock.withLock { count += 1 } }
    }

    private func makeRig() throws -> Rig {
        let suiteName = "zeus.desktop-copilot.master-switch.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        let settings = DesktopCopilotSettings(defaults: defaults)
        let agent = DesktopCopilotAgent.shared
        let executor = DesktopCopilotExecutor.shared
        let rig = Rig(suiteName: suiteName, defaults: defaults, settings: settings, priorSettings: agent.settings, httpCalls: CallCounter())
        agent.settings = settings
        executor.accessibilityTrustedOverride = { false }
        executor.screenPermissionOverride = { true }
        executor.frameCaptureOverride = { Self.syntheticFrame(fillByte: 90) }
        executor.physicalPointerEnabledOverride = { false }
        let calls = rig.httpCalls
        agent.httpTransportOverride = { request in
            calls.bump()
            throw URLError(.notConnectedToInternet)
        }
        DesktopOverlayMarksController.shared.clear()
        return rig
    }

    private func tearDown(_ rig: Rig) {
        let agent = DesktopCopilotAgent.shared
        let executor = DesktopCopilotExecutor.shared
        agent.stop()
        agent.resetConversation()
        agent.settings = rig.priorSettings
        agent.httpTransportOverride = nil
        executor.accessibilityTrustedOverride = nil
        executor.screenPermissionOverride = nil
        executor.frameCaptureOverride = nil
        executor.physicalPointerEnabledOverride = nil
        DesktopOverlayMarksController.shared.clear()
        DesktopCopilotBarController.shared.close()
        rig.defaults.removePersistentDomain(forName: rig.suiteName)
    }

    // MARK: Defaults and persistence

    @Test func freshDefaultsAreAllOff() throws {
        let rig = try makeRig()
        defer { tearDown(rig) }
        #expect(rig.settings.enabled == false)
        #expect(rig.settings.enableLiveDesktopTools == false)
        #expect(rig.settings.liveToolsActive == false)
        #expect(rig.settings.shareControlNames == false)
        #expect(rig.settings.slowerMouseMovement == false)

        rig.settings.enabled = true
        let reloaded = DesktopCopilotSettings(defaults: rig.defaults)
        #expect(reloaded.enabled == true)
        #expect(reloaded.enableLiveDesktopTools == false)
    }

    @Test func liveToolsNeedBothSwitches() throws {
        let rig = try makeRig()
        defer { tearDown(rig) }
        rig.settings.enableLiveDesktopTools = true
        #expect(rig.settings.liveToolsActive == false, "live tools alone never count while the master switch is off")
        rig.settings.enabled = true
        #expect(rig.settings.liveToolsActive == true)
        rig.settings.enableLiveDesktopTools = false
        #expect(rig.settings.liveToolsActive == false)
    }

    // MARK: Agent entry points

    @Test func disabledAgentExecutesNothing() async throws {
        let rig = try makeRig()
        defer { tearDown(rig) }
        let agent = DesktopCopilotAgent.shared
        let overlay = DesktopOverlayMarksController.shared

        #expect(await agent.tryLocalOrPoint("label Test Marker", fromVoice: false) == nil)
        #expect(await agent.tryLocalOrPoint("scroll down", fromVoice: true) == nil)
        #expect(await agent.tryLocalOrPoint("point to the Save button", fromVoice: true) == nil)
        #expect(overlay.marks.isEmpty)

        #expect(await agent.run("label Test Marker", fromVoice: false) == DesktopCopilotAgent.offMessage)
        #expect(await agent.run("highlight the save button", fromVoice: false) == DesktopCopilotAgent.offMessage)
        #expect(overlay.marks.isEmpty)
        #expect(agent.isRunning == false)
        #expect(rig.httpCalls.value == 0)
    }

    @Test func enabledAgentStillRunsLocalCommands() async throws {
        let rig = try makeRig()
        defer { tearDown(rig) }
        rig.settings.enabled = true
        let reply = await DesktopCopilotAgent.shared.tryLocalOrPoint("label Test Marker", fromVoice: false)
        #expect(reply != nil)
        #expect(DesktopOverlayMarksController.shared.marks.last?.step.text == "Test Marker")
    }

    @Test func disabledLiveToolCallsAreRefusedWithoutRunningAnything() async throws {
        let rig = try makeRig()
        defer { tearDown(rig) }
        let agent = DesktopCopilotAgent.shared
        let args = #"{"steps":[{"action":"label","x":300,"y":400,"text":"Settings"}]}"#

        rig.settings.enableLiveDesktopTools = true
        let masterOff = await agent.handleLiveToolCall(callID: "g1-master-off", name: "desktop", argsJSON: args, activeTranscript: "")
        #expect(masterOff.output == DesktopCopilotAgent.offMessage)
        #expect(DesktopOverlayMarksController.shared.marks.isEmpty)

        rig.settings.enabled = true
        rig.settings.enableLiveDesktopTools = false
        let liveOff = await agent.handleLiveToolCall(callID: "g1-live-off", name: "desktop", argsJSON: args, activeTranscript: "")
        #expect(liveOff.output.contains("disabled"))
        #expect(DesktopOverlayMarksController.shared.marks.isEmpty)

        rig.settings.enableLiveDesktopTools = true
        let allowed = await agent.handleLiveToolCall(callID: "g1-both-on", name: "desktop", argsJSON: args, activeTranscript: "")
        #expect(allowed.output != DesktopCopilotAgent.offMessage)
        #expect(DesktopOverlayMarksController.shared.marks.last?.step.text == "Settings")
    }

    // MARK: Live sessions

    @Test func liveSessionsAreExactlyAsBeforeWhenEitherSwitchIsOff() throws {
        let rig = try makeRig()
        defer { tearDown(rig) }

        func expectLegacy(_ label: String, sourceLocation: SourceLocation = #_sourceLocation) {
            let profile = DesktopLiveSessionProfile.resolve(settings: rig.settings, canSeeScreen: true)
            #expect(profile.attachesDesktopTool == false, "\(label): no desktop tool", sourceLocation: sourceLocation)
            #expect(profile.desktopInstructionSuffix == nil, "\(label): prompt unchanged", sourceLocation: sourceLocation)
            #expect(profile.geminiSilenceDurationMs == nil, "\(label): default silence detection", sourceLocation: sourceLocation)
            #expect(profile.geminiSlidingWindowCompression == false, sourceLocation: sourceLocation)
            #expect(profile.geminiFrameInterval == .seconds(4), "\(label): Gemini frames every 4 s", sourceLocation: sourceLocation)
            #expect(profile.openAIFrameInterval == .seconds(5), "\(label): OpenAI frames every 5 s", sourceLocation: sourceLocation)
        }

        expectLegacy("fresh defaults")
        rig.settings.enableLiveDesktopTools = true
        expectLegacy("live tools on, master off")
        rig.settings.enableLiveDesktopTools = false
        rig.settings.enabled = true
        expectLegacy("master on, live tools off")
    }

    @Test func liveSessionsGetTheDesktopToolOnlyWithBothSwitchesAndScreenSight() throws {
        let rig = try makeRig()
        defer { tearDown(rig) }
        rig.settings.enabled = true
        rig.settings.enableLiveDesktopTools = true

        let sighted = DesktopLiveSessionProfile.resolve(settings: rig.settings, canSeeScreen: true)
        #expect(sighted.attachesDesktopTool)
        #expect(sighted.desktopInstructionSuffix?.isEmpty == false)
        #expect(sighted.geminiSilenceDurationMs == 260)
        #expect(sighted.geminiSlidingWindowCompression)
        #expect(sighted.geminiFrameInterval == .seconds(1))
        #expect(sighted.openAIFrameInterval == .milliseconds(1500))

        let blind = DesktopLiveSessionProfile.resolve(settings: rig.settings, canSeeScreen: false)
        #expect(blind.attachesDesktopTool == false)
        #expect(blind.desktopInstructionSuffix == nil)
    }

    // MARK: Chat

    private final class ScriptedBrain: BrainProvider, @unchecked Sendable {
        let id: ProviderID = .claudeCLI
        let capabilities: ProviderCapabilities = [.streaming]
        private let lock = NSLock()
        private var seen: [BrainRequest] = []
        var requests: [BrainRequest] { lock.withLock { seen } }
        func healthCheck() async -> ProviderHealth { .ready(version: "scripted") }
        func cancel(turn: UUID) async {}
        func send(_ request: BrainRequest) -> AsyncThrowingStream<BrainEvent, Error> {
            lock.withLock { seen.append(request) }
            return AsyncThrowingStream { continuation in
                continuation.yield(.textDelta("Scripted reply."))
                continuation.yield(.done(nil))
                continuation.finish()
            }
        }
    }

    private func makeChat() throws -> (ChatModel, URL) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("zeus-g1-chat-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let model = ChatModel(store: ChatStore(root: root))
        model.brain = ScriptedBrain()
        return (model, root)
    }

    @Test(arguments: [false, true])
    func plainChatHighlightPhrasesNeverReachTheCopilot(masterSwitchOn: Bool) throws {
        let rig = try makeRig()
        defer { tearDown(rig) }
        rig.settings.enabled = masterSwitchOn
        let (model, root) = try makeChat()
        defer { try? FileManager.default.removeItem(at: root) }

        for phrase in ["Highlight the key risks in this plan", "Highlight the three biggest risks in this plan"] {
            // The phrase must not look like a screen question, so no capture can start in this test.
            try #require(!ScreenAwareness.isScreenQuestion(phrase))
            try #require(!BrainTurnPrep.usesFrontContext(transcript: phrase))
            model.newChat()
            model.draft = phrase
            model.send()
            model.stop()
            let messages = model.conversations.flatMap(\.messages)
            #expect(messages.contains { $0.role == .user && $0.text == phrase })
            #expect(!messages.contains { $0.engine == "desktop-copilot" }, "\(phrase): routed to the Copilot")
            #expect(DesktopCopilotAgent.shared.isRunning == false)
        }
        #expect(DesktopOverlayMarksController.shared.marks.isEmpty)
        #expect(rig.httpCalls.value == 0)
    }

    @Test func desktopSlashCommandWithMasterSwitchOffSaysSo() async throws {
        let rig = try makeRig()
        defer { tearDown(rig) }
        let (model, root) = try makeChat()
        defer { try? FileManager.default.removeItem(at: root) }

        model.draft = "/desktop highlight the save button"
        model.send()
        for _ in 0..<200 where model.isSending { try await Task.sleep(for: .milliseconds(10)) }
        #expect(model.isSending == false)
        let last = try #require(model.current.messages.last)
        #expect(last.text == DesktopCopilotAgent.offMessage)
        #expect(DesktopOverlayMarksController.shared.marks.isEmpty)
    }

    // MARK: CLI

    @MainActor
    private final class Quiet: LineSpeaking {
        var isSpeaking: Bool { false }
        var engineDescription: String { "quiet" }
        func speak(_ text: String, onStart: (@MainActor () -> Void)?) { onStart?() }
        func stop() {}
    }

    private func runCLI(_ text: String, cue: CallCounter) async throws -> ZeusCommandReply {
        let voice = VoiceTurnController(buddy: BuddyController(), notch: NotchController(), brain: ClaudeCLIProvider(), speaker: Quiet())
        let center = CommandCenter(voice: voice, gateEnabled: { true })
        center.onSensitiveCue = { message in if message != nil { cue.bump() } }
        let line = try JSONEncoder().encode(ZeusCommand(op: .desktop, text: text, speak: false))
        let data = try #require(await center.handle(line, peer: PeerContext { .allow }))
        return try JSONDecoder().decode(ZeusCommandReply.self, from: data)
    }

    @Test func cliDesktopCommandsReturnTheOffErrorWhileDisabled() async throws {
        let rig = try makeRig()
        defer { tearDown(rig) }
        let cue = CallCounter()
        for text in ["highlight the save button", "scroll down", "bar", "bar show"] {
            let reply = try await runCLI(text, cue: cue)
            #expect(reply.ok == false, "\(text)")
            #expect(reply.text == DesktopCopilotAgent.offMessage, "\(text)")
        }
        #expect(DesktopCopilotBarController.shared.isVisible == false)
        #expect(DesktopOverlayMarksController.shared.marks.isEmpty)
        #expect(cue.value == 0, "a refused desktop command never raises the capture cue")

        let status = try await runCLI("status", cue: cue)
        #expect(status.ok == true)
        #expect(status.status["enabled"] == "off")
        let stop = try await runCLI("stop", cue: cue)
        #expect(stop.ok == true, "stop stays available while off")
    }
}
