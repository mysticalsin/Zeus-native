import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the trim inside `TranscriptPolish.dropLeadingSpeechFillers`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
/// The filler pattern still runs after each trim. It is not this box. A separator that pattern
/// already treats as blank, such as U+3000 after `um`, is still consumed by that pattern.
@Suite("Leading speech filler box")
struct LeadingSpeechFillerBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(LeadingSpeechFillerBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(LeadingSpeechFillerBox.blankScalars.count == 5)
        #expect(LeadingSpeechFillerBox.blankScalars.contains(" "))
        #expect(LeadingSpeechFillerBox.blankScalars.contains("\t"))
        #expect(LeadingSpeechFillerBox.blankScalars.contains("\n"))
        #expect(LeadingSpeechFillerBox.blankScalars.contains("\r"))
        #expect(LeadingSpeechFillerBox.blankScalars.contains("\u{00A0}"))
        #expect(!LeadingSpeechFillerBox.blankScalars.contains("\u{200B}"))
        #expect(!LeadingSpeechFillerBox.blankScalars.contains("\u{000B}"))
        #expect(!LeadingSpeechFillerBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedText() {
        #expect(LeadingSpeechFillerBox.trimmedText("\u{200B}") == "\u{200B}")
        #expect(LeadingSpeechFillerBox.trimmedText(" \u{200B} ") == "\u{200B}")
        #expect(LeadingSpeechFillerBox.trimmedText("\t\u{200B}\n") == "\u{200B}")
        #expect(LeadingSpeechFillerBox.trimmedText("\u{200B}Zeus") == "\u{200B}Zeus")
        #expect(LeadingSpeechFillerBox.trimmedText("Zeus\u{200B}") == "Zeus\u{200B}")
        #expect(LeadingSpeechFillerBox.trimmedText("Ze\u{200B}us") == "Ze\u{200B}us")
        #expect(LeadingSpeechFillerBox.trimmedText(" \t\n\r\u{00A0}") == "")
        #expect(LeadingSpeechFillerBox.trimmedText("") == "")
        #expect(LeadingSpeechFillerBox.trimmedText("\u{000B}Zeus") == "\u{000B}Zeus")
        #expect(LeadingSpeechFillerBox.trimmedText("\u{3000}Zeus") == "\u{3000}Zeus")
        #expect(LeadingSpeechFillerBox.trimmedText(" \tZeus\r\n") == "Zeus")
        #expect(LeadingSpeechFillerBox.trimmedText("\u{00A0}Zeus\u{00A0}") == "Zeus")
        #expect(LeadingSpeechFillerBox.trimmedText("Zeus") == "Zeus")
        #expect(LeadingSpeechFillerBox.trimmedText("\n") == "")
        #expect(LeadingSpeechFillerBox.trimmedText("\r") == "")
        #expect(LeadingSpeechFillerBox.trimmedText("\n\u{200B}\r") == "\u{200B}")
        #expect(LeadingSpeechFillerBox.trimmedText("\n\u{200B}\n") == "\u{200B}")
        #expect(LeadingSpeechFillerBox.trimmedText("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(LeadingSpeechFillerBox.trimmedText("\u{3000}") == "\u{3000}")
        #expect(LeadingSpeechFillerBox.trimmedText("\u{000B}") == "\u{000B}")
    }

    @Test func aZeroWidthSpaceStaysWhenLeadingFillersDrop() {
        #expect(TranscriptPolish.dropLeadingSpeechFillers("\u{200B}") == "\u{200B}")
        #expect(TranscriptPolish.dropLeadingSpeechFillers(" \u{200B} ") == "\u{200B}")
        #expect(TranscriptPolish.dropLeadingSpeechFillers("\t\u{200B}\n") == "\u{200B}")
        #expect(TranscriptPolish.dropLeadingSpeechFillers("\u{200B}Zeus") == "\u{200B}Zeus")
        #expect(TranscriptPolish.dropLeadingSpeechFillers("Zeus\u{200B}") == "Zeus\u{200B}")
        #expect(TranscriptPolish.dropLeadingSpeechFillers("Ze\u{200B}us") == "Ze\u{200B}us")
        #expect(TranscriptPolish.dropLeadingSpeechFillers(" \t\n\r\u{00A0}") == "")
        #expect(TranscriptPolish.dropLeadingSpeechFillers("") == "")
        #expect(TranscriptPolish.dropLeadingSpeechFillers(" \tZeus\r\n") == "Zeus")
        #expect(TranscriptPolish.dropLeadingSpeechFillers("\u{00A0}Zeus\u{00A0}") == "Zeus")
        #expect(TranscriptPolish.dropLeadingSpeechFillers("\n") == "")
        #expect(TranscriptPolish.dropLeadingSpeechFillers("\r") == "")
        #expect(TranscriptPolish.dropLeadingSpeechFillers("\n\u{200B}\r") == "\u{200B}")
        #expect(TranscriptPolish.dropLeadingSpeechFillers("\n\u{200B}\n") == "\u{200B}")
        #expect(TranscriptPolish.dropLeadingSpeechFillers("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(TranscriptPolish.dropLeadingSpeechFillers("\u{3000}") == "\u{3000}")
        #expect(TranscriptPolish.dropLeadingSpeechFillers("\u{000B}") == "\u{000B}")
        #expect(TranscriptPolish.dropLeadingSpeechFillers("\u{3000}Zeus") == "\u{3000}Zeus")
        #expect(TranscriptPolish.dropLeadingSpeechFillers("\u{000B}Zeus") == "\u{000B}Zeus")
        #expect(TranscriptPolish.dropLeadingSpeechFillers("um, hello") == "hello")
        #expect(TranscriptPolish.dropLeadingSpeechFillers("UM, Hello") == "Hello")
        #expect(TranscriptPolish.dropLeadingSpeechFillers("  um, uh, hello\n") == "hello")
        #expect(TranscriptPolish.dropLeadingSpeechFillers("erm, ah, hmm, Zeus") == "Zeus")
        #expect(TranscriptPolish.dropLeadingSpeechFillers("hello um,") == "hello um,")
        #expect(TranscriptPolish.dropLeadingSpeechFillers("um") == "um")
        #expect(TranscriptPolish.dropLeadingSpeechFillers("um, \u{200B}hello") == "\u{200B}hello")
        #expect(TranscriptPolish.dropLeadingSpeechFillers("\u{200B}um, hello") == "\u{200B}um, hello")
        #expect(TranscriptPolish.dropLeadingSpeechFillers("um\u{200B}") == "um\u{200B}")
        #expect(TranscriptPolish.dropLeadingSpeechFillers("um\u{200B} hello") == "um\u{200B} hello")
        #expect(TranscriptPolish.dropLeadingSpeechFillers("\u{00A0}um,\u{00A0}hello\u{00A0}") == "hello")
        #expect(TranscriptPolish.dropLeadingSpeechFillers("\u{3000}um, hello") == "\u{3000}um, hello")
        #expect(TranscriptPolish.dropLeadingSpeechFillers("um\u{3000}hello") == "hello")
        #expect(TranscriptPolish.dropLeadingSpeechFillers("um\u{000B}hello") == "hello")
        #expect(TranscriptPolish.dropLeadingSpeechFillers("uh \u{200B}Zeus") == "\u{200B}Zeus")
    }
}
