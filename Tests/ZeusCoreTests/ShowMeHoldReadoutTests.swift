import Testing
@testable import ZeusCore

@Suite("Show me hold readout")
struct ShowMeHoldReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(ShowMeHoldReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(ShowMeHoldReadout.blankScalars.count == 5)
        #expect(ShowMeHoldReadout.blankScalars.contains(" "))
        #expect(ShowMeHoldReadout.blankScalars.contains("\t"))
        #expect(ShowMeHoldReadout.blankScalars.contains("\n"))
        #expect(ShowMeHoldReadout.blankScalars.contains("\r"))
        #expect(ShowMeHoldReadout.blankScalars.contains("\u{00A0}"))
        #expect(!ShowMeHoldReadout.blankScalars.contains("\u{200B}"))
        #expect(!ShowMeHoldReadout.blankScalars.contains("\u{000B}"))
        #expect(!ShowMeHoldReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(ShowMeHoldReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(ShowMeHoldReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(ShowMeHoldReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(ShowMeHoldReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(ShowMeHoldReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(ShowMeHoldReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(ShowMeHoldReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(ShowMeHoldReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(ShowMeHoldReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(ShowMeHoldReadout.trimmedNote("a\nb") == "a\nb")
        #expect(ShowMeHoldReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(ShowMeHoldReadout.trimmedNote("") == "")
        #expect(ShowMeHoldReadout.trimmedNote(" lane ") == "lane")
        #expect(ShowMeHoldReadout.trimmedNote("\u{00A0}lane\u{00A0}") == "lane")
    }

    @Test func aReleaseAndTheWrongKeyStayQuiet() {
        #expect(ShowMeHoldReadout.title(modifiers: [], keyCode: ShowMeKey.keyCode, pressedMouseButtons: 0, note: "59") == "")
        #expect(ShowMeHoldReadout.title(modifiers: .shift, keyCode: 56, pressedMouseButtons: 0, note: "350") == "")
        #expect(ShowMeHoldReadout.title(modifiers: .control, keyCode: 62, pressedMouseButtons: 0, note: "lane") == "")
        #expect(ShowMeHoldReadout.title(modifiers: .command, keyCode: 55, pressedMouseButtons: 0, note: "\u{200B}") == "")
        let quiet = ShowMeKey.holdReadout(modifiers: [], keyCode: ShowMeKey.keyCode, pressedMouseButtons: 0, note: "59")
        #expect(quiet.isEmpty)
        #expect(!quiet.contains("59"))
        #expect(!quiet.contains("350"))
        #expect(!quiet.contains("left Control"))
    }

    @Test func leftControlAloneSpeaksShowMeAndDropsTheKeyCode() {
        #expect(ShowMeHoldReadout.title(modifiers: .control, keyCode: ShowMeKey.keyCode, pressedMouseButtons: 0, note: " \t\n\r\u{00A0}") == "Show me")
        #expect(ShowMeHoldReadout.title(modifiers: .control, keyCode: ShowMeKey.keyCode, pressedMouseButtons: 0, note: " lane ") == "Show me lane")
        #expect(ShowMeHoldReadout.title(modifiers: .control, keyCode: ShowMeKey.keyCode, pressedMouseButtons: 0, note: "\u{200B}") == "Show me \u{200B}")
        #expect(ShowMeHoldReadout.title(modifiers: .control, keyCode: ShowMeKey.keyCode, pressedMouseButtons: 0, note: " \u{200B} ") == "Show me \u{200B}")
        #expect(ShowMeKey.holdReadout(modifiers: .control, keyCode: ShowMeKey.keyCode, pressedMouseButtons: 0, note: "\t\u{200B}\n") == "Show me \u{200B}")
        let spoken = ShowMeKey.holdReadout(modifiers: .control, keyCode: ShowMeKey.keyCode, pressedMouseButtons: 0, note: "")
        #expect(spoken == "Show me")
        #expect(!spoken.contains("59"))
        #expect(!spoken.contains("350"))
        #expect(!spoken.contains("left Control"))
        #expect(ShowMeKey.holdReadout(modifiers: .control, keyCode: ShowMeKey.keyCode, pressedMouseButtons: 0) == "Show me")
    }

    @Test func aMouseButtonAndAChordStayNamed() {
        #expect(ShowMeHoldReadout.title(modifiers: .control, keyCode: ShowMeKey.keyCode, pressedMouseButtons: 1, note: "") == "Button")
        let button = ShowMeKey.holdReadout(modifiers: .control, keyCode: ShowMeKey.keyCode, pressedMouseButtons: 2, note: "")
        #expect(button == "Button")
        #expect(!button.contains("59"))
        #expect(!button.contains("350"))
        let chord = ShowMeKey.holdReadout(modifiers: [.control, .option], keyCode: ShowMeKey.keyCode, pressedMouseButtons: 0, note: "")
        #expect(chord == "Chord")
        #expect(!chord.contains("59"))
        #expect(!chord.contains("350"))
        #expect(ShowMeHoldReadout.title(modifiers: .control, keyCode: ShowMeKey.keyCode, pressedMouseButtons: 1, note: "\u{000B}") == "Button \u{000B}")
        #expect(ShowMeHoldReadout.title(modifiers: [.control, .option], keyCode: ShowMeKey.keyCode, pressedMouseButtons: 0, note: "\n\u{200B}\r") == "Chord \u{200B}")
        #expect(ShowMeKey.holdReadout(modifiers: [.control, .shift], keyCode: ShowMeKey.keyCode, pressedMouseButtons: 1, note: "\u{000B}lane") == "Chord \u{000B}lane")
        #expect(ShowMeHoldReadout.title(modifiers: [.control, .command], keyCode: ShowMeKey.keyCode, pressedMouseButtons: 0, note: "\u{3000}") == "Chord \u{3000}")
        #expect(ShowMeHoldReadout.title(modifiers: .control, keyCode: ShowMeKey.keyCode, pressedMouseButtons: 1, note: "\u{00A0}\u{3000}\u{00A0}") == "Button \u{3000}")
        #expect(ShowMeKey.holdReadout(modifiers: [], keyCode: 62, pressedMouseButtons: 0, note: "350") == "")
    }
}
