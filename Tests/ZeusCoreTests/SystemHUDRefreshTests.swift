import Testing
@testable import ZeusCore

@Suite struct SystemHUDRefreshTests {
    @Test func aVolumeTickContinuesTheSameCue() {
        let current = NotchCue.volume(0.4, muted: false)
        let next = NotchCue.volume(0.46, muted: false)
        #expect(SystemHUDRefresh.continues(next, replacing: current))
        #expect(SystemHUDRefresh.continues(NotchCue.volume(0, muted: true), replacing: current))
    }

    @Test func aDifferentCueOrAHiddenNotchStartsFresh() {
        let volume = NotchCue.volume(0.4, muted: false)
        #expect(!SystemHUDRefresh.continues(volume, replacing: nil))
        #expect(!SystemHUDRefresh.continues(volume, replacing: .brightness(0.5)))
        #expect(!SystemHUDRefresh.continues(.copied("note"), replacing: volume))
        #expect(SystemHUDRefresh.continues(.brightness(0.2), replacing: .brightness(0.8)))
        #expect(SystemHUDRefresh.continues(.keyboardBacklight(0.2), replacing: .keyboardBacklight(1)))
    }

    @Test func volumeLevelChangesShareOneWingMotion() {
        let quiet = NotchCue.volume(0.2, muted: false).stabilizedForWingMotion()
        let loud = NotchCue.volume(0.9, muted: true).stabilizedForWingMotion()
        #expect(quiet == loud)
        #expect(quiet == .volume(0, muted: false))
        #expect(NotchCue.brightness(0.2).stabilizedForWingMotion() == .brightness(0))
        #expect(NotchCue.keyboardBacklight(0.4).stabilizedForWingMotion() == .keyboardBacklight(0))
        #expect(NotchCue.copied("note").stabilizedForWingMotion() == .copied("note"))
        #expect(quiet != NotchCue.brightness(0).stabilizedForWingMotion())
    }
}
