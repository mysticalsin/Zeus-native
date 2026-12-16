import Foundation
import Testing
@testable import ZeusCore

/// The privacy badge reads transport byte counters and nothing else (docs/zeus-plan/ZEUS-LIVE-DESIGN.md section 10).
@Suite("Live privacy badge")
struct LivePrivacyBadgeTests {
    private func snapshot(
        turnStart: LiveTransportReading = .zero, previous: LiveTransportReading = .zero, current: LiveTransportReading = .zero,
        connecting: Bool = false, paused: Bool = false
    ) -> LiveTransportSnapshot {
        LiveTransportSnapshot(turnStart: turnStart, previous: previous, current: current, connecting: connecting, paused: paused)
    }

    @Test func zeroBytesThisTurnIsOnThisMac() {
        #expect(LivePrivacyBadge.state(snapshot()) == .onThisMac)
    }

    @Test func liveOnlyWhileBytesAreFlowing() {
        let audio = LiveTransportReading(audioBytes: 3_200)
        #expect(LivePrivacyBadge.state(snapshot(current: audio)) == .live([.mic]))
        let both = LiveTransportReading(audioBytes: 3_200, frameBytes: 40_000)
        #expect(LivePrivacyBadge.state(snapshot(current: both)) == .live([.mic, .screen]))
        let text = LiveTransportReading(textBytes: 120)
        #expect(LivePrivacyBadge.state(snapshot(current: text)) == .live([.text]))
        let model = LiveTransportReading(modelBytes: 9_000)
        #expect(LivePrivacyBadge.state(snapshot(current: model)) == .live([.text]))
    }

    @Test func liveNeedsAPositiveDeltaNotJustAPositiveTotal() {
        let sent = LiveTransportReading(audioBytes: 8_000)
        let idleNow = snapshot(previous: sent, current: sent)
        #expect(LivePrivacyBadge.state(idleNow) != .live([.mic]))
        #expect(LivePrivacyBadge.state(idleNow) == .paused, "bytes left earlier this turn, none now: never On this Mac")
    }

    @Test func localOnlyIfTheCountersAreZeroForTheWholeTurn() {
        let earlier = LiveTransportReading(audioBytes: 10)
        #expect(LivePrivacyBadge.state(snapshot(previous: earlier, current: earlier)) != .onThisMac)
        // A counter that started before this turn does not count against it.
        #expect(LivePrivacyBadge.state(snapshot(turnStart: earlier, previous: earlier, current: earlier)) == .onThisMac)
    }

    @Test func pausedIsGreyAndOnlyWhenNothingFlows() {
        #expect(LivePrivacyBadge.state(snapshot(paused: true)) == .paused)
        let flowing = LiveTransportReading(frameBytes: 500)
        #expect(LivePrivacyBadge.state(snapshot(current: flowing, paused: true)) == .live([.screen]), "counters win over intent")
    }

    @Test func connectingWithZeroBytesStaysTruthfulAndNeverShowsLive() {
        let state = LivePrivacyBadge.state(snapshot(connecting: true))
        #expect(state == .onThisMac)
        #expect(LivePrivacyBadge.label(state, connecting: true) == "Connecting")
    }

    @Test func labelsAreTheThreeStatesFromTheDesign() {
        #expect(LivePrivacyBadge.label(.onThisMac, connecting: false) == "On this Mac")
        #expect(LivePrivacyBadge.label(.live([.mic]), connecting: false) == "Live")
        #expect(LivePrivacyBadge.label(.paused, connecting: false) == "Paused")
    }

    @Test func glyphsFollowTheChannels() {
        #expect(LivePrivacyBadge.glyphs(for: [.mic, .screen]) == ["mic.fill", "display"])
        #expect(LivePrivacyBadge.glyphs(for: [.text]) == ["text.cursor"])
        #expect(LivePrivacyBadge.glyphs(for: []) == [])
    }

    @Test func readingsAreSummedAndSubtracted() {
        let a = LiveTransportReading(audioBytes: 5, frameBytes: 7, textBytes: 1, modelBytes: 2)
        #expect(a.total == 15)
        let delta = a.minus(LiveTransportReading(audioBytes: 2, frameBytes: 7))
        #expect(delta == LiveTransportReading(audioBytes: 3, frameBytes: 0, textBytes: 1, modelBytes: 2))
        #expect(LiveTransportReading(audioBytes: 1).minus(LiveTransportReading(audioBytes: 5)).total == 0, "never negative")
    }
}
