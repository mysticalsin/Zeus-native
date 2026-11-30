import Testing
@testable import ZeusCore

@Suite("Core version readout")
struct CoreVersionReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(CoreVersionReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(CoreVersionReadout.blankScalars.count == 5)
        #expect(CoreVersionReadout.blankScalars.contains(" "))
        #expect(CoreVersionReadout.blankScalars.contains("\t"))
        #expect(CoreVersionReadout.blankScalars.contains("\n"))
        #expect(CoreVersionReadout.blankScalars.contains("\r"))
        #expect(CoreVersionReadout.blankScalars.contains("\u{00A0}"))
        #expect(!CoreVersionReadout.blankScalars.contains("\u{200B}"))
        #expect(!CoreVersionReadout.blankScalars.contains("\u{000B}"))
        #expect(!CoreVersionReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(CoreVersionReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(CoreVersionReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(CoreVersionReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(CoreVersionReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(CoreVersionReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(CoreVersionReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(CoreVersionReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(CoreVersionReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(CoreVersionReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(CoreVersionReadout.trimmedNote("a\nb") == "a\nb")
        #expect(CoreVersionReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(CoreVersionReadout.trimmedNote("") == "")
        #expect(CoreVersionReadout.trimmedNote(" lid ") == "lid")
        #expect(CoreVersionReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func aMissingVersionStaysQuiet() {
        #expect(CoreVersionReadout.title(version: "", note: "Secret Buds") == "")
        #expect(CoreVersionReadout.title(version: "", note: "\u{200B}") == "")
        #expect(CoreVersionReadout.title(version: "", note: "\u{000B}lid") == "")
        #expect(!CoreVersionReadout.title(version: "", note: "Secret Buds").contains("Secret"))
    }

    @Test func theStoredVersionSpeaksAndANoteKeepsTheThreeScalars() {
        #expect(ZeusCoreVersion.string == "0.1.0")
        #expect(CoreVersionReadout.title(version: "0.1.0", note: "") == "Core 0.1.0")
        #expect(CoreVersionReadout.title(version: "0.1.0", note: " \t\n\r\u{00A0}") == "Core 0.1.0")
        #expect(CoreVersionReadout.title(version: "0.1.0", note: " lid ") == "Core 0.1.0 lid")
        #expect(CoreVersionReadout.title(version: "0.1.0", note: "\u{200B}") == "Core 0.1.0 \u{200B}")
        #expect(CoreVersionReadout.title(version: "0.1.0", note: " \u{200B} ") == "Core 0.1.0 \u{200B}")
        #expect(CoreVersionReadout.title(version: "0.1.0", note: "\t\u{200B}\n") == "Core 0.1.0 \u{200B}")
        #expect(CoreVersionReadout.title(version: "0.1.0", note: "\u{000B}") == "Core 0.1.0 \u{000B}")
        #expect(CoreVersionReadout.title(version: "0.1.0", note: "\u{3000}") == "Core 0.1.0 \u{3000}")
        #expect(CoreVersionReadout.title(version: "0.1.0", note: "\n\u{200B}\r") == "Core 0.1.0 \u{200B}")
        #expect(CoreVersionReadout.title(version: "0.1.0", note: "\u{00A0}\u{3000}\u{00A0}") == "Core 0.1.0 \u{3000}")
        #expect(ZeusCoreVersion.readout() == "Core 0.1.0")
        #expect(ZeusCoreVersion.readout(note: "\t\u{200B}\n") == "Core 0.1.0 \u{200B}")
        #expect(ZeusCoreVersion.readout(note: "\u{000B}lid") == "Core 0.1.0 \u{000B}lid")
        #expect(ZeusCoreVersion.readout(note: "\u{3000}lid") == "Core 0.1.0 \u{3000}lid")
        #expect(!ZeusCoreVersion.readout().contains("Secret"))
    }
}
