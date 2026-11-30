import Testing
@testable import ZeusCore

@Suite("Link clean readout")
struct LinkCleanReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(LinkCleanReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(LinkCleanReadout.blankScalars.count == 5)
        #expect(LinkCleanReadout.blankScalars.contains(" "))
        #expect(LinkCleanReadout.blankScalars.contains("\t"))
        #expect(LinkCleanReadout.blankScalars.contains("\n"))
        #expect(LinkCleanReadout.blankScalars.contains("\r"))
        #expect(LinkCleanReadout.blankScalars.contains("\u{00A0}"))
        #expect(!LinkCleanReadout.blankScalars.contains("\u{200B}"))
        #expect(!LinkCleanReadout.blankScalars.contains("\u{000B}"))
        #expect(!LinkCleanReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(LinkCleanReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(LinkCleanReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(LinkCleanReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(LinkCleanReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(LinkCleanReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(LinkCleanReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(LinkCleanReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(LinkCleanReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(LinkCleanReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(LinkCleanReadout.trimmedNote("a\nb") == "a\nb")
        #expect(LinkCleanReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(LinkCleanReadout.trimmedNote("") == "")
        #expect(LinkCleanReadout.trimmedNote(" lid ") == "lid")
        #expect(LinkCleanReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func aNonLinkStaysQuietAndTheSiteNameIsNotRead() {
        #expect(LinkCleanReadout.title(raw: "not a link", note: "Secret Site") == "")
        #expect(LinkCleanReadout.title(raw: "mailto:a@b.c?utm_source=x", note: "\u{200B}") == "")
        #expect(LinkCleanReadout.title(raw: "\u{200B}https://secret.example/a?id=4", note: "Secret Site") == "")
        #expect(LinkClean.cleanReadout("not a link", note: "Secret Site") == "")
        let kept = LinkCleanReadout.title(raw: "https://secret.example/a?id=4", note: "")
        #expect(kept == "Kept")
        #expect(!kept.contains("secret"))
        #expect(!kept.contains("Secret"))
    }

    @Test func aKeptLinkSpeaksKeptAndANoteKeepsTheThreeScalars() {
        #expect(LinkCleanReadout.title(raw: "https://example.com/a?id=4", note: " \t\n\r\u{00A0}") == "Kept")
        #expect(LinkCleanReadout.title(raw: " \t\n\r\u{00A0}https://example.com/a?id=4\u{00A0} ", note: " lid ") == "Kept lid")
        #expect(LinkCleanReadout.title(raw: "https://example.com/a?id=4", note: "\u{200B}") == "Kept \u{200B}")
        #expect(LinkCleanReadout.title(raw: " https://example.com/a?id=4 ", note: " \u{200B} ") == "Kept \u{200B}")
        #expect(LinkClean.cleanReadout("https://example.com/a?id=4", note: "\t\u{200B}\n") == "Kept \u{200B}")
    }

    @Test func aRewrittenQuerySpeaksCleaned() {
        let raw = "https://example.com/a?utm_source=news&id=4&fbclid=abc&keep=yes#part"
        #expect(LinkCleanReadout.title(raw: raw, note: "") == "Cleaned")
        #expect(LinkCleanReadout.title(raw: raw, note: "lid") == "Cleaned lid")
        #expect(LinkCleanReadout.title(raw: raw, note: "\u{000B}") == "Cleaned \u{000B}")
        #expect(LinkCleanReadout.title(raw: raw, note: "\n\u{200B}\r") == "Cleaned \u{200B}")
        #expect(LinkClean.cleanReadout(raw, note: "\u{000B}lid") == "Cleaned \u{000B}lid")
    }

    @Test func aClearedQuerySpeaksPlain() {
        let raw = "https://example.com/a?gclid=1&mc_cid=2"
        #expect(LinkCleanReadout.title(raw: raw, note: "") == "Plain")
        #expect(LinkCleanReadout.title(raw: raw, note: " \t\n\r\u{00A0}") == "Plain")
        #expect(LinkCleanReadout.title(raw: raw, note: "\u{3000}") == "Plain \u{3000}")
        #expect(LinkCleanReadout.title(raw: raw, note: "\u{00A0}\u{3000}\u{00A0}") == "Plain \u{3000}")
        #expect(LinkClean.cleanReadout(raw, note: "\u{3000}lid") == "Plain \u{3000}lid")
    }
}
