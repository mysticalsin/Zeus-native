import Testing
@testable import ZeusCore

@Suite("Link clean")
struct LinkCleanTests {
    @Test func trackingParametersDropAndTheFragmentStays() {
        let raw = "https://example.com/a?utm_source=news&id=4&fbclid=abc&keep=yes#part"
        #expect(LinkClean.cleaned(raw) == "https://example.com/a?id=4&keep=yes#part")
        let only = "https://example.com/a?gclid=1&mc_cid=2"
        let cleaned = LinkClean.cleaned(only)
        #expect(cleaned?.contains("gclid") == false)
        #expect(cleaned?.contains("mc_cid") == false)
        #expect(cleaned?.contains("?") == false)
        #expect(cleaned?.hasPrefix("https://example.com/a") == true)
    }

    @Test func aNonLinkIsLeftAlone() {
        #expect(LinkClean.cleaned("not a link") == nil)
        #expect(LinkClean.cleaned("mailto:a@b.c?utm_source=x") == nil)
        let plain = "https://example.com/a?id=4"
        #expect(LinkClean.cleaned(plain) == plain)
    }

    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(LinkCleanBlankBox.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(LinkCleanBlankBox.blankScalars.count == 5)
        #expect(LinkCleanBlankBox.blankScalars.contains(" "))
        #expect(LinkCleanBlankBox.blankScalars.contains("\t"))
        #expect(LinkCleanBlankBox.blankScalars.contains("\n"))
        #expect(LinkCleanBlankBox.blankScalars.contains("\r"))
        #expect(LinkCleanBlankBox.blankScalars.contains("\u{00A0}"))
        #expect(!LinkCleanBlankBox.blankScalars.contains("\u{200B}"))
        #expect(!LinkCleanBlankBox.blankScalars.contains("\u{000B}"))
        #expect(!LinkCleanBlankBox.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedLineKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(LinkCleanBlankBox.trimmedLine("\u{200B}") == "\u{200B}")
        #expect(LinkCleanBlankBox.trimmedLine(" \u{200B} ") == "\u{200B}")
        #expect(LinkCleanBlankBox.trimmedLine("\t\u{200B}\n") == "\u{200B}")
        #expect(LinkCleanBlankBox.trimmedLine("\u{000B}") == "\u{000B}")
        #expect(LinkCleanBlankBox.trimmedLine("\u{3000}") == "\u{3000}")
        #expect(LinkCleanBlankBox.trimmedLine("\n\u{200B}\r") == "\u{200B}")
        #expect(LinkCleanBlankBox.trimmedLine("\n\u{200B}\n") == "\u{200B}")
        #expect(LinkCleanBlankBox.trimmedLine("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(LinkCleanBlankBox.trimmedLine("a\u{200B}b") == "a\u{200B}b")
        #expect(LinkCleanBlankBox.trimmedLine("a\nb") == "a\nb")
        #expect(LinkCleanBlankBox.trimmedLine(" \t\n\r\u{00A0}") == "")
        #expect(LinkCleanBlankBox.trimmedLine("") == "")
        #expect(LinkCleanBlankBox.trimmedLine(" https://example.com ") == "https://example.com")
        #expect(LinkCleanBlankBox.trimmedLine("\u{00A0}https://example.com\u{00A0}") == "https://example.com")
    }

    @Test func fiveScalarsComeOffAndTrackingStillDrops() {
        let padded = " \t\n\r\u{00A0}https://example.com/a?utm_source=news&id=4#part\u{00A0}\r\n"
        #expect(LinkClean.cleaned(padded) == "https://example.com/a?id=4#part")
        let nbsp = "\u{00A0}https://example.com/a?utm_source=news&id=4\u{00A0}"
        #expect(LinkClean.cleaned(nbsp) == "https://example.com/a?id=4")
        let broken = "\nhttps://example.com/a?fbclid=abc\r"
        #expect(LinkClean.cleaned(broken) == "https://example.com/a")
        let mixed = " \t\n\r\u{00A0}https://example.com/a?gclid=1&id=4\u{00A0}\r\n"
        #expect(LinkClean.cleaned(mixed) == "https://example.com/a?id=4")
        let plain = " \t\n\r\u{00A0}https://example.com/a?id=4\u{00A0} "
        #expect(LinkClean.cleaned(plain) == "https://example.com/a?id=4")
    }

    @Test func aZeroWidthSpaceIsNotPeeledOffALink() {
        #expect(LinkClean.cleaned("\u{200B}https://example.com/a?utm_source=news&id=4") == nil)
        #expect(LinkClean.cleaned("\u{000B}https://example.com/a?id=4") == nil)
        #expect(LinkClean.cleaned("\u{3000}https://example.com/a?id=4") == nil)
        #expect(LinkClean.cleaned("\u{200B}") == nil)
        let kept = "https://example.com/a?id=4\u{200B}"
        #expect(LinkClean.cleaned(kept) == kept)
        #expect(LinkClean.cleaned("https://example.com/a?utm_source=news&id=4#part\u{200B}")
            == "https://example.com/a?id=4#part%E2%80%8B")
        #expect(LinkClean.cleaned("https://example.com/a?utm_source=news&id=4\u{200B}")
            == "https://example.com/a?id=4%E2%80%8B")
    }

    @Test func clickTrackerRedirectorsUnwrapAndStripTracking() {
        let google = "https://www.google.com/url?q=https%3A%2F%2Fexample.com%2Fdocs%3Futm_source%3Dgoogle%26page%3D2&sa=D"
        #expect(LinkClean.cleaned(google) == "https://example.com/docs?page=2")

        let facebook = "https://l.facebook.com/l.php?u=https%3A%2F%2Fnews.example.com%2Fstory%3Ffbclid%3Dxyz%26id%3D9&h=AT1"
        #expect(LinkClean.cleaned(facebook) == "https://news.example.com/story?id=9")

        let instagram = "https://l.instagram.com/l.php?u=https%3A%2F%2Fshop.example.com%2Fitem%3Figshid%3D123"
        #expect(LinkClean.cleaned(instagram) == "https://shop.example.com/item")

        let safelinks = "https://nam12.safelinks.protection.outlook.com/?url=https%3A%2F%2Fzeus.example.com%2Fpr%3Futm_medium%3Demail%26tab%3Ddiff&data=05"
        #expect(LinkClean.cleaned(safelinks) == "https://zeus.example.com/pr?tab=diff")

        // Non-http redirect targets are never unwrapped.
        let badRedirect = "https://www.google.com/url?q=javascript%3Aalert(1)"
        #expect(LinkClean.cleaned(badRedirect)?.hasPrefix("https://www.google.com/url") == true)
    }
}
