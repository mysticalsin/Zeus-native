import Testing
@testable import ZeusCore

@Suite("Chime quiet readout")
struct ChimeQuietReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(ChimeQuietReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(ChimeQuietReadout.blankScalars.count == 5)
        #expect(ChimeQuietReadout.blankScalars.contains(" "))
        #expect(ChimeQuietReadout.blankScalars.contains("\t"))
        #expect(ChimeQuietReadout.blankScalars.contains("\n"))
        #expect(ChimeQuietReadout.blankScalars.contains("\r"))
        #expect(ChimeQuietReadout.blankScalars.contains("\u{00A0}"))
        #expect(!ChimeQuietReadout.blankScalars.contains("\u{200B}"))
        #expect(!ChimeQuietReadout.blankScalars.contains("\u{000B}"))
        #expect(!ChimeQuietReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(ChimeQuietReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(ChimeQuietReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(ChimeQuietReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(ChimeQuietReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(ChimeQuietReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(ChimeQuietReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(ChimeQuietReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(ChimeQuietReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(ChimeQuietReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(ChimeQuietReadout.trimmedNote("a\nb") == "a\nb")
        #expect(ChimeQuietReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(ChimeQuietReadout.trimmedNote("") == "")
        #expect(ChimeQuietReadout.trimmedNote(" lid ") == "lid")
        #expect(ChimeQuietReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func anAllowedChimeStaysQuietAndTheFilePathIsNotRead() {
        let snapshot = ChimeSettingsSnapshot(
            enabled: true,
            volume: 0.7,
            close: ChimeFileReference(path: "Secret.wav", bookmark: nil),
            open: ChimeFileReference(path: "Secret.wav", bookmark: nil))
        #expect(ChimeQuietReadout.title(enabled: true, focusActive: false, note: "Secret.wav") == "")
        #expect(snapshot.quietReadout(focusActive: false, note: "Secret.wav") == "")
        let quiet = snapshot.quietReadout(focusActive: false, soundFeedback: true, meeting: false, focusKnown: true, note: "\u{200B}")
        #expect(quiet.isEmpty)
        #expect(!quiet.contains("Secret"))
        #expect(!quiet.contains(".wav"))
        #expect(!quiet.contains("Off"))
        #expect(!quiet.contains("Focus"))
    }

    @Test func aWithheldChimeSpeaksTheFirstReasonAndANoteKeepsTheThreeScalars() {
        let path = ChimeSettingsSnapshot(
            enabled: false,
            volume: 1,
            close: ChimeFileReference(path: "/tmp/Secret.wav", bookmark: nil),
            open: nil)
        #expect(ChimeQuietReadout.title(enabled: false, focusActive: true, soundFeedback: false, meeting: true, focusKnown: false, note: " \t\n\r\u{00A0}") == "Off")
        #expect(path.quietReadout(focusActive: true, soundFeedback: false, meeting: true, focusKnown: false, note: "") == "Off")
        #expect(!path.quietReadout(focusActive: false, note: "").contains("Secret"))
        #expect(!path.quietReadout(focusActive: false, note: "").contains(".wav"))
        #expect(ChimeQuietReadout.title(enabled: true, focusActive: false, soundFeedback: false, meeting: true, focusKnown: false, note: " lid ") == "Feedback off lid")
        #expect(ChimeQuietReadout.title(enabled: true, focusActive: true, soundFeedback: true, meeting: true, focusKnown: false, note: "") == "Meeting")
        #expect(ChimeQuietReadout.title(enabled: true, focusActive: true, soundFeedback: true, meeting: false, focusKnown: false, note: "") == "Unknown")
        #expect(ChimeQuietReadout.title(enabled: true, focusActive: true, soundFeedback: true, meeting: false, focusKnown: true, note: "") == "Focus")
        #expect(ChimeQuietReadout.title(enabled: false, focusActive: false, note: "\u{200B}") == "Off \u{200B}")
        #expect(ChimeQuietReadout.title(enabled: false, focusActive: false, note: " \u{200B} ") == "Off \u{200B}")
        #expect(ChimeQuietReadout.title(enabled: true, focusActive: true, note: "\u{000B}") == "Focus \u{000B}")
        #expect(ChimeQuietReadout.title(enabled: true, focusActive: false, meeting: true, note: "\n\u{200B}\r") == "Meeting \u{200B}")
        #expect(ChimeQuietReadout.title(enabled: true, focusActive: false, focusKnown: false, note: "\u{3000}") == "Unknown \u{3000}")
        #expect(ChimeQuietReadout.title(enabled: true, focusActive: false, soundFeedback: false, note: "\u{00A0}\u{3000}\u{00A0}") == "Feedback off \u{3000}")
        #expect(path.quietReadout(focusActive: false, note: "\t\u{200B}\n") == "Off \u{200B}")
        let spoken = path.quietReadout(focusActive: true, soundFeedback: false, meeting: true, note: "")
        #expect(spoken == "Off")
        #expect(!spoken.contains("Secret"))
        #expect(!spoken.contains(".wav"))
    }
}
