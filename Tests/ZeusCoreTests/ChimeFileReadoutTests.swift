import Testing
@testable import ZeusCore

@Suite("Chime file readout")
struct ChimeFileReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(ChimeFileReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(ChimeFileReadout.blankScalars.count == 5)
        #expect(ChimeFileReadout.blankScalars.contains(" "))
        #expect(ChimeFileReadout.blankScalars.contains("\t"))
        #expect(ChimeFileReadout.blankScalars.contains("\n"))
        #expect(ChimeFileReadout.blankScalars.contains("\r"))
        #expect(ChimeFileReadout.blankScalars.contains("\u{00A0}"))
        #expect(!ChimeFileReadout.blankScalars.contains("\u{200B}"))
        #expect(!ChimeFileReadout.blankScalars.contains("\u{000B}"))
        #expect(!ChimeFileReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(ChimeFileReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(ChimeFileReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(ChimeFileReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(ChimeFileReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(ChimeFileReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(ChimeFileReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(ChimeFileReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(ChimeFileReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(ChimeFileReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(ChimeFileReadout.trimmedNote("a\nb") == "a\nb")
        #expect(ChimeFileReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(ChimeFileReadout.trimmedNote("") == "")
        #expect(ChimeFileReadout.trimmedNote(" lid ") == "lid")
        #expect(ChimeFileReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func aMeasuredFileSpeaksMeasuredAndKeepsTheNote() {
        #expect(ChimeFileReadout.title(problem: nil, note: "") == "Measured")
        #expect(ChimeFileReadout.title(problem: nil, note: " \t\n\r\u{00A0}") == "Measured")
        #expect(ChimeFileReadout.title(problem: nil, note: " lid ") == "Measured lid")
        #expect(ChimeFileReadout.title(problem: nil, note: "\u{200B}") == "Measured \u{200B}")
        #expect(ChimeFileReadout.title(problem: nil, note: " \u{200B} ") == "Measured \u{200B}")
        #expect(ChimeFileAccess.readout(problem: nil, note: "\t\u{200B}\n") == "Measured \u{200B}")
        let spoken = ChimeFileAccess.readout(problem: nil, note: "")
        #expect(spoken == "Measured")
        #expect(!spoken.contains("/"))
    }

    @Test func anUnreadableFileDoesNotSpeakAPath() {
        #expect(ChimeFileReadout.title(problem: .unreadable, note: "") == "Unreadable")
        #expect(ChimeFileReadout.title(problem: .unreadable, note: "\u{3000}") == "Unreadable \u{3000}")
        #expect(ChimeFileReadout.title(problem: .unreadable, note: "\u{00A0}\u{3000}\u{00A0}") == "Unreadable \u{3000}")
        #expect(ChimeFileAccess.readout(problem: .unreadable, note: "\u{3000}lid") == "Unreadable \u{3000}lid")
        let spoken = ChimeFileAccess.readout(problem: .unreadable, note: "")
        #expect(spoken == "Unreadable")
        #expect(!spoken.contains("/tmp"))
        #expect(!spoken.contains("chime"))
    }

    @Test func notAFileAndTooLargeKeepAVerticalTab() {
        #expect(ChimeFileReadout.title(problem: .notRegular, note: "") == "Not a file")
        #expect(ChimeFileReadout.title(problem: .notRegular, note: "\u{000B}") == "Not a file \u{000B}")
        #expect(ChimeFileReadout.title(problem: .notRegular, note: "\n\u{200B}\r") == "Not a file \u{200B}")
        #expect(ChimeFileAccess.readout(problem: .notRegular, note: "\u{000B}lid") == "Not a file \u{000B}lid")
        #expect(ChimeFileReadout.title(problem: .tooLarge, note: "") == "Too large")
        #expect(ChimeFileReadout.title(problem: .tooLarge, note: " \t\n\r\u{00A0}") == "Too large")
        #expect(ChimeFileReadout.title(problem: .tooLarge, note: "\u{200B}") == "Too large \u{200B}")
        let spoken = ChimeFileAccess.readout(problem: .tooLarge, note: "")
        #expect(spoken == "Too large")
        #expect(!spoken.contains("/"))
    }
}
