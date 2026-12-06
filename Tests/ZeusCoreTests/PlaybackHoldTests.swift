import Foundation
import Testing
@testable import ZeusCore

@Suite struct PlaybackHoldTests {
    private let music = NowPlayingSource.player(.music)
    private let start = Date(timeIntervalSince1970: 10_000)

    private func item(title: String = "Song", playing: Bool, position: Double = 40, at now: Date) -> NowPlaying {
        NowPlaying(source: music, title: title, artist: "Band", album: "Record", isPlaying: playing,
                   duration: 200, position: position, positionAt: now, trackID: nil)
    }

    @Test func aContradictingSampleKeepsPlayPauseAndTheBar() {
        let paused = item(playing: false, position: 40, at: start)
        let latch = PlaybackHold.begin(paused, now: start)
        let stale = item(playing: true, position: 12, at: start.addingTimeInterval(0.4))
        let held = PlaybackHold.reconcile(sample: stale, latch: latch, now: start.addingTimeInterval(0.4))
        #expect(held.sample.isPlaying == false)
        #expect(held.sample.position == 40)
        #expect(held.latch == latch)
    }

    @Test func aMatchingSampleEndsTheHold() {
        let paused = item(playing: false, position: 40, at: start)
        let latch = PlaybackHold.begin(paused, now: start)
        let confirmed = item(playing: false, position: 41, at: start.addingTimeInterval(0.5))
        let held = PlaybackHold.reconcile(sample: confirmed, latch: latch, now: start.addingTimeInterval(0.5))
        #expect(held.sample.position == 41)
        #expect(held.latch == nil)
    }

    @Test func aNewTrackOrALateSampleWins() {
        let playing = item(playing: true, position: 10, at: start)
        let latch = PlaybackHold.begin(playing, now: start)
        let renamed = item(title: "Next", playing: false, position: 1, at: start.addingTimeInterval(0.2))
        let changed = PlaybackHold.reconcile(sample: renamed, latch: latch, now: start.addingTimeInterval(0.2))
        #expect(changed.sample.title == "Next")
        #expect(changed.sample.isPlaying == false)
        #expect(changed.latch == nil)

        let late = item(playing: false, position: 3, at: start.addingTimeInterval(2))
        let after = PlaybackHold.reconcile(sample: late, latch: latch, now: start.addingTimeInterval(2))
        #expect(after.sample.isPlaying == false)
        #expect(after.latch == nil)
    }

    @Test func anotherSourceDoesNotDropTheHold() {
        let paused = item(playing: false, position: 40, at: start)
        let latch = PlaybackHold.begin(paused, now: start)
        let other = NowPlaying(source: .player(.spotify), title: "Else", artist: "", album: "", isPlaying: true,
                               duration: 100, position: 1, positionAt: start)
        let held = PlaybackHold.reconcile(sample: other, latch: latch, now: start.addingTimeInterval(0.2))
        #expect(held.sample.source == .player(.spotify))
        #expect(held.latch == latch)
    }
}
