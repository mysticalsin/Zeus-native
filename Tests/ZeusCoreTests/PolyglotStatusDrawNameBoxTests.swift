import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the name trim inside `PolyglotStatusAsk.cardName`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Polyglot status name box")
struct PolyglotStatusDrawNameBoxTests {
    private func cards(_ plan: PolyglotStatusDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(PolyglotStatusDrawNameBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(PolyglotStatusDrawNameBox.blankScalars.count == 5)
        #expect(PolyglotStatusDrawNameBox.blankScalars.contains(" "))
        #expect(PolyglotStatusDrawNameBox.blankScalars.contains("\t"))
        #expect(PolyglotStatusDrawNameBox.blankScalars.contains("\n"))
        #expect(PolyglotStatusDrawNameBox.blankScalars.contains("\r"))
        #expect(PolyglotStatusDrawNameBox.blankScalars.contains("\u{00A0}"))
        #expect(!PolyglotStatusDrawNameBox.blankScalars.contains("\u{200B}"))
        #expect(!PolyglotStatusDrawNameBox.blankScalars.contains("\u{000B}"))
        #expect(!PolyglotStatusDrawNameBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedName() {
        #expect(PolyglotStatusDrawNameBox.trimmedName("\u{200B}") == "\u{200B}")
        #expect(PolyglotStatusDrawNameBox.trimmedName(" \u{200B} ") == "\u{200B}")
        #expect(PolyglotStatusDrawNameBox.trimmedName("\t\u{200B}\n") == "\u{200B}")
        #expect(PolyglotStatusDrawNameBox.trimmedName("\u{200B}Portuguese") == "\u{200B}Portuguese")
        #expect(PolyglotStatusDrawNameBox.trimmedName("Portuguese\u{200B}") == "Portuguese\u{200B}")
        #expect(PolyglotStatusDrawNameBox.trimmedName("P\u{200B}ortuguese") == "P\u{200B}ortuguese")
        #expect(PolyglotStatusDrawNameBox.trimmedName(" \t\n\r\u{00A0}") == "")
        #expect(PolyglotStatusDrawNameBox.trimmedName("") == "")
        #expect(PolyglotStatusDrawNameBox.trimmedName("\u{000B}Portuguese") == "\u{000B}Portuguese")
        #expect(PolyglotStatusDrawNameBox.trimmedName("\u{3000}Portuguese") == "\u{3000}Portuguese")
        #expect(PolyglotStatusDrawNameBox.trimmedName(" \tPortuguese\r\n") == "Portuguese")
        #expect(PolyglotStatusDrawNameBox.trimmedName("\u{00A0}Portuguese\u{00A0}") == "Portuguese")
        #expect(PolyglotStatusDrawNameBox.trimmedName("Portuguese") == "Portuguese")
        #expect(PolyglotStatusDrawNameBox.trimmedName("\n") == "")
        #expect(PolyglotStatusDrawNameBox.trimmedName("\r") == "")
        #expect(PolyglotStatusDrawNameBox.trimmedName("\n\u{200B}\r") == "\u{200B}")
        #expect(PolyglotStatusDrawNameBox.trimmedName("\n\u{200B}\n") == "\u{200B}")
        #expect(PolyglotStatusDrawNameBox.trimmedName("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(PolyglotStatusDrawNameBox.trimmedName("a\nb") == "a\nb")
    }

    @Test func aZeroWidthSpaceStaysOnALanguageName() {
        #expect(PolyglotStatusAsk.cardName("\u{200B}") == "\u{200B}")
        #expect(PolyglotStatusAsk.cardName(" \u{200B} ") == "\u{200B}")
        #expect(PolyglotStatusAsk.cardName("\t\u{200B}\n") == "\u{200B}")
        #expect(PolyglotStatusAsk.cardName("\u{200B}Portuguese") == "\u{200B}Portuguese")
        #expect(PolyglotStatusAsk.cardName("Portuguese\u{200B}") == "Portuguese\u{200B}")
        #expect(PolyglotStatusAsk.cardName("\u{000B}Portuguese") == "\u{000B}Portuguese")
        #expect(PolyglotStatusAsk.cardName("\u{3000}Portuguese") == "\u{3000}Portuguese")
        #expect(PolyglotStatusAsk.cardName("\n") == nil)
        #expect(PolyglotStatusAsk.cardName(" \t\n\r\u{00A0}") == nil)
        #expect(PolyglotStatusAsk.cardName("") == nil)
        #expect(PolyglotStatusAsk.cardName(" Portuguese ") == "Portuguese")
        #expect(PolyglotStatusAsk.cardName("\u{00A0}Portuguese\u{00A0}") == "Portuguese")
        #expect(PolyglotStatusAsk.cardName("Portu\nguese") == "Portu guese")
        #expect(PolyglotStatusAsk.line(seen: true, phase: "Listening", language: "\u{200B}Portuguese") == "Polyglot is listening. It translates to \u{200B}Portuguese.")
        #expect(PolyglotStatusAsk.line(seen: true, phase: "Listening", language: "\u{000B}Portuguese") == "Polyglot is listening. It translates to \u{000B}Portuguese.")
        #expect(PolyglotStatusAsk.line(seen: true, phase: "Listening", language: "\u{3000}Portuguese") == "Polyglot is listening. It translates to \u{3000}Portuguese.")
        #expect(PolyglotStatusAsk.line(seen: true, phase: "Listening", language: " Portuguese ") == "Polyglot is listening. It translates to Portuguese.")
        #expect(PolyglotStatusAsk.line(seen: true, phase: "Listening", language: "\u{00A0}Portuguese\u{00A0}") == "Polyglot is listening. It translates to Portuguese.")
        #expect(PolyglotStatusAsk.line(seen: true, phase: "Ready", language: " ") == "Polyglot is ready.")
        #expect(PolyglotStatusAsk.line(seen: true, phase: "Ready", language: "\u{200B}") == "Polyglot is ready. It translates to \u{200B}.")
        let kept = PolyglotStatusDraw.plan(seen: true, phase: "Listening", language: "\u{200B}Portuguese")
        #expect(kept.name == "\u{200B}Portuguese")
        #expect(cards(kept) == ["Polyglot", "Listening", "\u{200B}Portuguese"])
        #expect(kept.boltCaption(at: 0) == "Polyglot")
        #expect(kept.boltCaption(at: ExplainBeatSchedule.gap) == "Listening")
        #expect(kept.boltCaption(at: ExplainBeatSchedule.gap * 2) == "\u{200B}Portuguese")
        let vertical = PolyglotStatusDraw.plan(seen: true, phase: "Listening", language: "\u{000B}Portuguese")
        #expect(vertical.name == "\u{000B}Portuguese")
        #expect(cards(vertical) == ["Polyglot", "Listening", "\u{000B}Portuguese"])
        let ideographic = PolyglotStatusDraw.plan(seen: true, phase: "Listening", language: "\u{3000}Portuguese")
        #expect(ideographic.name == "\u{3000}Portuguese")
        #expect(cards(ideographic) == ["Polyglot", "Listening", "\u{3000}Portuguese"])
        let plain = PolyglotStatusDraw.plan(seen: true, phase: "Listening", language: " Portuguese ")
        #expect(plain.name == "Portuguese")
        #expect(cards(plain) == ["Polyglot", "Listening", "Portuguese"])
        #expect(plain.boltCaption(at: 0) == "Polyglot")
        #expect(plain.boltCaption(at: ExplainBeatSchedule.gap) == "Listening")
        #expect(plain.boltCaption(at: ExplainBeatSchedule.gap * 2) == "Portuguese")
        let blank = PolyglotStatusDraw.plan(seen: true, phase: "Ready", language: " \t\n\r\u{00A0}")
        #expect(blank.name == "")
        #expect(cards(blank) == ["Polyglot", "Ready"])
        #expect(blank.boltCaption(at: ExplainBeatSchedule.gap) == "Ready")
        #expect(PolyglotStatusAsk.line(seen: true, phase: "Ready", language: " \t\n\r\u{00A0}") == "Polyglot is ready.")
    }
}
