import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on the name trim inside `UsageTodayAsk.cardName`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Usage today name box")
struct UsageTodayDrawNameBoxTests {
    private func cards(_ plan: UsageTodayDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    private func fact(_ name: String, today: Int = 980) -> UsageTodayFact {
        UsageTodayFact(name: name, today: today, hasData: true)
    }

    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(UsageTodayDrawNameBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(UsageTodayDrawNameBox.blankScalars.count == 5)
        #expect(UsageTodayDrawNameBox.blankScalars.contains(" "))
        #expect(UsageTodayDrawNameBox.blankScalars.contains("\t"))
        #expect(UsageTodayDrawNameBox.blankScalars.contains("\n"))
        #expect(UsageTodayDrawNameBox.blankScalars.contains("\r"))
        #expect(UsageTodayDrawNameBox.blankScalars.contains("\u{00A0}"))
        #expect(!UsageTodayDrawNameBox.blankScalars.contains("\u{200B}"))
        #expect(!UsageTodayDrawNameBox.blankScalars.contains("\u{000B}"))
        #expect(!UsageTodayDrawNameBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedName() {
        #expect(UsageTodayDrawNameBox.trimmedName("\u{200B}") == "\u{200B}")
        #expect(UsageTodayDrawNameBox.trimmedName(" \u{200B} ") == "\u{200B}")
        #expect(UsageTodayDrawNameBox.trimmedName("\t\u{200B}\n") == "\u{200B}")
        #expect(UsageTodayDrawNameBox.trimmedName("\u{200B}Claude") == "\u{200B}Claude")
        #expect(UsageTodayDrawNameBox.trimmedName("Claude\u{200B}") == "Claude\u{200B}")
        #expect(UsageTodayDrawNameBox.trimmedName("Cla\u{200B}ude") == "Cla\u{200B}ude")
        #expect(UsageTodayDrawNameBox.trimmedName(" \t\n\r\u{00A0}") == "")
        #expect(UsageTodayDrawNameBox.trimmedName("") == "")
        #expect(UsageTodayDrawNameBox.trimmedName("\u{000B}Claude") == "\u{000B}Claude")
        #expect(UsageTodayDrawNameBox.trimmedName("\u{3000}Claude") == "\u{3000}Claude")
        #expect(UsageTodayDrawNameBox.trimmedName(" \tClaude\r\n") == "Claude")
        #expect(UsageTodayDrawNameBox.trimmedName("\u{00A0}Claude\u{00A0}") == "Claude")
        #expect(UsageTodayDrawNameBox.trimmedName("Claude") == "Claude")
        #expect(UsageTodayDrawNameBox.trimmedName("\n") == "")
        #expect(UsageTodayDrawNameBox.trimmedName("\r") == "")
        #expect(UsageTodayDrawNameBox.trimmedName("\n\u{200B}\r") == "\u{200B}")
        #expect(UsageTodayDrawNameBox.trimmedName("\n\u{200B}\n") == "\u{200B}")
        #expect(UsageTodayDrawNameBox.trimmedName("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(UsageTodayDrawNameBox.trimmedName("\u{3000}") == "\u{3000}")
        #expect(UsageTodayDrawNameBox.trimmedName("\u{000B}") == "\u{000B}")
        #expect(UsageTodayDrawNameBox.trimmedName("a\nb") == "a\nb")
    }

    @Test func aZeroWidthSpaceStaysOnAUsageName() {
        #expect(UsageTodayAsk.cardName("\u{200B}") == "\u{200B}")
        #expect(UsageTodayAsk.cardName(" \u{200B} ") == "\u{200B}")
        #expect(UsageTodayAsk.cardName("\t\u{200B}\n") == "\u{200B}")
        #expect(UsageTodayAsk.cardName("\u{200B}Claude Code") == "\u{200B}Claude Code")
        #expect(UsageTodayAsk.cardName("Claude Code\u{200B}") == "Claude Code\u{200B}")
        #expect(UsageTodayAsk.cardName("\u{000B}Claude Code") == "\u{000B}Claude Code")
        #expect(UsageTodayAsk.cardName("\u{3000}Claude Code") == "\u{3000}Claude Code")
        #expect(UsageTodayAsk.cardName("\n") == nil)
        #expect(UsageTodayAsk.cardName(" \t\n\r\u{00A0}") == nil)
        #expect(UsageTodayAsk.cardName("") == nil)
        #expect(UsageTodayAsk.cardName(" Claude Code ") == "Claude Code")
        #expect(UsageTodayAsk.cardName("\u{00A0}Claude Code\u{00A0}") == "Claude Code")
        #expect(UsageTodayAsk.cardName("Claude\nCode") == "Claude Code")
        #expect(UsageTodayAsk.line(facts: [fact("\u{200B}Claude")]) == "\u{200B}Claude used 980 tokens today.")
        #expect(UsageTodayAsk.line(facts: [fact("\u{000B}Claude")]) == "\u{000B}Claude used 980 tokens today.")
        #expect(UsageTodayAsk.line(facts: [fact("\u{3000}Claude")]) == "\u{3000}Claude used 980 tokens today.")
        #expect(UsageTodayAsk.line(facts: [fact(" Claude ")]) == "Claude used 980 tokens today.")
        #expect(UsageTodayAsk.line(facts: [fact("\u{00A0}Claude\u{00A0}")]) == "Claude used 980 tokens today.")
        #expect(UsageTodayAsk.line(facts: [fact(" ")]) == "I can't read usage yet.")
        #expect(UsageTodayAsk.line(facts: [fact("\u{200B}")]) == "\u{200B} used 980 tokens today.")
        let kept = UsageTodayDraw.plan(facts: [fact("\u{200B}Claude")])
        #expect(kept.name == "\u{200B}Claude")
        #expect(cards(kept) == ["Usage", "\u{200B}Claude", "980"])
        #expect(kept.boltCaption(at: 0) == "Usage")
        #expect(kept.boltCaption(at: ExplainBeatSchedule.gap) == "\u{200B}Claude")
        #expect(kept.boltCaption(at: ExplainBeatSchedule.gap * 2) == "980")
        let vertical = UsageTodayDraw.plan(facts: [fact("\u{000B}Claude")])
        #expect(vertical.name == "\u{000B}Claude")
        #expect(cards(vertical) == ["Usage", "\u{000B}Claude", "980"])
        let ideographic = UsageTodayDraw.plan(facts: [fact("\u{3000}Claude")])
        #expect(ideographic.name == "\u{3000}Claude")
        #expect(cards(ideographic) == ["Usage", "\u{3000}Claude", "980"])
        let plain = UsageTodayDraw.plan(facts: [fact(" Claude ")])
        #expect(plain.name == "Claude")
        #expect(cards(plain) == ["Usage", "Claude", "980"])
        #expect(plain.boltCaption(at: 0) == "Usage")
        #expect(plain.boltCaption(at: ExplainBeatSchedule.gap) == "Claude")
        let blank = UsageTodayDraw.plan(facts: [fact(" \t\n\r\u{00A0}")])
        #expect(blank.name == "")
        #expect(cards(blank) == ["Usage", "Can't"])
        #expect(blank.boltCaption(at: ExplainBeatSchedule.gap) == "Can't")
    }
}
