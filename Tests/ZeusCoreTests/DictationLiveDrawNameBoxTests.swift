import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the name trim inside `DictationLiveAsk.cardName`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Dictation live name box")
struct DictationLiveDrawNameBoxTests {
    private func cards(_ plan: DictationLiveDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(DictationLiveDrawNameBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(DictationLiveDrawNameBox.blankScalars.count == 5)
        #expect(DictationLiveDrawNameBox.blankScalars.contains(" "))
        #expect(DictationLiveDrawNameBox.blankScalars.contains("\t"))
        #expect(DictationLiveDrawNameBox.blankScalars.contains("\n"))
        #expect(DictationLiveDrawNameBox.blankScalars.contains("\r"))
        #expect(DictationLiveDrawNameBox.blankScalars.contains("\u{00A0}"))
        #expect(!DictationLiveDrawNameBox.blankScalars.contains("\u{200B}"))
        #expect(!DictationLiveDrawNameBox.blankScalars.contains("\u{000B}"))
        #expect(!DictationLiveDrawNameBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedName() {
        #expect(DictationLiveDrawNameBox.trimmedName("\u{200B}") == "\u{200B}")
        #expect(DictationLiveDrawNameBox.trimmedName(" \u{200B} ") == "\u{200B}")
        #expect(DictationLiveDrawNameBox.trimmedName("\t\u{200B}\n") == "\u{200B}")
        #expect(DictationLiveDrawNameBox.trimmedName("\u{200B}Voice") == "\u{200B}Voice")
        #expect(DictationLiveDrawNameBox.trimmedName("Voice\u{200B}") == "Voice\u{200B}")
        #expect(DictationLiveDrawNameBox.trimmedName("V\u{200B}oice") == "V\u{200B}oice")
        #expect(DictationLiveDrawNameBox.trimmedName(" \t\n\r\u{00A0}") == "")
        #expect(DictationLiveDrawNameBox.trimmedName("") == "")
        #expect(DictationLiveDrawNameBox.trimmedName("\u{000B}Voice") == "\u{000B}Voice")
        #expect(DictationLiveDrawNameBox.trimmedName("\u{3000}Voice") == "\u{3000}Voice")
        #expect(DictationLiveDrawNameBox.trimmedName(" \tVoice\r\n") == "Voice")
        #expect(DictationLiveDrawNameBox.trimmedName("\u{00A0}Voice\u{00A0}") == "Voice")
        #expect(DictationLiveDrawNameBox.trimmedName("Voice") == "Voice")
        #expect(DictationLiveDrawNameBox.trimmedName("\n") == "")
        #expect(DictationLiveDrawNameBox.trimmedName("\r") == "")
        #expect(DictationLiveDrawNameBox.trimmedName("\n\u{200B}\r") == "\u{200B}")
        #expect(DictationLiveDrawNameBox.trimmedName("\n\u{200B}\n") == "\u{200B}")
        #expect(DictationLiveDrawNameBox.trimmedName("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
    }

    @Test func aZeroWidthSpaceStaysOnADictationModeName() {
        #expect(DictationLiveAsk.cardName("\u{200B}") == "\u{200B}")
        #expect(DictationLiveAsk.cardName(" \u{200B} ") == "\u{200B}")
        #expect(DictationLiveAsk.cardName("\t\u{200B}\n") == "\u{200B}")
        #expect(DictationLiveAsk.cardName("\u{200B}Voice") == "\u{200B}Voice")
        #expect(DictationLiveAsk.cardName("Voice\u{200B}") == "Voice\u{200B}")
        #expect(DictationLiveAsk.cardName("\u{000B}Voice") == "\u{000B}Voice")
        #expect(DictationLiveAsk.cardName("\u{3000}Voice") == "\u{3000}Voice")
        #expect(DictationLiveAsk.cardName("\n") == nil)
        #expect(DictationLiveAsk.cardName(" \t\n\r\u{00A0}") == nil)
        #expect(DictationLiveAsk.cardName("") == nil)
        #expect(DictationLiveAsk.cardName(" Voice ") == "Voice")
        #expect(DictationLiveAsk.cardName("\u{00A0}Voice\u{00A0}") == "Voice")
        #expect(DictationLiveAsk.line(seen: true, phase: "Listening", mode: "\u{200B}Voice") == "Dictation is listening in \u{200B}Voice.")
        #expect(DictationLiveAsk.line(seen: true, phase: "Listening", mode: "\u{000B}Voice") == "Dictation is listening in \u{000B}Voice.")
        #expect(DictationLiveAsk.line(seen: true, phase: "Listening", mode: "\u{3000}Voice") == "Dictation is listening in \u{3000}Voice.")
        #expect(DictationLiveAsk.line(seen: true, phase: "Listening", mode: " Voice ") == "Dictation is listening in Voice.")
        #expect(DictationLiveAsk.line(seen: true, phase: "Polishing", mode: "\u{00A0}Clean\u{00A0}") == "Dictation is polishing with Clean.")
        let plan = DictationLiveDraw.plan(seen: true, phase: "Listening", mode: "\u{200B}Voice")
        #expect(plan.name == "\u{200B}Voice")
        #expect(cards(plan) == ["Dictation", "Listening", "\u{200B}Voice"])
        let vertical = DictationLiveDraw.plan(seen: true, phase: "Polishing", mode: "\u{000B}Clean")
        #expect(vertical.name == "\u{000B}Clean")
        #expect(cards(vertical) == ["Dictation", "Polishing", "\u{000B}Clean"])
        let ideographic = DictationLiveDraw.plan(seen: true, phase: "Listening", mode: "\u{3000}Voice")
        #expect(ideographic.name == "\u{3000}Voice")
        #expect(cards(ideographic) == ["Dictation", "Listening", "\u{3000}Voice"])
    }
}
