import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the remainder trim inside `SentenceSplitter.flush`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Sentence flush box")
struct SentenceFlushBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(SentenceFlushBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(SentenceFlushBox.blankScalars.count == 5)
        #expect(SentenceFlushBox.blankScalars.contains(" "))
        #expect(SentenceFlushBox.blankScalars.contains("\t"))
        #expect(SentenceFlushBox.blankScalars.contains("\n"))
        #expect(SentenceFlushBox.blankScalars.contains("\r"))
        #expect(SentenceFlushBox.blankScalars.contains("\u{00A0}"))
        #expect(!SentenceFlushBox.blankScalars.contains("\u{200B}"))
        #expect(!SentenceFlushBox.blankScalars.contains("\u{000B}"))
        #expect(!SentenceFlushBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedRest() {
        #expect(SentenceFlushBox.trimmedRest("\u{200B}") == "\u{200B}")
        #expect(SentenceFlushBox.trimmedRest(" \u{200B} ") == "\u{200B}")
        #expect(SentenceFlushBox.trimmedRest("\t\u{200B}\n") == "\u{200B}")
        #expect(SentenceFlushBox.trimmedRest("\u{200B}Hi") == "\u{200B}Hi")
        #expect(SentenceFlushBox.trimmedRest("Hi\u{200B}") == "Hi\u{200B}")
        #expect(SentenceFlushBox.trimmedRest("H\u{200B}i") == "H\u{200B}i")
        #expect(SentenceFlushBox.trimmedRest(" \t\n\r\u{00A0}") == "")
        #expect(SentenceFlushBox.trimmedRest("") == "")
        #expect(SentenceFlushBox.trimmedRest("\u{000B}Hi") == "\u{000B}Hi")
        #expect(SentenceFlushBox.trimmedRest("\u{3000}Hi") == "\u{3000}Hi")
        #expect(SentenceFlushBox.trimmedRest("\u{3000}") == "\u{3000}")
        #expect(SentenceFlushBox.trimmedRest("\u{000B}") == "\u{000B}")
        #expect(SentenceFlushBox.trimmedRest(" \tHi\r\n") == "Hi")
        #expect(SentenceFlushBox.trimmedRest("\u{00A0}Hi\u{00A0}") == "Hi")
        #expect(SentenceFlushBox.trimmedRest("Hi") == "Hi")
        #expect(SentenceFlushBox.trimmedRest("\n") == "")
        #expect(SentenceFlushBox.trimmedRest("\r") == "")
        #expect(SentenceFlushBox.trimmedRest("\n\u{200B}\r") == "\u{200B}")
        #expect(SentenceFlushBox.trimmedRest("\n\u{200B}\n") == "\u{200B}")
        #expect(SentenceFlushBox.trimmedRest("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
    }

    @Test func aZeroWidthSpaceStaysWhenTheReplyFinishes() {
        #expect(flushed("\u{200B}") == "\u{200B}")
        #expect(flushed(" \u{200B} ") == "\u{200B}")
        #expect(flushed("\t\u{200B}") == "\u{200B}")
        #expect(flushed("\u{200B}Hi") == "\u{200B}Hi")
        #expect(flushed("Hi\u{200B}") == "Hi\u{200B}")
        #expect(flushed("H\u{200B}i") == "H\u{200B}i")
        #expect(flushed("\u{3000}") == "\u{3000}")
        #expect(flushed("\u{000B}") == "\u{000B}")
        #expect(flushed("\u{3000}Hi") == "\u{3000}Hi")
        #expect(flushed("\u{000B}Hi") == "\u{000B}Hi")
        #expect(flushed("\r\u{200B}\r") == "\u{200B}")
        #expect(flushed("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(flushed(" \tHi") == "Hi")
        #expect(flushed("\u{00A0}Hi\u{00A0}") == "Hi")
        #expect(flushed("Hi") == "Hi")
        #expect(flushed("") == nil)
        #expect(flushed("   ") == nil)
        #expect(flushed("\t") == nil)
        #expect(flushed("\r") == nil)
        #expect(flushed("\u{00A0}") == nil)
        #expect(flushed(" \t\r\u{00A0}") == nil)
        var splitter = SentenceSplitter()
        #expect(splitter.flush() == nil)
        #expect(splitter.feed("Hi. ") == ["Hi."])
        #expect(splitter.flush() == nil)
    }

    private func flushed(_ text: String) -> String? {
        var splitter = SentenceSplitter()
        _ = splitter.feed(text)
        return splitter.flush()
    }
}
