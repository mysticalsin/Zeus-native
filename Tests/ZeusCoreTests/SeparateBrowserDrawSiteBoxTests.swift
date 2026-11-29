import Foundation
import Testing
@testable import ZeusCore

/// A zero-width space stays on each site inside `SeparateBrowserAsk.siteCount`.
/// These tests name the blanks. Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank.
@Suite("Separate browser site box")
struct SeparateBrowserDrawSiteBoxTests {
    @Test func blankScalarsAreSpaceTabNewlineCarriageReturnAndNoBreakSpace() {
        #expect(SeparateBrowserDrawSiteBox.blankScalars == Set<Unicode.Scalar>([
            " ", "\t", "\n", "\r", "\u{00A0}",
        ]))
        #expect(SeparateBrowserDrawSiteBox.blankScalars.count == 5)
        #expect(SeparateBrowserDrawSiteBox.blankScalars.contains(" "))
        #expect(SeparateBrowserDrawSiteBox.blankScalars.contains("\t"))
        #expect(SeparateBrowserDrawSiteBox.blankScalars.contains("\n"))
        #expect(SeparateBrowserDrawSiteBox.blankScalars.contains("\r"))
        #expect(SeparateBrowserDrawSiteBox.blankScalars.contains("\u{00A0}"))
        #expect(!SeparateBrowserDrawSiteBox.blankScalars.contains("\u{200B}"))
        #expect(!SeparateBrowserDrawSiteBox.blankScalars.contains("\u{000B}"))
        #expect(!SeparateBrowserDrawSiteBox.blankScalars.contains("\u{3000}"))
    }

    @Test func aZeroWidthSpaceStaysOnTheTrimmedSite() {
        #expect(SeparateBrowserDrawSiteBox.trimmedSite("\u{200B}") == "\u{200B}")
        #expect(SeparateBrowserDrawSiteBox.trimmedSite(" \u{200B} ") == "\u{200B}")
        #expect(SeparateBrowserDrawSiteBox.trimmedSite("\t\u{200B}\n") == "\u{200B}")
        #expect(SeparateBrowserDrawSiteBox.trimmedSite("\u{200B}example.com") == "\u{200B}example.com")
        #expect(SeparateBrowserDrawSiteBox.trimmedSite("example.com\u{200B}") == "example.com\u{200B}")
        #expect(SeparateBrowserDrawSiteBox.trimmedSite("e\u{200B}x") == "e\u{200B}x")
        #expect(SeparateBrowserDrawSiteBox.trimmedSite(" \t\n\r\u{00A0}") == "")
        #expect(SeparateBrowserDrawSiteBox.trimmedSite("") == "")
        #expect(SeparateBrowserDrawSiteBox.trimmedSite("\u{000B}example.com") == "\u{000B}example.com")
        #expect(SeparateBrowserDrawSiteBox.trimmedSite("\u{3000}example.com") == "\u{3000}example.com")
        #expect(SeparateBrowserDrawSiteBox.trimmedSite(" \texample.com\r\n") == "example.com")
        #expect(SeparateBrowserDrawSiteBox.trimmedSite("\u{00A0}example.com\u{00A0}") == "example.com")
        #expect(SeparateBrowserDrawSiteBox.trimmedSite("example.com") == "example.com")
        #expect(SeparateBrowserDrawSiteBox.trimmedSite("\n") == "")
        #expect(SeparateBrowserDrawSiteBox.trimmedSite("\r") == "")
        #expect(SeparateBrowserDrawSiteBox.trimmedSite("\n\u{200B}\r") == "\u{200B}")
        #expect(SeparateBrowserDrawSiteBox.trimmedSite("\n\u{200B}\n") == "\u{200B}")
        #expect(SeparateBrowserDrawSiteBox.trimmedSite("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
    }

    @Test func aZeroWidthSpaceCountsAsASite() {
        #expect(SeparateBrowserAsk.siteCount("\u{200B}") == 1)
        #expect(SeparateBrowserAsk.siteCount(" \u{200B} ") == 1)
        #expect(SeparateBrowserAsk.siteCount("\t\u{200B}\n") == 1)
        #expect(SeparateBrowserAsk.siteCount("\u{200B}example.com") == 1)
        #expect(SeparateBrowserAsk.siteCount("example.com\u{200B}") == 1)
        #expect(SeparateBrowserAsk.siteCount("ex\u{200B}.com") == 1)
        #expect(SeparateBrowserAsk.siteCount(" \t\n\r\u{00A0}") == 0)
        #expect(SeparateBrowserAsk.siteCount("") == 0)
        #expect(SeparateBrowserAsk.siteCount("\u{000B}") == 1)
        #expect(SeparateBrowserAsk.siteCount("\u{3000}") == 1)
        #expect(SeparateBrowserAsk.siteCount(" \texample.com\r\n") == 1)
        #expect(SeparateBrowserAsk.siteCount("\u{00A0}example.com\u{00A0}") == 1)
        #expect(SeparateBrowserAsk.siteCount("example.com") == 1)
        #expect(SeparateBrowserAsk.siteCount("\n") == 0)
        #expect(SeparateBrowserAsk.siteCount("\r") == 0)
        #expect(SeparateBrowserAsk.siteCount("\n\u{200B}\r") == 1)
        #expect(SeparateBrowserAsk.siteCount("\n\u{200B}\n") == 1)
        #expect(SeparateBrowserAsk.siteCount("\u{00A0}\u{200B}\u{00A0}") == 1)
        #expect(SeparateBrowserAsk.siteCount("a,\u{200B},b") == 3)
        #expect(SeparateBrowserAsk.siteCount("\u{00A0}") == 0)
        #expect(SeparateBrowserAsk.siteCount("\u{000B}example.com") == 1)
        #expect(SeparateBrowserAsk.siteCount("\u{3000}example.com") == 1)
    }
}
