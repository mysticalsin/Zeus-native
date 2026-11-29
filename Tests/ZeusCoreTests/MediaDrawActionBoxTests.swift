import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the action trim inside `MediaDraw.plan`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Media action box")
struct MediaDrawActionBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(MediaDrawActionBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(MediaDrawActionBox.blankScalars.count == 5)
        #expect(MediaDrawActionBox.blankScalars.contains(" "))
        #expect(MediaDrawActionBox.blankScalars.contains("\t"))
        #expect(MediaDrawActionBox.blankScalars.contains("\n"))
        #expect(MediaDrawActionBox.blankScalars.contains("\r"))
        #expect(MediaDrawActionBox.blankScalars.contains("\u{00A0}"))
        #expect(!MediaDrawActionBox.blankScalars.contains("\u{200B}"))
        #expect(!MediaDrawActionBox.blankScalars.contains("\u{000B}"))
        #expect(!MediaDrawActionBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedAction() {
        #expect(MediaDrawActionBox.trimmedAction("\u{200B}") == "\u{200B}")
        #expect(MediaDrawActionBox.trimmedAction(" \u{200B} ") == "\u{200B}")
        #expect(MediaDrawActionBox.trimmedAction("\t\u{200B}\n") == "\u{200B}")
        #expect(MediaDrawActionBox.trimmedAction("\u{200B}play") == "\u{200B}play")
        #expect(MediaDrawActionBox.trimmedAction("play\u{200B}") == "play\u{200B}")
        #expect(MediaDrawActionBox.trimmedAction("p\u{200B}lay") == "p\u{200B}lay")
        #expect(MediaDrawActionBox.trimmedAction(" \t\n\r\u{00A0}") == "")
        #expect(MediaDrawActionBox.trimmedAction("") == "")
        #expect(MediaDrawActionBox.trimmedAction("\u{000B}play") == "\u{000B}play")
        #expect(MediaDrawActionBox.trimmedAction("\u{3000}play") == "\u{3000}play")
        #expect(MediaDrawActionBox.trimmedAction(" \tplay\r\n") == "play")
        #expect(MediaDrawActionBox.trimmedAction("\u{00A0}play\u{00A0}") == "play")
        #expect(MediaDrawActionBox.trimmedAction("play") == "play")
        #expect(MediaDrawActionBox.trimmedAction("\n") == "")
        #expect(MediaDrawActionBox.trimmedAction("\r") == "")
        #expect(MediaDrawActionBox.trimmedAction("\n\u{200B}\r") == "\u{200B}")
        #expect(MediaDrawActionBox.trimmedAction("\n\u{200B}\n") == "\u{200B}")
        #expect(MediaDrawActionBox.trimmedAction("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
    }

    @Test func aZeroWidthSpaceStaysOffTheMediaAction() {
        #expect(MediaDraw.plan(action: "\u{200B}play") == nil)
        #expect(MediaDraw.plan(action: "play\u{200B}") == nil)
        #expect(MediaDraw.plan(action: " \u{200B}play") == nil)
        #expect(MediaDraw.plan(action: "\u{000B}play") == nil)
        #expect(MediaDraw.plan(action: "\u{3000}play") == nil)
        #expect(MediaDraw.plan(action: "\u{200B}") == nil)
        #expect(MediaDraw.plan(action: " play ") != nil)
        #expect(MediaDraw.plan(action: "\tplay\r") != nil)
        #expect(MediaDraw.plan(action: "\u{00A0}play\u{00A0}") != nil)
        #expect(MediaDraw.plan(action: "\nplay") != nil)
        #expect(MediaDraw.plan(action: "play") != nil)
        let planned = MediaDraw.plan(action: " \tPLAY\r\n")
        #expect(planned != nil)
        #expect(planned?.boltCaption(at: 0) == "Media")
    }
}
