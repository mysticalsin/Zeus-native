import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on a screen question. These tests name the blanks.
/// Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank. Punctuation still drops.
@Suite("Screen awareness question box")
struct ScreenAwarenessQuestionBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(ScreenAwarenessQuestionBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(ScreenAwarenessQuestionBox.blankScalars.count == 5)
        #expect(ScreenAwarenessQuestionBox.blankScalars.contains(" "))
        #expect(ScreenAwarenessQuestionBox.blankScalars.contains("\t"))
        #expect(ScreenAwarenessQuestionBox.blankScalars.contains("\n"))
        #expect(ScreenAwarenessQuestionBox.blankScalars.contains("\r"))
        #expect(ScreenAwarenessQuestionBox.blankScalars.contains("\u{00A0}"))
        #expect(!ScreenAwarenessQuestionBox.blankScalars.contains("\u{200B}"))
        #expect(!ScreenAwarenessQuestionBox.blankScalars.contains("\u{000B}"))
        #expect(!ScreenAwarenessQuestionBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysInTheTrimmedQuestion() {
        #expect(ScreenAwarenessQuestionBox.trimmedQuestion("\u{200B}") == "\u{200B}")
        #expect(ScreenAwarenessQuestionBox.trimmedQuestion(" \u{200B} ") == "\u{200B}")
        #expect(ScreenAwarenessQuestionBox.trimmedQuestion("\t\u{200B}\n") == "\u{200B}")
        #expect(ScreenAwarenessQuestionBox.trimmedQuestion("\u{000B}") == "\u{000B}")
        #expect(ScreenAwarenessQuestionBox.trimmedQuestion("\u{3000}") == "\u{3000}")
        #expect(ScreenAwarenessQuestionBox.trimmedQuestion("\n\u{200B}\r") == "\u{200B}")
        #expect(ScreenAwarenessQuestionBox.trimmedQuestion("\n\u{200B}\n") == "\u{200B}")
        #expect(ScreenAwarenessQuestionBox.trimmedQuestion("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(ScreenAwarenessQuestionBox.trimmedQuestion("\u{200B}what's on my screen") == "\u{200B}what's on my screen")
        #expect(ScreenAwarenessQuestionBox.trimmedQuestion("what's on my screen\u{200B}") == "what's on my screen\u{200B}")
        #expect(ScreenAwarenessQuestionBox.trimmedQuestion("\u{000B}what's on my screen") == "\u{000B}what's on my screen")
        #expect(ScreenAwarenessQuestionBox.trimmedQuestion("\u{3000}What's on my screen?") == "\u{3000}what's on my screen")
        #expect(ScreenAwarenessQuestionBox.trimmedQuestion("what\u{200B}'s") == "what\u{200B}'s")
        #expect(ScreenAwarenessQuestionBox.trimmedQuestion("a\nb") == "a\nb")
        #expect(ScreenAwarenessQuestionBox.trimmedQuestion(" \t\n\r\u{00A0}") == "")
        #expect(ScreenAwarenessQuestionBox.trimmedQuestion("") == "")
        #expect(ScreenAwarenessQuestionBox.trimmedQuestion("???") == "")
        #expect(ScreenAwarenessQuestionBox.trimmedQuestion("What's on my screen?") == "what's on my screen")
        #expect(ScreenAwarenessQuestionBox.trimmedQuestion(" \twhat's on my screen?\r\n") == "what's on my screen")
        #expect(ScreenAwarenessQuestionBox.trimmedQuestion("\u{00A0}what's on my screen?\u{00A0}") == "what's on my screen")
    }

    @Test func aWrappedQuestionIsStillHeard() {
        #expect(ScreenAwareness.isScreenQuestion("Hey, what's on my screen?"))
        #expect(ScreenAwareness.isScreenQuestion("what am I looking at"))
        #expect(!ScreenAwareness.isScreenQuestion("open calculator"))
        #expect(ScreenAwareness.isScreenQuestion("What's on my screen?"))
        #expect(ScreenAwareness.isScreenQuestion(" \t\n\r\u{00A0}What's on my screen?\u{00A0}\r\n"))
        #expect(ScreenAwareness.isScreenQuestion("\u{200B}What's on my screen?"))
        #expect(ScreenAwareness.isScreenQuestion("What's on my screen\u{200B}"))
        #expect(ScreenAwareness.isScreenQuestion("\u{000B}what am I looking at"))
        #expect(ScreenAwareness.isScreenQuestion("\u{3000}What's on my screen?"))
        #expect(!ScreenAwareness.isScreenQuestion("\u{200B}"))
        #expect(!ScreenAwareness.isScreenQuestion("\u{000B}"))
        #expect(!ScreenAwareness.isScreenQuestion("\u{3000}"))
        #expect(!ScreenAwareness.isScreenQuestion("???"))
        #expect(!ScreenAwareness.isScreenQuestion(" \t\n\r\u{00A0}"))
        let asked = ScreenAwareness.plan(transcript: "What's on my screen?", axSummary: "  Panel  ", tab: nil)
        #expect(asked.promptPrefix.contains("Screen question"))
        #expect(asked.needsCapture)
        let kept = ScreenAwareness.plan(transcript: "\u{200B}What's on my screen?", axSummary: "  Panel  ", tab: nil)
        #expect(kept.promptPrefix.contains("Screen question"))
        #expect(kept.needsCapture)
        let vertical = ScreenAwareness.plan(transcript: "\u{000B}what am I looking at", axSummary: nil, tab: nil)
        #expect(vertical.promptPrefix.contains("Screen question"))
        let ideographic = ScreenAwareness.plan(transcript: "\u{3000}What's on my screen?", axSummary: nil, tab: nil)
        #expect(ideographic.promptPrefix.contains("Screen question"))
        let quiet = ScreenAwareness.plan(transcript: "\u{200B}", axSummary: nil, tab: nil)
        #expect(quiet.promptPrefix == "")
        #expect(!quiet.needsCapture)
    }
}
