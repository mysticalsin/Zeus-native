import Foundation
import Testing
@testable import ZeusCore

@Suite struct PlaybackEchoHoldTests {
    private let music = NowPlayingSource.player(.music)
    private let spotify = NowPlayingSource.player(.spotify)

    @Test func aContradictorySampleInsideTheWindowIsDropped() {
        let now = Date(timeIntervalSince1970: 10_000)
        let hold = PlaybackEchoHold(source: music, expectsPlaying: false, now: now)
        #expect(!hold.keeps(source: music, isPlaying: true, now: now))
        #expect(!hold.keeps(source: music, isPlaying: true, now: now.addingTimeInterval(PlaybackEchoHold.window - 0.01)))
    }

    @Test func aMatchingSampleAnotherSourceARemovalAndALateSampleAreKept() {
        let now = Date(timeIntervalSince1970: 10_000)
        let hold = PlaybackEchoHold(source: music, expectsPlaying: false, now: now)
        #expect(hold.keeps(source: music, isPlaying: false, now: now))
        #expect(hold.keeps(source: spotify, isPlaying: true, now: now))
        #expect(hold.keeps(source: music, isPlaying: nil, now: now))
        #expect(hold.keeps(source: music, isPlaying: true, now: now.addingTimeInterval(PlaybackEchoHold.window)))
    }
}
