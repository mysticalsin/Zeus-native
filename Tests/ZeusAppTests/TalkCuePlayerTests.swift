import AVFoundation
import Testing
@testable import Zeus
import ZeusCore

/// AVFAudio tells a player that its state changed with a perform on the main thread, which it schedules from
/// the audio queue's thread. A player released while it plays can be messaged after it is freed, which ends
/// the process. So the cue player keeps every player it makes. Nothing here plays: a test host is silent.
@MainActor
@Suite("Talk cue player lifetime")
struct TalkCuePlayerTests {
    @Test func aSecondPreloadKeepsTheCuePlayers() throws {
        let cues = InstalledTalkCuePlayer()
        cues.preload()
        let start = try #require(cues.heldPlayer(.start))
        let end = try #require(cues.heldPlayer(.end))
        cues.preload()
        #expect(cues.heldPlayer(.start) === start)
        #expect(cues.heldPlayer(.end) === end)
    }

    @Test func stoppingTheAmbientBedKeepsItsPlayer() throws {
        let cues = InstalledTalkCuePlayer()
        cues.startAmbient(volume: 0.5)
        let bed = try #require(cues.heldAmbientPlayer)
        cues.stopAmbient()
        #expect(cues.heldAmbientPlayer === bed)
        cues.startAmbient(volume: 0.5)
        #expect(cues.heldAmbientPlayer === bed)
    }

    @Test func aCueLoadsAtItsOwnVolumeAndAMutedHostStartsNone() throws {
        let cues = InstalledTalkCuePlayer()
        cues.preload()
        let start = try #require(cues.heldPlayer(.start) as? AVAudioPlayer)
        let end = try #require(cues.heldPlayer(.end) as? AVAudioPlayer)
        #expect(start.volume == 1 && end.volume == 1, "the person hears the cue")
        cues.playStart()
        #expect(!start.isPlaying, "a test host plays nothing")
    }
}
