import Testing
@testable import ZeusCore

@Suite("Focused field readout")
struct FocusedFieldWriteReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(FocusedFieldWriteReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(FocusedFieldWriteReadout.blankScalars.count == 5)
        #expect(FocusedFieldWriteReadout.blankScalars.contains(" "))
        #expect(FocusedFieldWriteReadout.blankScalars.contains("\t"))
        #expect(FocusedFieldWriteReadout.blankScalars.contains("\n"))
        #expect(FocusedFieldWriteReadout.blankScalars.contains("\r"))
        #expect(FocusedFieldWriteReadout.blankScalars.contains("\u{00A0}"))
        #expect(!FocusedFieldWriteReadout.blankScalars.contains("\u{200B}"))
        #expect(!FocusedFieldWriteReadout.blankScalars.contains("\u{000B}"))
        #expect(!FocusedFieldWriteReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(FocusedFieldWriteReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(FocusedFieldWriteReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(FocusedFieldWriteReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(FocusedFieldWriteReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(FocusedFieldWriteReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(FocusedFieldWriteReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(FocusedFieldWriteReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(FocusedFieldWriteReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(FocusedFieldWriteReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(FocusedFieldWriteReadout.trimmedNote("a\nb") == "a\nb")
        #expect(FocusedFieldWriteReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(FocusedFieldWriteReadout.trimmedNote("") == "")
        #expect(FocusedFieldWriteReadout.trimmedNote(" lid ") == "lid")
        #expect(FocusedFieldWriteReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func aStaleTurnStaysQuietAndTheDictatedTextIsNotRead() {
        #expect(FocusedFieldWriteReadout.title(turnCurrent: false, fieldWritable: true, fieldWriteLanded: true, note: "hello there") == "")
        #expect(FocusedFieldWriteReadout.title(turnCurrent: false, fieldWritable: false, fieldWriteLanded: false, note: "\u{200B}") == "")
        #expect(FocusedFieldWriteReadout.title(turnCurrent: false, fieldWritable: true, fieldWriteLanded: false, note: "hello there") == "")
        #expect(FocusedFieldWrite.fieldReadout(turnCurrent: false, fieldWritable: true, fieldWriteLanded: true, note: "hello there") == "")
        let clipboard = FocusedFieldWriteReadout.title(turnCurrent: true, fieldWritable: false, fieldWriteLanded: false, note: "")
        #expect(clipboard == "Clipboard")
        #expect(!clipboard.contains("hello"))
    }

    @Test func aClosedFieldSpeaksClipboardAndANoteKeepsZeroWidthSpace() {
        #expect(FocusedFieldWriteReadout.title(turnCurrent: true, fieldWritable: false, fieldWriteLanded: true, note: " \t\n\r\u{00A0}") == "Clipboard")
        #expect(FocusedFieldWriteReadout.title(turnCurrent: true, fieldWritable: false, fieldWriteLanded: false, note: " lid ") == "Clipboard lid")
        #expect(FocusedFieldWriteReadout.title(turnCurrent: true, fieldWritable: false, fieldWriteLanded: true, note: "\u{200B}") == "Clipboard \u{200B}")
        #expect(FocusedFieldWriteReadout.title(turnCurrent: true, fieldWritable: false, fieldWriteLanded: false, note: " \u{200B} ") == "Clipboard \u{200B}")
        #expect(FocusedFieldWrite.fieldReadout(turnCurrent: true, fieldWritable: false, fieldWriteLanded: true, note: "\t\u{200B}\n") == "Clipboard \u{200B}")
    }

    @Test func aWritableFieldSpeaksFieldUntilTheWriteLands() {
        #expect(FocusedFieldWriteReadout.title(turnCurrent: true, fieldWritable: true, fieldWriteLanded: false, note: "") == "Field")
        #expect(FocusedFieldWriteReadout.title(turnCurrent: true, fieldWritable: true, fieldWriteLanded: false, note: "lid") == "Field lid")
        #expect(FocusedFieldWriteReadout.title(turnCurrent: true, fieldWritable: true, fieldWriteLanded: false, note: "\u{000B}") == "Field \u{000B}")
        #expect(FocusedFieldWriteReadout.title(turnCurrent: true, fieldWritable: true, fieldWriteLanded: false, note: "\n\u{200B}\r") == "Field \u{200B}")
        #expect(FocusedFieldWrite.fieldReadout(turnCurrent: true, fieldWritable: true, fieldWriteLanded: false, note: "\u{000B}lid") == "Field \u{000B}lid")
    }

    @Test func aLandedWriteSpeaksInserted() {
        #expect(FocusedFieldWriteReadout.title(turnCurrent: true, fieldWritable: true, fieldWriteLanded: true, note: "") == "Inserted")
        #expect(FocusedFieldWriteReadout.title(turnCurrent: true, fieldWritable: true, fieldWriteLanded: true, note: " \t\n\r\u{00A0}") == "Inserted")
        #expect(FocusedFieldWriteReadout.title(turnCurrent: true, fieldWritable: true, fieldWriteLanded: true, note: "\u{3000}") == "Inserted \u{3000}")
        #expect(FocusedFieldWriteReadout.title(turnCurrent: true, fieldWritable: true, fieldWriteLanded: true, note: "\u{00A0}\u{3000}\u{00A0}") == "Inserted \u{3000}")
        #expect(FocusedFieldWrite.fieldReadout(turnCurrent: true, fieldWritable: true, fieldWriteLanded: true, note: "\u{3000}lid") == "Inserted \u{3000}lid")
    }
}
