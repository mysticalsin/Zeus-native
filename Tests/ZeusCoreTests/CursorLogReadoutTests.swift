import Testing
@testable import ZeusCore

@Suite("Cursor log readout")
struct CursorLogReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(CursorLogReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(CursorLogReadout.blankScalars.count == 5)
        #expect(CursorLogReadout.blankScalars.contains(" "))
        #expect(CursorLogReadout.blankScalars.contains("\t"))
        #expect(CursorLogReadout.blankScalars.contains("\n"))
        #expect(CursorLogReadout.blankScalars.contains("\r"))
        #expect(CursorLogReadout.blankScalars.contains("\u{00A0}"))
        #expect(!CursorLogReadout.blankScalars.contains("\u{200B}"))
        #expect(!CursorLogReadout.blankScalars.contains("\u{000B}"))
        #expect(!CursorLogReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(CursorLogReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(CursorLogReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(CursorLogReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(CursorLogReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(CursorLogReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(CursorLogReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(CursorLogReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(CursorLogReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(CursorLogReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(CursorLogReadout.trimmedNote("a\nb") == "a\nb")
        #expect(CursorLogReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(CursorLogReadout.trimmedNote("") == "")
        #expect(CursorLogReadout.trimmedNote(" lid ") == "lid")
        #expect(CursorLogReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func aRepeatedSampleStaysQuietAndThePathIsNotRead() {
        #expect(CursorLogReadout.title(repeated: true, clicked: true, note: "Secret Path") == "")
        #expect(CursorLogReadout.title(repeated: true, clicked: false, note: "\u{200B}") == "")
        #expect(RecordlyCursorLog.cursorReadout(repeated: true, clicked: true, note: "Secret Path") == "")
        let click = CursorLogReadout.title(repeated: false, clicked: true, note: "")
        #expect(click == "Click")
        #expect(!click.contains("Secret"))
    }

    @Test func aClickSpeaksAndANoteKeepsTheThreeScalars() {
        #expect(CursorLogReadout.title(repeated: false, clicked: true, note: " \t\n\r\u{00A0}") == "Click")
        #expect(CursorLogReadout.title(repeated: false, clicked: true, note: " lid ") == "Click lid")
        #expect(CursorLogReadout.title(repeated: false, clicked: true, note: "\u{200B}") == "Click \u{200B}")
        #expect(CursorLogReadout.title(repeated: false, clicked: true, note: " \u{200B} ") == "Click \u{200B}")
        #expect(RecordlyCursorLog.cursorReadout(repeated: false, clicked: true, note: "\t\u{200B}\n") == "Click \u{200B}")
    }

    @Test func aMoveSpeaksMove() {
        #expect(CursorLogReadout.title(repeated: false, clicked: false, note: "") == "Move")
        #expect(CursorLogReadout.title(repeated: false, clicked: false, note: "lid") == "Move lid")
        #expect(CursorLogReadout.title(repeated: false, clicked: false, note: "\u{000B}") == "Move \u{000B}")
        #expect(CursorLogReadout.title(repeated: false, clicked: false, note: "\n\u{200B}\r") == "Move \u{200B}")
        #expect(RecordlyCursorLog.cursorReadout(repeated: false, clicked: false, note: "\u{000B}lid") == "Move \u{000B}lid")
    }

    @Test func aMoveKeepsAnIdeographicSpace() {
        #expect(CursorLogReadout.title(repeated: false, clicked: false, note: "") == "Move")
        #expect(CursorLogReadout.title(repeated: false, clicked: false, note: " \t\n\r\u{00A0}") == "Move")
        #expect(CursorLogReadout.title(repeated: false, clicked: false, note: "\u{3000}") == "Move \u{3000}")
        #expect(CursorLogReadout.title(repeated: false, clicked: false, note: "\u{00A0}\u{3000}\u{00A0}") == "Move \u{3000}")
        #expect(RecordlyCursorLog.cursorReadout(repeated: false, clicked: false, note: "\u{3000}lid") == "Move \u{3000}lid")
    }
}
