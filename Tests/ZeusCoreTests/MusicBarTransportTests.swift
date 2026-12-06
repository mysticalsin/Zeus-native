import Foundation
import Testing
@testable import ZeusCore

@Suite struct MusicBarTransportTests {
    @Test func musicBarStaysWhileATrackIsPaused() {
        #expect(MusicBarTransport.shows(liveWings: true, hasTrack: true))
        #expect(MusicBarTransport.symbol(isPlaying: false) == "play.fill")
        #expect(MusicBarTransport.label(isPlaying: false) == "Play")
    }

    @Test func musicBarHidesWithoutATrackOrWhenWingsAreOff() {
        #expect(!MusicBarTransport.shows(liveWings: true, hasTrack: false))
        #expect(!MusicBarTransport.shows(liveWings: false, hasTrack: true))
    }

    @Test func musicBarCommandIsPlayPause() {
        #expect(MusicBarTransport.command == .playPause)
        #expect(MusicBarTransport.symbol(isPlaying: true) == "pause.fill")
        #expect(MusicBarTransport.label(isPlaying: true) == "Pause")
    }

    @Test func aClosedScriptStillSendsPlayPauseAsAMediaKey() {
        #expect(MusicTransportRoute.fallback(.playPause) == .mediaKey)
        #expect(MusicTransportRoute.fallback(.play) == .mediaKey)
        #expect(MusicTransportRoute.fallback(.pause) == .mediaKey)
        #expect(MusicTransportRoute.fallback(.next) == .mediaKey)
        #expect(MusicTransportRoute.fallback(.previous) == .mediaKey)
        #expect(MusicTransportRoute.fallback(.toggleShuffle) == .automationHint)
        #expect(MusicTransportRoute.fallback(.cycleRepeat) == .automationHint)
        #expect(MusicTransportRoute.fallback(.seek) == .automationHint)
        #expect(MusicTransportRoute.fallback(.open) == .none)
    }

    @Test func mediaKeyPressUsesThePlayNextAndPreviousCodes() {
        #expect(MusicKeyEvent.play == 16)
        #expect(MusicKeyEvent.next == 17)
        #expect(MusicKeyEvent.previous == 18)
        #expect(MusicKeyEvent.data1(key: MusicKeyEvent.play, down: true) == (16 << 16) | 0x0A00)
        #expect(MusicKeyEvent.data1(key: MusicKeyEvent.play, down: false) == (16 << 16) | 0x0B00)
        #expect(MusicKeyEvent.modifierFlags(down: true) == 0x0A00)
        #expect(MusicKeyEvent.modifierFlags(down: false) == 0x0B00)
    }

    @Test func thePressStaysInFlightPastTheKeyUp() {
        let posted: TimeInterval = 10
        let covered = MediaKeyFlight.coveredUntil(postedAt: posted)
        let keyUp = posted + MediaKeyFlight.holdSeconds
        #expect(MediaKeyFlight.inFlight(coveredUntil: covered, now: posted))
        #expect(MediaKeyFlight.inFlight(coveredUntil: covered, now: keyUp))
        #expect(MediaKeyFlight.inFlight(coveredUntil: covered, now: keyUp + MediaKeyFlight.afterKeyUpSeconds - 0.001))
        #expect(!MediaKeyFlight.inFlight(coveredUntil: covered, now: keyUp + MediaKeyFlight.afterKeyUpSeconds))
        let later = MediaKeyFlight.coveredUntil(postedAt: posted + 1, existing: covered)
        #expect(later > covered)
        #expect(MediaKeyFlight.coveredUntil(postedAt: posted, existing: later) == later)
    }
}
