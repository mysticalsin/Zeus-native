import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the caption trim in `PolyglotTextFilter.isPhantom`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Polyglot phantom box")
struct PolyglotPhantomBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(PolyglotPhantomBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(PolyglotPhantomBox.blankScalars.count == 5)
        #expect(PolyglotPhantomBox.blankScalars.contains(" "))
        #expect(PolyglotPhantomBox.blankScalars.contains("\t"))
        #expect(PolyglotPhantomBox.blankScalars.contains("\n"))
        #expect(PolyglotPhantomBox.blankScalars.contains("\r"))
        #expect(PolyglotPhantomBox.blankScalars.contains("\u{00A0}"))
        #expect(!PolyglotPhantomBox.blankScalars.contains("\u{200B}"))
        #expect(!PolyglotPhantomBox.blankScalars.contains("\u{000B}"))
        #expect(!PolyglotPhantomBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedCaption() {
        #expect(PolyglotPhantomBox.trimmedPhantom("\u{200B}") == "\u{200B}")
        #expect(PolyglotPhantomBox.trimmedPhantom(" \u{200B} ") == "\u{200B}")
        #expect(PolyglotPhantomBox.trimmedPhantom("\t\u{200B}\n") == "\u{200B}")
        #expect(PolyglotPhantomBox.trimmedPhantom("\u{200B}Thanks") == "\u{200B}thanks")
        #expect(PolyglotPhantomBox.trimmedPhantom("Thanks\u{200B}") == "thanks\u{200B}")
        #expect(PolyglotPhantomBox.trimmedPhantom("Th\u{200B}anks") == "th\u{200B}anks")
        #expect(PolyglotPhantomBox.trimmedPhantom(" \t\n\r\u{00A0}") == "")
        #expect(PolyglotPhantomBox.trimmedPhantom("") == "")
        #expect(PolyglotPhantomBox.trimmedPhantom("\u{000B}Thanks") == "\u{000B}thanks")
        #expect(PolyglotPhantomBox.trimmedPhantom("\u{3000}Thanks") == "\u{3000}thanks")
        #expect(PolyglotPhantomBox.trimmedPhantom(" \tThanks!\r\n") == "thanks")
        #expect(PolyglotPhantomBox.trimmedPhantom("\u{00A0}you\u{00A0}") == "you")
        #expect(PolyglotPhantomBox.trimmedPhantom("...") == "")
        #expect(PolyglotPhantomBox.trimmedPhantom(".\u{200B}.") == "\u{200B}")
        #expect(PolyglotPhantomBox.trimmedPhantom("Thanks for watching!") == "thanks for watching")
        #expect(PolyglotPhantomBox.trimmedPhantom("\n") == "")
        #expect(PolyglotPhantomBox.trimmedPhantom("\r") == "")
        #expect(PolyglotPhantomBox.trimmedPhantom("\n\u{200B}\r") == "\u{200B}")
        #expect(PolyglotPhantomBox.trimmedPhantom("\u{3000}") == "\u{3000}")
        #expect(PolyglotPhantomBox.trimmedPhantom("\u{000B}") == "\u{000B}")
        #expect(PolyglotPhantomBox.trimmedPhantom("you") == "you")
    }

    @Test func aLeadingZeroWidthSpaceKeepsACaptionOffThePhantomList() {
        #expect(PolyglotTextFilter.isPhantom("\u{200B}thanks for watching") == false)
        #expect(PolyglotTextFilter.isPhantom(" \u{200B} ") == true)
        #expect(PolyglotTextFilter.isPhantom("\u{200B}") == true)
        #expect(PolyglotTextFilter.isPhantom("\u{200B}you") == false)
        #expect(PolyglotTextFilter.isPhantom("you\u{200B}") == false)
        #expect(PolyglotTextFilter.isPhantom("y\u{200B}ou") == false)
        #expect(PolyglotTextFilter.isPhantom("\u{3000}thanks for watching") == false)
        #expect(PolyglotTextFilter.isPhantom("\u{000B}you") == false)
        #expect(PolyglotTextFilter.isPhantom("\u{3000}") == true)
        #expect(PolyglotTextFilter.isPhantom("\u{000B}") == true)
        #expect(PolyglotTextFilter.isPhantom("\n\u{200B}\r") == true)
        #expect(PolyglotTextFilter.isPhantom("Thanks for watching!") == true)
        #expect(PolyglotTextFilter.isPhantom("thanks for watching\u{200B}") == true)
        #expect(PolyglotTextFilter.isPhantom(" \tthanks for watching!\r\n") == true)
        #expect(PolyglotTextFilter.isPhantom("\u{00A0}you\u{00A0}") == true)
        #expect(PolyglotTextFilter.isPhantom("...") == true)
        #expect(PolyglotTextFilter.isPhantom("") == true)
        #expect(PolyglotTextFilter.isPhantom("  ") == true)
        #expect(PolyglotTextFilter.isPhantom("you") == true)
        #expect(PolyglotTextFilter.isPhantom("Obrigado pela reunião.") == false)
        #expect(PolyglotTextFilter.isPhantom("Vamos começar.") == false)
        #expect(PolyglotTextFilter.isPhantom(" \t\n\r\u{00A0}") == true)
    }
}
