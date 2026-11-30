import Testing
@testable import ZeusCore

@Suite("Dictation wing readout")
struct DictationWingReadoutTests {
    private let longPartial = "this is a long dictation that will not fit on the closed notch wing"

    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(DictationWingReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(DictationWingReadout.blankScalars.count == 5)
        #expect(DictationWingReadout.blankScalars.contains(" "))
        #expect(DictationWingReadout.blankScalars.contains("\t"))
        #expect(DictationWingReadout.blankScalars.contains("\n"))
        #expect(DictationWingReadout.blankScalars.contains("\r"))
        #expect(DictationWingReadout.blankScalars.contains("\u{00A0}"))
        #expect(!DictationWingReadout.blankScalars.contains("\u{200B}"))
        #expect(!DictationWingReadout.blankScalars.contains("\u{000B}"))
        #expect(!DictationWingReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(DictationWingReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(DictationWingReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(DictationWingReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(DictationWingReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(DictationWingReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(DictationWingReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(DictationWingReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(DictationWingReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(DictationWingReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(DictationWingReadout.trimmedNote("a\nb") == "a\nb")
        #expect(DictationWingReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(DictationWingReadout.trimmedNote("") == "")
        #expect(DictationWingReadout.trimmedNote(" lid ") == "lid")
        #expect(DictationWingReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func aQuietWingStaysQuietAndThePartialIsNotRead() {
        #expect(DictationWingReadout.title(listening: false, partial: "Secret Buds", note: "Secret Buds") == "")
        #expect(DictationWingReadout.title(listening: false, partial: "hello", note: "\u{200B}") == "")
        #expect(DictationWingReadout.title(listening: false, partial: "", note: "lid") == "")
        #expect(DictationWingText.wingReadout(listening: false, partial: "Secret Buds", note: "Secret Buds") == "")
        let wave = DictationWingReadout.title(listening: true, partial: "   ", note: "")
        #expect(wave == "Wave")
        #expect(!wave.contains("Secret"))
    }

    @Test func anEmptyPartialSpeaksWaveAndANoteKeepsTheThreeScalars() {
        #expect(DictationWingReadout.title(listening: true, partial: " \t\n\r\u{00A0}", note: " \t\n\r\u{00A0}") == "Wave")
        #expect(DictationWingReadout.title(listening: true, partial: "", note: " lid ") == "Wave lid")
        #expect(DictationWingReadout.title(listening: true, partial: " ", note: "\u{200B}") == "Wave \u{200B}")
        #expect(DictationWingReadout.title(listening: true, partial: "\n", note: " \u{200B} ") == "Wave \u{200B}")
        #expect(DictationWingText.wingReadout(listening: true, partial: "", note: "\t\u{200B}\n") == "Wave \u{200B}")
    }

    @Test func aFittingPartialSpeaksWords() {
        #expect(DictationWingReadout.title(listening: true, partial: "hello there", note: "") == "Words")
        #expect(DictationWingReadout.title(listening: true, partial: "hello there", note: "lid") == "Words lid")
        #expect(!DictationWingReadout.title(listening: true, partial: "Secret Buds", note: "").contains("Secret"))
        #expect(DictationWingReadout.title(listening: true, partial: "\u{200B}", note: "") == "Words")
        #expect(DictationWingReadout.title(listening: true, partial: "\u{000B}", note: "") == "Words")
        #expect(DictationWingReadout.title(listening: true, partial: "\u{3000}", note: "") == "Words")
        #expect(DictationWingReadout.title(listening: true, partial: "hello", note: "\u{000B}") == "Words \u{000B}")
        #expect(DictationWingReadout.title(listening: true, partial: "hello", note: "\n\u{200B}\r") == "Words \u{200B}")
        #expect(DictationWingText.wingReadout(listening: true, partial: "hello", note: "\u{000B}lid") == "Words \u{000B}lid")
    }

    @Test func aCutPartialSpeaksCut() {
        #expect(DictationWingReadout.title(listening: true, partial: longPartial, note: "") == "Cut")
        #expect(DictationWingReadout.title(listening: true, partial: longPartial, note: " \t\n\r\u{00A0}") == "Cut")
        #expect(!DictationWingReadout.title(listening: true, partial: longPartial, note: "").contains("dictation"))
        #expect(DictationWingReadout.title(listening: true, partial: longPartial, note: "\u{3000}") == "Cut \u{3000}")
        #expect(DictationWingReadout.title(listening: true, partial: longPartial, note: "\u{00A0}\u{3000}\u{00A0}") == "Cut \u{3000}")
        #expect(DictationWingText.wingReadout(listening: true, partial: longPartial, note: "\u{3000}lid") == "Cut \u{3000}lid")
    }
}
