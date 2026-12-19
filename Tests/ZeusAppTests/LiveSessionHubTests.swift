import Foundation
import Testing
import ZeusCore
@testable import Zeus

@MainActor
final class RecordingFallbackSurface: LiveFallbackSurface {
    private(set) var visible = false
    private(set) var history: [Bool] = []
    func setVisible(_ visible: Bool) {
        guard visible != self.visible || history.isEmpty && visible else { return }
        self.visible = visible
        history.append(visible)
    }
}

/// Nested in the serialized Desktop Copilot parent: the hub swaps the shared agent's settings and stops the shared agent,
/// so it must not run in parallel with the tests that own those singletons.
extension DesktopCopilotAppTests {
    /// The hub on the real controller and the real voice transport, with a fake backend underneath: no socket, no
    /// microphone, no screen, no window. The settings are an ephemeral store, so nothing of the user's is read or written.
    @MainActor @Suite("Live session hub", .serialized)
    struct LiveSessionHubTests {
        @MainActor
        final class Rig {
            let hub: LiveSessionHub
            let backend: FakeLiveBackend
            let surface: RecordingFallbackSurface
            let defaults: UserDefaults
            private let suite: String
            private let priorAgentSettings: DesktopCopilotSettings
            private let agentDefaults: UserDefaults
            private let agentSuite: String

            init(_ configure: (inout LiveSettingsValues) -> Void = { _ in }, copilotOn: Bool = true) throws {
                let suite = NSTemporaryDirectory() + "zeus.live.hub.\(UUID().uuidString)"
                let defaults = try #require(UserDefaults(suiteName: suite))
                var values = LiveSettingsValues()
                configure(&values)
                LiveSettingsStore.save(values, to: defaults)
                let agentSuite = NSTemporaryDirectory() + "zeus.live.hub.agent.\(UUID().uuidString)"
                let agentDefaults = try #require(UserDefaults(suiteName: agentSuite))
                let settings = DesktopCopilotSettings(defaults: agentDefaults)
                settings.enabled = copilotOn
                let agent = DesktopCopilotAgent.shared
                let backend = FakeLiveBackend()
                let surface = RecordingFallbackSurface()
                self.suite = suite
                self.defaults = defaults
                self.agentSuite = agentSuite
                self.agentDefaults = agentDefaults
                self.backend = backend
                self.surface = surface
                priorAgentSettings = agent.settings
                agent.settings = settings
                hub = LiveSessionHub(
                    cursorDriverProvider: { nil }, defaults: defaults,
                    transportFactory: { LiveVoiceTransport(chooseBackend: { backend }, pollMs: 5, connectPolls: 20) },
                    fallbackSurface: surface)
            }

            func finish() {
                if hub.controller.isActive { hub.controller.stop(source: .stopButton) }
                DesktopCopilotAgent.shared.settings = priorAgentSettings
                defaults.removePersistentDomain(forName: suite)
                agentDefaults.removePersistentDomain(forName: agentSuite)
            }
        }

        // MARK: The real controller path honours the settings

        @Test func textOnlyModeOpensNoMicrophoneOrScreenStreamOnTheRealControllerPath() async throws {
            let rig = try Rig { $0.liveStream = false }
            defer { rig.finish() }
            rig.hub.controller.start(source: .shortcut)
            #expect(await liveWaitUntil { !rig.backend.startCalls.isEmpty })
            #expect(rig.backend.startCalls == [.init(withMicrophone: false, streamsScreen: false)],
                    "with Live stream off the backend is told no screen frames and no microphone")
        }

        @Test func voiceModeOpensTheMicrophoneAndTheScreenStream() async throws {
            let rig = try Rig()
            defer { rig.finish() }
            rig.hub.controller.start(source: .shortcut)
            #expect(await liveWaitUntil { !rig.backend.startCalls.isEmpty })
            #expect(rig.backend.startCalls == [.init(withMicrophone: true, streamsScreen: true)])
        }

        @Test func switchingLiveStreamOffMidSessionStopsTheScreenShareAtOnce() async throws {
            let rig = try Rig()
            defer { rig.finish() }
            rig.hub.controller.start(source: .shortcut)
            #expect(await liveWaitUntil { !rig.backend.startCalls.isEmpty })
            #expect(rig.backend.screenAllowance.isAllowed, "stream on at the start")
            var values = LiveSettingsStore.load(from: rig.defaults)
            values.liveStream = false
            LiveSettingsStore.save(values, to: rig.defaults)
            #expect(!rig.backend.screenAllowance.isAllowed, "the open connection sees the switch at its next send")
            values.liveStream = true
            LiveSettingsStore.save(values, to: rig.defaults)
            #expect(rig.backend.screenAllowance.isAllowed)
        }

        @Test func thePollClosesTheMicrophoneWhenTheStreamSwitchGoesOff() async throws {
            let rig = try Rig()
            defer { rig.finish() }
            rig.hub.controller.start(source: .shortcut)
            #expect(await liveWaitUntil { !rig.backend.startCalls.isEmpty })
            #expect(rig.backend.microphoneClosedCount == 0)
            var values = LiveSettingsStore.load(from: rig.defaults)
            values.liveStream = false
            LiveSettingsStore.save(values, to: rig.defaults)
            #expect(await liveWaitUntil { rig.backend.microphoneClosedCount == 1 }, "the hub's poll closes the mic with no other trigger")
        }

        @Test func startingInTextKeepsTheScreenStreamButOpensNoMicrophone() async throws {
            let rig = try Rig { $0.startIn = .text }
            defer { rig.finish() }
            rig.hub.controller.start(source: .shortcut)
            #expect(await liveWaitUntil { !rig.backend.startCalls.isEmpty })
            #expect(rig.backend.startCalls == [.init(withMicrophone: false, streamsScreen: true)])
        }

        // MARK: The wake phrase

        @Test func theWakePhraseStartsLiveOnlyWithItsOwnOptInAndDesktopCopilotOn() throws {
            let off = try Rig()
            defer { off.finish() }
            #expect(off.hub.startFromWakePhrase(request: "open notes") == false, "the Live wake opt-in defaults to off")
            #expect(!off.hub.controller.isActive)

            let noCopilot = try Rig({ $0.wakeStartsLive = true }, copilotOn: false)
            defer { noCopilot.finish() }
            #expect(noCopilot.hub.startFromWakePhrase(request: "open notes") == false)
            #expect(!noCopilot.hub.controller.isActive)
        }

        @Test func anOptedInWakePhraseOpensLiveAndTheSpokenRequestGoesIn() async throws {
            let rig = try Rig { $0.wakeStartsLive = true }
            defer { rig.finish() }
            #expect(rig.hub.startFromWakePhrase(request: "open notes"))
            #expect(rig.hub.controller.isActive)
            #expect(await liveWaitUntil { rig.backend.sent == ["open notes"] }, "\(rig.backend.sent)")
        }

        // MARK: A surface for the open microphone

        @Test func withNoNotchAttachedTheFallbackStripShowsForTheSessionAndHidesAfter() async throws {
            let rig = try Rig()
            defer { rig.finish() }
            rig.hub.controller.start(source: .menuBar)
            #expect(await liveWaitUntil { rig.surface.visible }, "an open microphone must have a visible strip, badge and Stop")
            rig.hub.controller.stop(source: .stopButton)
            #expect(await liveWaitUntil(4) { !rig.surface.visible }, "the strip leaves once the end notice has shown")
        }

        @Test func theHubTellsTheSurfaceOnlyWhenItsNeedChanges() async throws {
            let rig = try Rig()
            defer { rig.finish() }
            rig.hub.controller.start(source: .menuBar)
            #expect(await liveWaitUntil { rig.surface.visible })
            try? await Task.sleep(for: .milliseconds(500))
            rig.hub.controller.stop(source: .stopButton)
            #expect(await liveWaitUntil(4) { !rig.surface.visible })
            #expect(rig.surface.history == [true, false], "a poll every 120 ms must not re-show a strip that is already up: \(rig.surface.history)")
        }

        @Test func theHoldersCanBeReadWithoutLiveForTheChordLiveMustStayOff() {
            let hub = LiveSessionHub.shared
            _ = hub.hotkeys()
            let without = TalkChordRouting.holders(includingLive: false)
            #expect(!without.contains { $0.name == LiveSessionHub.holderName })
            #expect(TalkChordRouting.holders().contains { $0.name == LiveSessionHub.holderName })
            #expect(without.count + 1 == TalkChordRouting.holders().count)
        }

        // MARK: The notch click is opt-in

        @Test func aWingClickStartsLiveOnlyWhenItsSettingIsOn() throws {
            let off = try Rig()
            defer { off.finish() }
            let notchOff = NotchController()
            off.hub.attach(to: notchOff)
            #expect(notchOff.onLiveWingClick?() == false, "the setting is off: the click is left to the notch")
            #expect(!off.hub.controller.isActive)

            let on = try Rig { $0.notchClickStartsLive = true }
            defer { on.finish() }
            let notchOn = NotchController()
            on.hub.attach(to: notchOn)
            #expect(notchOn.onLiveWingClick?() == true)
            #expect(on.hub.controller.isActive)
        }

        // MARK: Observers by token

        @Test func aSessionObservesTheAgentByTokenAndLeavesOnStatusChangeAlone() throws {
            let rig = try Rig()
            defer { rig.finish() }
            let agent = DesktopCopilotAgent.shared
            let statusBefore = agent.statusObserverCount
            let outcomeBefore = agent.runOutcomeObserverCount
            var seen: [String] = []
            rig.hub.controller.start(source: .shortcut)
            #expect(agent.statusObserverCount == statusBefore + 1)
            #expect(agent.runOutcomeObserverCount == outcomeBefore + 1)
            // The chat assigns and then clears onStatusChange in the middle of a session.
            agent.onStatusChange = { seen.append($0) }
            agent.onStatusChange = nil
            #expect(agent.statusObserverCount == statusBefore + 1, "Live keeps its signals")
            agent.onStatusChange = { seen.append($0) }
            rig.hub.controller.stop(source: .stopButton)
            #expect(agent.statusObserverCount == statusBefore)
            #expect(agent.runOutcomeObserverCount == outcomeBefore)
            agent.stop()
            #expect(seen.contains("Stopped."), "ending the session did not restore a stale observer over the owner's")
            agent.onStatusChange = nil
            agent.resetConversation()
        }

        // MARK: The key that is actually registered

        @Test func theKeyThatWasRegisteredIsTheOneTheCardTheMenuAndTheOtherHoldersSee() throws {
            let hub = LiveSessionHub.shared
            let entries = hub.hotkeys()
            if hub.registeredShortcut == nil {
                #expect(entries.isEmpty, "no key registered (VoiceOver, or every candidate taken)")
                return
            }
            let choice = try #require(hub.registeredShortcut)
            #expect(entries.count == 1 && entries[0].0 == UInt32(choice.keyCode))
            #expect(hub.shortcutSummary == "Press \(choice.title).")
            #expect(hub.menuTitle.contains(choice.title))
            let holders = TalkChordRouting.holders()
            let live = holders.first { $0.name == LiveSessionHub.holderName }
            #expect(live?.shortcut == hub.registeredShortcutValue, "Live is one of the Carbon holders the talk chord yields to")
            let others = holders.filter { $0.name != LiveSessionHub.holderName }.compactMap(\.shortcut)
            #expect(!others.contains(try #require(hub.registeredShortcutValue)), "Live never takes a key another Zeus shortcut holds")
            #expect(TilingKeyClash.Keys.live().others.contains { $0.name == LiveSessionHub.holderName && $0.shortcut == hub.registeredShortcutValue })
        }
    }
}
