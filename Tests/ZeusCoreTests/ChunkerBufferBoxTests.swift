import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the remainder emptiness test inside `SentenceChunker.feed`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Chunker buffer box")
struct ChunkerBufferBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(ChunkerBufferBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(ChunkerBufferBox.blankScalars.count == 5)
        #expect(ChunkerBufferBox.blankScalars.contains(" "))
        #expect(ChunkerBufferBox.blankScalars.contains("\t"))
        #expect(ChunkerBufferBox.blankScalars.contains("\n"))
        #expect(ChunkerBufferBox.blankScalars.contains("\r"))
        #expect(ChunkerBufferBox.blankScalars.contains("\u{00A0}"))
        #expect(!ChunkerBufferBox.blankScalars.contains("\u{200B}"))
        #expect(!ChunkerBufferBox.blankScalars.contains("\u{000B}"))
        #expect(!ChunkerBufferBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedRemainder() {
        #expect(ChunkerBufferBox.trimmedRemainder("\u{200B}") == "\u{200B}")
        #expect(ChunkerBufferBox.trimmedRemainder(" \u{200B} ") == "\u{200B}")
        #expect(ChunkerBufferBox.trimmedRemainder("\t\u{200B}\n") == "\u{200B}")
        #expect(ChunkerBufferBox.trimmedRemainder("\u{200B}Hi") == "\u{200B}Hi")
        #expect(ChunkerBufferBox.trimmedRemainder("Hi\u{200B}") == "Hi\u{200B}")
        #expect(ChunkerBufferBox.trimmedRemainder("H\u{200B}i") == "H\u{200B}i")
        #expect(ChunkerBufferBox.trimmedRemainder(" \t\n\r\u{00A0}") == "")
        #expect(ChunkerBufferBox.trimmedRemainder("") == "")
        #expect(ChunkerBufferBox.trimmedRemainder("\u{000B}Hi") == "\u{000B}Hi")
        #expect(ChunkerBufferBox.trimmedRemainder("\u{3000}Hi") == "\u{3000}Hi")
        #expect(ChunkerBufferBox.trimmedRemainder("\u{3000}") == "\u{3000}")
        #expect(ChunkerBufferBox.trimmedRemainder("\u{000B}") == "\u{000B}")
        #expect(ChunkerBufferBox.trimmedRemainder(" \tHi\r\n") == "Hi")
        #expect(ChunkerBufferBox.trimmedRemainder("\u{00A0}Hi\u{00A0}") == "Hi")
        #expect(ChunkerBufferBox.trimmedRemainder("Hi") == "Hi")
        #expect(ChunkerBufferBox.trimmedRemainder("\n") == "")
        #expect(ChunkerBufferBox.trimmedRemainder("\r") == "")
        #expect(ChunkerBufferBox.trimmedRemainder("\n\u{200B}\r") == "\u{200B}")
        #expect(ChunkerBufferBox.trimmedRemainder("\n\u{200B}\n") == "\u{200B}")
        #expect(ChunkerBufferBox.trimmedRemainder("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
    }

    @Test func aZeroWidthSpaceKeepsTheUntrimmedRemainder() {
        #expect(kept("\u{200B}") == "\u{200B}")
        #expect(kept(" \u{200B} ") == " \u{200B} ")
        #expect(kept("\t\u{200B}") == "\t\u{200B}")
        #expect(kept("\u{200B}Hi") == "\u{200B}Hi")
        #expect(kept("Hi\u{200B}") == "Hi\u{200B}")
        #expect(kept("H\u{200B}i") == "H\u{200B}i")
        #expect(kept("\u{3000}") == "\u{3000}")
        #expect(kept("\u{000B}") == "\u{000B}")
        #expect(kept("\u{3000}Hi") == "\u{3000}Hi")
        #expect(kept("\u{000B}Hi") == "\u{000B}Hi")
        #expect(kept("\r\u{200B}\r") == "\r\u{200B}\r")
        #expect(kept("\u{00A0}\u{200B}\u{00A0}") == "\u{00A0}\u{200B}\u{00A0}")
        #expect(kept(" \tHi") == " \tHi")
        #expect(kept("\u{00A0}Hi\u{00A0}") == "\u{00A0}Hi\u{00A0}")
        #expect(kept("Hi") == "Hi")
        #expect(kept(" Hi ") == " Hi ")
        #expect(kept("") == "")
        #expect(kept("   ") == "")
        #expect(kept("\t") == "")
        #expect(kept("\n") == "")
        #expect(kept("\r") == "")
        #expect(kept("\u{00A0}") == "")
        #expect(kept(" \t\n\r\u{00A0}") == "")
        var chunker = SentenceChunker()
        #expect(chunker.feed("Hi. ") == ["Hi."])
        #expect(chunker.flush() == nil)
        #expect(chunker.feed(" \t\n\r\u{00A0}") == [])
        #expect(chunker.feed("Next. ") == ["Next."])
        #expect(chunker.flush() == nil)
        #expect(chunker.feed("\u{200B}") == [])
        #expect(chunker.flush() == "\u{200B}")
        #expect(fed("Hi") == [])
        #expect(flushed("Hi") == "Hi")
        #expect(flushed(" Hi ") == "Hi")
        #expect(flushed("\u{200B}") == "\u{200B}")
        #expect(fed("Hi. \u{200B}") == ["Hi."])
        #expect(flushed("Hi. \u{200B}") == "\u{200B}")
    }

    /// The line in `feed` keeps `rest` when the trimmed copy is non-empty, and clears it when that copy is empty.
    private func kept(_ rest: String) -> String {
        ChunkerBufferBox.trimmedRemainder(rest).isEmpty ? "" : rest
    }

    private func fed(_ text: String) -> [String] {
        var chunker = SentenceChunker()
        return chunker.feed(text)
    }

    private func flushed(_ text: String) -> String? {
        var chunker = SentenceChunker()
        _ = chunker.feed(text)
        return chunker.flush()
    }
}
