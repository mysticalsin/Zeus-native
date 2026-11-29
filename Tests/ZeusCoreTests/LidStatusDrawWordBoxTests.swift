import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the page-word trim inside `LidStatusAsk.cardWord`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Lid status word box")
struct LidStatusDrawWordBoxTests {
    private func cards(_ plan: LidStatusDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(LidStatusDrawWordBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(LidStatusDrawWordBox.blankScalars.count == 5)
        #expect(LidStatusDrawWordBox.blankScalars.contains(" "))
        #expect(LidStatusDrawWordBox.blankScalars.contains("\t"))
        #expect(LidStatusDrawWordBox.blankScalars.contains("\n"))
        #expect(LidStatusDrawWordBox.blankScalars.contains("\r"))
        #expect(LidStatusDrawWordBox.blankScalars.contains("\u{00A0}"))
        #expect(!LidStatusDrawWordBox.blankScalars.contains("\u{200B}"))
        #expect(!LidStatusDrawWordBox.blankScalars.contains("\u{000B}"))
        #expect(!LidStatusDrawWordBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedWord() {
        #expect(LidStatusDrawWordBox.trimmedWord("\u{200B}") == "\u{200B}")
        #expect(LidStatusDrawWordBox.trimmedWord(" \u{200B} ") == "\u{200B}")
        #expect(LidStatusDrawWordBox.trimmedWord("\t\u{200B}\n") == "\u{200B}")
        #expect(LidStatusDrawWordBox.trimmedWord("\u{200B}Off") == "\u{200B}Off")
        #expect(LidStatusDrawWordBox.trimmedWord("Off\u{200B}") == "Off\u{200B}")
        #expect(LidStatusDrawWordBox.trimmedWord("O\u{200B}ff") == "O\u{200B}ff")
        #expect(LidStatusDrawWordBox.trimmedWord(" \t\n\r\u{00A0}") == "")
        #expect(LidStatusDrawWordBox.trimmedWord("") == "")
        #expect(LidStatusDrawWordBox.trimmedWord("\u{000B}Off") == "\u{000B}Off")
        #expect(LidStatusDrawWordBox.trimmedWord("\u{3000}Off") == "\u{3000}Off")
        #expect(LidStatusDrawWordBox.trimmedWord(" \tOff\r\n") == "Off")
        #expect(LidStatusDrawWordBox.trimmedWord("\u{00A0}Off\u{00A0}") == "Off")
        #expect(LidStatusDrawWordBox.trimmedWord("Off") == "Off")
        #expect(LidStatusDrawWordBox.trimmedWord("\n") == "")
        #expect(LidStatusDrawWordBox.trimmedWord("\r") == "")
        #expect(LidStatusDrawWordBox.trimmedWord("\n\u{200B}\r") == "\u{200B}")
        #expect(LidStatusDrawWordBox.trimmedWord("\n\u{200B}\n") == "\u{200B}")
        #expect(LidStatusDrawWordBox.trimmedWord("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
    }

    @Test func aZeroWidthSpaceStaysOnALidPageWord() {
        #expect(LidStatusAsk.cardWord("\u{200B}") == "\u{200B}")
        #expect(LidStatusAsk.cardWord(" \u{200B} ") == "\u{200B}")
        #expect(LidStatusAsk.cardWord("\t\u{200B}\n") == "\u{200B}")
        #expect(LidStatusAsk.cardWord("\u{200B}Off") == "\u{200B}Off")
        #expect(LidStatusAsk.cardWord("Off\u{200B}") == "Off\u{200B}")
        #expect(LidStatusAsk.cardWord("\u{000B}Off") == "\u{000B}Off")
        #expect(LidStatusAsk.cardWord("\u{3000}Off") == "\u{3000}Off")
        #expect(LidStatusAsk.cardWord("\n") == nil)
        #expect(LidStatusAsk.cardWord(" \t\n\r\u{00A0}") == nil)
        #expect(LidStatusAsk.cardWord("") == nil)
        #expect(LidStatusAsk.cardWord(" Off ") == "Off")
        #expect(LidStatusAsk.cardWord("\u{00A0}Off\u{00A0}") == "Off")
        #expect(LidStatusAsk.line(word: "\u{200B}Off") == "I can't read the lid.")
        #expect(LidStatusAsk.line(word: "\u{000B}Off") == "I can't read the lid.")
        #expect(LidStatusAsk.line(word: "\u{3000}Off") == "I can't read the lid.")
        #expect(LidStatusAsk.line(word: " Off ") == "Lid-closed mode is off.")
        #expect(LidStatusAsk.line(word: "\u{00A0}Off\u{00A0}") == "Lid-closed mode is off.")
        #expect(LidStatusAsk.line(word: " ") == "I can't read the lid.")
        #expect(LidStatusAsk.line(word: "\u{200B}") == "I can't read the lid.")
        let kept = LidStatusDraw.plan(word: "\u{200B}Off")
        #expect(kept.name == "")
        #expect(cards(kept) == ["Lid", "Can't"])
        let vertical = LidStatusDraw.plan(word: "\u{000B}Open")
        #expect(vertical.name == "")
        #expect(cards(vertical) == ["Lid", "Can't"])
        let ideographic = LidStatusDraw.plan(word: "\u{3000}Open")
        #expect(ideographic.name == "")
        #expect(cards(ideographic) == ["Lid", "Can't"])
        let plain = LidStatusDraw.plan(word: " Open ")
        #expect(plain.name == "Open")
        #expect(cards(plain) == ["Lid", "Open"])
    }
}
