import Testing
@testable import ZeusCore

@Suite("Chat hotkey readout")
struct ChatHotkeyReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(ChatHotkeyReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(ChatHotkeyReadout.blankScalars.count == 5)
        #expect(ChatHotkeyReadout.blankScalars.contains(" "))
        #expect(ChatHotkeyReadout.blankScalars.contains("\t"))
        #expect(ChatHotkeyReadout.blankScalars.contains("\n"))
        #expect(ChatHotkeyReadout.blankScalars.contains("\r"))
        #expect(ChatHotkeyReadout.blankScalars.contains("\u{00A0}"))
        #expect(!ChatHotkeyReadout.blankScalars.contains("\u{200B}"))
        #expect(!ChatHotkeyReadout.blankScalars.contains("\u{000B}"))
        #expect(!ChatHotkeyReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(ChatHotkeyReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(ChatHotkeyReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(ChatHotkeyReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(ChatHotkeyReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(ChatHotkeyReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(ChatHotkeyReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(ChatHotkeyReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(ChatHotkeyReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(ChatHotkeyReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(ChatHotkeyReadout.trimmedNote("a\nb") == "a\nb")
        #expect(ChatHotkeyReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(ChatHotkeyReadout.trimmedNote("") == "")
        #expect(ChatHotkeyReadout.trimmedNote(" lid ") == "lid")
        #expect(ChatHotkeyReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func offStaysOffAndABlankNoteAddsNothing() {
        #expect(ChatHotkeyReadout.title(choice: .off, note: "") == "Off")
        #expect(ChatHotkeyReadout.title(choice: .off, note: " \t\n\r\u{00A0}") == "Off")
        #expect(ChatHotkey.off.menuReadout() == "Off")
        #expect(ChatHotkey.off.menuReadout(note: " \t\n\r\u{00A0}") == "Off")
        #expect(!ChatHotkeyReadout.title(choice: .off, note: "").contains("49"))
    }

    @Test func aChordSpeaksItsMenuTitleAndKeepsTheThreeScalars() {
        #expect(ChatHotkeyReadout.title(choice: .controlOptionC, note: "") == "Control-Option-C")
        #expect(ChatHotkeyReadout.title(choice: .controlOptionC, note: " lid ") == "Control-Option-C lid")
        #expect(ChatHotkeyReadout.title(choice: .optionSpace, note: "\u{200B}") == "Option-Space \u{200B}")
        #expect(ChatHotkeyReadout.title(choice: .optionShiftSpace, note: " \u{200B} ") == "Option-Shift-Space \u{200B}")
        #expect(ChatHotkeyReadout.title(choice: .commandShiftSpace, note: "\u{000B}") == "Command-Shift-Space \u{000B}")
        #expect(ChatHotkeyReadout.title(choice: .controlOptionSpace, note: "\u{3000}") == "Control-Option-Space \u{3000}")
        #expect(ChatHotkeyReadout.title(choice: .controlOptionC, note: "\n\u{200B}\r") == "Control-Option-C \u{200B}")
        #expect(ChatHotkeyReadout.title(choice: .optionSpace, note: "\u{00A0}\u{3000}\u{00A0}") == "Option-Space \u{3000}")
        #expect(ChatHotkey.controlOptionC.menuReadout(note: "\t\u{200B}\n") == "Control-Option-C \u{200B}")
        #expect(ChatHotkey.optionSpace.menuReadout(note: "\u{000B}lid") == "Option-Space \u{000B}lid")
        #expect(!ChatHotkeyReadout.title(choice: .controlOptionC, note: "Secret Buds").contains("49"))
    }
}
