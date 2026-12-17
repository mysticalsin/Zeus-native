import Foundation
import Testing
import ZeusCore
@testable import Zeus

/// What Zeus Live hears from the Desktop Copilot agent: status text through observers added by token, and how each
/// Live tool call ended as a typed outcome. Nested in the serialized parent because both touch the shared agent
/// and executor.
extension DesktopCopilotAppTests {
    @MainActor @Suite("Live agent signals", .serialized)
    struct LiveAgentSignalsTests {
        @Test func aThrownErrorIsReadByItsTypeNeverByItsMessage() {
            #expect(LiveRunOutcome(error: DesktopExecutorError.cancelled) == .stopped)
            #expect(LiveRunOutcome(error: DesktopExecutorError.tookControl) == .tookControl)
            let others: [DesktopExecutorError] = [.busy, .targetChanged, .noEffectRepeat, .waitingForNewScreen, .unconfirmedNativeButton,
                                                  .pointerOutsideDisplay, .accessibilityMissing, .physicalPointerDisabled,
                                                  .screenPermissionMissing, .secureFieldBlocked, .unsupported("anything")]
            for error in others { #expect(LiveRunOutcome(error: error) == .failed, "\(error)") }
            #expect(LiveRunOutcome(error: URLError(.badURL)) == .failed)
        }

        @Test func statusObserversComeAndGoByTokenWhileOnStatusChangeKeepsItsOwner() {
            let agent = DesktopCopilotAgent.shared
            defer {
                agent.onStatusChange = nil
                agent.resetConversation()
            }
            var first: [String] = []
            var second: [String] = []
            var owner: [String] = []
            let one = agent.addStatusObserver { first.append($0) }
            let two = agent.addStatusObserver { second.append($0) }
            agent.onStatusChange = { owner.append($0) }
            agent.stop()
            #expect(first.contains("Stopped.") && second.contains("Stopped.") && owner.contains("Stopped."))
            agent.onStatusChange = nil
            let before = first.count
            agent.stop()
            #expect(first.count > before, "a later owner clearing onStatusChange does not touch the observers")
            agent.removeStatusObserver(one)
            let firstAfter = first.count
            let secondBefore = second.count
            agent.stop()
            #expect(first.count == firstAfter)
            #expect(second.count > secondBefore)
            agent.removeStatusObserver(two)
        }

        private func armedAgent(_ defaults: UserDefaults) -> (agent: DesktopCopilotAgent, restore: @MainActor () -> Void) {
            let settings = DesktopCopilotSettings(defaults: defaults)
            settings.enabled = true
            settings.enableLiveDesktopTools = true
            let agent = DesktopCopilotAgent.shared
            let executor = DesktopCopilotExecutor.shared
            let prior = agent.settings
            agent.settings = settings
            executor.accessibilityTrustedOverride = { true }
            executor.screenPermissionOverride = { true }
            let frame = DesktopCopilotAppTests.syntheticFrame(fillByte: 120)
            executor.frameCaptureOverride = { frame }
            return (agent, {
                agent.stop()
                agent.resetConversation()
                agent.settings = prior
                executor.accessibilityTrustedOverride = nil
                executor.screenPermissionOverride = nil
                executor.physicalPointerEnabledOverride = nil
                executor.frameCaptureOverride = nil
                DesktopOverlayMarksController.shared.clear()
            })
        }

        @Test func aLiveToolCallReportsSuccessAndAFailureAsTypedOutcomes() async throws {
            let suite = NSTemporaryDirectory() + "zeus.live.outcome.\(UUID().uuidString)"
            let defaults = try #require(UserDefaults(suiteName: suite))
            let (agent, restore) = armedAgent(defaults)
            defer {
                restore()
                defaults.removePersistentDomain(forName: suite)
            }
            // Answer every review from the seam: a real review card would wait for a click that never comes.
            DesktopActionReviewController.shared.approvalOverride = { _ in true }
            defer { DesktopActionReviewController.shared.approvalOverride = nil }
            var outcomes: [LiveRunOutcome] = []
            let token = agent.addRunOutcomeObserver { outcomes.append($0) }
            defer { agent.removeRunOutcomeObserver(token) }

            let marked = await agent.handleLiveToolCall(
                callID: "live-outcome-label-\(UUID().uuidString)", name: "desktop",
                argsJSON: #"{"steps":[{"action":"label","x":300,"y":400,"text":"Settings"}]}"#, activeTranscript: "label the settings")
            #expect(!marked.silent)
            #expect(outcomes == [.succeeded], "\(outcomes)")

            DesktopCopilotExecutor.shared.physicalPointerEnabledOverride = { false }
            _ = await agent.handleLiveToolCall(
                callID: "live-outcome-click-\(UUID().uuidString)", name: "desktop",
                argsJSON: #"{"steps":[{"action":"click","x":300,"y":400}]}"#, activeTranscript: "click it")
            #expect(outcomes == [.succeeded, .failed], "\(outcomes)")
        }
    }
}
