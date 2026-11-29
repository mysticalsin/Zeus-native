import Foundation
import Testing
@testable import ZeusCore

/// The command bar keeps a zero-width space on a title.
/// Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Command bar filter")
struct CommandBarFilterTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(CommandBarFilter.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(CommandBarFilter.blankScalars.count == 5)
        #expect(CommandBarFilter.blankScalars.contains(" "))
        #expect(CommandBarFilter.blankScalars.contains("\t"))
        #expect(CommandBarFilter.blankScalars.contains("\n"))
        #expect(CommandBarFilter.blankScalars.contains("\r"))
        #expect(CommandBarFilter.blankScalars.contains("\u{00A0}"))
        #expect(!CommandBarFilter.blankScalars.contains("\u{200B}"))
        #expect(!CommandBarFilter.blankScalars.contains("\u{000B}"))
        #expect(!CommandBarFilter.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnACommandTitle() {
        #expect(CommandBarFilter.trimmedText("\u{200B}") == "\u{200B}")
        #expect(CommandBarFilter.trimmedText(" \u{200B} ") == "\u{200B}")
        #expect(CommandBarFilter.trimmedText("\t\u{200B}\n") == "\u{200B}")
        #expect(CommandBarFilter.trimmedText("\u{200B}Open an app") == "\u{200B}Open an app")
        #expect(CommandBarFilter.trimmedText("Open an app\u{200B}") == "Open an app\u{200B}")
        #expect(CommandBarFilter.trimmedText(" \t\n\r\u{00A0}") == "")
        #expect(CommandBarFilter.trimmedText("") == "")
        #expect(CommandBarFilter.trimmedText("\u{000B}") == "\u{000B}")
        #expect(CommandBarFilter.trimmedText("\u{3000}") == "\u{3000}")
        #expect(CommandBarFilter.trimmedText(" \tOpen an app\r\n") == "Open an app")
        #expect(CommandBarFilter.trimmedText("\u{00A0}Open an app\u{00A0}") == "Open an app")
        #expect(CommandBarFilter.trimmedText("Open an app") == "Open an app")
        #expect(CommandBarFilter.trimmedText("\n") == "")
        #expect(CommandBarFilter.trimmedText("\r") == "")
        #expect(CommandBarFilter.trimmedText("\n\u{200B}\r") == "\u{200B}")
        #expect(CommandBarFilter.trimmedText("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(CommandBarFilter.trimmedText("Open\nan app") == "Open\nan app")
        #expect(CommandBarFilter.trimmedText("\u{000B}Type text") == "\u{000B}Type text")
        #expect(CommandBarFilter.trimmedText("\u{3000}Read the window") == "\u{3000}Read the window")
    }

    @Test func theBarKeepsTitlesThatContainTheQuery() {
        let titles = ["Open an app", "Read the window", "Type text", "  ", "Type slowly"]
        #expect(CommandBarFilter.shown(titles: titles, query: "win") == ["Read the window"])
        #expect(CommandBarFilter.shown(titles: titles, query: "  APP \n") == ["Open an app"])
        #expect(CommandBarFilter.shown(titles: titles, query: "") == ["Open an app", "Read the window", "Type text", "Type slowly"])
        #expect(CommandBarFilter.shown(titles: titles, query: " \t\n\r\u{00A0}") == ["Open an app", "Read the window", "Type text", "Type slowly"])
        #expect(CommandBarFilter.shown(titles: titles, query: "type") == ["Type text", "Type slowly"])
        #expect(CommandBarFilter.shown(titles: titles, query: "shelf") == [])
        #expect(CommandBarFilter.shown(titles: [" \tOpen an app\r\n"], query: "app") == ["Open an app"])
        #expect(CommandBarFilter.shown(titles: ["\u{200B}Open an app", "Open an app"], query: "\u{200B}") == ["\u{200B}Open an app"])
        #expect(CommandBarFilter.shown(titles: ["\u{200B}Open an app", "Open an app"], query: "") == ["\u{200B}Open an app", "Open an app"])
        #expect(CommandBarFilter.shown(titles: ["\u{000B}Type text"], query: "") == ["\u{000B}Type text"])
        #expect(CommandBarFilter.shown(titles: ["\u{3000}Read the window"], query: "read") == ["\u{3000}Read the window"])
        #expect(CommandBarFilter.shown(titles: ["Open\nan app"], query: "open") == ["Open\nan app"])
        #expect(CommandBarFilter.shown(titles: ["\u{00A0}Type text\u{00A0}"], query: "TYPE") == ["Type text"])
    }
}
