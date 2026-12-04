import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the cut trim inside `ChatConversation.shorten`.
/// These tests name the blanks. Linux `CharacterSet.whitespaces` treats U+200B as blank.
@Suite("Chat shorten base box")
struct ChatShortenBaseBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(ChatShortenBaseBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(ChatShortenBaseBox.blankScalars.count == 5)
        #expect(ChatShortenBaseBox.blankScalars.contains(" "))
        #expect(ChatShortenBaseBox.blankScalars.contains("\t"))
        #expect(ChatShortenBaseBox.blankScalars.contains("\n"))
        #expect(ChatShortenBaseBox.blankScalars.contains("\r"))
        #expect(ChatShortenBaseBox.blankScalars.contains("\u{00A0}"))
        #expect(!ChatShortenBaseBox.blankScalars.contains("\u{200B}"))
        #expect(!ChatShortenBaseBox.blankScalars.contains("\u{000B}"))
        #expect(!ChatShortenBaseBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedBase() {
        #expect(ChatShortenBaseBox.trimmedBase("\u{200B}") == "\u{200B}")
        #expect(ChatShortenBaseBox.trimmedBase(" \u{200B} ") == "\u{200B}")
        #expect(ChatShortenBaseBox.trimmedBase("\t\u{200B}\n") == "\u{200B}")
        #expect(ChatShortenBaseBox.trimmedBase("\u{200B}hello") == "\u{200B}hello")
        #expect(ChatShortenBaseBox.trimmedBase("hello\u{200B}") == "hello\u{200B}")
        #expect(ChatShortenBaseBox.trimmedBase("he\u{200B}llo") == "he\u{200B}llo")
        #expect(ChatShortenBaseBox.trimmedBase(" \t\n\r\u{00A0}") == "")
        #expect(ChatShortenBaseBox.trimmedBase("") == "")
        #expect(ChatShortenBaseBox.trimmedBase("\u{000B}hello") == "\u{000B}hello")
        #expect(ChatShortenBaseBox.trimmedBase("\u{3000}hello") == "\u{3000}hello")
        #expect(ChatShortenBaseBox.trimmedBase(" \thello\r\n") == "hello")
        #expect(ChatShortenBaseBox.trimmedBase("\u{00A0}hello\u{00A0}") == "hello")
        #expect(ChatShortenBaseBox.trimmedBase("hello") == "hello")
        #expect(ChatShortenBaseBox.trimmedBase("\n") == "")
        #expect(ChatShortenBaseBox.trimmedBase("\r") == "")
        #expect(ChatShortenBaseBox.trimmedBase("\n\u{200B}\r") == "\u{200B}")
        #expect(ChatShortenBaseBox.trimmedBase("\u{3000}") == "\u{3000}")
        #expect(ChatShortenBaseBox.trimmedBase("\u{000B}") == "\u{000B}")
    }

    @Test func aZeroWidthSpaceStaysOnTheShortenedCut() {
        let marked = "hello\u{200B} " + String(repeating: "x", count: 80)
        let wide = "hello\u{3000} " + String(repeating: "x", count: 80)
        let tabbed = "hello\t " + String(repeating: "x", count: 80)
        let nobreak = "hello\u{00A0} " + String(repeating: "x", count: 80)
        let chat = ChatConversation(messages: [ChatMessage(role: .user, text: marked)])
        #expect(ChatConversation.shorten(marked, to: 80) == "hello\u{200B}…")
        #expect(chat.preview == "hello\u{200B}…")
        #expect(ChatConversation.shorten(wide, to: 80) == "hello\u{3000}…")
        #expect(ChatConversation.shorten(tabbed, to: 80) == "hello…")
        #expect(ChatConversation.shorten(nobreak, to: 80) == "hello…")
        #expect(ChatConversation.shorten("\u{200B}", to: 80) == "\u{200B}")
        #expect(ChatConversation.shorten(" \u{200B} ", to: 80) == "\u{200B}")
        #expect(ChatConversation.shorten("\u{3000}hello", to: 80) == "\u{3000}hello")
        #expect(ChatConversation.shorten(" \thello\r\n", to: 80) == "hello")
        #expect(ChatConversation(title: "\u{200B}Picnic").displayTitle == "\u{200B}Picnic")
        #expect(ChatConversation.shorten(
            "What is the weather like in Paris this weekend for a picnic with friends?",
            to: 48
        ) == "What is the weather like in Paris this weekend…")
    }
}
