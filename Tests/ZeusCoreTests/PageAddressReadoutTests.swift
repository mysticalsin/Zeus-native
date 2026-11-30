import Testing
@testable import ZeusCore

@Suite("Page address readout")
struct PageAddressReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(PageAddressReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(PageAddressReadout.blankScalars.count == 5)
        #expect(PageAddressReadout.blankScalars.contains(" "))
        #expect(PageAddressReadout.blankScalars.contains("\t"))
        #expect(PageAddressReadout.blankScalars.contains("\n"))
        #expect(PageAddressReadout.blankScalars.contains("\r"))
        #expect(PageAddressReadout.blankScalars.contains("\u{00A0}"))
        #expect(!PageAddressReadout.blankScalars.contains("\u{200B}"))
        #expect(!PageAddressReadout.blankScalars.contains("\u{000B}"))
        #expect(!PageAddressReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(PageAddressReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(PageAddressReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(PageAddressReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(PageAddressReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(PageAddressReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(PageAddressReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(PageAddressReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(PageAddressReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(PageAddressReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(PageAddressReadout.trimmedNote("a\nb") == "a\nb")
        #expect(PageAddressReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(PageAddressReadout.trimmedNote("") == "")
        #expect(PageAddressReadout.trimmedNote(" lid ") == "lid")
        #expect(PageAddressReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func anUnofferedFieldStaysQuietAndTheAddressIsNotRead() {
        let secret = "https://user:SecretBuds@example.com/vault"
        #expect(PageAddressReadout.title(offered: false, raw: secret, note: secret) == "")
        #expect(PageAddressReadout.title(offered: false, raw: "javascript:alert(1)", note: "\u{200B}") == "")
        #expect(WebAddress.pageReadout(offered: false, raw: secret, note: secret) == "")
        let spoken = WebAddress.pageReadout(offered: false, raw: secret, note: "SecretBuds")
        #expect(spoken.isEmpty)
        #expect(!spoken.contains("Secret"))
        #expect(!spoken.contains("example.com"))
    }

    @Test func aPageSpeaksPage() {
        let secret = "https://user:SecretBuds@example.com/vault"
        #expect(PageAddressReadout.title(offered: true, raw: "https://example.com", note: "") == "Page")
        #expect(PageAddressReadout.title(offered: true, raw: "example.com", note: " \t\n\r\u{00A0}") == "Page")
        #expect(PageAddressReadout.title(offered: true, raw: "localhost:3000", note: "") == "Page")
        #expect(!PageAddressReadout.title(offered: true, raw: "https://example.com", note: "").contains("example"))
        #expect(!PageAddressReadout.title(offered: true, raw: secret, note: "").contains("Secret"))
        #expect(PageAddressReadout.title(offered: true, raw: "example.com", note: "\u{200B}") == "Page \u{200B}")
        #expect(PageAddressReadout.title(offered: true, raw: "example.com", note: " \u{200B} ") == "Page \u{200B}")
        #expect(PageAddressReadout.title(offered: true, raw: "example.com", note: "\t\u{200B}\n") == "Page \u{200B}")
        #expect(PageAddressReadout.title(offered: true, raw: "https://example.com", note: "\u{000B}") == "Page \u{000B}")
        #expect(PageAddressReadout.title(offered: true, raw: "localhost:3000", note: "\n\u{200B}\r") == "Page \u{200B}")
        #expect(WebAddress.pageReadout(offered: true, raw: "example.com", note: "\t\u{200B}\n") == "Page \u{200B}")
        #expect(PageAddressReadout.title(offered: true, raw: secret, note: "lid") == "Page lid")
        #expect(!PageAddressReadout.title(offered: true, raw: secret, note: "lid").contains("Secret"))
    }

    @Test func aRefusedAddressSpeaksRefused() {
        #expect(PageAddressReadout.title(offered: true, raw: "javascript:alert(1)", note: "") == "Refused")
        #expect(PageAddressReadout.title(offered: true, raw: "mailto:secret@example.com", note: "\u{3000}") == "Refused \u{3000}")
        #expect(PageAddressReadout.title(offered: true, raw: "", note: "\u{00A0}\u{3000}\u{00A0}") == "Refused \u{3000}")
        #expect(PageAddressReadout.title(offered: true, raw: "file:///etc/passwd", note: "\u{000B}") == "Refused \u{000B}")
        #expect(WebAddress.pageReadout(offered: true, raw: "data:text/html,hi", note: "\u{000B}lid") == "Refused \u{000B}lid")
        #expect(PageAddressReadout.title(offered: true, raw: "not a page", note: "\u{3000}lid") == "Refused \u{3000}lid")
        #expect(!PageAddressReadout.title(offered: true, raw: "javascript:alert(1)", note: "").contains("alert"))
        #expect(!PageAddressReadout.title(offered: true, raw: "mailto:secret@example.com", note: "").contains("secret"))
    }
}
