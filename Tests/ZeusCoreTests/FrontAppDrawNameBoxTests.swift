import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the name trim inside `FrontAppAsk.cardName`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Front app name box")
struct FrontAppDrawNameBoxTests {
    private func cards(_ plan: FrontAppDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(FrontAppDrawNameBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(FrontAppDrawNameBox.blankScalars.count == 5)
        #expect(FrontAppDrawNameBox.blankScalars.contains(" "))
        #expect(FrontAppDrawNameBox.blankScalars.contains("\t"))
        #expect(FrontAppDrawNameBox.blankScalars.contains("\n"))
        #expect(FrontAppDrawNameBox.blankScalars.contains("\r"))
        #expect(FrontAppDrawNameBox.blankScalars.contains("\u{00A0}"))
        #expect(!FrontAppDrawNameBox.blankScalars.contains("\u{200B}"))
        #expect(!FrontAppDrawNameBox.blankScalars.contains("\u{000B}"))
        #expect(!FrontAppDrawNameBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedName() {
        #expect(FrontAppDrawNameBox.trimmedName("\u{200B}") == "\u{200B}")
        #expect(FrontAppDrawNameBox.trimmedName(" \u{200B} ") == "\u{200B}")
        #expect(FrontAppDrawNameBox.trimmedName("\t\u{200B}\n") == "\u{200B}")
        #expect(FrontAppDrawNameBox.trimmedName("\u{200B}Safari") == "\u{200B}Safari")
        #expect(FrontAppDrawNameBox.trimmedName("Safari\u{200B}") == "Safari\u{200B}")
        #expect(FrontAppDrawNameBox.trimmedName("Sa\u{200B}fari") == "Sa\u{200B}fari")
        #expect(FrontAppDrawNameBox.trimmedName(" \t\n\r\u{00A0}") == "")
        #expect(FrontAppDrawNameBox.trimmedName("") == "")
        #expect(FrontAppDrawNameBox.trimmedName("\u{000B}Safari") == "\u{000B}Safari")
        #expect(FrontAppDrawNameBox.trimmedName("\u{3000}Safari") == "\u{3000}Safari")
        #expect(FrontAppDrawNameBox.trimmedName(" \tSafari\r\n") == "Safari")
        #expect(FrontAppDrawNameBox.trimmedName("\u{00A0}Safari\u{00A0}") == "Safari")
        #expect(FrontAppDrawNameBox.trimmedName("Safari") == "Safari")
        #expect(FrontAppDrawNameBox.trimmedName("\n") == "")
        #expect(FrontAppDrawNameBox.trimmedName("\r") == "")
        #expect(FrontAppDrawNameBox.trimmedName("\n\u{200B}\r") == "\u{200B}")
        #expect(FrontAppDrawNameBox.trimmedName("\n\u{200B}\n") == "\u{200B}")
        #expect(FrontAppDrawNameBox.trimmedName("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
    }

    @Test func aZeroWidthSpaceStaysOnAFrontAppName() {
        #expect(FrontAppAsk.cardName("\u{200B}") == "\u{200B}")
        #expect(FrontAppAsk.cardName(" \u{200B} ") == "\u{200B}")
        #expect(FrontAppAsk.cardName("\t\u{200B}\n") == "\u{200B}")
        #expect(FrontAppAsk.cardName("\u{200B}Safari") == "\u{200B}Safari")
        #expect(FrontAppAsk.cardName("Safari\u{200B}") == "Safari\u{200B}")
        #expect(FrontAppAsk.cardName("Sa\u{200B}fari") == "Sa\u{200B}fari")
        #expect(FrontAppAsk.cardName("\u{000B}Safari") == "\u{000B}Safari")
        #expect(FrontAppAsk.cardName("\u{3000}Safari") == "\u{3000}Safari")
        #expect(FrontAppAsk.cardName("\u{3000}") == "\u{3000}")
        #expect(FrontAppAsk.cardName("\u{000B}") == "\u{000B}")
        #expect(FrontAppAsk.cardName("\n") == nil)
        #expect(FrontAppAsk.cardName("\r") == nil)
        #expect(FrontAppAsk.cardName(" \t\n\r\u{00A0}") == nil)
        #expect(FrontAppAsk.cardName("") == nil)
        #expect(FrontAppAsk.cardName("   ") == nil)
        #expect(FrontAppAsk.cardName(" Safari ") == "Safari")
        #expect(FrontAppAsk.cardName("\u{00A0}Safari\u{00A0}") == "Safari")
        #expect(FrontAppAsk.line(name: "\u{200B}Safari") == "\u{200B}Safari is in front.")
        #expect(FrontAppAsk.line(name: "\u{000B}Safari") == "\u{000B}Safari is in front.")
        #expect(FrontAppAsk.line(name: "\u{3000}Safari") == "\u{3000}Safari is in front.")
        #expect(FrontAppAsk.line(name: " Safari ") == "Safari is in front.")
        #expect(FrontAppAsk.line(name: "\u{00A0}Safari\u{00A0}") == "Safari is in front.")
        #expect(FrontAppAsk.line(name: " ") == nil)
        #expect(FrontAppAsk.line(name: "\u{200B}") == "\u{200B} is in front.")
        let plan = FrontAppDraw.plan(name: "\u{200B}Safari")
        #expect(plan?.name == "\u{200B}Safari")
        #expect(plan.map(cards) == ["Front", "\u{200B}Safari"])
        let vertical = FrontAppDraw.plan(name: "\u{000B}Safari")
        #expect(vertical?.name == "\u{000B}Safari")
        #expect(vertical.map(cards) == ["Front", "\u{000B}Safari"])
        let ideographic = FrontAppDraw.plan(name: "\u{3000}Safari")
        #expect(ideographic?.name == "\u{3000}Safari")
        #expect(ideographic.map(cards) == ["Front", "\u{3000}Safari"])
        #expect(FrontAppDraw.plan(name: " \t\n\r\u{00A0}") == nil)
        #expect(FrontAppDraw.plan(name: "  ") == nil)
        let kept = FrontAppDraw.plan(name: "\u{200B}")
        #expect(kept?.name == "\u{200B}")
        #expect(kept.map(cards) == ["Front", "\u{200B}"])
    }
}
