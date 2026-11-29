import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the name trim inside `OutputAsk.cardName`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Output name box")
struct OutputDrawNameBoxTests {
    private func cards(_ plan: OutputDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(OutputDrawNameBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(OutputDrawNameBox.blankScalars.count == 5)
        #expect(OutputDrawNameBox.blankScalars.contains(" "))
        #expect(OutputDrawNameBox.blankScalars.contains("\t"))
        #expect(OutputDrawNameBox.blankScalars.contains("\n"))
        #expect(OutputDrawNameBox.blankScalars.contains("\r"))
        #expect(OutputDrawNameBox.blankScalars.contains("\u{00A0}"))
        #expect(!OutputDrawNameBox.blankScalars.contains("\u{200B}"))
        #expect(!OutputDrawNameBox.blankScalars.contains("\u{000B}"))
        #expect(!OutputDrawNameBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedName() {
        #expect(OutputDrawNameBox.trimmedName("\u{200B}") == "\u{200B}")
        #expect(OutputDrawNameBox.trimmedName(" \u{200B} ") == "\u{200B}")
        #expect(OutputDrawNameBox.trimmedName("\t\u{200B}\n") == "\u{200B}")
        #expect(OutputDrawNameBox.trimmedName("\u{200B}Speakers") == "\u{200B}Speakers")
        #expect(OutputDrawNameBox.trimmedName("Speakers\u{200B}") == "Speakers\u{200B}")
        #expect(OutputDrawNameBox.trimmedName("S\u{200B}peakers") == "S\u{200B}peakers")
        #expect(OutputDrawNameBox.trimmedName(" \t\n\r\u{00A0}") == "")
        #expect(OutputDrawNameBox.trimmedName("") == "")
        #expect(OutputDrawNameBox.trimmedName("\u{000B}Speakers") == "\u{000B}Speakers")
        #expect(OutputDrawNameBox.trimmedName("\u{3000}Speakers") == "\u{3000}Speakers")
        #expect(OutputDrawNameBox.trimmedName(" \tSpeakers\r\n") == "Speakers")
        #expect(OutputDrawNameBox.trimmedName("\u{00A0}Speakers\u{00A0}") == "Speakers")
        #expect(OutputDrawNameBox.trimmedName("Speakers") == "Speakers")
        #expect(OutputDrawNameBox.trimmedName("\n") == "")
        #expect(OutputDrawNameBox.trimmedName("\r") == "")
        #expect(OutputDrawNameBox.trimmedName("\n\u{200B}\r") == "\u{200B}")
        #expect(OutputDrawNameBox.trimmedName("\n\u{200B}\n") == "\u{200B}")
        #expect(OutputDrawNameBox.trimmedName("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(OutputDrawNameBox.trimmedName("a\nb") == "a\nb")
    }

    @Test func aZeroWidthSpaceStaysOnAnOutputName() {
        #expect(OutputAsk.cardName("\u{200B}") == "\u{200B}")
        #expect(OutputAsk.cardName(" \u{200B} ") == "\u{200B}")
        #expect(OutputAsk.cardName("\t\u{200B}\n") == "\u{200B}")
        #expect(OutputAsk.cardName("\u{200B}MacBook Speakers") == "\u{200B}MacBook Speakers")
        #expect(OutputAsk.cardName("MacBook Speakers\u{200B}") == "MacBook Speakers\u{200B}")
        #expect(OutputAsk.cardName("\u{000B}MacBook Speakers") == "\u{000B}MacBook Speakers")
        #expect(OutputAsk.cardName("\u{3000}MacBook Speakers") == "\u{3000}MacBook Speakers")
        #expect(OutputAsk.cardName("\n") == nil)
        #expect(OutputAsk.cardName(" \t\n\r\u{00A0}") == nil)
        #expect(OutputAsk.cardName("") == nil)
        #expect(OutputAsk.cardName(" MacBook Speakers ") == "MacBook Speakers")
        #expect(OutputAsk.cardName("\u{00A0}MacBook Speakers\u{00A0}") == "MacBook Speakers")
        #expect(OutputAsk.cardName("Air\nPods Pro") == "Air Pods Pro")
        #expect(OutputAsk.line(name: "\u{200B}MacBook Speakers") == "The sound is going to \u{200B}MacBook Speakers.")
        #expect(OutputAsk.line(name: "\u{000B}MacBook Speakers") == "The sound is going to \u{000B}MacBook Speakers.")
        #expect(OutputAsk.line(name: "\u{3000}MacBook Speakers") == "The sound is going to \u{3000}MacBook Speakers.")
        #expect(OutputAsk.line(name: " MacBook Speakers ") == "The sound is going to MacBook Speakers.")
        #expect(OutputAsk.line(name: "\u{00A0}MacBook Speakers\u{00A0}") == "The sound is going to MacBook Speakers.")
        #expect(OutputAsk.line(name: " ") == "I can't see the output.")
        #expect(OutputAsk.line(name: "\u{200B}") == "The sound is going to \u{200B}.")
        let kept = OutputDraw.plan(name: "\u{200B}MacBook Speakers")
        #expect(kept.name == "\u{200B}MacBook Speakers")
        #expect(cards(kept) == ["Output", "\u{200B}MacBook Speakers"])
        #expect(kept.boltCaption(at: 0) == "Output")
        #expect(kept.boltCaption(at: ExplainBeatSchedule.gap) == "\u{200B}MacBook Speakers")
        let vertical = OutputDraw.plan(name: "\u{000B}MacBook Speakers")
        #expect(vertical.name == "\u{000B}MacBook Speakers")
        #expect(cards(vertical) == ["Output", "\u{000B}MacBook Speakers"])
        let ideographic = OutputDraw.plan(name: "\u{3000}MacBook Speakers")
        #expect(ideographic.name == "\u{3000}MacBook Speakers")
        #expect(cards(ideographic) == ["Output", "\u{3000}MacBook Speakers"])
        let plain = OutputDraw.plan(name: " MacBook Speakers ")
        #expect(plain.name == "MacBook Speakers")
        #expect(cards(plain) == ["Output", "MacBook Speakers"])
        #expect(plain.boltCaption(at: 0) == "Output")
        #expect(plain.boltCaption(at: ExplainBeatSchedule.gap) == "MacBook Speakers")
        let blank = OutputDraw.plan(name: " \t\n\r\u{00A0}")
        #expect(blank.name == "")
        #expect(cards(blank) == ["Output", "Can't"])
        #expect(blank.boltCaption(at: ExplainBeatSchedule.gap) == "Can't")
    }
}
