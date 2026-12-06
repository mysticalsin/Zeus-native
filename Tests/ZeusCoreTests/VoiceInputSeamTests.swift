import Foundation
import Testing
@testable import ZeusCore

@Suite("Voice input seam")
struct VoiceInputSeamTests {
    @Test func talkTypeAndDictateArmTheHotkeyTheSameWay() {
        for opening in [true, false] {
            for announced in [true, false] {
                for armed in [true, false] {
                    for granted in [true, false] {
                        let talk = hotkey(.talk, opening: opening, announced: announced, armed: armed, granted: granted)
                        #expect(hotkey(.type, opening: opening, announced: announced, armed: armed, granted: granted) == talk)
                        #expect(hotkey(.dictate, opening: opening, announced: announced, armed: armed, granted: granted) == talk)
                    }
                }
            }
        }
        #expect(hotkey(.dictate, opening: true, announced: false, armed: false, granted: false) == [.announceMissing])
        #expect(hotkey(.talk, opening: true, announced: true, armed: false, granted: false).isEmpty)
        #expect(hotkey(.type, opening: true, announced: false, armed: false, granted: true) == [.armMonitors])
        #expect(hotkey(.dictate, opening: false, announced: false, armed: false, granted: true) == [.armMonitors, .clearStuckPress])
        #expect(hotkey(.talk, opening: false, announced: false, armed: true, granted: true).isEmpty)
        #expect(hotkey(.type, opening: false, announced: false, armed: false, granted: false).isEmpty)
    }

    @Test func aMissingHotkeyGrantAnnouncesOnceAndALaterGrantArmsOnce() {
        var recovery = KeyListenRecovery()
        #expect(recovery.send(.start(granted: false)) == hotkey(.talk, opening: true, announced: false, armed: false, granted: false))
        #expect(recovery.send(.start(granted: false)) == hotkey(.dictate, opening: true, announced: true, armed: false, granted: false))
        #expect(recovery.send(.granted) == hotkey(.type, opening: false, announced: true, armed: false, granted: true))
        #expect(recovery.send(.granted) == hotkey(.talk, opening: false, announced: true, armed: true, granted: true))
        #expect(recovery.armed)
    }

    @Test func talkAndDictateShareTheVoiceStepUnlessALocalEngineIsReady() {
        let voices: [CommandHotkeyAccess.Voice] = [.ready, .needsPrompt, .denied]
        for microphone in voices {
            for speech in voices {
                let shared = VoiceInputPicture(microphone: microphone, speech: speech, localSpeech: false, keyStillDown: true)
                #expect(VoiceInputSeam.press(.talk, shared) == VoiceInputSeam.press(.dictate, shared))
                let local = VoiceInputPicture(microphone: microphone, speech: speech, localSpeech: true, keyStillDown: true)
                let microphoneOnly = VoiceInputPicture(microphone: microphone, speech: microphone, localSpeech: false, keyStillDown: true)
                #expect(VoiceInputSeam.press(.dictate, local) == VoiceInputSeam.press(.talk, microphoneOnly))
                #expect(VoiceInputSeam.press(.talk, local) == VoiceInputSeam.press(.talk, shared))
            }
        }
    }

    @Test func aPromptThatBecomesReadyWhileHeldStartsTalkAndDictate() {
        let asking = VoiceInputPicture(microphone: .needsPrompt, speech: .needsPrompt, keyStillDown: true)
        #expect(VoiceInputSeam.press(.talk, asking) == .ask)
        #expect(VoiceInputSeam.press(.dictate, asking) == .ask)
        let held = VoiceInputPicture(microphone: .ready, speech: .ready, keyStillDown: true)
        #expect(VoiceInputSeam.recover(.talk, held) == .start)
        #expect(VoiceInputSeam.recover(.dictate, held) == .start)
        let released = VoiceInputPicture(microphone: .ready, speech: .ready, keyStillDown: false)
        #expect(VoiceInputSeam.recover(.talk, released) == .wait)
        #expect(VoiceInputSeam.recover(.dictate, released) == .wait)
    }

    @Test func aLocalDictationHoldFollowsTheMicrophoneAlone() {
        let speechDenied = VoiceInputPicture(microphone: .ready, speech: .denied, localSpeech: true, keyStillDown: true)
        #expect(VoiceInputSeam.press(.dictate, speechDenied) == .start)
        #expect(VoiceInputSeam.press(.talk, speechDenied) == .degradeVoice)
        let micUnasked = VoiceInputPicture(microphone: .needsPrompt, speech: .denied, localSpeech: true, keyStillDown: true)
        #expect(VoiceInputSeam.press(.dictate, micUnasked) == .ask)
        #expect(VoiceInputSeam.recover(.dictate, VoiceInputPicture(microphone: .ready, speech: .denied, localSpeech: true, keyStillDown: true)) == .start)
        #expect(VoiceInputSeam.recover(.dictate, VoiceInputPicture(microphone: .ready, speech: .denied, localSpeech: true, keyStillDown: false)) == .wait)
    }

    @Test func aDeniedGrantDoesNotStartOrAskAgain() {
        let microphoneDenied = VoiceInputPicture(microphone: .denied, speech: .ready, keyStillDown: true)
        #expect(VoiceInputSeam.press(.talk, microphoneDenied) == .degradeVoice)
        #expect(VoiceInputSeam.press(.dictate, microphoneDenied) == .degradeVoice)
        #expect(VoiceInputSeam.recover(.talk, microphoneDenied) == .degradeVoice)
        let speechDenied = VoiceInputPicture(microphone: .ready, speech: .denied, keyStillDown: true)
        #expect(VoiceInputSeam.press(.dictate, speechDenied) == .degradeVoice)
        #expect(VoiceInputSeam.recover(.dictate, speechDenied) == .degradeVoice)
    }

    @Test func typeWritesACurrentFieldAndLeavesTheClipboardOtherwise() {
        #expect(VoiceInputSeam.press(.type, VoiceInputPicture(canType: true, turnCurrent: true, fieldWritable: true)) == .start)
        #expect(VoiceInputSeam.press(.type, VoiceInputPicture(canType: false, turnCurrent: true, fieldWritable: true)) == .announceKeys)
        #expect(VoiceInputSeam.press(.type, VoiceInputPicture(canType: true, turnCurrent: true, fieldWritable: false)) == .clipboard)
        #expect(VoiceInputSeam.press(.type, VoiceInputPicture(canType: true, turnCurrent: false, fieldWritable: true)) == .clipboard)
        let released = VoiceInputPicture(canType: true, keyStillDown: false, turnCurrent: true, fieldWritable: true)
        #expect(VoiceInputSeam.recover(.type, released) == .start)
        #expect(VoiceInputSeam.press(.talk, released) == .start)
        #expect(VoiceInputSeam.press(.type, VoiceInputPicture(microphone: .denied, speech: .denied, canType: true, turnCurrent: true, fieldWritable: true)) == .start)
    }

    @Test func aTalkPressThatAlreadyArrivedDoesNotWaitOnTheHotkeyGrant() {
        let picture = VoiceInputPicture(microphone: .ready, speech: .ready, keysGranted: false)
        #expect(VoiceInputSeam.press(.talk, picture) == .start)
        #expect(VoiceInputSeam.press(.dictate, picture) == .start)
        #expect(hotkey(.talk, opening: true, announced: false, armed: false, granted: false) == [.announceMissing])
    }

    @Test func aWaitingPressStaysQuietAndANoteKeepsAZeroWidthSpace() {
        let waiting = VoiceInputPicture(microphone: .ready, speech: .ready, keyStillDown: false)
        #expect(VoiceInputSeam.recoverReadout(.talk, waiting, note: "Secret") == "")
        #expect(VoiceInputSeam.recoverReadout(.dictate, waiting, note: "Secret") == "")
        let asking = VoiceInputPicture(microphone: .needsPrompt, speech: .ready)
        #expect(VoiceInputSeam.pressReadout(.dictate, asking, note: "\t\u{200B}\n") == "Ask \u{200B}")
        let keys = VoiceInputPicture(canType: false, turnCurrent: true, fieldWritable: true)
        #expect(VoiceInputSeam.pressReadout(.type, keys, note: "  lid") == "Keys lid")
        #expect(VoiceInputSeam.pressReadout(.type, VoiceInputPicture(canType: true, turnCurrent: false, fieldWritable: true), note: "") == "Clipboard")
        #expect(VoiceInputSeam.keysCue(granted: true) == nil)
        let cue = VoiceInputSeam.keysCue(granted: false)
        #expect(cue?.pane == "Privacy_Accessibility")
        #expect(cue?.text.contains("Talk") == true)
        #expect(cue?.text.contains("type") == true)
        #expect(cue?.text.contains("dictate") == true)
        #expect(VoiceInputLane.talk.title == "Talk")
        #expect(VoiceInputLane.type.title == "Type")
        #expect(VoiceInputLane.dictate.title == "Dictate")
    }

    private func hotkey(
        _ lane: VoiceInputLane,
        opening: Bool,
        announced: Bool,
        armed: Bool,
        granted: Bool
    ) -> [KeyListenRecovery.Effect] {
        VoiceInputSeam.hotkey(lane, opening: opening, announcedMissing: announced, armed: armed, keysGranted: granted)
    }
}
