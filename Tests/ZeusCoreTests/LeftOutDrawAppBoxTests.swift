import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on each app id inside `LeftOutAsk.appCount`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Left out app box")
struct LeftOutDrawAppBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(LeftOutDrawAppBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(LeftOutDrawAppBox.blankScalars.count == 5)
        #expect(LeftOutDrawAppBox.blankScalars.contains(" "))
        #expect(LeftOutDrawAppBox.blankScalars.contains("\t"))
        #expect(LeftOutDrawAppBox.blankScalars.contains("\n"))
        #expect(LeftOutDrawAppBox.blankScalars.contains("\r"))
        #expect(LeftOutDrawAppBox.blankScalars.contains("\u{00A0}"))
        #expect(!LeftOutDrawAppBox.blankScalars.contains("\u{200B}"))
        #expect(!LeftOutDrawAppBox.blankScalars.contains("\u{000B}"))
        #expect(!LeftOutDrawAppBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedApp() {
        #expect(LeftOutDrawAppBox.trimmedApp("\u{200B}") == "\u{200B}")
        #expect(LeftOutDrawAppBox.trimmedApp(" \u{200B} ") == "\u{200B}")
        #expect(LeftOutDrawAppBox.trimmedApp("\t\u{200B}\n") == "\u{200B}")
        #expect(LeftOutDrawAppBox.trimmedApp("\u{200B}App") == "\u{200B}App")
        #expect(LeftOutDrawAppBox.trimmedApp("App\u{200B}") == "App\u{200B}")
        #expect(LeftOutDrawAppBox.trimmedApp("A\u{200B}p") == "A\u{200B}p")
        #expect(LeftOutDrawAppBox.trimmedApp(" \t\n\r\u{00A0}") == "")
        #expect(LeftOutDrawAppBox.trimmedApp("") == "")
        #expect(LeftOutDrawAppBox.trimmedApp("\u{000B}App") == "\u{000B}App")
        #expect(LeftOutDrawAppBox.trimmedApp("\u{3000}App") == "\u{3000}App")
        #expect(LeftOutDrawAppBox.trimmedApp(" \tApp\r\n") == "App")
        #expect(LeftOutDrawAppBox.trimmedApp("\u{00A0}App\u{00A0}") == "App")
        #expect(LeftOutDrawAppBox.trimmedApp("App") == "App")
        #expect(LeftOutDrawAppBox.trimmedApp("\n") == "")
        #expect(LeftOutDrawAppBox.trimmedApp("\r") == "")
        #expect(LeftOutDrawAppBox.trimmedApp("\n\u{200B}\r") == "\u{200B}")
        #expect(LeftOutDrawAppBox.trimmedApp("\n\u{200B}\n") == "\u{200B}")
        #expect(LeftOutDrawAppBox.trimmedApp("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
    }

    @Test func aZeroWidthSpaceCountsAsAnApp() {
        #expect(LeftOutAsk.appCount("\u{200B}") == 1)
        #expect(LeftOutAsk.appCount(" \u{200B} ") == 1)
        #expect(LeftOutAsk.appCount("\t\u{200B}\n") == 1)
        #expect(LeftOutAsk.appCount("\u{200B}com.example.app") == 1)
        #expect(LeftOutAsk.appCount("com.example.app\u{200B}") == 1)
        #expect(LeftOutAsk.appCount("com\u{200B}.example") == 1)
        #expect(LeftOutAsk.appCount(" \t\n\r\u{00A0}") == 0)
        #expect(LeftOutAsk.appCount("") == 0)
        #expect(LeftOutAsk.appCount("\u{000B}") == 1)
        #expect(LeftOutAsk.appCount("\u{3000}") == 1)
        #expect(LeftOutAsk.appCount(" \tcom.example.app\r\n") == 1)
        #expect(LeftOutAsk.appCount("\u{00A0}com.example.app\u{00A0}") == 1)
        #expect(LeftOutAsk.appCount("com.example.app") == 1)
        #expect(LeftOutAsk.appCount("\n") == 0)
        #expect(LeftOutAsk.appCount("\r") == 0)
        #expect(LeftOutAsk.appCount("\n\u{200B}\r") == 1)
        #expect(LeftOutAsk.appCount("\n\u{200B}\n") == 1)
        #expect(LeftOutAsk.appCount("\u{00A0}\u{200B}\u{00A0}") == 1)
        #expect(LeftOutAsk.appCount("a,\u{200B},b") == 3)
        #expect(LeftOutAsk.appCount("\u{00A0}") == 0)
        #expect(LeftOutAsk.appCount("\u{000B}com.example.app") == 1)
        #expect(LeftOutAsk.appCount("\u{3000}com.example.app") == 1)
    }
}
