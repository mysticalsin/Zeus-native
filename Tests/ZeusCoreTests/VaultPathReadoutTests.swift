import Testing
@testable import ZeusCore

@Suite("Vault path readout")
struct VaultPathReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(VaultPathReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(VaultPathReadout.blankScalars.count == 5)
        #expect(VaultPathReadout.blankScalars.contains(" "))
        #expect(VaultPathReadout.blankScalars.contains("\t"))
        #expect(VaultPathReadout.blankScalars.contains("\n"))
        #expect(VaultPathReadout.blankScalars.contains("\r"))
        #expect(VaultPathReadout.blankScalars.contains("\u{00A0}"))
        #expect(!VaultPathReadout.blankScalars.contains("\u{200B}"))
        #expect(!VaultPathReadout.blankScalars.contains("\u{000B}"))
        #expect(!VaultPathReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(VaultPathReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(VaultPathReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(VaultPathReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(VaultPathReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(VaultPathReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(VaultPathReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(VaultPathReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(VaultPathReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(VaultPathReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(VaultPathReadout.trimmedNote("a\nb") == "a\nb")
        #expect(VaultPathReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(VaultPathReadout.trimmedNote("") == "")
        #expect(VaultPathReadout.trimmedNote(" lid ") == "lid")
        #expect(VaultPathReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func aNonFileStaysQuietAndTheVaultPathIsNotRead() {
        #expect(VaultPathReadout.title(admitted: true, fileURL: false, note: "Secret Vault") == "")
        #expect(VaultPathReadout.title(admitted: false, fileURL: false, note: "\u{200B}") == "")
        #expect(VaultPathBoundary.pathReadout(admitted: false, fileURL: false, note: "Secret Vault") == "")
        let spoken = VaultPathBoundary.pathReadout(admitted: true, fileURL: false, note: "Secret Vault")
        #expect(spoken.isEmpty)
        #expect(!spoken.contains("Secret"))
        #expect(!spoken.contains("Vault"))
    }

    @Test func anAdmittedFileSpeaksInside() {
        #expect(VaultPathReadout.title(admitted: true, fileURL: true, note: " \t\n\r\u{00A0}") == "Inside")
        #expect(VaultPathReadout.title(admitted: true, fileURL: true, note: " lid ") == "Inside lid")
        #expect(VaultPathReadout.title(admitted: true, fileURL: true, note: "\u{200B}") == "Inside \u{200B}")
        #expect(VaultPathReadout.title(admitted: true, fileURL: true, note: " \u{200B} ") == "Inside \u{200B}")
        #expect(VaultPathReadout.title(admitted: true, fileURL: true, note: "\t\u{200B}\n") == "Inside \u{200B}")
        #expect(VaultPathBoundary.pathReadout(admitted: true, fileURL: true, note: "\t\u{200B}\n") == "Inside \u{200B}")
        let spoken = VaultPathBoundary.pathReadout(admitted: true, fileURL: true, note: "")
        #expect(spoken == "Inside")
        #expect(!spoken.contains("Secret"))
        #expect(!spoken.contains("/"))
    }

    @Test func aTurnedAwayFileSpeaksOutside() {
        #expect(VaultPathReadout.title(admitted: false, fileURL: true, note: "") == "Outside")
        #expect(VaultPathReadout.title(admitted: false, fileURL: true, note: " \t\n\r\u{00A0}") == "Outside")
        #expect(VaultPathReadout.title(admitted: false, fileURL: true, note: "\u{3000}") == "Outside \u{3000}")
        #expect(VaultPathReadout.title(admitted: false, fileURL: true, note: "\u{00A0}\u{3000}\u{00A0}") == "Outside \u{3000}")
        #expect(VaultPathReadout.title(admitted: false, fileURL: true, note: "\u{000B}") == "Outside \u{000B}")
        #expect(VaultPathBoundary.pathReadout(admitted: false, fileURL: true, note: "\u{000B}lid") == "Outside \u{000B}lid")
        #expect(VaultPathBoundary.pathReadout(admitted: false, fileURL: true, note: "\u{3000}lid") == "Outside \u{3000}lid")
        let spoken = VaultPathBoundary.pathReadout(admitted: false, fileURL: true, note: "")
        #expect(spoken == "Outside")
        #expect(!spoken.contains("Secret"))
        #expect(!spoken.contains("/"))
    }
}
