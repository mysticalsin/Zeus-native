import Testing
@testable import ZeusCore

@Suite("Mic confirm readout")
struct MicConfirmReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(MicConfirmReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(MicConfirmReadout.blankScalars.count == 5)
        #expect(MicConfirmReadout.blankScalars.contains(" "))
        #expect(MicConfirmReadout.blankScalars.contains("\t"))
        #expect(MicConfirmReadout.blankScalars.contains("\n"))
        #expect(MicConfirmReadout.blankScalars.contains("\r"))
        #expect(MicConfirmReadout.blankScalars.contains("\u{00A0}"))
        #expect(!MicConfirmReadout.blankScalars.contains("\u{200B}"))
        #expect(!MicConfirmReadout.blankScalars.contains("\u{000B}"))
        #expect(!MicConfirmReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(MicConfirmReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(MicConfirmReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(MicConfirmReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(MicConfirmReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(MicConfirmReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(MicConfirmReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(MicConfirmReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(MicConfirmReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(MicConfirmReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(MicConfirmReadout.trimmedNote("a\nb") == "a\nb")
        #expect(MicConfirmReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(MicConfirmReadout.trimmedNote("") == "")
        #expect(MicConfirmReadout.trimmedNote(" lid ") == "lid")
        #expect(MicConfirmReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func anotherWordStaysQuietAndTheAppNameIsNotRead() {
        #expect(MicConfirmReadout.title(word: .muted, note: "Secret App") == "")
        #expect(MicConfirmReadout.title(word: .live, note: "Secret App") == "")
        #expect(MicConfirmReadout.title(word: .noSwitch, note: "\u{200B}") == "")
        #expect(MicConfirmReadout.title(word: .unavailable, note: "Secret App") == "")
        #expect(MicConfirmReadout.title(word: .waiting, note: "Secret App") == "")
        #expect(SoundDesk.micConfirmReadout(word: .muted, note: "Secret App") == "")
        let quiet = SoundDesk.micConfirmReadout(word: .live, note: "Secret App")
        #expect(quiet.isEmpty)
        #expect(!quiet.contains("Secret"))
        #expect(!quiet.contains("App"))
        #expect(!quiet.contains("Not confirmed"))
    }

    @Test func anUnconfirmedMuteSpeaksAndANoteKeepsTheThreeScalars() {
        #expect(MicConfirmReadout.title(word: .unconfirmed, note: " \t\n\r\u{00A0}") == "Not confirmed")
        #expect(MicConfirmReadout.title(word: .unconfirmed, note: "") == "Not confirmed")
        #expect(MicConfirmReadout.title(word: .unconfirmed, note: " lid ") == "Not confirmed lid")
        #expect(MicConfirmReadout.title(word: .unconfirmed, note: "\u{200B}") == "Not confirmed \u{200B}")
        #expect(MicConfirmReadout.title(word: .unconfirmed, note: " \u{200B} ") == "Not confirmed \u{200B}")
        #expect(MicConfirmReadout.title(word: .unconfirmed, note: "\u{000B}") == "Not confirmed \u{000B}")
        #expect(MicConfirmReadout.title(word: .unconfirmed, note: "\n\u{200B}\r") == "Not confirmed \u{200B}")
        #expect(MicConfirmReadout.title(word: .unconfirmed, note: "\u{3000}") == "Not confirmed \u{3000}")
        #expect(MicConfirmReadout.title(word: .unconfirmed, note: "\u{00A0}\u{3000}\u{00A0}") == "Not confirmed \u{3000}")
        #expect(SoundDesk.micConfirmReadout(word: .unconfirmed, note: "\t\u{200B}\n") == "Not confirmed \u{200B}")
        let spoken = SoundDesk.micConfirmReadout(word: .unconfirmed, note: "")
        #expect(spoken == "Not confirmed")
        #expect(!spoken.contains("Secret"))
        #expect(!spoken.contains("App"))
    }
}
