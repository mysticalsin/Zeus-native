import Testing
@testable import ZeusCore

@Suite("Zeus path readout")
struct ZeusPathReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(ZeusPathReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(ZeusPathReadout.blankScalars.count == 5)
        #expect(ZeusPathReadout.blankScalars.contains(" "))
        #expect(ZeusPathReadout.blankScalars.contains("\t"))
        #expect(ZeusPathReadout.blankScalars.contains("\n"))
        #expect(ZeusPathReadout.blankScalars.contains("\r"))
        #expect(ZeusPathReadout.blankScalars.contains("\u{00A0}"))
        #expect(!ZeusPathReadout.blankScalars.contains("\u{200B}"))
        #expect(!ZeusPathReadout.blankScalars.contains("\u{000B}"))
        #expect(!ZeusPathReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(ZeusPathReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(ZeusPathReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(ZeusPathReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(ZeusPathReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(ZeusPathReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(ZeusPathReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(ZeusPathReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(ZeusPathReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(ZeusPathReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(ZeusPathReadout.trimmedNote("a\nb") == "a\nb")
        #expect(ZeusPathReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(ZeusPathReadout.trimmedNote("") == "")
        #expect(ZeusPathReadout.trimmedNote(" lid ") == "lid")
        #expect(ZeusPathReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func aMissingOverrideStaysHomeAndThePathIsNotRead() {
        #expect(ZeusPathReadout.title(override: nil, note: "") == "Home")
        #expect(ZeusPathReadout.title(override: nil, note: " \t\n\r\u{00A0}") == "Home")
        #expect(ZeusPaths.supportReadout(override: nil, note: "") == "Home")
        let moved = ZeusPathReadout.title(override: "/tmp/secret-vault", note: "")
        #expect(moved == "Moved")
        #expect(!moved.contains("secret"))
        #expect(!moved.contains("/tmp"))
        #expect(!moved.contains("vault"))
    }

    @Test func anEmptyOverrideStaysHome() {
        #expect(ZeusPathReadout.title(override: "", note: "") == "Home")
        #expect(ZeusPathReadout.title(override: "", note: "lid") == "Home lid")
        #expect(ZeusPaths.supportReadout(override: "", note: " \t\n\r\u{00A0}") == "Home")
        #expect(ZeusPathReadout.title(override: " ", note: "") == "Moved")
        #expect(ZeusPathReadout.title(override: "\u{00A0}", note: "") == "Moved")
        #expect(ZeusPathReadout.title(override: "\t\n\r", note: "") == "Moved")
    }

    @Test func aPresentOverrideSpeaksMoved() {
        #expect(ZeusPathReadout.title(override: "/opt/zeus", note: "") == "Moved")
        #expect(ZeusPathReadout.title(override: "\u{200B}", note: "") == "Moved")
        #expect(ZeusPathReadout.title(override: "\u{000B}", note: "") == "Moved")
        #expect(ZeusPathReadout.title(override: "\u{3000}", note: "") == "Moved")
        #expect(ZeusPaths.supportReadout(override: "x", note: "lid") == "Moved lid")
        let line = ZeusPaths.supportReadout(override: "/tmp/secret-vault", note: "\u{200B}")
        #expect(line == "Moved \u{200B}")
        #expect(!line.contains("secret"))
    }

    @Test func aNoteKeepsTheThreeScalars() {
        #expect(ZeusPathReadout.title(override: nil, note: "\u{200B}") == "Home \u{200B}")
        #expect(ZeusPathReadout.title(override: nil, note: " \u{200B} ") == "Home \u{200B}")
        #expect(ZeusPathReadout.title(override: "", note: "\u{000B}") == "Home \u{000B}")
        #expect(ZeusPathReadout.title(override: "", note: "\u{3000}") == "Home \u{3000}")
        #expect(ZeusPathReadout.title(override: "x", note: "\n\u{200B}\r") == "Moved \u{200B}")
        #expect(ZeusPathReadout.title(override: "x", note: "\u{00A0}\u{3000}\u{00A0}") == "Moved \u{3000}")
        #expect(ZeusPaths.supportReadout(override: nil, note: "\t\u{200B}\n") == "Home \u{200B}")
        #expect(ZeusPaths.supportReadout(override: "x", note: "\u{3000}lid") == "Moved \u{3000}lid")
    }
}
