import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the name trim inside `EarbudsStatusAsk.cardName`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Earbuds status name box")
struct EarbudsStatusDrawNameBoxTests {
    private func cards(_ plan: EarbudsStatusDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(EarbudsStatusDrawNameBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(EarbudsStatusDrawNameBox.blankScalars.count == 5)
        #expect(EarbudsStatusDrawNameBox.blankScalars.contains(" "))
        #expect(EarbudsStatusDrawNameBox.blankScalars.contains("\t"))
        #expect(EarbudsStatusDrawNameBox.blankScalars.contains("\n"))
        #expect(EarbudsStatusDrawNameBox.blankScalars.contains("\r"))
        #expect(EarbudsStatusDrawNameBox.blankScalars.contains("\u{00A0}"))
        #expect(!EarbudsStatusDrawNameBox.blankScalars.contains("\u{200B}"))
        #expect(!EarbudsStatusDrawNameBox.blankScalars.contains("\u{000B}"))
        #expect(!EarbudsStatusDrawNameBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedName() {
        #expect(EarbudsStatusDrawNameBox.trimmedName("\u{200B}") == "\u{200B}")
        #expect(EarbudsStatusDrawNameBox.trimmedName(" \u{200B} ") == "\u{200B}")
        #expect(EarbudsStatusDrawNameBox.trimmedName("\t\u{200B}\n") == "\u{200B}")
        #expect(EarbudsStatusDrawNameBox.trimmedName("\u{200B}Air") == "\u{200B}Air")
        #expect(EarbudsStatusDrawNameBox.trimmedName("Air\u{200B}") == "Air\u{200B}")
        #expect(EarbudsStatusDrawNameBox.trimmedName("A\u{200B}ir") == "A\u{200B}ir")
        #expect(EarbudsStatusDrawNameBox.trimmedName(" \t\n\r\u{00A0}") == "")
        #expect(EarbudsStatusDrawNameBox.trimmedName("") == "")
        #expect(EarbudsStatusDrawNameBox.trimmedName("\u{000B}Air") == "\u{000B}Air")
        #expect(EarbudsStatusDrawNameBox.trimmedName("\u{3000}Air") == "\u{3000}Air")
        #expect(EarbudsStatusDrawNameBox.trimmedName(" \tAir\r\n") == "Air")
        #expect(EarbudsStatusDrawNameBox.trimmedName("\u{00A0}Air\u{00A0}") == "Air")
        #expect(EarbudsStatusDrawNameBox.trimmedName("Air") == "Air")
        #expect(EarbudsStatusDrawNameBox.trimmedName("\n") == "")
        #expect(EarbudsStatusDrawNameBox.trimmedName("\r") == "")
        #expect(EarbudsStatusDrawNameBox.trimmedName("\n\u{200B}\r") == "\u{200B}")
        #expect(EarbudsStatusDrawNameBox.trimmedName("\n\u{200B}\n") == "\u{200B}")
        #expect(EarbudsStatusDrawNameBox.trimmedName("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
    }

    @Test func aZeroWidthSpaceStaysOnAnEarbudDeviceName() {
        #expect(EarbudsStatusAsk.cardName("\u{200B}") == "\u{200B}")
        #expect(EarbudsStatusAsk.cardName(" \u{200B} ") == "\u{200B}")
        #expect(EarbudsStatusAsk.cardName("\t\u{200B}\n") == "\u{200B}")
        #expect(EarbudsStatusAsk.cardName("\u{200B}Air") == "\u{200B}Air")
        #expect(EarbudsStatusAsk.cardName("Air\u{200B}") == "Air\u{200B}")
        #expect(EarbudsStatusAsk.cardName("\u{200B}Earbuds") == "\u{200B}Earbuds")
        #expect(EarbudsStatusAsk.cardName("Earbuds\u{200B}") == "Earbuds\u{200B}")
        #expect(EarbudsStatusAsk.cardName("\u{000B}Air") == "\u{000B}Air")
        #expect(EarbudsStatusAsk.cardName("\u{3000}Air") == "\u{3000}Air")
        #expect(EarbudsStatusAsk.cardName("\n") == nil)
        #expect(EarbudsStatusAsk.cardName(" \t\n\r\u{00A0}") == nil)
        #expect(EarbudsStatusAsk.cardName("") == nil)
        #expect(EarbudsStatusAsk.cardName(" Earbuds ") == nil)
        #expect(EarbudsStatusAsk.cardName("\u{00A0}Earbuds\u{00A0}") == nil)
        #expect(EarbudsStatusAsk.cardName(" Air ") == "Air")
        #expect(EarbudsStatusAsk.cardName("\u{00A0}Air\u{00A0}") == "Air")
        #expect(EarbudsStatusAsk.line(connected: true, name: "\u{200B}Air") == "\u{200B}Air connected.")
        #expect(EarbudsStatusAsk.line(connected: true, name: "\u{000B}Air") == "\u{000B}Air connected.")
        #expect(EarbudsStatusAsk.line(connected: true, name: "\u{3000}Air") == "\u{3000}Air connected.")
        #expect(EarbudsStatusAsk.line(connected: true, name: " Air ") == "Air connected.")
        #expect(EarbudsStatusAsk.line(connected: true, name: "\u{00A0}Air\u{00A0}") == "Air connected.")
        #expect(EarbudsStatusAsk.line(connected: true, name: " ") == "Earbuds connected.")
        #expect(EarbudsStatusAsk.line(connected: false, name: "\u{200B}Air") == "Earbuds disconnected.")
        let plan = EarbudsStatusDraw.plan(connected: true, name: "\u{200B}Air")
        #expect(plan.name == "\u{200B}Air")
        #expect(cards(plan) == ["Earbuds", "Connected", "\u{200B}Air"])
        let vertical = EarbudsStatusDraw.plan(connected: true, name: "\u{000B}Air")
        #expect(vertical.name == "\u{000B}Air")
        #expect(cards(vertical) == ["Earbuds", "Connected", "\u{000B}Air"])
        let ideographic = EarbudsStatusDraw.plan(connected: true, name: "\u{3000}Air")
        #expect(ideographic.name == "\u{3000}Air")
        #expect(cards(ideographic) == ["Earbuds", "Connected", "\u{3000}Air"])
        let title = EarbudsStatusDraw.plan(connected: true, name: "  Earbuds  ")
        #expect(title.name == "")
        #expect(cards(title) == ["Earbuds", "Connected"])
    }
}
