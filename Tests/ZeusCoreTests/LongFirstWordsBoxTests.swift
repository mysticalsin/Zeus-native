import Foundation
import Testing
@testable import ZeusCore

@Suite("Long first words box")
struct LongFirstWordsBoxTests {
    private static let dozen = (1...12).map { "w\($0)" }.joined(separator: " ")

    @Test func aZeroWidthSpaceStaysOnTheHead() {
        #expect(LongFirstWordsBox.trimmedHead("\u{200B}") == "\u{200B}")
        #expect(LongFirstWordsBox.trimmedHead(" \u{200B} ") == "\u{200B}")
        #expect(LongFirstWordsBox.trimmedHead("\t\u{200B}\n") == "\u{200B}")
        #expect(LongFirstWordsBox.trimmedHead("\u{200B}hello") == "\u{200B}hello")
        #expect(LongFirstWordsBox.trimmedHead("hello\u{200B}") == "hello\u{200B}")
        #expect(LongFirstWordsBox.trimmedHead("he\u{200B}llo") == "he\u{200B}llo")
        #expect(LongFirstWordsBox.trimmedHead("\u{000B}hello") == "\u{000B}hello")
        #expect(LongFirstWordsBox.trimmedHead("\u{3000}hello") == "\u{3000}hello")
        #expect(LongFirstWordsBox.trimmedHead("\n\u{200B}\r") == "\u{200B}")
        #expect(LongFirstWordsBox.trimmedHead("\n\u{200B}\n") == "\u{200B}")
        #expect(LongFirstWordsBox.trimmedHead("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(LongFirstWordsBox.trimmedHead("\u{3000}") == "\u{3000}")
        #expect(LongFirstWordsBox.trimmedHead("\u{000B}") == "\u{000B}")
        #expect(LongFirstWordsBox.trimmedHead(" \t\n\r\u{00A0}") == "")
        #expect(LongFirstWordsBox.trimmedHead("") == "")
        #expect(LongFirstWordsBox.trimmedHead("hello") == "hello")
        #expect(LongFirstWordsBox.trimmedHead(" \thello\r\n") == "hello")
        #expect(LongFirstWordsBox.trimmedHead("\u{00A0}hello\u{00A0}") == "hello")
        #expect(LongFirstWordsBox.trimmedHead("\n") == "")
        #expect(LongFirstWordsBox.trimmedHead("\r") == "")
    }

    @Test func blankScalarsNameFiveAndLeaveTheZeroWidthSpace() {
        #expect(LongFirstWordsBox.blankScalars == [
            "\u{0009}", "\u{000A}", "\u{000D}", "\u{0020}", "\u{00A0}",
        ])
        #expect(!LongFirstWordsBox.blankScalars.contains("\u{200B}"))
        #expect(!LongFirstWordsBox.blankScalars.contains("\u{000B}"))
        #expect(!LongFirstWordsBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aLongFirstChunkKeepsAZeroWidthSpace() {
        let kept = Self.dozen
        #expect(Self.feed("\u{200B}" + kept + " tail") == ["\u{200B}" + kept])
        #expect(Self.feed(" \u{200B}" + kept + " tail") == ["\u{200B}" + kept])
        #expect(Self.feed("\n\u{200B}" + kept + " tail") == ["\u{200B}" + kept])
        #expect(Self.feed(kept + "\u{200B} tail") == [kept + "\u{200B}"])
        #expect(Self.feed("w1 w2\u{200B} w3 w4 w5 w6 w7 w8 w9 w10 w11 w12 tail") == ["w1 w2\u{200B} w3 w4 w5 w6 w7 w8 w9 w10 w11 w12"])
        #expect(Self.feed("\u{3000}" + kept + " tail") == ["\u{3000}" + kept])
        #expect(Self.feed("\u{000B}" + kept + " tail") == ["\u{000B}" + kept])
        #expect(Self.feed(" \t" + kept + "\r\n tail") == [kept])
        #expect(Self.feed("\u{00A0}" + kept + "\u{00A0} tail") == [kept])
        #expect(Self.feed(kept + " tail") == [kept])
        var sentence = SentenceSplitter()
        #expect(sentence.feed("\u{200B}Hi. ") == ["\u{200B}Hi."])
        #expect(sentence.flush() == nil)
        var untouched = SentenceSplitter()
        #expect(untouched.flush() == nil)
    }

    private static func feed(_ text: String) -> [String] {
        var splitter = SentenceSplitter()
        return splitter.feed(text)
    }
}
