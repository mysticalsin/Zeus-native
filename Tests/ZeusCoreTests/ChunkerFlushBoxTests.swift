import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the remainder trim inside `SentenceChunker.flush`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Chunker flush box")
struct ChunkerFlushBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(ChunkerFlushBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(ChunkerFlushBox.blankScalars.count == 5)
        #expect(ChunkerFlushBox.blankScalars.contains(" "))
        #expect(ChunkerFlushBox.blankScalars.contains("\t"))
        #expect(ChunkerFlushBox.blankScalars.contains("\n"))
        #expect(ChunkerFlushBox.blankScalars.contains("\r"))
        #expect(ChunkerFlushBox.blankScalars.contains("\u{00A0}"))
        #expect(!ChunkerFlushBox.blankScalars.contains("\u{200B}"))
        #expect(!ChunkerFlushBox.blankScalars.contains("\u{000B}"))
        #expect(!ChunkerFlushBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedFlush() {
        #expect(ChunkerFlushBox.trimmedFlush("\u{200B}") == "\u{200B}")
        #expect(ChunkerFlushBox.trimmedFlush(" \u{200B} ") == "\u{200B}")
        #expect(ChunkerFlushBox.trimmedFlush("\t\u{200B}\n") == "\u{200B}")
        #expect(ChunkerFlushBox.trimmedFlush("\u{200B}Hi") == "\u{200B}Hi")
        #expect(ChunkerFlushBox.trimmedFlush("Hi\u{200B}") == "Hi\u{200B}")
        #expect(ChunkerFlushBox.trimmedFlush("H\u{200B}i") == "H\u{200B}i")
        #expect(ChunkerFlushBox.trimmedFlush(" \t\n\r\u{00A0}") == "")
        #expect(ChunkerFlushBox.trimmedFlush("") == "")
        #expect(ChunkerFlushBox.trimmedFlush("\u{000B}Hi") == "\u{000B}Hi")
        #expect(ChunkerFlushBox.trimmedFlush("\u{3000}Hi") == "\u{3000}Hi")
        #expect(ChunkerFlushBox.trimmedFlush("\u{3000}") == "\u{3000}")
        #expect(ChunkerFlushBox.trimmedFlush("\u{000B}") == "\u{000B}")
        #expect(ChunkerFlushBox.trimmedFlush(" \tHi\r\n") == "Hi")
        #expect(ChunkerFlushBox.trimmedFlush("\u{00A0}Hi\u{00A0}") == "Hi")
        #expect(ChunkerFlushBox.trimmedFlush("Hi") == "Hi")
        #expect(ChunkerFlushBox.trimmedFlush("\n") == "")
        #expect(ChunkerFlushBox.trimmedFlush("\r") == "")
        #expect(ChunkerFlushBox.trimmedFlush("\n\u{200B}\r") == "\u{200B}")
        #expect(ChunkerFlushBox.trimmedFlush("\n\u{200B}\n") == "\u{200B}")
        #expect(ChunkerFlushBox.trimmedFlush("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
    }

    @Test func aZeroWidthSpaceStaysWhenTheStreamEnds() {
        #expect(flushed("\u{200B}Hi") == "\u{200B}Hi")
        #expect(flushed("Hi\u{200B}") == "Hi\u{200B}")
        #expect(flushed("H\u{200B}i") == "H\u{200B}i")
        #expect(flushed(" \u{200B}Hi") == "\u{200B}Hi")
        #expect(flushed("Hi\u{200B}\n") == "Hi\u{200B}")
        #expect(flushed("\t\u{200B}Hi\t") == "\u{200B}Hi")
        #expect(flushed("\n\u{200B}Hi\r") == "\u{200B}Hi")
        #expect(flushed("\u{00A0}\u{200B}Hi\u{00A0}") == "\u{200B}Hi")
        #expect(flushed("\u{3000}Hi") == "\u{3000}Hi")
        #expect(flushed("\u{000B}Hi") == "\u{000B}Hi")
        #expect(flushed("\u{3000}Hi\u{3000}") == "\u{3000}Hi\u{3000}")
        #expect(flushed("Hi.\u{200B}") == "Hi.\u{200B}")
        #expect(flushed("\u{200B}.") == "\u{200B}.")
        #expect(flushed(" \tHi") == "Hi")
        #expect(flushed("\u{00A0}Hi\u{00A0}") == "Hi")
        #expect(flushed("Hi") == "Hi")
        #expect(flushed(" Hi ") == "Hi")
        #expect(flushed("") == nil)
        #expect(flushed("   ") == nil)
        #expect(flushed("\t") == nil)
        #expect(flushed("\n") == nil)
        #expect(flushed("\r") == nil)
        #expect(flushed("\u{00A0}") == nil)
        #expect(flushed(" \t\n\r\u{00A0}") == nil)
        #expect(flushed("\u{200B}") == "\u{200B}")
        #expect(flushed(" \u{200B} ") == "\u{200B}")
        #expect(flushed("\t\u{200B}") == "\u{200B}")
        #expect(flushed("\u{3000}") == "\u{3000}")
        #expect(flushed("\u{000B}") == "\u{000B}")
        #expect(flushed("\r\u{200B}\r") == "\u{200B}")
        #expect(flushed("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(flushed("\n\u{200B}\r") == "\u{200B}")
        var chunker = SentenceChunker()
        #expect(chunker.flush() == nil)
        #expect(chunker.feed("Hi. ") == ["Hi."])
        #expect(chunker.flush() == nil)
        #expect(chunker.feed("\u{200B}Hi. ") == ["\u{200B}Hi."])
        #expect(chunker.flush() == nil)
        #expect(chunker.feed("Hi. \u{200B}") == ["Hi."])
        #expect(chunker.flush() == "\u{200B}")
        #expect(chunker.feed(" \t\n\r\u{00A0}") == [])
        #expect(chunker.feed("Next. ") == ["Next."])
        #expect(chunker.flush() == nil)
        var tail = SentenceChunker()
        #expect(tail.feed("Hi. \u{200B}Yo") == ["Hi."])
        #expect(tail.flush() == "\u{200B}Yo")
        #expect(flushed("It is 3.5 percent. Dr. Lee agrees. Done.") == "Done.")
        var streamed = SentenceChunker()
        var out: [String] = []
        for delta in ["Good eve", "ning, Tony. The desk is q", "uiet. Shall we", " begin? Yes"] {
            out += streamed.feed(delta)
        }
        #expect(out == ["Good evening, Tony.", "The desk is quiet.", "Shall we begin?"])
        #expect(streamed.flush() == "Yes")
        #expect(streamed.flush() == nil)
    }

    private func flushed(_ text: String) -> String? {
        var chunker = SentenceChunker()
        _ = chunker.feed(text)
        return chunker.flush()
    }
}
