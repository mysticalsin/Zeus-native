import Testing
@testable import ZeusCore

@Suite("Chime playback readout")
struct ChimePlaybackReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(ChimePlaybackReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(ChimePlaybackReadout.blankScalars.count == 5)
        #expect(ChimePlaybackReadout.blankScalars.contains(" "))
        #expect(ChimePlaybackReadout.blankScalars.contains("\t"))
        #expect(ChimePlaybackReadout.blankScalars.contains("\n"))
        #expect(ChimePlaybackReadout.blankScalars.contains("\r"))
        #expect(ChimePlaybackReadout.blankScalars.contains("\u{00A0}"))
        #expect(!ChimePlaybackReadout.blankScalars.contains("\u{200B}"))
        #expect(!ChimePlaybackReadout.blankScalars.contains("\u{000B}"))
        #expect(!ChimePlaybackReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(ChimePlaybackReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(ChimePlaybackReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(ChimePlaybackReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(ChimePlaybackReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(ChimePlaybackReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(ChimePlaybackReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(ChimePlaybackReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(ChimePlaybackReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(ChimePlaybackReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(ChimePlaybackReadout.trimmedNote("a\nb") == "a\nb")
        #expect(ChimePlaybackReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(ChimePlaybackReadout.trimmedNote("") == "")
        #expect(ChimePlaybackReadout.trimmedNote(" room ") == "room")
        #expect(ChimePlaybackReadout.trimmedNote("\u{00A0}room\u{00A0}") == "room")
    }

    @Test func aDisabledChimeStaysQuietAndTheDeviceNameIsNotRead() {
        #expect(ChimePlaybackReadout.title(enabled: false, focusActive: false, soundFeedback: true, meeting: false, focusKnown: true, note: "Secret Room") == "")
        #expect(ChimePlaybackReadout.title(enabled: false, focusActive: true, soundFeedback: false, meeting: true, focusKnown: false, note: "\u{200B}") == "")
        #expect(ChimePlaybackGate.playbackReadout(enabled: false, focusActive: false, note: "Secret Room") == "")
        let play = ChimePlaybackReadout.title(enabled: true, focusActive: false, soundFeedback: true, meeting: false, focusKnown: true, note: "")
        #expect(play == "Play")
        #expect(!play.contains("Secret"))
        #expect(ChimePlaybackGate.allows(enabled: false, focusActive: false) == false)
        #expect(ChimePlaybackGate.allows(enabled: true, focusActive: false) == true)
    }

    @Test func quietSoundWinsAndANoteKeepsTheThreeScalars() {
        #expect(ChimePlaybackReadout.title(enabled: true, focusActive: true, soundFeedback: false, meeting: true, focusKnown: false, note: " \t\n\r\u{00A0}") == "Quiet")
        #expect(ChimePlaybackReadout.title(enabled: true, focusActive: false, soundFeedback: false, meeting: false, focusKnown: true, note: " room ") == "Quiet room")
        #expect(ChimePlaybackReadout.title(enabled: true, focusActive: true, soundFeedback: false, meeting: true, focusKnown: true, note: "\u{200B}") == "Quiet \u{200B}")
        #expect(ChimePlaybackReadout.title(enabled: true, focusActive: false, soundFeedback: false, meeting: false, focusKnown: false, note: " \u{200B} ") == "Quiet \u{200B}")
        #expect(ChimePlaybackGate.playbackReadout(enabled: true, focusActive: true, soundFeedback: false, meeting: true, focusKnown: true, note: "\t\u{200B}\n") == "Quiet \u{200B}")
        #expect(ChimePlaybackGate.allows(enabled: true, focusActive: false, soundFeedback: false) == false)
    }

    @Test func aMeetingSpeaksMeeting() {
        #expect(ChimePlaybackReadout.title(enabled: true, focusActive: false, soundFeedback: true, meeting: true, focusKnown: true, note: "") == "Meeting")
        #expect(ChimePlaybackReadout.title(enabled: true, focusActive: true, soundFeedback: true, meeting: true, focusKnown: false, note: "room") == "Meeting room")
        #expect(ChimePlaybackReadout.title(enabled: true, focusActive: false, soundFeedback: true, meeting: true, focusKnown: true, note: "\u{000B}") == "Meeting \u{000B}")
        #expect(ChimePlaybackReadout.title(enabled: true, focusActive: false, soundFeedback: true, meeting: true, focusKnown: true, note: "\n\u{200B}\r") == "Meeting \u{200B}")
        #expect(ChimePlaybackGate.playbackReadout(enabled: true, focusActive: false, meeting: true, note: "\u{000B}room") == "Meeting \u{000B}room")
        #expect(ChimePlaybackGate.allows(enabled: true, focusActive: false, meeting: true) == false)
    }

    @Test func anUnknownFocusSpeaksUnknownAndAnActiveFocusSpeaksFocus() {
        #expect(ChimePlaybackReadout.title(enabled: true, focusActive: true, soundFeedback: true, meeting: false, focusKnown: false, note: "") == "Unknown")
        #expect(ChimePlaybackReadout.title(enabled: true, focusActive: false, soundFeedback: true, meeting: false, focusKnown: false, note: " \t\n\r\u{00A0}") == "Unknown")
        #expect(ChimePlaybackReadout.title(enabled: true, focusActive: false, soundFeedback: true, meeting: false, focusKnown: false, note: "\u{3000}") == "Unknown \u{3000}")
        #expect(ChimePlaybackReadout.title(enabled: true, focusActive: false, soundFeedback: true, meeting: false, focusKnown: false, note: "\u{00A0}\u{3000}\u{00A0}") == "Unknown \u{3000}")
        #expect(ChimePlaybackGate.playbackReadout(enabled: true, focusActive: true, focusKnown: false, note: "\u{3000}room") == "Unknown \u{3000}room")
        #expect(ChimePlaybackReadout.title(enabled: true, focusActive: true, soundFeedback: true, meeting: false, focusKnown: true, note: "") == "Focus")
        #expect(ChimePlaybackReadout.title(enabled: true, focusActive: true, soundFeedback: true, meeting: false, focusKnown: true, note: "\u{200B}") == "Focus \u{200B}")
        #expect(ChimePlaybackReadout.title(enabled: true, focusActive: false, soundFeedback: true, meeting: false, focusKnown: true, note: "\u{3000}") == "Play \u{3000}")
        #expect(ChimePlaybackGate.allows(enabled: true, focusActive: false, focusKnown: false) == false)
        #expect(ChimePlaybackGate.allows(enabled: true, focusActive: true) == false)
    }
}
