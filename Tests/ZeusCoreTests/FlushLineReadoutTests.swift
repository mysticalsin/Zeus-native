import Testing
@testable import ZeusCore

@Suite("Flush line readout")
struct FlushLineReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(FlushLineReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(FlushLineReadout.blankScalars.count == 5)
        #expect(FlushLineReadout.blankScalars.contains(" "))
        #expect(FlushLineReadout.blankScalars.contains("\t"))
        #expect(FlushLineReadout.blankScalars.contains("\n"))
        #expect(FlushLineReadout.blankScalars.contains("\r"))
        #expect(FlushLineReadout.blankScalars.contains("\u{00A0}"))
        #expect(!FlushLineReadout.blankScalars.contains("\u{200B}"))
        #expect(!FlushLineReadout.blankScalars.contains("\u{000B}"))
        #expect(!FlushLineReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(FlushLineReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(FlushLineReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(FlushLineReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(FlushLineReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(FlushLineReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(FlushLineReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(FlushLineReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(FlushLineReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(FlushLineReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(FlushLineReadout.trimmedNote("a\nb") == "a\nb")
        #expect(FlushLineReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(FlushLineReadout.trimmedNote("") == "")
        #expect(FlushLineReadout.trimmedNote(" lid ") == "lid")
        #expect(FlushLineReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func anUnarmedTurnStaysQuietAndTheDeviceNameIsNotRead() {
        #expect(FlushLineReadout.title(generation: 0, cancelled: true, textLanded: true, note: "Secret Buds") == "")
        #expect(FlushLineReadout.title(generation: 0, cancelled: false, textLanded: false, note: "\u{200B}") == "")
        #expect(FlushLineReadout.title(generation: 0, cancelled: false, textLanded: true, note: "Secret Buds") == "")
        #expect(STTFlushLines.flushReadout(generation: 0, cancelled: true, textLanded: true, note: "Secret Buds") == "")
        let aborted = FlushLineReadout.title(generation: 1, cancelled: true, textLanded: true, note: "")
        #expect(aborted == "Aborted")
        #expect(!aborted.contains("Secret"))
    }

    @Test func aCancelWinsAndANoteKeepsTheThreeScalars() {
        #expect(FlushLineReadout.title(generation: 3, cancelled: true, textLanded: true, note: " \t\n\r\u{00A0}") == "Aborted")
        #expect(FlushLineReadout.title(generation: 1, cancelled: true, textLanded: false, note: " lid ") == "Aborted lid")
        #expect(FlushLineReadout.title(generation: 1, cancelled: true, textLanded: true, note: "\u{200B}") == "Aborted \u{200B}")
        #expect(FlushLineReadout.title(generation: 2, cancelled: true, textLanded: false, note: " \u{200B} ") == "Aborted \u{200B}")
        #expect(STTFlushLines.flushReadout(generation: 1, cancelled: true, textLanded: true, note: "\t\u{200B}\n") == "Aborted \u{200B}")
    }

    @Test func landedTextSpeaksHeard() {
        #expect(FlushLineReadout.title(generation: 1, cancelled: false, textLanded: true, note: "") == "Heard")
        #expect(FlushLineReadout.title(generation: 4, cancelled: false, textLanded: true, note: "lid") == "Heard lid")
        #expect(FlushLineReadout.title(generation: 1, cancelled: false, textLanded: true, note: "\u{000B}") == "Heard \u{000B}")
        #expect(FlushLineReadout.title(generation: 1, cancelled: false, textLanded: true, note: "\n\u{200B}\r") == "Heard \u{200B}")
        #expect(STTFlushLines.flushReadout(generation: 1, cancelled: false, textLanded: true, note: "\u{000B}lid") == "Heard \u{000B}lid")
    }

    @Test func anEmptyTurnSpeaksNoText() {
        #expect(FlushLineReadout.title(generation: 1, cancelled: false, textLanded: false, note: "") == "No text")
        #expect(FlushLineReadout.title(generation: 1, cancelled: false, textLanded: false, note: " \t\n\r\u{00A0}") == "No text")
        #expect(FlushLineReadout.title(generation: 1, cancelled: false, textLanded: false, note: "\u{3000}") == "No text \u{3000}")
        #expect(FlushLineReadout.title(generation: 1, cancelled: false, textLanded: false, note: "\u{00A0}\u{3000}\u{00A0}") == "No text \u{3000}")
        #expect(STTFlushLines.flushReadout(generation: 1, cancelled: false, textLanded: false, note: "\u{3000}lid") == "No text \u{3000}lid")
    }
}
