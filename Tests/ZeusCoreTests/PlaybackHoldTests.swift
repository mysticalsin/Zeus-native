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

    @Test func reconcilePropertiesPreserveMonotonicityAndNumericalBounds() {
        let playing = item(playing: true, position: 40, at: start)
        let latch = PlaybackHold.begin(playing, now: start)

        // Pressing Play on a paused track: contradicting paused sample carries rate=0; bar must still advance at 1x.
        var pausedSample = item(playing: false, position: 39, at: start.addingTimeInterval(0.5))
        pausedSample.rate = 0
        let atHalf = PlaybackHold.reconcile(sample: pausedSample, latch: latch, now: start.addingTimeInterval(0.5))
        #expect(atHalf.sample.isPlaying == true)
        #expect(abs(atHalf.sample.position - 40.5) < 1e-9)
        #expect(atHalf.latch == latch)

        // Monotonicity across increasing timestamps inside the hold window, even with rate=0 or 1.5x.
        for sampleRate in [0.0, 1.0, 1.5, -2.0, .nan, .infinity] {
            var previous = 0.0
            for step in 0..<15 {
                let dt = Double(step) * 0.1
                let now = start.addingTimeInterval(dt)
                var sample = item(playing: false, position: 10, at: now)
                sample.rate = sampleRate
                let result = PlaybackHold.reconcile(sample: sample, latch: latch, now: now)
                #expect(result.sample.position.isFinite)
                #expect(result.sample.position >= 0 && result.sample.position <= sample.duration)
                #expect(result.sample.position >= previous)
                previous = result.sample.position
            }
        }

        // Negative clock skew (now < latch.positionAt) must never rewind behind latch.position.
        let skewed = PlaybackHold.reconcile(sample: pausedSample, latch: latch, now: start.addingTimeInterval(-0.5))
        #expect(skewed.sample.position == 40)

        // Non-finite duration and extreme positions never produce NaN or negative positions.
        var bad = item(playing: false, position: 10, at: start.addingTimeInterval(1.0))
        bad.duration = .nan
        bad.rate = .infinity
        let badResult = PlaybackHold.reconcile(sample: bad, latch: latch, now: start.addingTimeInterval(1.0))
        #expect(badResult.sample.position.isFinite && badResult.sample.position >= 0)

        // Duration clamp holds near the end of a track.
        let nearEnd = item(playing: true, position: 199.5, at: start)
        let endLatch = PlaybackHold.begin(nearEnd, now: start)
        let clamped = PlaybackHold.reconcile(sample: pausedSample, latch: endLatch, now: start.addingTimeInterval(1.2))
        #expect(clamped.sample.position == 200)
    }
}
