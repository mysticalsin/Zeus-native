import AppKit
import CoreGraphics
import Foundation
import Testing
import ZeusCore
@testable import Zeus

@MainActor
@Suite("Desktop Copilot native app integration", .serialized)
struct DesktopCopilotAppTests {
    /// The real host with every takeover input fixed: the pointer sits mid-display and nobody has typed for 1000 s,
    /// so a developer using the Mac while the suite runs can never read as "you took control". Any review that no
    /// test answered is declined at once instead of raising a real card that waits forever.
    static func hermeticHost() -> SystemDesktopHost {
        let host = SystemDesktopHost()
        #if DEBUG
        let primary = DesktopCopilotExecutor.primaryDisplayBounds()
        host.testingPointerLocation = DesktopPoint(x: primary.x + primary.width / 2, y: primary.y + primary.height / 2)
        host.testingSecondsSinceLastKeyDown = 1_000
        #endif
        return host
    }

    static func enterHermeticDesktop() -> any DesktopHost {
        let executor = DesktopCopilotExecutor.shared
        let prior = executor.host
        executor.testingInstallHost(hermeticHost())
        #if DEBUG
        DesktopActionReviewController.shared.testingDeclinesWithoutOverride = true
        #endif
        return prior
    }

    static func leaveHermeticDesktop(_ prior: any DesktopHost) {
        DesktopCopilotExecutor.shared.testingInstallHost(prior)
        #if DEBUG
        DesktopActionReviewController.shared.testingDeclinesWithoutOverride = false
        #endif
    }

    static func syntheticFrame(fillByte: UInt8) -> DesktopCopilotExecutor.FrameSnapshot {
        let width = 120
        let height = 120
        var pixels = [UInt8](repeating: fillByte, count: width * height * 4)
        for i in stride(from: 3, to: pixels.count, by: 4) { pixels[i] = 255 }
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
        let cg: CGImage = pixels.withUnsafeMutableBytes { raw in
            let ctx = CGContext(
                data: raw.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: colorSpace,
                bitmapInfo: bitmapInfo.rawValue
            )!
            return ctx.makeImage()!
        }
        let rep = NSBitmapImageRep(cgImage: cg)
        let jpeg = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.9]) ?? Data([fillByte])
        return DesktopCopilotExecutor.FrameSnapshot(
            jpegData: jpeg,
            cgImage: cg,
            width: width,
            height: height,
            capturedAtMs: DesktopCopilotExecutor.nowMs(),
            displayBounds: DesktopRect(x: 0, y: 0, width: 1440, height: 900)
        )
    }

    @Test func settingsResetShareControlNamesOnProviderSwitchAndDefaultSafe() throws {
        let suiteName = NSTemporaryDirectory() + "zeus.desktop-copilot.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = DesktopCopilotSettings(defaults: defaults)
        #expect(settings.shareControlNames == false)
        #expect(settings.pointerTolerance == .sensitive)
        #expect(settings.connection == .zeusBrain)
        #expect(settings.enabled == false)
        #expect(settings.enableLiveDesktopTools == false)
        #expect(!PhysicalPointerSettings.enabled(storedValue: nil))

        settings.shareControlNames = true
        #expect(settings.shareControlNames == true)
        settings.connection = .openRouter
        #expect(settings.shareControlNames == false)

        // Custom instructions capped at 3000 characters
        settings.customInstructions = String(repeating: "x", count: 3500)
        #expect(settings.customInstructions.count == 3000)

        // Unknown language falls back cleanly to "auto"
        settings.language = "zz-unknown"
        #expect(settings.language == "auto")
    }

    @Test func executorEnforcesReviewAndAbortsWhenTargetPatchChanges() async throws {
        let executor = DesktopCopilotExecutor.shared
        let hermeticPriorHost = Self.enterHermeticDesktop()
        defer { Self.leaveHermeticDesktop(hermeticPriorHost) }
        let review = DesktopActionReviewController.shared
        defer {
            executor.cancel()
            executor.frameCaptureOverride = nil
            executor.accessibilityTrustedOverride = nil
            executor.screenPermissionOverride = nil
            executor.physicalPointerEnabledOverride = nil
            review.approvalOverride = nil
        }

        executor.accessibilityTrustedOverride = { true }
        executor.screenPermissionOverride = { true }

        // 1. Declining review aborts with .cancelled
        let frameA = Self.syntheticFrame(fillByte: 40)
        executor.frameCaptureOverride = { frameA }
        var reviewedTitle: String?
        review.approvalOverride = { req in
            reviewedTitle = req.step.action.reviewTitle
            return false
        }
        await #expect(throws: DesktopExecutorError.cancelled) {
            _ = try await executor.execute(steps: [DesktopActionStep(action: .click, x: 500, y: 500)], localOnly: false)
        }
        #expect(reviewedTitle == "Click")

        // 2. Approving review while target visually changes aborts with .targetChanged BEFORE any click
        let frameB = Self.syntheticFrame(fillByte: 230)
        var calls = 0
        executor.frameCaptureOverride = {
            calls += 1
            return calls == 1 ? frameA : frameB
        }
        review.approvalOverride = { _ in true }
        executor.cancel()
        await #expect(throws: DesktopExecutorError.targetChanged) {
            _ = try await executor.execute(steps: [DesktopActionStep(action: .click, x: 500, y: 500)], localOnly: false)
        }
    }

    @Test func executorGatesRawPointerClicksBehindPhysicalPointerSettings() async throws {
        let executor = DesktopCopilotExecutor.shared
        let hermeticPriorHost = Self.enterHermeticDesktop()
        defer { Self.leaveHermeticDesktop(hermeticPriorHost) }
        let review = DesktopActionReviewController.shared
        defer {
            executor.cancel()
            executor.frameCaptureOverride = nil
            executor.accessibilityTrustedOverride = nil
            executor.screenPermissionOverride = nil
            executor.physicalPointerEnabledOverride = nil
            review.approvalOverride = nil
        }

        executor.physicalPointerEnabledOverride = { false }
        executor.accessibilityTrustedOverride = { true }
        executor.screenPermissionOverride = { true }
        let frame = Self.syntheticFrame(fillByte: 120)
        executor.frameCaptureOverride = { frame }
        review.approvalOverride = { _ in true }

        await #expect(throws: DesktopExecutorError.physicalPointerDisabled) {
            _ = try await executor.execute(steps: [DesktopActionStep(action: .click, x: 500, y: 500)], localOnly: false)
        }
    }

    @Test func agentHandlesLocalMarksDuplicateLiveCallsAndPointingClickGuard() async throws {
        let suiteName = NSTemporaryDirectory() + "zeus.desktop-copilot.agent.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        let testSettings = DesktopCopilotSettings(defaults: defaults)
        testSettings.enabled = true
        let agent = DesktopCopilotAgent.shared
        let executor = DesktopCopilotExecutor.shared
        let hermeticPriorHost = Self.enterHermeticDesktop()
        defer { Self.leaveHermeticDesktop(hermeticPriorHost) }
        let overlay = DesktopOverlayMarksController.shared
        let priorSettings = agent.settings
        agent.settings = testSettings
        defer {
            agent.stop()
            agent.resetConversation()
            agent.settings = priorSettings
            executor.frameCaptureOverride = nil
            overlay.clear()
            defaults.removePersistentDomain(forName: suiteName)
        }

        testSettings.enableLiveDesktopTools = true

        // Instant local label command executes with zero network calls and updates overlay marks
        let localReply = await agent.tryLocalOrPoint("label Test Marker", fromVoice: false)
        #expect(localReply != nil)
        #expect(overlay.marks.last?.step.text == "Test Marker")

        // Live tool call rejects clicks when user only asked to point
        let pointGuard = await agent.handleLiveToolCall(
            callID: "live-call-point-1",
            name: "desktop",
            argsJSON: #"{"steps":[{"action":"click","x":300,"y":400}]}"#,
            activeTranscript: "point to the Settings button"
        )
        #expect(pointGuard.output.contains("not click"))

        // Duplicate live tool call ID is ignored silently
        let duplicate = await agent.handleLiveToolCall(
            callID: "live-call-point-1",
            name: "desktop",
            argsJSON: #"{"steps":[{"action":"label","x":300,"y":400,"text":"Settings"}]}"#,
            activeTranscript: "point to the Settings button"
        )
        #expect(duplicate.silent == true)
        #expect(duplicate.output.contains("Duplicate"))

        // Unknown tool name is rejected
        let unknown = await agent.handleLiveToolCall(
            callID: "live-call-unknown-1",
            name: "shell",
            argsJSON: #"{"steps":[]}"#,
            activeTranscript: ""
        )
        #expect(unknown.output.contains("Unknown tool"))
    }

    @Test func agentExecutesMockedGatewayToolLoopAndSkipsScreenshotsOnMetaFollowUp() async throws {
        let suiteName = NSTemporaryDirectory() + "zeus.desktop-copilot.gateway.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        let testSettings = DesktopCopilotSettings(defaults: defaults)
        testSettings.enabled = true
        let agent = DesktopCopilotAgent.shared
        let executor = DesktopCopilotExecutor.shared
        let hermeticPriorHost = Self.enterHermeticDesktop()
        defer { Self.leaveHermeticDesktop(hermeticPriorHost) }
        let overlay = DesktopOverlayMarksController.shared
        let priorSettings = agent.settings
        agent.settings = testSettings
        defer {
            agent.stop()
            agent.resetConversation()
            agent.settings = priorSettings
            agent.httpTransportOverride = nil
            executor.frameCaptureOverride = nil
            executor.screenPermissionOverride = nil
            overlay.clear()
            defaults.removePersistentDomain(forName: suiteName)
        }

        testSettings.connection = .customGateway
        testSettings.customGatewayBaseURL = "http://127.0.0.1:9999/v1"
        testSettings.customGatewayModel = "vision-test"

        var captureCalls = 0
        executor.screenPermissionOverride = { true }
        executor.frameCaptureOverride = {
            captureCalls += 1
            return Self.syntheticFrame(fillByte: 80)
        }

        final class RequestCounter: @unchecked Sendable {
            private let lock = NSLock()
            private var value = 0
            func next() -> Int {
                lock.withLock {
                    value += 1
                    return value
                }
            }
        }
        let counter = RequestCounter()
        agent.httpTransportOverride = { request in
            let idx = counter.next()
            let responseJSON: String
            if idx == 1 {
                // Tool call returning a safe visual label mark
                responseJSON = """
                {
                  "choices": [{
                    "message": {
                      "role": "assistant",
                      "content": "Highlighted the search bar.",
                      "tool_calls": [{
                        "id": "call_mock_1",
                        "type": "function",
                        "function": {
                          "name": "desktop",
                          "arguments": "{\\"steps\\":[{\\"action\\":\\"label\\",\\"x\\":500,\\"y\\":200,\\"text\\":\\"Search bar\\"}]}"
                        }
                      }]
                    }
                  }]
                }
                """
            } else {
                // Second turn is conversation-only follow-up: must NOT contain image_url
                let bodyStr = request.httpBody.map { String(decoding: $0, as: UTF8.self) } ?? ""
                let hadImage = bodyStr.contains("image_url")
                responseJSON = """
                {
                  "choices": [{
                    "message": {
                      "role": "assistant",
                      "content": "\(hadImage ? "SAW_IMAGE" : "NO_IMAGE_FOLLOWUP")"
                    }
                  }]
                }
                """
            }
            let http = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (Data(responseJSON.utf8), http)
        }

        let firstReply = await agent.run("Show me where the search bar is", fromVoice: false)
        #expect(firstReply == "Highlighted the search bar.")
        #expect(overlay.marks.last?.step.text == "Search bar")
        #expect(captureCalls == 1)

        // Meta-conversation follow-up must skip screenshots completely!
        let followUp = await agent.run("What did I just ask?", fromVoice: false)
        #expect(followUp == "NO_IMAGE_FOLLOWUP")
        #expect(captureCalls == 1)
    }

    @Test func ollamaVisionBlocksCloudTaggedModelsAndZeusCLIParsesDesktopSubcommands() async throws {
        let suiteName = NSTemporaryDirectory() + "zeus.desktop-copilot.ollama.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        let testSettings = DesktopCopilotSettings(defaults: defaults)
        testSettings.enabled = true
        let agent = DesktopCopilotAgent.shared
        let priorSettings = agent.settings
        agent.settings = testSettings
        defer {
            agent.stop()
            agent.settings = priorSettings
            defaults.removePersistentDomain(forName: suiteName)
        }

        testSettings.connection = .ollamaVision
        testSettings.ollamaVisionModel = "qwen3-vl:cloud"
        let reply = await agent.run("Describe the active window", fromVoice: false)
        #expect(reply.contains("cloud-tagged"))

        let parsedStatus = try ZeusCLI.parse(["desktop", "status"])
        let statusCmd = try #require(parsedStatus.command)
        #expect(statusCmd.op == .desktop)
        #expect(statusCmd.text == "status")

        let parsedGoal = try ZeusCLI.parse(["desktop", "highlight", "the", "save", "button"])
        let goalCmd = try #require(parsedGoal.command)
        #expect(goalCmd.op == .desktop)
        #expect(goalCmd.speak == true)
        #expect(goalCmd.text == "highlight the save button")

        let parsedQuiet = try ZeusCLI.parse(["desktop", "--quiet", "scroll", "down"])
        let quietCmd = try #require(parsedQuiet.command)
        #expect(quietCmd.op == .desktop)
        #expect(quietCmd.speak == false)
        #expect(quietCmd.text == "scroll down")
    }
}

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
        let priorHost: any DesktopHost
    }

    private final class CallCounter: @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0
        var value: Int { lock.withLock { count } }
        func bump() { lock.withLock { count += 1 } }
    }

    private func makeRig() throws -> Rig {
        let suiteName = NSTemporaryDirectory() + "zeus.desktop-copilot.master-switch.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        let settings = DesktopCopilotSettings(defaults: defaults)
        let agent = DesktopCopilotAgent.shared
        let executor = DesktopCopilotExecutor.shared
        let rig = Rig(suiteName: suiteName, defaults: defaults, settings: settings, priorSettings: agent.settings, httpCalls: CallCounter(), priorHost: executor.host)
        agent.settings = settings
        // The real host with a fixed pointer: these tests never read where the developer's pointer happens to be
        // (a pointer on a second display read as "Pointer outside the primary display").
        let host = Self.hermeticHost()
        #if DEBUG
        DesktopActionReviewController.shared.testingDeclinesWithoutOverride = true
        #endif
        executor.testingInstallHost(host)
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
        executor.testingInstallHost(rig.priorHost)
        #if DEBUG
        DesktopActionReviewController.shared.testingDeclinesWithoutOverride = false
        #endif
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
        let model = ChatModel(store: ChatStore(root: root), router: Self.emptyMac())
        model.brain = ScriptedBrain()
        return (model, root)
    }

    /// A Mac with no AI command line tool, no key, no endpoint and no local model: what CI runs on.
    private static func emptyMac(localServer: BrainProvider? = nil) -> RouterSettings {
        let suite = NSTemporaryDirectory() + "zeus-chat-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return RouterSettings(defaults: defaults, detect: { [:] }, hasAnthropicKey: { false }, openAIKey: { nil },
                              anyLLM: { nil }, localServer: { localServer })
    }

    private final class FailingBrain: BrainProvider, @unchecked Sendable {
        let id: ProviderID = .claudeCLI
        let capabilities: ProviderCapabilities = [.streaming]
        func healthCheck() async -> ProviderHealth { .notInstalled }
        func cancel(turn: UUID) async {}
        func send(_ request: BrainRequest) -> AsyncThrowingStream<BrainEvent, Error> {
            AsyncThrowingStream { $0.finish(throwing: ClaudeCLIProvider.ProviderError.failed("HTTP 500")) }
        }
    }

    private func finishedMessages(_ model: ChatModel) async throws -> [ChatMessage] {
        for _ in 0..<500 where model.isSending { try await Task.sleep(for: .milliseconds(10)) }
        #expect(model.isSending == false)
        return model.current.messages
    }

    private static let plainQuestion = "Name three colours of the rainbow"

    @Test func chatWithoutACLIStillAsksTheAppsOwnProvider() async throws {
        let (model, root) = try makeChat()
        defer { try? FileManager.default.removeItem(at: root) }
        model.draft = Self.plainQuestion
        model.send()
        let messages = try await finishedMessages(model)
        #expect(messages.map(\.text) == [Self.plainQuestion, "Scripted reply."])
    }

    @Test func chatWithOnlyALocalModelIsAnswered() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("zeus-g1-local-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let model = ChatModel(store: ChatStore(root: root), router: Self.emptyMac(localServer: ScriptedBrain()))
        model.draft = Self.plainQuestion
        model.send()
        let messages = try await finishedMessages(model)
        #expect(messages.map(\.text) == [Self.plainQuestion, "Scripted reply."])
    }

    @Test func chatWithNoAIAtAllKeepsTheMessageAndSaysWhy() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("zeus-g1-none-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let model = ChatModel(store: ChatStore(root: root), router: Self.emptyMac())
        model.draft = Self.plainQuestion
        model.send()
        let messages = try await finishedMessages(model)
        #expect(messages.first?.role == .user && messages.first?.text == Self.plainQuestion)
        #expect(messages.last?.failed == true && messages.last?.text.isEmpty == false)
        #expect(messages.count == 2)
    }

    /// A key or an endpoint is enough to be a candidate, and a private task never leaves the Mac.
    @Test func chatCandidatesCountKeysAndEndpointsAndKeepPrivateTasksLocal() {
        let defaults = UserDefaults(suiteName: NSTemporaryDirectory() + "zeus-chat-\(UUID().uuidString)")!
        let router = RouterSettings(defaults: defaults, detect: { [:] }, hasAnthropicKey: { true }, openAIKey: { nil },
                                    anyLLM: { (AnyLLMConfig(baseURL: "https://llm.example.com/v1", model: "small-model"), nil) },
                                    localServer: { ScriptedBrain() })
        #expect(router.hasConnectedAI)
        #expect(router.chatCandidates(task: .quickAnswer, claude: nil).map(\.engine) == ["anthropic-api", "any-llm", "ollama"])
        #expect(router.chatCandidates(task: .privateLocal, claude: ScriptedBrain()).map(\.engine) == ["ollama"])
    }

    @Test func chatKeepsTheMessageWhenTheProviderFailsBeforeAnyText() async throws {
        let (model, root) = try makeChat()
        defer { try? FileManager.default.removeItem(at: root) }
        model.brain = FailingBrain()
        model.draft = Self.plainQuestion
        model.send()
        let messages = try await finishedMessages(model)
        #expect(messages.first?.role == .user && messages.first?.text == Self.plainQuestion)
        #expect(messages.last?.failed == true)
        #expect(messages.count == 2)
    }

    private final class CutOffBrain: BrainProvider, @unchecked Sendable {
        let id: ProviderID = .claudeCLI
        let capabilities: ProviderCapabilities = [.streaming]
        func healthCheck() async -> ProviderHealth { .notInstalled }
        func cancel(turn: UUID) async {}
        func send(_ request: BrainRequest) -> AsyncThrowingStream<BrainEvent, Error> {
            AsyncThrowingStream {
                $0.yield(.textDelta("Red, orange"))
                $0.finish(throwing: ClaudeCLIProvider.ProviderError.failed("HTTP 500"))
            }
        }
    }

    @Test func sendingAFailedQuestionAgainShowsItOnce() async throws {
        let (model, root) = try makeChat()
        defer { try? FileManager.default.removeItem(at: root) }
        model.brain = FailingBrain()
        model.draft = Self.plainQuestion
        model.send()
        _ = try await finishedMessages(model)
        #expect(model.draft == Self.plainQuestion)
        model.brain = ScriptedBrain()
        model.send()
        let messages = try await finishedMessages(model)
        #expect(messages.map(\.text) == [Self.plainQuestion, "Scripted reply."])
    }

    @Test func sendingAgainWithNoAIShowsTheQuestionOnce() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("zeus-g1-again-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let model = ChatModel(store: ChatStore(root: root), router: Self.emptyMac())
        model.draft = Self.plainQuestion
        model.send()
        model.send()
        let messages = try await finishedMessages(model)
        #expect(messages.count == 2)
        #expect(messages.first?.text == Self.plainQuestion && messages.last?.failed == true)
    }

    @Test func anEditedQuestionIsAddedBelowTheFailedOne() async throws {
        let (model, root) = try makeChat()
        defer { try? FileManager.default.removeItem(at: root) }
        model.brain = FailingBrain()
        model.draft = Self.plainQuestion
        model.send()
        _ = try await finishedMessages(model)
        model.brain = ScriptedBrain()
        model.draft = Self.plainQuestion + " please"
        model.send()
        let messages = try await finishedMessages(model)
        #expect(messages.count == 4)
        #expect(messages.first?.text == Self.plainQuestion)
    }

    @Test func aPartialAnswerIsNeverRemoved() async throws {
        let (model, root) = try makeChat()
        defer { try? FileManager.default.removeItem(at: root) }
        model.brain = CutOffBrain()
        model.draft = Self.plainQuestion
        model.send()
        let first = try await finishedMessages(model)
        #expect(first.last?.failed == true && first.last?.text.hasPrefix("Red, orange") == true)
        model.brain = ScriptedBrain()
        model.draft = Self.plainQuestion
        model.send()
        let messages = try await finishedMessages(model)
        #expect(messages.count == 4)
        #expect(Array(messages.prefix(2)) == first)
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

    // MARK: Screen marks

    private func answered(_ model: ChatModel, _ phrase: String) async throws {
        model.draft = phrase
        model.send()
        for _ in 0..<500 where model.isSending { try await Task.sleep(for: .milliseconds(10)) }
        #expect(model.isSending == false)
    }

    @Test func aChatReplyIsMarkedWhenItsTurnCarriedAScreenAnswer() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("zeus-marks-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let brain = ScriptedBrain()
        let model = ChatModel(store: ChatStore(root: root))
        model.providerOverride = brain
        try await answered(model, "Highlight the key risks in this plan")
        #expect(brain.requests.last?.carriesScreenContent == false)
        #expect(model.current.messages.last?.fromScreen == false)
        model.recordExchange(user: "research", assistant: "from the web")
        #expect(model.conversations.first?.messages.last?.fromScreen == true)
        let research = try #require(model.conversations.first)
        model.select(research.id)
        try await answered(model, "Highlight the three biggest risks in this plan")
        #expect(brain.requests.last?.carriesScreenContent == true)
        #expect(model.current.messages.last?.fromScreen == true)
    }

    @Test func aDesktopCopilotExchangeIsMarkedInChatAndInItsOwnHistory() async throws {
        let rig = try makeRig()
        defer { tearDown(rig) }
        let (model, root) = try makeChat()
        defer { try? FileManager.default.removeItem(at: root) }
        model.draft = "/desktop highlight the save button"
        model.send()
        for _ in 0..<200 where model.isSending { try await Task.sleep(for: .milliseconds(10)) }
        #expect(model.current.messages.last?.fromScreen == true)
        let agent = DesktopCopilotAgent.shared
        agent.resetConversation()
        defer { agent.resetConversation() }
        agent.recordHistory(user: "what is on screen", assistant: "a form")
        #expect(agent.history.map(\.fromScreen) == [true])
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

    // MARK: Review findings

    private func sourceText(_ relativePath: String, file: StaticString = #filePath) throws -> String {
        var url = URL(fileURLWithPath: "\(file)")
        while url.lastPathComponent != "Tests" { url.deleteLastPathComponent() }
        url.deleteLastPathComponent()
        return try String(contentsOf: url.appendingPathComponent(relativePath), encoding: .utf8)
    }

    @Test func agentOwnedLiveSessionsAttachTheToolWheneverTheMasterSwitchIsOn() throws {
        let rig = try makeRig()
        defer { tearDown(rig) }
        // Master on, ordinary live tools off (the default): the agent's own session must still be able to act.
        rig.settings.enabled = true
        #expect(DesktopLiveSessionProfile.resolve(settings: rig.settings, canSeeScreen: true, agentOwned: true).attachesDesktopTool)
        #expect(DesktopLiveSessionProfile.resolve(settings: rig.settings, canSeeScreen: true, agentOwned: false).attachesDesktopTool == false)
        // The user's own live session cadence stays as before while its live tools are off.
        #expect(DesktopLiveSessionProfile.resolve(settings: rig.settings, canSeeScreen: true, agentOwned: false).geminiFrameInterval == .seconds(4))
        // Master off: nothing attaches, owned or not.
        rig.settings.enabled = false
        rig.settings.enableLiveDesktopTools = true
        #expect(DesktopLiveSessionProfile.resolve(settings: rig.settings, canSeeScreen: true, agentOwned: true).attachesDesktopTool == false)
    }

    @Test func liveConnectArgumentsDeclareTheToolOnlyForAnAttachingProfile() throws {
        let rig = try makeRig()
        defer { tearDown(rig) }

        let off = DesktopLiveSessionProfile.resolve(settings: rig.settings, canSeeScreen: true)
        let offGemini = off.geminiConnection(systemInstruction: nil, canSeeScreen: true)
        #expect(offGemini.tools == nil)
        #expect(offGemini.instruction == ZeusPrompt.system)
        #expect(offGemini.silenceDurationMs == nil)
        #expect(offGemini.slidingWindowCompression == false)
        let offBlind = off.geminiConnection(systemInstruction: nil, canSeeScreen: false)
        #expect(offBlind.instruction == ZeusPrompt.system + "\n\n" + ScreenSightNote.textOnlyLine)
        let offOpenAI = off.openAIConnection(systemInstruction: nil, canSeeScreen: true, modelAcceptsLowReasoningEffort: true)
        #expect(offOpenAI.tools == nil)
        #expect(offOpenAI.instructions == ZeusPrompt.system)
        #expect(offOpenAI.reasoningEffort == nil)

        rig.settings.enabled = true
        rig.settings.enableLiveDesktopTools = true
        let on = DesktopLiveSessionProfile.resolve(settings: rig.settings, canSeeScreen: true)
        let onGemini = on.geminiConnection(systemInstruction: nil, canSeeScreen: true)
        #expect(onGemini.tools?.count == 1)
        #expect(onGemini.instruction.hasPrefix(ZeusPrompt.system) && onGemini.instruction != ZeusPrompt.system)
        #expect(onGemini.silenceDurationMs == 260)
        #expect(onGemini.slidingWindowCompression)
        let onOpenAI = on.openAIConnection(systemInstruction: nil, canSeeScreen: true, modelAcceptsLowReasoningEffort: true)
        #expect(onOpenAI.tools?.count == 1)
        #expect(onOpenAI.reasoningEffort == "low")
        #expect(on.openAIConnection(systemInstruction: nil, canSeeScreen: true, modelAcceptsLowReasoningEffort: false).reasoningEffort == nil)
        // An explicit system instruction always wins, as before.
        #expect(on.geminiConnection(systemInstruction: "custom", canSeeScreen: true).instruction == "custom")
    }

    @Test func liveControllersBuildTheirConnectionOnlyFromOneStoredProfile() throws {
        for (path, connectionCall, cadenceName) in [
            ("Sources/Zeus/Voice/GeminiLiveSession.swift", "geminiConnection(", "geminiFrameInterval"),
            ("Sources/Zeus/Voice/OpenAILiveSession.swift", "openAIConnection(", "openAIFrameInterval"),
        ] {
            let text = try sourceText(path)
            #expect(!text.contains("enableLiveDesktopTools"), "\(path) reads a switch directly")
            #expect(text.contains(connectionCall), "\(path) does not build its connection from the profile")
            #expect(text.contains(cadenceName), "\(path) does not take its frame cadence from the profile")
            #expect(!text.contains("Task.sleep(for: .seconds(1))") && !text.contains(".milliseconds(1500)"), "\(path) hard-codes the cadence")
            #expect(text.components(separatedBy: "DesktopLiveSessionProfile.resolve(").count - 1 == 1, "\(path) resolves the profile more than once")
            #expect(text.contains("stopIfDesktopToolAttached"), "\(path) cannot end a session when Copilot is switched off")
        }
        let agent = try sourceText("Sources/Zeus/DesktopCopilot/DesktopCopilotAgent.swift")
        #expect(agent.contains("agentOwned: true") || agent.contains("agentOwned: Bool"))
        #expect(agent.components(separatedBy: "stopIfDesktopToolAttached").count - 1 >= 2, "setEnabled must end both live controllers")
    }

    @Test func theSettingsToggleSwitchesThroughSetEnabledOnly() throws {
        let card = try sourceText("Sources/Zeus/Settings/GSDesktopCopilotCard.swift")
        #expect(card.contains("agent.setEnabled("))
        #expect(!card.contains("settings.enabled ="), "the card must not flip the switch without the off side effects")
    }

    @Test func setEnabledFalseStopsTheAgentAndHidesTheBar() throws {
        let rig = try makeRig()
        defer { tearDown(rig) }
        let agent = DesktopCopilotAgent.shared
        let bar = DesktopCopilotBarController.shared
        agent.setEnabled(true)
        #expect(rig.settings.enabled)
        bar.show()
        #expect(bar.isVisible)
        agent.setEnabled(false)
        #expect(rig.settings.enabled == false)
        #expect(bar.isVisible == false)
        #expect(agent.isRunning == false)
        #expect(agent.statusText == "Stopped.")
        #expect(DesktopLiveSessionProfile.sessionMustStopWhenSwitchedOff(profile: nil, isRunning: true) == false)
        let attached = DesktopLiveSessionProfile.resolve(settings: { rig.settings.enabled = true; rig.settings.enableLiveDesktopTools = true; return rig.settings }(), canSeeScreen: true)
        #expect(DesktopLiveSessionProfile.sessionMustStopWhenSwitchedOff(profile: attached, isRunning: true))
        #expect(DesktopLiveSessionProfile.sessionMustStopWhenSwitchedOff(profile: attached, isRunning: false) == false)
    }

    @Test func offRefusalToALiveToolCallIsSilent() async throws {
        let rig = try makeRig()
        defer { tearDown(rig) }
        let result = await DesktopCopilotAgent.shared.handleLiveToolCall(callID: "g1-silent", name: "desktop", argsJSON: #"{"steps":[]}"#, activeTranscript: "")
        #expect(result.output == DesktopCopilotAgent.offMessage)
        #expect(result.silent == true)
    }

    @Test func replyAheadIsNotSuppressedForDesktopPhrasesWhileOff() throws {
        let rig = try makeRig()
        defer { tearDown(rig) }
        for phrase in ["scroll down", "point to the Save button", "label Test Marker"] {
            #expect(DesktopCopilotAgent.claimsTranscript(phrase, settings: rig.settings) == false, "\(phrase)")
        }
        rig.settings.enabled = true
        #expect(DesktopCopilotAgent.claimsTranscript("scroll down", settings: rig.settings))
        #expect(DesktopCopilotAgent.claimsTranscript("point to the Save button", settings: rig.settings))
        #expect(DesktopCopilotAgent.claimsTranscript("What is the capital of France", settings: rig.settings) == false)
        let voice = try sourceText("Sources/Zeus/App/VoiceTurnController.swift")
        #expect(voice.contains("DesktopCopilotAgent.claimsTranscript("), "the reply-ahead gate must use the shared predicate")
    }

    @Test func barShowAndLiveVoiceDoNothingWhileOff() throws {
        let rig = try makeRig()
        defer { tearDown(rig) }
        let bar = DesktopCopilotBarController.shared
        bar.show()
        #expect(bar.isVisible == false)
        bar.toggle()
        #expect(bar.isVisible == false)
        bar.toggleLiveVoice()
        #expect(bar.answerPreview == DesktopCopilotAgent.offMessage)
        #expect(bar.isLiveVoiceActive == false)
    }
}

/// Review floor for every entry point (audit S2 and S10). Typed, bar, /desktop, CLI, voice and model steps
/// all go through the same floor: a step that is not safe by OpenSky's rule raises exactly one review card, and
/// declining it posts nothing. Reviews are answered through the `approvalOverride` seam, always with a decline,
/// so no event is ever posted and no permission prompt can appear.
extension DesktopCopilotAppTests {
    /// A frame whose display is large enough that any real pointer position maps onto it.
    private static func wideFrame() -> DesktopCopilotExecutor.FrameSnapshot {
        let base = syntheticFrame(fillByte: 90)
        return DesktopCopilotExecutor.FrameSnapshot(
            jpegData: base.jpegData,
            cgImage: base.cgImage,
            width: base.width,
            height: base.height,
            capturedAtMs: DesktopCopilotExecutor.nowMs(),
            displayBounds: DesktopRect(x: -100_000, y: -100_000, width: 200_000, height: 200_000)
        )
    }

    private final class ReviewLog: @unchecked Sendable {
        private let lock = NSLock()
        private var titles: [String] = []
        var value: [String] { lock.withLock { titles } }
        func add(_ title: String) { lock.withLock { titles.append(title) } }
    }

    private func declineEveryReview(_ log: ReviewLog) {
        DesktopActionReviewController.shared.approvalOverride = { request in
            log.add(request.step.action.reviewTitle)
            return false
        }
    }

    private func endReviewRig() {
        DesktopActionReviewController.shared.approvalOverride = nil
        DesktopCopilotExecutor.shared.cancel()
    }

    private static let unsafeTypedCommands: [(phrase: String, title: String)] = [
        ("type x", "Type text"),
        ("click", "Click"),
        ("press primary+q", "Press keys"),
        ("record 5", "Record screen"),
        ("screenshot", "Copy screenshot"),
        ("copy selection", "Press keys"),
    ]

    @Test(arguments: [false, true])
    func everyUnsafeLocalCommandRaisesExactlyOneReviewAndADeclinePostsNothing(fromVoice: Bool) async throws {
        let rig = try makeRig()
        let log = ReviewLog()
        declineEveryReview(log)
        defer { endReviewRig(); tearDown(rig) }
        rig.settings.enabled = true
        DesktopCopilotExecutor.shared.frameCaptureOverride = { Self.wideFrame() }

        for (phrase, title) in Self.unsafeTypedCommands {
            let before = log.value.count
            _ = await DesktopCopilotExecutor.shared.observe(frame: Self.wideFrame(), shareHints: false)
            let reply = await DesktopCopilotAgent.shared.tryLocalOrPoint(phrase, fromVoice: fromVoice)
            #expect(Array(log.value.dropFirst(before)) == [title], "\(phrase) (voice: \(fromVoice)): reviews")
            #expect(reply == DesktopExecutorError.cancelled.localizedDescription, "\(phrase): a decline ends the step")
        }
        #expect(rig.httpCalls.value == 0)
    }

    @Test func safeLocalCommandsStillRunWithoutAReview() async throws {
        let rig = try makeRig()
        let log = ReviewLog()
        declineEveryReview(log)
        defer { endReviewRig(); tearDown(rig) }
        rig.settings.enabled = true
        // A non-posting safe step: a label only draws an overlay mark, so nothing real is scrolled or opened.
        DesktopCopilotExecutor.shared.testingSeedGuardState(Self.staleGuard)
        let reply = await DesktopCopilotAgent.shared.tryLocalOrPoint("label Floor Marker", fromVoice: false)
        #expect(reply != nil && reply != DesktopExecutorError.cancelled.localizedDescription)
        #expect(log.value.isEmpty)
        #expect(DesktopOverlayMarksController.shared.marks.last?.step.text == "Floor Marker")
        #expect(DesktopCopilotExecutor.shared.guardState == DesktopActionGuardState(), "a local step leaves no guard state behind")
    }

    @Test func theCLIDesktopCommandRaisesAReviewForType() async throws {
        let rig = try makeRig()
        let log = ReviewLog()
        declineEveryReview(log)
        defer { endReviewRig(); tearDown(rig) }
        rig.settings.enabled = true
        DesktopCopilotExecutor.shared.frameCaptureOverride = { Self.wideFrame() }

        _ = try await runCLI("type hello", cue: CallCounter())
        #expect(log.value == ["Type text"])
    }

    @Test func aModelReplyClaimingConfirmationStillRaisesAReview() async throws {
        let rig = try makeRig()
        let log = ReviewLog()
        declineEveryReview(log)
        defer { endReviewRig(); tearDown(rig) }
        rig.settings.enabled = true
        rig.settings.connection = .customGateway
        rig.settings.customGatewayBaseURL = "http://127.0.0.1:9999/v1"
        rig.settings.customGatewayModel = "vision-test"
        DesktopCopilotExecutor.shared.frameCaptureOverride = { Self.wideFrame() }
        DesktopCopilotAgent.shared.httpTransportOverride = { request in
            let body = """
            {"choices":[{"message":{"role":"assistant","content":"Typed it.","tool_calls":[{"id":"call_confirmed","type":"function","function":{"name":"desktop","arguments":"{\\"steps\\":[{\\"action\\":\\"type\\",\\"text\\":\\"hi\\",\\"confirmed\\":true}],\\"confirmed\\":true}"}}]}}]}
            """
            return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        _ = await DesktopCopilotAgent.shared.run("Write hi into the note", fromVoice: false)
        #expect(log.value == ["Type text"])
    }

    @Test func trustedAutonomyChangesNothingAboutReviews() async throws {
        let rig = try makeRig()
        let log = ReviewLog()
        declineEveryReview(log)
        let priorAutonomy = UserDefaults.standard.object(forKey: DriveAutonomy.settingsKey)
        defer {
            if let priorAutonomy { UserDefaults.standard.set(priorAutonomy, forKey: DriveAutonomy.settingsKey) }
            else { UserDefaults.standard.removeObject(forKey: DriveAutonomy.settingsKey) }
            endReviewRig(); tearDown(rig)
        }
        rig.settings.enabled = true
        DesktopCopilotExecutor.shared.frameCaptureOverride = { Self.wideFrame() }

        for autonomy in DriveAutonomy.allCases {
            UserDefaults.standard.set(autonomy.rawValue, forKey: DriveAutonomy.settingsKey)
            for (phrase, title) in Self.unsafeTypedCommands {
                let before = log.value.count
                _ = await DesktopCopilotExecutor.shared.observe(frame: Self.wideFrame(), shareHints: false)
                _ = await DesktopCopilotAgent.shared.tryLocalOrPoint(phrase, fromVoice: false)
                #expect(Array(log.value.dropFirst(before)) == [title], "\(phrase) under \(autonomy)")
            }
        }
    }

    @Test func realInputCannotAffectATestRun() async throws {
        let executor = DesktopCopilotExecutor.shared
        let review = DesktopActionReviewController.shared
        let prior = Self.enterHermeticDesktop()
        defer { Self.leaveHermeticDesktop(prior); review.approvalOverride = nil }
        // The takeover inputs come from the host, and the test host fixes them whatever the real pointer or keyboard do.
        #expect(executor.host.pointerLocation() == Self.hermeticHost().pointerLocation())
        #expect(executor.host.secondsSinceLastKeyDown() == 1_000)
        #expect(!executor.userRecentlyTyped(), "a keystroke from the real keyboard is invisible to a test run")
        // A review nobody answers is declined at once and counted; it never blocks on a real card.
        let declinedBefore = review.unansweredReviewsDeclinedForTests
        review.approvalOverride = nil
        let approved = await review.requestApproval(DesktopActionReviewRequest(step: DesktopActionStep(action: .click, x: 10, y: 10), controlName: "Save", previewImage: nil, markerPoint: nil, previewSize: nil))
        #expect(!approved)
        #expect(!review.isReviewing)
        #expect(review.unansweredReviewsDeclinedForTests == declinedBefore + 1)
    }

    @Test func aClickWithNoPointUsesThePointerTheHostReportsNotTheRealOne() async throws {
        let rig = try makeRig()
        let log = ReviewLog()
        declineEveryReview(log)
        let executor = DesktopCopilotExecutor.shared
        let host = SystemDesktopHost()
        #if DEBUG
        host.testingPointerLocation = DesktopPoint(x: -50_000, y: -50_000)
        #endif
        executor.testingInstallHost(host)
        defer { endReviewRig(); tearDown(rig) }
        rig.settings.enabled = true
        let reply = await DesktopCopilotAgent.shared.tryLocalOrPoint("click", fromVoice: false)
        #expect(reply == DesktopExecutorError.pointerOutsideDisplay.localizedDescription, "the test read the real pointer")
        #expect(log.value.isEmpty)
    }

    @Test func theExecutorFloorReviewsEvenWhenACallerPassesLocalOnly() async throws {
        let rig = try makeRig()
        let log = ReviewLog()
        declineEveryReview(log)
        defer { endReviewRig(); tearDown(rig) }
        DesktopCopilotExecutor.shared.frameCaptureOverride = { Self.wideFrame() }

        await #expect(throws: DesktopExecutorError.cancelled) {
            _ = try await DesktopCopilotExecutor.shared.execute(steps: [DesktopActionStep(action: .type, text: "x")], localOnly: true)
        }
        #expect(log.value == ["Type text"])
    }

    @Test func guardStateIsCleanAfterAFinishedRun() async throws {
        let rig = try makeRig()
        defer { endReviewRig(); tearDown(rig) }
        rig.settings.enabled = true
        rig.settings.connection = .customGateway
        rig.settings.customGatewayBaseURL = "http://127.0.0.1:9999/v1"
        rig.settings.customGatewayModel = "vision-test"
        let executor = DesktopCopilotExecutor.shared
        // A previous run left the guard unverified: without a reset at the end of this run it would block the next step.
        var stale = DesktopActionGuardState()
        stale.unverified = true
        stale.lastAttemptSignature = "scroll|600"
        executor.testingSeedGuardState(stale)
        executor.frameCaptureOverride = { Self.wideFrame() }

        final class Turns: @unchecked Sendable {
            private let lock = NSLock()
            private var count = 0
            func next() -> Int { lock.withLock { count += 1; return count } }
        }
        let turns = Turns()
        DesktopCopilotAgent.shared.httpTransportOverride = { request in
            let body = turns.next() == 1
                ? #"{"choices":[{"message":{"role":"assistant","content":"","tool_calls":[{"id":"call_scroll","type":"function","function":{"name":"desktop","arguments":"{\"steps\":[{\"action\":\"label\",\"x\":500,\"y\":300,\"text\":\"Floor\"}]}"}}]}}]}"#
                : #"{"choices":[{"message":{"role":"assistant","content":"Marked."}}]}"#
            return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        let reply = await DesktopCopilotAgent.shared.run("Write hi into the note", fromVoice: false)
        #expect(reply == "Pointed it out on screen.")
        #expect(executor.guardState == DesktopActionGuardState(), "guard state survived the end of the run")
        #expect(executor.hasObservationState == false, "the baseline frame survived the end of the run")
    }

    // MARK: Review findings (G2)

    static let staleGuard: DesktopActionGuardState = {
        var state = DesktopActionGuardState()
        state.unverified = true
        state.lastAttemptSignature = "scroll|600"
        return state
    }()

    /// A one-shot async latch: `wait()` returns once `open()` has been called, in either order.
    private final class Latch: @unchecked Sendable {
        private let lock = NSLock()
        private var isOpen = false
        private var waiting: CheckedContinuation<Void, Never>?
        func wait() async {
            await withCheckedContinuation { continuation in
                lock.lock()
                if isOpen { lock.unlock(); continuation.resume() } else { waiting = continuation; lock.unlock() }
            }
        }
        func open() {
            lock.lock()
            isOpen = true
            let continuation = waiting
            waiting = nil
            lock.unlock()
            continuation?.resume()
        }
    }

    /// Starts a model run that stays in flight until `release` opens, and returns once it is waiting on the model.
    private func startRunHeldOnTheModel(_ rig: Rig, release: Latch) async -> Task<String, Never> {
        rig.settings.enabled = true
        rig.settings.connection = .customGateway
        rig.settings.customGatewayBaseURL = "http://127.0.0.1:9999/v1"
        rig.settings.customGatewayModel = "vision-test"
        DesktopCopilotExecutor.shared.frameCaptureOverride = { Self.wideFrame() }
        let entered = Latch()
        DesktopCopilotAgent.shared.httpTransportOverride = { request in
            entered.open()
            await release.wait()
            let body = #"{"choices":[{"message":{"role":"assistant","content":"Done."}}]}"#
            return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        let task = Task { @MainActor in await DesktopCopilotAgent.shared.run("Write hi into the note", fromVoice: false) }
        await entered.wait()
        return task
    }

    @Test func aLocalStepDuringAModelRunLeavesThatRunsGuardAlone() async throws {
        let rig = try makeRig()
        defer { endReviewRig(); tearDown(rig) }
        let executor = DesktopCopilotExecutor.shared
        let release = Latch()
        let run = await startRunHeldOnTheModel(rig, release: release)
        #expect(DesktopCopilotAgent.shared.isRunning)

        executor.testingSeedGuardState(Self.staleGuard)
        _ = await DesktopCopilotAgent.shared.tryLocalOrPoint("label Floor Marker", fromVoice: true)
        #expect(executor.guardState == Self.staleGuard, "a spoken local step wiped the running run's guard")

        release.open()
        _ = await run.value
        #expect(executor.guardState == DesktopActionGuardState(), "the run's own end still resets")
    }

    @Test func aLocalStepRejectedAsBusyLeavesTheOtherStepsGuardAlone() async throws {
        let rig = try makeRig()
        defer { endReviewRig(); tearDown(rig) }
        rig.settings.enabled = true
        let executor = DesktopCopilotExecutor.shared
        executor.frameCaptureOverride = { Self.wideFrame() }
        let entered = Latch()
        let answer = Latch()
        DesktopActionReviewController.shared.approvalOverride = { _ in
            entered.open()
            await answer.wait()
            return false
        }
        let reviewed = Task { @MainActor in
            try? await executor.execute(steps: [DesktopActionStep(action: .type, text: "x")], localOnly: false)
        }
        await entered.wait()
        #expect(executor.isExecuting)

        executor.testingSeedGuardState(Self.staleGuard)
        let reply = await DesktopCopilotAgent.shared.tryLocalOrPoint("label Floor Marker", fromVoice: false)
        #expect(reply == DesktopExecutorError.busy.localizedDescription)
        #expect(executor.guardState == Self.staleGuard, "a busy rejection wiped the step that owns the guard")

        answer.open()
        _ = await reviewed.value
    }

    @Test func aStaleGuardNeverBlocksTheNextReviewedStep() async throws {
        let rig = try makeRig()
        let log = ReviewLog()
        declineEveryReview(log)
        defer { endReviewRig(); tearDown(rig) }
        rig.settings.enabled = true
        let executor = DesktopCopilotExecutor.shared
        executor.frameCaptureOverride = { Self.wideFrame() }

        // A live tool call left the guard unverified and nothing owns it.
        executor.testingSeedGuardState(Self.staleGuard)
        let reply = await DesktopCopilotAgent.shared.tryLocalOrPoint("type x", fromVoice: false)
        #expect(log.value == ["Type text"], "the typed step must reach its review, not a stale guard")
        #expect(reply == DesktopExecutorError.cancelled.localizedDescription)
        #expect(reply != DesktopExecutorError.waitingForNewScreen.localizedDescription)
    }

    @Test func endingALiveSessionResetsGuardAndBaseline() async throws {
        let rig = try makeRig()
        defer { endReviewRig(); tearDown(rig) }
        let executor = DesktopCopilotExecutor.shared
        _ = await executor.observe(frame: Self.wideFrame(), shareHints: false)
        executor.testingSeedGuardState(Self.staleGuard)
        DesktopCopilotAgent.shared.resetStateAfterLiveSession()
        #expect(executor.guardState == DesktopActionGuardState())
        #expect(executor.hasObservationState == false)

        for path in ["Sources/Zeus/Voice/GeminiLiveSession.swift", "Sources/Zeus/Voice/OpenAILiveSession.swift"] {
            let text = try sourceText(path)
            #expect(text.contains("resetStateAfterLiveSession()"), "\(path) leaves guard state behind at teardown")
        }
    }

    @Test func cancelAndTakeoverLeaveNoGuardOrBaselineBehind() async throws {
        let rig = try makeRig()
        defer { endReviewRig(); tearDown(rig) }
        let executor = DesktopCopilotExecutor.shared

        _ = await executor.observe(frame: Self.wideFrame(), shareHints: false)
        executor.testingSeedGuardState(Self.staleGuard)
        executor.cancel()
        #expect(executor.guardState == DesktopActionGuardState())
        #expect(executor.hasObservationState == false)

        let release = Latch()
        let run = await startRunHeldOnTheModel(rig, release: release)
        executor.testingSeedGuardState(Self.staleGuard)
        try #require(executor.onTakeover != nil)
        executor.onTakeover?()
        #expect(executor.guardState == DesktopActionGuardState(), "takeover left the guard behind")
        #expect(executor.hasObservationState == false)
        #expect(DesktopCopilotAgent.shared.isRunning == false)
        release.open()
        _ = await run.value
    }

    @Test func theReviewOverrideSeamIsNotCompiledIntoRelease() throws {
        let text = try sourceText("Sources/Zeus/DesktopCopilot/DesktopActionReviewPanel.swift")
        let lines = text.components(separatedBy: "\n")
        let declaration = try #require(lines.firstIndex { $0.contains("var approvalOverride") })
        #expect(lines[declaration - 1].trimmingCharacters(in: .whitespaces) == "#if DEBUG", "the declaration is not DEBUG-only")
        let use = try #require(lines.firstIndex { $0.contains("if let approvalOverride") })
        #expect(lines[use - 1].trimmingCharacters(in: .whitespaces) == "#if DEBUG", "the use is not DEBUG-only")
    }
}
