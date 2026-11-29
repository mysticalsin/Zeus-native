import Testing
@testable import ZeusCore

struct CalendarEventDrawTests {
    @Test func anEventShowsTheTitleThenTheTime() throws {
        let plan = try #require(CalendarEventDraw.plan(title: "Lunch with Ana", when: "1:00 PM"))
        let cards = plan.draw.marks.compactMap { mark -> String? in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
        #expect(cards == ["Calendar", "Lunch with Ana", "1:00 PM"])
        #expect(plan.boltCaption(at: 0) == "Calendar")
        #expect(plan.boltCaption(at: ExplainBeatSchedule.gap) == "Lunch with Ana")
        #expect(plan.boltCaption(at: ExplainBeatSchedule.gap * 2) == "1:00 PM")
        #expect(plan.guideBolt(at: 0) == TalkDraw.Point(x: 320, y: 320))
        #expect(plan.guideBolt(at: ExplainBeatSchedule.gap) == TalkDraw.Point(x: 920, y: 180))
        #expect(plan.guideBolt(at: ExplainBeatSchedule.gap * 2) == TalkDraw.Point(x: 920, y: 250))
    }

    @Test func aBlankTitleIsNotDrawnAndABlankTimeIsOmitted() throws {
        #expect(CalendarEventDraw.plan(title: "  ", when: "1:00 PM") == nil)
        #expect(CalendarEventDraw.plan(title: "\n", when: "All day") == nil)
        let plan = try #require(CalendarEventDraw.plan(title: "Dentist", when: "  "))
        let cards = plan.draw.marks.compactMap { mark -> String? in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
        #expect(cards == ["Calendar", "Dentist"])
        #expect(plan.boltCaption(at: ExplainBeatSchedule.gap * 3) == "Dentist")
    }
}

/// A zero-width space stays on the title and time trim inside `CalendarEventDraw`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Calendar event line box")
struct CalendarEventDrawLineBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(CalendarEventDrawLineBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(CalendarEventDrawLineBox.blankScalars.count == 5)
        #expect(CalendarEventDrawLineBox.blankScalars.contains(" "))
        #expect(CalendarEventDrawLineBox.blankScalars.contains("\t"))
        #expect(CalendarEventDrawLineBox.blankScalars.contains("\n"))
        #expect(CalendarEventDrawLineBox.blankScalars.contains("\r"))
        #expect(CalendarEventDrawLineBox.blankScalars.contains("\u{00A0}"))
        #expect(!CalendarEventDrawLineBox.blankScalars.contains("\u{200B}"))
        #expect(!CalendarEventDrawLineBox.blankScalars.contains("\u{000B}"))
        #expect(!CalendarEventDrawLineBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedLine() {
        let title = "Lunch with Ana"
        #expect(CalendarEventDrawLineBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(CalendarEventDrawLineBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(CalendarEventDrawLineBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(CalendarEventDrawLineBox.trimmedLine("\u{200B}" + title) == "\u{200B}" + title)
        #expect(CalendarEventDrawLineBox.trimmedLine(title + "\u{200B}") == title + "\u{200B}")
        #expect(CalendarEventDrawLineBox.trimmedLine("Lun\u{200B}ch") == "Lun\u{200B}ch")
        #expect(CalendarEventDrawLineBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(CalendarEventDrawLineBox.trimmedLine("") == "")
        #expect(CalendarEventDrawLineBox.trimmedLine("\u{000B}" + title) == "\u{000B}" + title)
        #expect(CalendarEventDrawLineBox.trimmedLine("\u{3000}" + title) == "\u{3000}" + title)
        #expect(CalendarEventDrawLineBox.trimmedLine(" \t" + title + "\r\n") == title)
        #expect(CalendarEventDrawLineBox.trimmedLine("\u{00A0}" + title + "\u{00A0}") == title)
        #expect(CalendarEventDrawLineBox.trimmedLine(title) == title)
        #expect(CalendarEventDrawLineBox.trimmedLine("\n") == "")
        #expect(CalendarEventDrawLineBox.trimmedLine("\r") == "")
        #expect(CalendarEventDrawLineBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(CalendarEventDrawLineBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(CalendarEventDrawLineBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(CalendarEventDrawLineBox.trimmedLine("\u{3000}") == "\u{3000}")
        #expect(CalendarEventDrawLineBox.trimmedLine("\u{000B}") == "\u{000B}")
        #expect(CalendarEventDrawLineBox.trimmedLine("a\nb") == "a\nb")
    }

    @Test func aZeroWidthSpaceStaysOnTheCalendarEvent() {
        func cards(_ plan: CalendarEventDraw?) -> [String]? {
            plan?.draw.marks.compactMap { mark in
                if case .card(_, let text) = mark.shape { return text }
                return nil
            }
        }
        let title = "Lunch with Ana"
        let kept = CalendarEventDraw.plan(title: "\u{200B}" + title, when: "1:00 PM")
        #expect(cards(kept) == ["Calendar", "\u{200B}" + title, "1:00 PM"])
        #expect(kept?.boltCaption(at: 0) == "Calendar")
        #expect(kept?.boltCaption(at: ExplainBeatSchedule.gap) == "\u{200B}" + title)
        let trailing = CalendarEventDraw.plan(title: title + "\u{200B}", when: "1:00 PM\u{200B}")
        #expect(cards(trailing) == ["Calendar", title + "\u{200B}", "1:00 PM\u{200B}"])
        #expect(trailing?.boltCaption(at: ExplainBeatSchedule.gap * 2) == "1:00 PM\u{200B}")
        let onlyMark = CalendarEventDraw.plan(title: "\u{200B}", when: "")
        #expect(cards(onlyMark) == ["Calendar", "\u{200B}"])
        #expect(onlyMark?.boltCaption(at: ExplainBeatSchedule.gap) == "\u{200B}")
        let vertical = CalendarEventDraw.plan(title: "\u{000B}", when: "\u{000B}")
        #expect(cards(vertical) == ["Calendar", "\u{000B}", "\u{000B}"])
        #expect(vertical?.boltCaption(at: ExplainBeatSchedule.gap) == "\u{000B}")
        let wide = CalendarEventDraw.plan(title: "\u{3000}", when: "\u{3000}")
        #expect(cards(wide) == ["Calendar", "\u{3000}", "\u{3000}"])
        #expect(wide?.boltCaption(at: ExplainBeatSchedule.gap) == "\u{3000}")
        #expect(CalendarEventDraw.plan(title: " \t\n\r\u{00A0}", when: "1:00 PM") == nil)
        let wrapped = CalendarEventDraw.plan(title: " \t" + title + "\r\n", when: "\u{00A0}1:00 PM\t")
        #expect(cards(wrapped) == ["Calendar", title, "1:00 PM"])
        #expect(wrapped?.boltCaption(at: 0) == "Calendar")
        #expect(wrapped?.boltCaption(at: ExplainBeatSchedule.gap) == title)
        #expect(wrapped?.boltCaption(at: ExplainBeatSchedule.gap * 2) == "1:00 PM")
        let folded = CalendarEventDraw.plan(title: "Lunch\nAna", when: "1:00 PM")
        #expect(cards(folded) == ["Calendar", "Lunch Ana", "1:00 PM"])
    }
}
