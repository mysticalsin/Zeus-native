import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the name trim inside `ScreenCountAsk.cardName`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Screen count name box")
struct ScreenCountDrawNameBoxTests {
    private func cards(_ plan: ScreenCountDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(ScreenCountDrawNameBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(ScreenCountDrawNameBox.blankScalars.count == 5)
        #expect(ScreenCountDrawNameBox.blankScalars.contains(" "))
        #expect(ScreenCountDrawNameBox.blankScalars.contains("\t"))
        #expect(ScreenCountDrawNameBox.blankScalars.contains("\n"))
        #expect(ScreenCountDrawNameBox.blankScalars.contains("\r"))
        #expect(ScreenCountDrawNameBox.blankScalars.contains("\u{00A0}"))
        #expect(!ScreenCountDrawNameBox.blankScalars.contains("\u{200B}"))
        #expect(!ScreenCountDrawNameBox.blankScalars.contains("\u{000B}"))
        #expect(!ScreenCountDrawNameBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedName() {
        #expect(ScreenCountDrawNameBox.trimmedName("\u{200B}") == "\u{200B}")
        #expect(ScreenCountDrawNameBox.trimmedName(" \u{200B} ") == "\u{200B}")
        #expect(ScreenCountDrawNameBox.trimmedName("\t\u{200B}\n") == "\u{200B}")
        #expect(ScreenCountDrawNameBox.trimmedName("\u{200B}Built-in") == "\u{200B}Built-in")
        #expect(ScreenCountDrawNameBox.trimmedName("Built-in\u{200B}") == "Built-in\u{200B}")
        #expect(ScreenCountDrawNameBox.trimmedName("B\u{200B}uilt-in") == "B\u{200B}uilt-in")
        #expect(ScreenCountDrawNameBox.trimmedName(" \t\n\r\u{00A0}") == "")
        #expect(ScreenCountDrawNameBox.trimmedName("") == "")
        #expect(ScreenCountDrawNameBox.trimmedName("\u{000B}Built-in") == "\u{000B}Built-in")
        #expect(ScreenCountDrawNameBox.trimmedName("\u{3000}Built-in") == "\u{3000}Built-in")
        #expect(ScreenCountDrawNameBox.trimmedName(" \tBuilt-in\r\n") == "Built-in")
        #expect(ScreenCountDrawNameBox.trimmedName("\u{00A0}Built-in\u{00A0}") == "Built-in")
        #expect(ScreenCountDrawNameBox.trimmedName("Built-in") == "Built-in")
        #expect(ScreenCountDrawNameBox.trimmedName("\n") == "")
        #expect(ScreenCountDrawNameBox.trimmedName("\r") == "")
        #expect(ScreenCountDrawNameBox.trimmedName("\n\u{200B}\r") == "\u{200B}")
        #expect(ScreenCountDrawNameBox.trimmedName("\n\u{200B}\n") == "\u{200B}")
        #expect(ScreenCountDrawNameBox.trimmedName("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(ScreenCountDrawNameBox.trimmedName("a\nb") == "a\nb")
    }

    @Test func aZeroWidthSpaceStaysOnAScreenName() {
        #expect(ScreenCountAsk.cardName("\u{200B}") == "\u{200B}")
        #expect(ScreenCountAsk.cardName(" \u{200B} ") == "\u{200B}")
        #expect(ScreenCountAsk.cardName("\t\u{200B}\n") == "\u{200B}")
        #expect(ScreenCountAsk.cardName("\u{200B}Built-in Retina") == "\u{200B}Built-in Retina")
        #expect(ScreenCountAsk.cardName("Built-in Retina\u{200B}") == "Built-in Retina\u{200B}")
        #expect(ScreenCountAsk.cardName("\u{000B}Built-in Retina") == "\u{000B}Built-in Retina")
        #expect(ScreenCountAsk.cardName("\u{3000}Built-in Retina") == "\u{3000}Built-in Retina")
        #expect(ScreenCountAsk.cardName("\n") == nil)
        #expect(ScreenCountAsk.cardName(" \t\n\r\u{00A0}") == nil)
        #expect(ScreenCountAsk.cardName("") == nil)
        #expect(ScreenCountAsk.cardName(" Built-in Retina ") == "Built-in Retina")
        #expect(ScreenCountAsk.cardName("\u{00A0}Built-in Retina\u{00A0}") == "Built-in Retina")
        #expect(ScreenCountAsk.cardName("LG\nUltraFine") == "LG UltraFine")
        #expect(ScreenCountAsk.line(count: 1, name: "\u{200B}Built-in Retina") == "You have 1 screen, \u{200B}Built-in Retina.")
        #expect(ScreenCountAsk.line(count: 1, name: "\u{000B}Built-in Retina") == "You have 1 screen, \u{000B}Built-in Retina.")
        #expect(ScreenCountAsk.line(count: 1, name: "\u{3000}Built-in Retina") == "You have 1 screen, \u{3000}Built-in Retina.")
        #expect(ScreenCountAsk.line(count: 1, name: " Built-in Retina ") == "You have 1 screen, Built-in Retina.")
        #expect(ScreenCountAsk.line(count: 1, name: "\u{00A0}Built-in Retina\u{00A0}") == "You have 1 screen, Built-in Retina.")
        #expect(ScreenCountAsk.line(count: 1, name: " ") == "You have 1 screen.")
        #expect(ScreenCountAsk.line(count: 1, name: "\u{200B}") == "You have 1 screen, \u{200B}.")
        #expect(ScreenCountAsk.line(count: 2, name: "\u{200B}LG UltraFine") == "You have 2 screens. This one is \u{200B}LG UltraFine.")
        #expect(ScreenCountDraw.plan(count: 0, name: "\u{200B}Built-in") == nil)
        let kept = ScreenCountDraw.plan(count: 1, name: "\u{200B}Built-in Retina")
        #expect(kept?.name == "\u{200B}Built-in Retina")
        #expect(kept.map(cards) == ["Screens", "\u{200B}Built-in Retina", "1"])
        #expect(kept?.boltCaption(at: 0) == "Screens")
        #expect(kept?.boltCaption(at: ExplainBeatSchedule.gap) == "\u{200B}Built-in Retina")
        let vertical = ScreenCountDraw.plan(count: 1, name: "\u{000B}Built-in Retina")
        #expect(vertical?.name == "\u{000B}Built-in Retina")
        #expect(vertical.map(cards) == ["Screens", "\u{000B}Built-in Retina", "1"])
        let ideographic = ScreenCountDraw.plan(count: 1, name: "\u{3000}Built-in Retina")
        #expect(ideographic?.name == "\u{3000}Built-in Retina")
        #expect(ideographic.map(cards) == ["Screens", "\u{3000}Built-in Retina", "1"])
        let plain = ScreenCountDraw.plan(count: 1, name: " Built-in Retina ")
        #expect(plain?.name == "Built-in Retina")
        #expect(plain.map(cards) == ["Screens", "Built-in Retina", "1"])
        #expect(plain?.boltCaption(at: 0) == "Screens")
        #expect(plain?.boltCaption(at: ExplainBeatSchedule.gap) == "Built-in Retina")
        let blank = ScreenCountDraw.plan(count: 1, name: " \t\n\r\u{00A0}")
        #expect(blank?.name == "")
        #expect(blank.map(cards) == ["Screens", "1"])
        #expect(blank?.boltCaption(at: ExplainBeatSchedule.gap) == "1")
    }
}
