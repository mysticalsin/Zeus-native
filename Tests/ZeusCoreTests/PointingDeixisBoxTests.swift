import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays in a pointing word. These tests name the blanks.
/// Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Pointing deixis box")
struct PointingDeixisBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(PointingDeixisBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(PointingDeixisBox.blankScalars.count == 5)
        #expect(PointingDeixisBox.blankScalars.contains(" "))
        #expect(PointingDeixisBox.blankScalars.contains("\t"))
        #expect(PointingDeixisBox.blankScalars.contains("\n"))
        #expect(PointingDeixisBox.blankScalars.contains("\r"))
        #expect(PointingDeixisBox.blankScalars.contains("\u{00A0}"))
        #expect(!PointingDeixisBox.blankScalars.contains("\u{200B}"))
        #expect(!PointingDeixisBox.blankScalars.contains("\u{000B}"))
        #expect(!PointingDeixisBox.blankScalars.contains("\u{3000}"))
        #expect(!CharacterSet.punctuationCharacters.contains(Unicode.Scalar(0x200B)!))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedWord() {
        #expect(PointingDeixisBox.trimmedWord("\u{200B}") == "\u{200B}")
        #expect(PointingDeixisBox.trimmedWord(" \u{200B} ") == "\u{200B}")
        #expect(PointingDeixisBox.trimmedWord("\t\u{200B}\n") == "\u{200B}")
        #expect(PointingDeixisBox.trimmedWord("\u{200B}This") == "\u{200B}this")
        #expect(PointingDeixisBox.trimmedWord("This\u{200B}") == "this\u{200B}")
        #expect(PointingDeixisBox.trimmedWord("Th\u{200B}is") == "th\u{200B}is")
        #expect(PointingDeixisBox.trimmedWord(" \t\n\r\u{00A0}") == "")
        #expect(PointingDeixisBox.trimmedWord("") == "")
        #expect(PointingDeixisBox.trimmedWord("\u{000B}This") == "\u{000B}this")
        #expect(PointingDeixisBox.trimmedWord("\u{3000}This") == "\u{3000}this")
        #expect(PointingDeixisBox.trimmedWord("\u{3000}") == "\u{3000}")
        #expect(PointingDeixisBox.trimmedWord("\u{000B}") == "\u{000B}")
        #expect(PointingDeixisBox.trimmedWord(" \tThis\r\n") == "this")
        #expect(PointingDeixisBox.trimmedWord("\u{00A0}This\u{00A0}") == "this")
        #expect(PointingDeixisBox.trimmedWord("This") == "this")
        #expect(PointingDeixisBox.trimmedWord("\n") == "")
        #expect(PointingDeixisBox.trimmedWord("\r") == "")
        #expect(PointingDeixisBox.trimmedWord("\n\u{200B}\r") == "\u{200B}")
        #expect(PointingDeixisBox.trimmedWord("\n\u{200B}\n") == "\u{200B}")
        #expect(PointingDeixisBox.trimmedWord("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(PointingDeixisBox.trimmedWord("This,") == "this")
        #expect(PointingDeixisBox.trimmedWord(" this, ") == "this")
        #expect(PointingDeixisBox.trimmedWord("\u{200B}This,") == "\u{200B}this")
        #expect(PointingDeixisBox.trimmedWord("HERE") == "here")
        #expect(PointingDeixisBox.trimmedWord("ça") == "ça")
    }

    @Test func aZeroWidthSpaceIsNotAPointingWord() {
        #expect(PointingDeixis.normalized("\u{200B}") == "\u{200B}")
        #expect(PointingDeixis.normalized(" \u{200B} ") == "\u{200B}")
        #expect(PointingDeixis.normalized("\u{200B}This") == "\u{200B}this")
        #expect(PointingDeixis.normalized("This\u{200B}") == "this\u{200B}")
        #expect(PointingDeixis.normalized("Th\u{200B}is") == "th\u{200B}is")
        #expect(PointingDeixis.normalized("\u{3000}This") == "\u{3000}this")
        #expect(PointingDeixis.normalized("\u{000B}This") == "\u{000B}this")
        #expect(PointingDeixis.normalized("\n\u{200B}\r") == "\u{200B}")
        #expect(PointingDeixis.isDeictic("\u{200B}this") == false)
        #expect(PointingDeixis.isDeictic("this\u{200B}") == false)
        #expect(PointingDeixis.isDeictic("\u{200B}") == false)
        #expect(PointingDeixis.isDeictic(" this ") == true)
        #expect(PointingDeixis.isDeictic("This,") == true)
        #expect(PointingDeixis.isDeictic("HERE") == true)
        #expect(PointingDeixis.isDeictic("ça") == true)
        #expect(PointingDeixis.isDeictic("\u{00A0}this\u{00A0}") == true)
        #expect(PointingDeixis.isDeictic("thistle") == false)
        let glued = PointingDeixis.resolve(
            words: [.init(text: "\u{200B}this")],
            evidence: [.init(time: 1, candidateID: "t0")],
            validIDs: ["t0"])
        #expect(glued.isEmpty)
        let plain = PointingDeixis.resolve(
            words: [.init(text: " This, ")],
            evidence: [.init(time: 1, candidateID: "t0")],
            validIDs: ["t0"])
        #expect(plain == [.init(word: "this", candidateID: "t0")])
        let kept = PointingDeixis.resolve(
            words: [.init(text: "\u{3000}this")],
            evidence: [.init(time: 1, candidateID: "t0")],
            validIDs: ["t0"])
        #expect(kept.isEmpty)
    }
}
