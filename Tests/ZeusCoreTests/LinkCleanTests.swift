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
}
