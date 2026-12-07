import Foundation
import Testing
@testable import ZeusCore

@Suite struct WingMotionTests {
    @Test func aRepeatedVolumeCueKeepsTheSameWingMotion() {
        let first = NotchCue.volume(0.25, muted: false)
        let next = NotchCue.volume(0.5, muted: false)
        let muted = NotchCue.volume(0, muted: true)
        #expect(WingMotion.hudIdentity(first) == .volume)
        #expect(WingMotion.continues(first, next))
        #expect(WingMotion.continues(next, muted))
        #expect(WingMotion.continues(first, first))
    }

    @Test func aDifferentHudOrAFreshCueStartsTheWing() {
        let volume = NotchCue.volume(0.25, muted: false)
        let brightness = NotchCue.brightness(0.2)
        let keyboard = NotchCue.keyboardBacklight(0.2)
        #expect(WingMotion.continues(nil, volume) == false)
        #expect(WingMotion.continues(.copied("note"), volume) == false)
        #expect(WingMotion.continues(volume, .brightness(0.4)) == false)
        #expect(WingMotion.continues(brightness, keyboard) == false)
        #expect(WingMotion.hudIdentity(.trackChanged(title: "Song", artist: "Band", source: nil, sourceChanged: false)) == nil)
    }
}
