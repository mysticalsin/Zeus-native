import Foundation
import Testing
@testable import ZeusCore

@Suite struct MurmurAmbientTests {
    private func live() -> MurmurHoldCue.Audibility {
        MurmurHoldCue.Audibility(dictationSounds: true, soundsOn: true, meeting: false, outputMuted: false)
    }

    @Test func aMutedHoldSkipsTheAmbientBedAndTheClassicFiles() {
        let closed = [
            MurmurHoldCue.Audibility(dictationSounds: false, soundsOn: true, meeting: false, outputMuted: false),
            MurmurHoldCue.Audibility(dictationSounds: true, soundsOn: false, meeting: false, outputMuted: false),
            MurmurHoldCue.Audibility(dictationSounds: true, soundsOn: true, meeting: true, outputMuted: false),
            MurmurHoldCue.Audibility(dictationSounds: true, soundsOn: true, meeting: false, outputMuted: true),
        ]
        for gate in closed {
            #expect(!gate.plays)
            #expect(!MurmurHoldCue.playsClassicNow(.holdToSpeak, audible: gate))
            #expect(!MurmurHoldCue.playsAmbient(behavior: .holdToSpeak, listening: true, audible: gate))
        }
        let open = live()
        #expect(open.plays)
        #expect(MurmurHoldCue.playsClassicFiles(.holdToSpeak))
        #expect(MurmurHoldCue.playsClassicNow(.holdToSpeak, audible: open))
        #expect(MurmurHoldCue.playsAmbient(behavior: .holdToSpeak, listening: true, audible: open))
        #expect(!MurmurHoldCue.playsAmbient(behavior: .holdToSpeak, listening: false, audible: open))
        #expect(!MurmurHoldCue.playsAmbient(behavior: .pressToToggle, listening: true, audible: open))
        #expect(!MurmurHoldCue.playsClassicNow(.pressToToggle, audible: open))
        #expect(MurmurHoldCue.playsPageCue(.pressToToggle))
        #expect(!MurmurHoldCue.opensVolumeHUD)
        #expect(MurmurHoldCue.ambientFileName == "running_loop.m4a")
        #expect(MurmurHoldCue.ambientFileName != TalkCueFiles.startFileName)
        #expect(MurmurHoldCue.ambientVolumeScale == 0.5)
        #expect(MurmurHoldCue.ambientUnit(cuePercent: 100) == 0.5)
        #expect(MurmurHoldCue.ambientUnit(cuePercent: 0) == 0)
        #expect(MurmurHoldCue.ambientUnit(cuePercent: -4) == 0)
        #expect(MurmurHoldCue.ambientUnit(cuePercent: 50) == 0.25)
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let bed = root.appendingPathComponent("Sources/Zeus/Sounds/\(MurmurHoldCue.ambientFileName)")
        #expect(FileManager.default.isReadableFile(atPath: bed.path))
    }
}

@Suite struct MusicIconToneTests {
    @Test func aMutedOrUnselectedMusicIconUsesTheGrayedNote() {
        #expect(MusicIconTone.grayedOpacity == 0.55)
        #expect(MusicIconTone.liveOpacity == 1)
        #expect(MusicIconTone.tone(selected: false, muted: false) == .grayed)
        #expect(MusicIconTone.tone(selected: true, muted: true) == .grayed)
        #expect(MusicIconTone.tone(selected: false, muted: true) == .grayed)
        #expect(MusicIconTone.tone(selected: true, muted: false) == .live)
        #expect(MusicIconTone.opacity(selected: false, muted: false) == MusicIconTone.grayedOpacity)
        #expect(MusicIconTone.opacity(selected: true, muted: true) == MusicIconTone.grayedOpacity)
        #expect(MusicIconTone.opacity(selected: true, muted: false) == MusicIconTone.liveOpacity)
        // The album calls the same rule: a missing track is unselected, a muted cover is muted.
        #expect(MusicIconTone.opacity(selected: false, muted: false) == MusicIconTone.grayedOpacity)
        #expect(MusicIconTone.opacity(selected: true, muted: true) == MusicIconTone.grayedOpacity)
    }
}
