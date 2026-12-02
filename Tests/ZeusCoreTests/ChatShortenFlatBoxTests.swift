import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the flat trim inside `ChatConversation.shorten`.
/// These tests name the blanks. Linux `CharacterSet.whitespaces` treats U+200B as blank.
@Suite("Chat shorten flat box")
struct ChatShortenFlatBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(ChatShortenFlatBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(ChatShortenFlatBox.blankScalars.count == 5)
        #expect(ChatShortenFlatBox.blankScalars.contains(" "))
        #expect(ChatShortenFlatBox.blankScalars.contains("\t"))
        #expect(ChatShortenFlatBox.blankScalars.contains("\n"))
        #expect(ChatShortenFlatBox.blankScalars.contains("\r"))
        #expect(ChatShortenFlatBox.blankScalars.contains("\u{00A0}"))
        #expect(!ChatShortenFlatBox.blankScalars.contains("\u{200B}"))
        #expect(!ChatShortenFlatBox.blankScalars.contains("\u{000B}"))
        #expect(!ChatShortenFlatBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedFlat() {
        #expect(ChatShortenFlatBox.trimmedFlat("\u{200B}") == "\u{200B}")
        #expect(ChatShortenFlatBox.trimmedFlat(" \u{200B} ") == "\u{200B}")
        #expect(ChatShortenFlatBox.trimmedFlat("\t\u{200B}\n") == "\u{200B}")
        #expect(ChatShortenFlatBox.trimmedFlat("\u{200B}hello") == "\u{200B}hello")
        #expect(ChatShortenFlatBox.trimmedFlat("hello\u{200B}") == "hello\u{200B}")
        #expect(ChatShortenFlatBox.trimmedFlat("he\u{200B}llo") == "he\u{200B}llo")
        #expect(ChatShortenFlatBox.trimmedFlat(" \t\n\r\u{00A0}") == "")
        #expect(ChatShortenFlatBox.trimmedFlat("") == "")
        #expect(ChatShortenFlatBox.trimmedFlat("\u{000B}hello") == "\u{000B}hello")
        #expect(ChatShortenFlatBox.trimmedFlat("\u{3000}hello") == "\u{3000}hello")
        #expect(ChatShortenFlatBox.trimmedFlat(" \thello\r\n") == "hello")
        #expect(ChatShortenFlatBox.trimmedFlat("\u{00A0}hello\u{00A0}") == "hello")
        #expect(ChatShortenFlatBox.trimmedFlat("hello") == "hello")
        #expect(ChatShortenFlatBox.trimmedFlat("\n") == "")
        #expect(ChatShortenFlatBox.trimmedFlat("\r") == "")
        #expect(ChatShortenFlatBox.trimmedFlat("\n\u{200B}\r") == "\u{200B}")
        #expect(ChatShortenFlatBox.trimmedFlat("\u{3000}") == "\u{3000}")
        #expect(ChatShortenFlatBox.trimmedFlat("\u{000B}") == "\u{000B}")
    }

    @Test func aZeroWidthSpaceStaysOnTheShortenedFlat() {
        let marked = "hello\u{200B} " + String(repeating: "x", count: 80)
        let chat = ChatConversation(messages: [ChatMessage(role: .user, text: "\u{200B}")])
        #expect(ChatConversation.shorten("\u{200B}", to: 80) == "\u{200B}")
        #expect(ChatConversation.shorten(" \u{200B} ", to: 80) == "\u{200B}")
        #expect(ChatConversation.shorten("\t\u{200B}\n", to: 80) == "\u{200B}")
        #expect(ChatConversation.shorten("\u{3000}hello", to: 80) == "\u{3000}hello")
        #expect(ChatConversation.shorten("\u{000B}hello", to: 80) == "hello")
        #expect(ChatConversation.shorten(" \thello\r\n", to: 80) == "hello")
        #expect(ChatConversation.shorten("\u{00A0}hello\u{00A0}", to: 80) == "hello")
        #expect(ChatConversation.shorten("he\u{200B}llo", to: 80) == "he\u{200B}llo")
        #expect(ChatConversation.shorten(" \t\n\r\u{00A0}", to: 80) == "")
        #expect(ChatConversation.shorten("\n", to: 80) == "")
        #expect(ChatConversation.shorten("\r", to: 80) == "")
        #expect(chat.preview == "\u{200B}")
        #expect(ChatConversation(messages: [ChatMessage(role: .user, text: "\u{200B}")]).displayTitle == "\u{200B}")
        #expect(ChatConversation(title: "\u{200B}Picnic").displayTitle == "\u{200B}Picnic")
        #expect(ChatConversation.shorten(marked, to: 80) == "hello\u{200B}…")
        #expect(ChatConversation.shorten(
            "What is the weather like in Paris this weekend for a picnic with friends?",
            to: 48
        ) == "What is the weather like in Paris this weekend…")
    }
}
