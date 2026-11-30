import Testing
@testable import ZeusCore

/// A zero-width space stays on the middle-bar shade note.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Middle bar shade readout")
struct MiddleBarShadeReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(MiddleBarShadeReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(MiddleBarShadeReadout.blankScalars.count == 5)
        #expect(MiddleBarShadeReadout.blankScalars.contains(" "))
        #expect(MiddleBarShadeReadout.blankScalars.contains("\t"))
        #expect(MiddleBarShadeReadout.blankScalars.contains("\n"))
        #expect(MiddleBarShadeReadout.blankScalars.contains("\r"))
        #expect(MiddleBarShadeReadout.blankScalars.contains("\u{00A0}"))
        #expect(!MiddleBarShadeReadout.blankScalars.contains("\u{200B}"))
        #expect(!MiddleBarShadeReadout.blankScalars.contains("\u{000B}"))
        #expect(!MiddleBarShadeReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(MiddleBarShadeReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(MiddleBarShadeReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(MiddleBarShadeReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(MiddleBarShadeReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(MiddleBarShadeReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(MiddleBarShadeReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(MiddleBarShadeReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(MiddleBarShadeReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(MiddleBarShadeReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(MiddleBarShadeReadout.trimmedNote("a\nb") == "a\nb")
        #expect(MiddleBarShadeReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(MiddleBarShadeReadout.trimmedNote("") == "")
        #expect(MiddleBarShadeReadout.trimmedNote(" lid ") == "lid")
        #expect(MiddleBarShadeReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func anIndexOutsideTheRowStaysQuietAndTheHexIsNotRead() {
        #expect(MiddleBarTone.shades.count == 7)
        #expect(MiddleBarShadeReadout.title(index: -1, note: "8B5CF6") == "")
        #expect(MiddleBarShadeReadout.title(index: 7, note: "\u{200B}") == "")
        #expect(MiddleBarShadeReadout.title(index: 99, note: "F5BA32") == "")
        #expect(MiddleBarTone.shadeReadout(index: -1, note: "8B5CF6") == "")
        #expect(!MiddleBarShadeReadout.title(index: 2, note: "lid").contains("8B5CF6"))
        #expect(!MiddleBarShadeReadout.title(index: 2, note: "lid").contains("F5BA32"))
    }

    @Test func theBarItselfSpeaksBar() {
        #expect(MiddleBarShadeReadout.title(index: 2, note: "") == "Bar")
        #expect(MiddleBarShadeReadout.title(index: 2, note: "lid") == "Bar lid")
        #expect(MiddleBarShadeReadout.title(index: 2, note: " \t\n\r\u{00A0}") == "Bar")
        #expect(MiddleBarShadeReadout.title(index: 2, note: "\u{200B}") == "Bar \u{200B}")
        #expect(MiddleBarShadeReadout.title(index: 2, note: " \u{200B} ") == "Bar \u{200B}")
        #expect(MiddleBarShadeReadout.title(index: 2, note: "\t\u{200B}\n") == "Bar \u{200B}")
        #expect(MiddleBarTone.shadeReadout(index: 2, note: "\t\u{200B}\n") == "Bar \u{200B}")
    }

    @Test func aLiftTowardWhiteSpeaksLift() {
        #expect(MiddleBarShadeReadout.title(index: 0, note: "") == "Lift")
        #expect(MiddleBarShadeReadout.title(index: 1, note: "lid") == "Lift lid")
        #expect(MiddleBarShadeReadout.title(index: 4, note: "") == "Lift")
        #expect(MiddleBarShadeReadout.title(index: 6, note: " \t\n\r\u{00A0}") == "Lift")
        #expect(MiddleBarShadeReadout.title(index: 0, note: "\u{000B}") == "Lift \u{000B}")
        #expect(MiddleBarShadeReadout.title(index: 1, note: "\n\u{200B}\r") == "Lift \u{200B}")
        #expect(MiddleBarTone.shadeReadout(index: 0, note: "\u{000B}lid") == "Lift \u{000B}lid")
        #expect(MiddleBarShadeReadout.title(index: 4, note: "\u{200B}") == "Lift \u{200B}")
    }

    @Test func aDarkenedShadeSpeaksShade() {
        #expect(MiddleBarShadeReadout.title(index: 3, note: "") == "Shade")
        #expect(MiddleBarShadeReadout.title(index: 5, note: "lid") == "Shade lid")
        #expect(MiddleBarShadeReadout.title(index: 5, note: " \t\n\r\u{00A0}") == "Shade")
        #expect(MiddleBarShadeReadout.title(index: 3, note: "\u{3000}") == "Shade \u{3000}")
        #expect(MiddleBarShadeReadout.title(index: 5, note: "\u{00A0}\u{3000}\u{00A0}") == "Shade \u{3000}")
        #expect(MiddleBarShadeReadout.title(index: 5, note: "\u{000B}") == "Shade \u{000B}")
        #expect(MiddleBarTone.shadeReadout(index: 3, note: "\u{3000}lid") == "Shade \u{3000}lid")
    }
}
