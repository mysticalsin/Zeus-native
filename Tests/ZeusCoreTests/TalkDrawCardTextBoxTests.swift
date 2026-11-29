import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the card-text trim inside `TalkDrawParser`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Talk draw card text box")
struct TalkDrawCardTextBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(TalkDrawCardTextBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(TalkDrawCardTextBox.blankScalars.count == 5)
        #expect(TalkDrawCardTextBox.blankScalars.contains(" "))
        #expect(TalkDrawCardTextBox.blankScalars.contains("\t"))
        #expect(TalkDrawCardTextBox.blankScalars.contains("\n"))
        #expect(TalkDrawCardTextBox.blankScalars.contains("\r"))
        #expect(TalkDrawCardTextBox.blankScalars.contains("\u{00A0}"))
        #expect(!TalkDrawCardTextBox.blankScalars.contains("\u{200B}"))
        #expect(!TalkDrawCardTextBox.blankScalars.contains("\u{000B}"))
        #expect(!TalkDrawCardTextBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedCard() {
        #expect(TalkDrawCardTextBox.trimmedText("\u{200B}") == "\u{200B}")
        #expect(TalkDrawCardTextBox.trimmedText(" \u{200B} ") == "\u{200B}")
        #expect(TalkDrawCardTextBox.trimmedText("\t\u{200B}\n") == "\u{200B}")
        #expect(TalkDrawCardTextBox.trimmedText("\u{200B}Hi") == "\u{200B}Hi")
        #expect(TalkDrawCardTextBox.trimmedText("Hi\u{200B}") == "Hi\u{200B}")
        #expect(TalkDrawCardTextBox.trimmedText("H\u{200B}i") == "H\u{200B}i")
        #expect(TalkDrawCardTextBox.trimmedText(" \t\n\r\u{00A0}") == "")
        #expect(TalkDrawCardTextBox.trimmedText("") == "")
        #expect(TalkDrawCardTextBox.trimmedText("\u{000B}Hi") == "\u{000B}Hi")
        #expect(TalkDrawCardTextBox.trimmedText("\u{3000}Hi") == "\u{3000}Hi")
        #expect(TalkDrawCardTextBox.trimmedText(" \tHi\r\n") == "Hi")
        #expect(TalkDrawCardTextBox.trimmedText("\u{00A0}Hi\u{00A0}") == "Hi")
        #expect(TalkDrawCardTextBox.trimmedText("Hi") == "Hi")
        #expect(TalkDrawCardTextBox.trimmedText("\n") == "")
        #expect(TalkDrawCardTextBox.trimmedText("\r") == "")
        #expect(TalkDrawCardTextBox.trimmedText("\n\u{200B}\r") == "\u{200B}")
        #expect(TalkDrawCardTextBox.trimmedText("\n\u{200B}\n") == "\u{200B}")
        #expect(TalkDrawCardTextBox.trimmedText("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
    }

    @Test func aZeroWidthSpaceStaysOnTheParsedCard() {
        #expect(card("\u{200B}") == "\u{200B}")
        #expect(card(" \u{200B} ") == "\u{200B}")
        #expect(card("\n\u{200B}\n") == "\u{200B}")
        #expect(card("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(card("\u{3000}") == "\u{3000}")
        #expect(card("\t\u{200B}\n") == "\u{200B}")
        #expect(card("\u{200B}Hi") == "\u{200B}Hi")
        #expect(card("Hi\u{200B}") == "Hi\u{200B}")
        #expect(card("H\u{200B}i") == "H\u{200B}i")
        #expect(card("\u{3000}Hi") == "\u{3000}Hi")
        #expect(card("\u{000B}Hi") == "\u{000B}Hi")
        #expect(card(" \tHi\r\n") == "Hi")
        #expect(card("\u{00A0}Hi\u{00A0}") == "Hi")
        #expect(card("Hi") == "Hi")
        #expect(card("\n") == nil)
        #expect(card("\r") == nil)
        #expect(card("\u{00A0}") == nil)
        #expect(card(" \t\n\r\u{00A0}") == nil)
        #expect(card("") == nil)
        #expect(card("   ") == nil)
        #expect(card("\t") == nil)
        #expect(card("\tHi\t") == "Hi")
        let long = String(repeating: "x", count: 70)
        #expect(card(long) == String(repeating: "x", count: TalkDraw.maxTextCharacters))
    }

    private func card(_ text: String) -> String? {
        let body: [String: Any] = [
            "s": 1,
            "m": [["k": "card", "x": 1.0, "y": 2.0, "t": text, "at": 0]],
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: body),
              let json = String(data: data, encoding: .utf8),
              let draw = TalkDrawParser.parse(json),
              let mark = draw.marks.first,
              case .card(_, let stored) = mark.shape else { return nil }
        return stored
    }
}
