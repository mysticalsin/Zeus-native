import Testing
@testable import ZeusCore

@Suite struct MurmurAmbientBedTests {
    @Test func aListeningMurmurShowsAQuietBed() {
        let order = MurmurAmbientBed.order(
            listening: true, soundsOn: true, cuesSilent: false,
            meetingActive: false, agentLoopPlaying: false)
        #expect(order.playing)
        #expect(order.gain == MurmurAmbientBed.gainOfSoundVolume)
        #expect(order.gain == 0.22)
        #expect(order.gain < 0.5)
        #expect(order.gain > 0)
        #expect(!MurmurAmbientBed.playsIntoOpenMicrophone)
        #expect(!MurmurAmbientBed.opensVolumeHUD)
        #expect(!MurmurAmbientBed.replacesCues)
        #expect(!MurmurAmbientBed.pausesPlayback)
    }

    @Test func silenceMeetingAndTheAgentLoopKeepTheBedOff() {
        let quiet = MurmurAmbientBed.Order(playing: false, gain: 0)
        #expect(MurmurAmbientBed.order(listening: false, soundsOn: true, cuesSilent: false, meetingActive: false, agentLoopPlaying: false) == quiet)
        #expect(MurmurAmbientBed.order(listening: true, soundsOn: false, cuesSilent: false, meetingActive: false, agentLoopPlaying: false) == quiet)
        #expect(MurmurAmbientBed.order(listening: true, soundsOn: true, cuesSilent: true, meetingActive: false, agentLoopPlaying: false) == quiet)
        #expect(MurmurAmbientBed.order(listening: true, soundsOn: true, cuesSilent: false, meetingActive: true, agentLoopPlaying: false) == quiet)
        #expect(MurmurAmbientBed.order(listening: true, soundsOn: true, cuesSilent: false, meetingActive: false, agentLoopPlaying: true) == quiet)
        #expect(MurmurAmbientBed.order(listening: true, soundsOn: false, cuesSilent: true, meetingActive: true, agentLoopPlaying: true) == quiet)
    }

    @Test func reduceMotionDoesNotSilenceTheBed() {
        let still = MurmurAmbientBed.order(
            listening: true, soundsOn: true, cuesSilent: false,
            meetingActive: false, agentLoopPlaying: false, reduceMotion: true)
        let moving = MurmurAmbientBed.order(
            listening: true, soundsOn: true, cuesSilent: false,
            meetingActive: false, agentLoopPlaying: false, reduceMotion: false)
        #expect(still == moving)
        #expect(still.playing)
        let heldQuiet = MurmurAmbientBed.order(
            listening: true, soundsOn: true, cuesSilent: false,
            meetingActive: true, agentLoopPlaying: false, reduceMotion: true)
        #expect(!heldQuiet.playing)
        #expect(heldQuiet.gain == 0)
    }
}
