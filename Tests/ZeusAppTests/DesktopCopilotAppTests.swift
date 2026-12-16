import AppKit
import CoreGraphics
import Foundation
import Testing
import ZeusCore
@testable import Zeus

@MainActor
@Suite("Desktop Copilot native app integration", .serialized)
struct DesktopCopilotAppTests {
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
