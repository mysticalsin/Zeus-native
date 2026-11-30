import Testing
@testable import ZeusCore

@Suite("Shortcut chord readout")
struct ShortcutChordReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(ShortcutChordReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(ShortcutChordReadout.blankScalars.count == 5)
        #expect(ShortcutChordReadout.blankScalars.contains(" "))
        #expect(ShortcutChordReadout.blankScalars.contains("\t"))
        #expect(ShortcutChordReadout.blankScalars.contains("\n"))
        #expect(ShortcutChordReadout.blankScalars.contains("\r"))
        #expect(ShortcutChordReadout.blankScalars.contains("\u{00A0}"))
        #expect(!ShortcutChordReadout.blankScalars.contains("\u{200B}"))
        #expect(!ShortcutChordReadout.blankScalars.contains("\u{000B}"))
        #expect(!ShortcutChordReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(ShortcutChordReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(ShortcutChordReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(ShortcutChordReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(ShortcutChordReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(ShortcutChordReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(ShortcutChordReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(ShortcutChordReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(ShortcutChordReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(ShortcutChordReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(ShortcutChordReadout.trimmedNote("a\nb") == "a\nb")
        #expect(ShortcutChordReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(ShortcutChordReadout.trimmedNote("") == "")
        #expect(ShortcutChordReadout.trimmedNote(" hold ") == "hold")
        #expect(ShortcutChordReadout.trimmedNote("\u{00A0}hold\u{00A0}") == "hold")
    }

    @Test func aKeptChordStaysQuietAndTheNoteIsNotRead() {
        #expect(ShortcutChordReadout.title(keyCode: 49, modifiers: [.option], note: "secret") == "")
        #expect(ShortcutChordReadout.title(keyCode: nil, modifiers: [.option, .command], note: "\u{200B}") == "")
        #expect(ShortcutChordReadout.title(keyCode: nil, modifiers: [.function], note: "122") == "")
        #expect(Shortcut.optionCommand.chordReadout(note: "secret") == "")
        #expect(Shortcut.rightOption.chordReadout(note: "\u{000B}") == "")
        #expect(Shortcut.function.chordReadout(note: "fn") == "")
        let kept = ShortcutChordReadout.title(keyCode: 122, modifiers: [], note: "F1")
        #expect(kept == "")
        #expect(!kept.contains("122"))
        #expect(!kept.contains("F1"))
        #expect(Shortcut(keyCode: 122, modifiers: []).chordReadout(note: "122") == "")
    }

    @Test func aBareLetterSpeaksAndTheKeyCodeIsNotRead() {
        let spoken = ShortcutChordReadout.title(keyCode: 0, modifiers: [], note: "")
        #expect(spoken == "Letter")
        #expect(!spoken.contains("0"))
        #expect(ShortcutChordReadout.title(keyCode: 49, modifiers: [], note: " hold ") == "Letter hold")
        #expect(ShortcutChordReadout.title(keyCode: 0, modifiers: [], note: "\u{200B}") == "Letter \u{200B}")
        #expect(ShortcutChordReadout.title(keyCode: 8, modifiers: [], note: " \u{200B} ") == "Letter \u{200B}")
        #expect(ShortcutChordReadout.title(keyCode: 0, modifiers: [], note: "\u{00A0}\u{200B}\u{00A0}") == "Letter \u{200B}")
        #expect(ShortcutChordReadout.title(keyCode: 49, modifiers: [], note: "\n\u{3000}\r") == "Letter \u{3000}")
        let viaChord = Shortcut(keyCode: 0, modifiers: []).chordReadout(note: "\t\u{200B}\n")
        #expect(viaChord == "Letter \u{200B}")
        #expect(!viaChord.contains("0"))
        #expect(ShortcutChordReadout.title(keyCode: 0, modifiers: [.option], note: "secret") == "")
    }

    @Test func anEmptyChordSpeaksAndABlankNoteStaysOnTheWord() {
        #expect(ShortcutChordReadout.title(keyCode: nil, modifiers: [], note: "") == "Empty")
        #expect(ShortcutChordReadout.title(keyCode: nil, modifiers: [], note: " \t\n\r\u{00A0}") == "Empty")
        #expect(Shortcut(modifiers: []).chordReadout(note: " \t\n\r\u{00A0}") == "Empty")
        #expect(ShortcutChordReadout.title(keyCode: nil, modifiers: [], note: "\u{000B}") == "Empty \u{000B}")
        #expect(ShortcutChordReadout.title(keyCode: nil, modifiers: [], note: " \u{000B} ") == "Empty \u{000B}")
        #expect(ShortcutChordReadout.title(keyCode: nil, modifiers: [], note: "\u{3000}") == "Empty \u{3000}")
        #expect(Shortcut(modifiers: []).chordReadout(note: "\n\u{200B}\r") == "Empty \u{200B}")
        let empty = ShortcutChordReadout.title(keyCode: nil, modifiers: [], note: "pad")
        #expect(empty == "Empty pad")
        #expect(!empty.contains("0"))
    }
}
