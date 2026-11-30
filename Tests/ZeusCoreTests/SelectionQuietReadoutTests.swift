import Testing
@testable import ZeusCore

@Suite("Selection quiet readout")
struct SelectionQuietReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(SelectionQuietReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(SelectionQuietReadout.blankScalars.count == 5)
        #expect(SelectionQuietReadout.blankScalars.contains(" "))
        #expect(SelectionQuietReadout.blankScalars.contains("\t"))
        #expect(SelectionQuietReadout.blankScalars.contains("\n"))
        #expect(SelectionQuietReadout.blankScalars.contains("\r"))
        #expect(SelectionQuietReadout.blankScalars.contains("\u{00A0}"))
        #expect(!SelectionQuietReadout.blankScalars.contains("\u{200B}"))
        #expect(!SelectionQuietReadout.blankScalars.contains("\u{000B}"))
        #expect(!SelectionQuietReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(SelectionQuietReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(SelectionQuietReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(SelectionQuietReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(SelectionQuietReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(SelectionQuietReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(SelectionQuietReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(SelectionQuietReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(SelectionQuietReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(SelectionQuietReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(SelectionQuietReadout.trimmedNote("a\nb") == "a\nb")
        #expect(SelectionQuietReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(SelectionQuietReadout.trimmedNote("") == "")
        #expect(SelectionQuietReadout.trimmedNote(" lid ") == "lid")
        #expect(SelectionQuietReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func anEditThatMayProceedStaysQuietAndTheSelectionIsNotRead() {
        #expect(SelectionQuietReadout.title(secret: false, refused: false, note: "alpha beta") == "")
        #expect(SelectionQuietReadout.title(secret: false, refused: false, note: "\u{200B}") == "")
        #expect(SelectionEditBox.quietReadout(utterance: "make this shorter", selection: "alpha beta", note: "alpha beta") == "")
        #expect(SelectionEditBox.quietReadout(utterance: "insert \u{200B}", selection: "hello", note: "") == "")
        #expect(SelectionEditBox.quietReadout(utterance: "insert On\u{200B} my way", selection: "hello", note: "password") == "")
        let spoken = SelectionEditBox.quietReadout(utterance: "make this shorter", selection: "change the password tomorrow please", note: "password")
        #expect(spoken.isEmpty)
        #expect(!spoken.contains("alpha"))
        #expect(!spoken.contains("password"))
        #expect(!spoken.contains("change"))
    }

    @Test func aBareSecretSpeaksSecretAndKeepsTheThreeScalars() {
        #expect(SelectionQuietReadout.title(secret: true, refused: true, note: " \t\n\r\u{00A0}") == "Secret")
        #expect(SelectionQuietReadout.title(secret: true, refused: true, note: " lid ") == "Secret lid")
        #expect(SelectionQuietReadout.title(secret: true, refused: false, note: "\u{200B}") == "Secret \u{200B}")
        #expect(SelectionQuietReadout.title(secret: true, refused: true, note: " \u{200B} ") == "Secret \u{200B}")
        #expect(SelectionQuietReadout.title(secret: true, refused: true, note: "\u{000B}") == "Secret \u{000B}")
        #expect(SelectionQuietReadout.title(secret: true, refused: true, note: "\u{3000}") == "Secret \u{3000}")
        #expect(SelectionQuietReadout.title(secret: true, refused: true, note: "\u{00A0}\u{3000}\u{00A0}") == "Secret \u{3000}")
        #expect(SelectionEditBox.quietReadout(utterance: "make this shorter", selection: "password", note: "\t\u{200B}\n") == "Secret \u{200B}")
        #expect(SelectionEditBox.quietReadout(utterance: "insert password", selection: "hello", note: "") == "Secret")
        #expect(SelectionEditBox.quietReadout(utterance: "reply to this. PIN", selection: "hello", note: "\u{000B}") == "Secret \u{000B}")
        let spoken = SelectionEditBox.quietReadout(utterance: "make this shorter", selection: "API key", note: "")
        #expect(spoken == "Secret")
        #expect(!spoken.contains("API"))
        #expect(!spoken.contains("key"))
        #expect(!spoken.contains("password"))
    }

    @Test func anUnplannedEditSpeaksQuietAndAVerticalTabInTheNoteStays() {
        #expect(SelectionQuietReadout.title(secret: false, refused: true, note: "") == "Quiet")
        #expect(SelectionQuietReadout.title(secret: false, refused: true, note: " \t\n\r\u{00A0}") == "Quiet")
        #expect(SelectionQuietReadout.title(secret: false, refused: true, note: "\u{000B}") == "Quiet \u{000B}")
        #expect(SelectionQuietReadout.title(secret: false, refused: true, note: "\n\u{200B}\r") == "Quiet \u{200B}")
        #expect(SelectionEditBox.quietReadout(utterance: "hello", selection: "meeting notes", note: "") == "Quiet")
        #expect(SelectionEditBox.quietReadout(utterance: "insert   ", selection: "hello", note: "") == "Quiet")
        #expect(SelectionEditBox.quietReadout(utterance: "\tinsert \u{3000}\n", selection: "hello", note: "\u{3000}") == "Quiet \u{3000}")
        #expect(SelectionEditBox.quietReadout(utterance: "\u{200B}insert On my way", selection: "hello", note: "\u{000B}lid") == "Quiet \u{000B}lid")
        let spoken = SelectionEditBox.quietReadout(utterance: "   ", selection: "kept", note: "")
        #expect(spoken == "Quiet")
        #expect(!spoken.contains("kept"))
        #expect(!spoken.contains("meeting"))
    }
}
