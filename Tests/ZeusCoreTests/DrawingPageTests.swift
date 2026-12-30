import Foundation
import Testing
@testable import ZeusCore

/// A small page that keeps the whole contract. Tests change one thing in it at a time.
enum DrawingPageFixture {
    static let script = """
    // It doesn't play itself: Zeus owns the clock.
    window.beats = [
      {say: "Don't fetch (yet): turn the key.", seconds: 3, from: {a: 0}, to: {a: 90}, focus: "key"}
    ];
    window.duration = 3;
    function pose(q) { document.getElementById("key").setAttribute("transform", `rotate(${q.a})`); }
    window.seek = function (t) { pose({a: 30 * t}); };
    """

    static func page(head: String = "<style>text { font: 28px sans-serif } .dim { opacity: .4 }</style>",
                     drawing: String = "<g id=\"key\"><path d=\"M0 0 L10 10\" fill=\"url(#steel)\"/></g><text x=\"40\" y=\"60\">Key &amp; lock</text>",
                     body: String = "", script: String = script) -> String {
        """
        <!doctype html>
        <html lang="en"><head><meta charset="utf-8"><title>How a lock works</title>\(head)</head>
        <body><!-- the drawing --><svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1600 900">
        <defs><linearGradient id="steel"><stop offset="0" stop-color="#ccd"/></linearGradient></defs>
        \(drawing)</svg>\(body)<script>\(script)</script></body></html>
        """
    }
}

@Suite("Drawing page policy")
struct DrawingPageTests {
    private func refusals(_ html: String) -> [DrawingPage.Refusal] {
        do { _ = try DrawingPage(modelHTML: html); return [] } catch { return error.refusals }
    }

    private func has(_ html: String, _ rule: DrawingPage.Rule, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(refusals(html).contains { $0.rule == rule }, "expected \(rule), got \(refusals(html))",
                sourceLocation: sourceLocation)
    }

    @Test func aPageThatKeepsTheContractPasses() {
        #expect(refusals(DrawingPageFixture.page()) == [])
        #expect(refusals("\n" + DrawingPageFixture.page().replacingOccurrences(of: "<!doctype html>", with: "<!DOCTYPE HTML>")) == [])
        #expect(refusals(DrawingPageFixture.page(drawing: "<g id='a'><use href=\"#key\"/><rect width=5 height=5 /></g>")) == [])
    }

    @Test func theNetworkLockComesBeforeAnythingTheModelWrote() throws {
        let html = DrawingPageFixture.page()
        let sealed = try DrawingPage(modelHTML: html).sealedHTML
        #expect(sealed.hasSuffix(html))
        let lock = try #require(sealed.range(of: "Content-Security-Policy"))
        let model = try #require(sealed.range(of: html))
        #expect(lock.upperBound < model.lowerBound)
        for directive in ["default-src 'none'", "connect-src 'none'", "img-src 'none'", "frame-src 'none'", "worker-src 'none'",
                          "form-action 'none'", "base-uri 'none'"] {
            #expect(sealed.contains(directive))
        }
        #expect(!DrawingPage.contentSecurityPolicy.contains("unsafe-eval"))
        #expect(!DrawingPage.contentSecurityPolicy.contains("http"))
    }

    @Test(arguments: [
        "<iframe></iframe>", "<object></object>", "<embed>", "<form></form>", "<input>", "<img>", "<video></video>", "<audio></audio>",
        "<link rel=\"dns-prefetch\">", "<base>", "<a>out</a>", "<template></template>", "<noscript></noscript>", "<textarea></textarea>",
        "<math></math>", "<portal></portal>", "<canvas></canvas>", "<IFRAME></IFRAME>",
    ])
    func anElementThatIsNotOnTheListIsRefused(_ markup: String) {
        has(DrawingPageFixture.page(body: markup), .element)
    }

    @Test(arguments: [
        "<foreignObject></foreignObject>", "<image/>", "<a></a>", "<animate/>", "<set/>", "<animateTransform/>", "<feImage/>",
        "<script></script>", "<div></div>", "<p></p>",
    ])
    func aDrawingHoldsOnlyDrawingElements(_ markup: String) {
        has(DrawingPageFixture.page(drawing: "<g id=\"key\"></g>" + markup), .element)
    }

    @Test(arguments: [
        "<g onload=\"x()\"></g>", "<g ONCLICK=x()></g>", "<g/onmouseover=x()></g>", "<use href=\"https://a.example/x.svg#a\"/>",
        "<use href=\"//a.example/x\"/>", "<use xlink:href=\"data:image/svg+xml,a\"/>", "<use href=\"&#104;ttps:x\"/>",
        "<g src=\"x\"></g>", "<g xml:base=\"x\"></g>", "<g srcdoc=\"x\"></g>",
    ])
    func anAttributeThatRunsOrLoadsIsRefused(_ markup: String) {
        has(DrawingPageFixture.page(drawing: "<g id=\"key\"></g>" + markup), .attribute)
    }

    @Test(arguments: [
        "<style>@import 'x.css';</style>", "<style>@font-face { font-family: a }</style>", "<style>g { fill: url(x.png) }</style>",
        "<style>g { fill: URL( 'x.png' ) }</style>", "<style>g { fill: u\\72l(x.png) }</style>",
        "<style>g { background: image-set('x.png' 1x) }</style>", "<style>g { fill: url(/**/x) }</style>",
    ])
    func aStyleThatLoadsIsRefused(_ head: String) {
        has(DrawingPageFixture.page(head: head), .style)
    }

    @Test(arguments: [
        "@-webkit-keyframes k { to { opacity: 0 } }", "g { animation/**/: k 1s infinite }", "g { transition /* a */ : opacity 3s }",
        "g { animation\(String(repeating: " ", count: 60)): k 1s }", "g { animation: none, k 1s }", "g { -webkit-animation-name: k }",
    ])
    func aStyleThatMovesOnItsOwnIsRefused(_ css: String) {
        has(DrawingPageFixture.page(head: "<style>\(css)</style>"), .clock)
    }

    @Test func turningMotionOffIsFine() {
        #expect(refusals(DrawingPageFixture.page(head: "<style>g { transition: none; animation:none } p { animation: none !important }</style>")) == [])
    }

    @Test func aLoadingWordIsRefusedInAnyAttribute() {
        has(DrawingPageFixture.page(drawing: "<g id=\"key\"/><rect mask=\"image-set('//a.example/x.png' 1x)\"/>"), .style)
        has(DrawingPageFixture.page(drawing: "<g id=\"key\"/><rect style=\"a:\\\u{301}72\"/>"), .style)
        has(DrawingPageFixture.page(head: "<style>a { x:\u{600}&#65; }</style>"), .style)
    }

    /// WebKit stops nesting near 512 levels and moves what follows somewhere else.
    @Test func deepNestingIsRefused() {
        let deep = 510
        has(DrawingPageFixture.page(body: String(repeating: "<div>", count: deep) + String(repeating: "</div>", count: deep)), .markup)
        #expect(refusals(DrawingPageFixture.page(drawing: "<g id=\"key\">" + String(repeating: "<g>", count: 40)
                                                 + String(repeating: "</g>", count: 40) + "</g>")) == [])
    }

    /// Each copy of a copy doubles the work: 17 levels in 1 KB froze layout for 9 seconds.
    @Test func aCopyOfACopyIsRefused() {
        has(DrawingPageFixture.page(drawing: "<g id=\"key\"/><g id=\"a\"><rect/></g><g id=\"b\"><g><use href=\"#a\"/></g></g><use href=\"#b\"/>"), .shape)
        has(DrawingPageFixture.page(drawing: "<use href=\"#b\"/><g id=\"b\"><use href=\"#key\"/></g><g id=\"key\"/>"), .shape)
        #expect(refusals(DrawingPageFixture.page(drawing: "<g id=\"key\"><use href=\"#a\"/><use href=\"#a\"/></g><g id=\"a\"/>")) == [])
    }

    @Test func aStyleAttributeIsHeldToTheSameRule() {
        has(DrawingPageFixture.page(drawing: "<g id=\"key\" style=\"fill: url(x.png)\"></g>"), .style)
        has(DrawingPageFixture.page(drawing: "<g id=\"key\" fill=\"url(x.svg#a)\"></g>"), .style)
        has(DrawingPageFixture.page(drawing: "<g id=\"key\" style=\"fill: &#117;rl(x.png)\"></g>"), .style)
        #expect(refusals(DrawingPageFixture.page(drawing: "<g id=\"key\" style=\"fill: url('#steel'); opacity: .5\"></g>")) == [])
    }

    @Test(arguments: [
        "fetch('x')", "new XMLHttpRequest()", "new WebSocket('x')", "new EventSource('x')", "new RTCPeerConnection()",
        "new webkitRTCPeerConnection()", "navigator.sendBeacon('x')", "import('x')", "import x from 'x'", "new Worker('x')",
        "eval('x')", "new Function('x')", "localStorage.a = 1", "sessionStorage.a = 1", "indexedDB.open('x')", "document.cookie = 'a'",
        "window.open('x')", "location.href = 'x'", "location = 'x'", "webkit.messageHandlers.a", "parent.postMessage(1)",
        "document.write('x')", "new Image()", "new Audio()", "x.attachShadow({})", "document.createElement('iframe')",
        "el.innerHTML = x", "new DOMParser()", "alert('x')", "caches.keys()", "new WebTransport('x')",
    ])
    func aScriptThatReachesOutIsRefused(_ line: String) {
        has(DrawingPageFixture.page(script: DrawingPageFixture.script + "\n" + line), .script)
    }

    @Test(arguments: ["Math.random()", "Date.now()", "new Date()", "performance.now()", "requestAnimationFrame(f)", "setTimeout(f, 1)",
                      "setInterval(f, 1)", "el.animate([])"])
    func aPageThatKeepsItsOwnTimeIsRefused(_ line: String) {
        has(DrawingPageFixture.page(script: DrawingPageFixture.script + "\n" + line), .clock)
    }

    @Test func wordsInASentenceOrACommentAreNotCode() {
        let script = DrawingPageFixture.script + """

        /* import x from y; setTimeout(1) */
        const a = "The location = here, so import the date: new Date()."; // fetch(x)
        const b = 'It\\'s eval(x)';
        """
        #expect(refusals(DrawingPageFixture.page(script: script)) == [])
    }

    /// Code a careful author would write. Refusing it costs a second try of a minute or more.
    @Test(arguments: [
        "const open = (deg) => deg; open(0);", "const valve = { location: 1200, open(level) { return level }, performance: 3 }; valve.open(1);",
        "const label = `${3} kPa at the print (inlet), location = left, new Date()`;",
        "const a = 'x'.replace(/'/g, '’'); // it's", "const parts = 'a/b'.split(/[/*]/);", "const q = /\"/g; const half = 4 / 2 / 1;",
        "const l = [1, 2].map(x => x / 2), import_ = 1, cookies = 2;",
    ])
    func ordinaryCodeIsNotRefused(_ line: String) {
        #expect(refusals(DrawingPageFixture.page(script: line + DrawingPageFixture.script)) == [])
        #expect(refusals(DrawingPageFixture.page(script: DrawingPageFixture.script + "\n" + line)) == [])
    }

    @Test func codeInsideATemplateIsStillCode() {
        has(DrawingPageFixture.page(script: DrawingPageFixture.script + "\nconst a = `it's ${ `x ${fetch('a')}` } now`;"), .script)
        has(DrawingPageFixture.page(script: DrawingPageFixture.script + "\nconst a = /'/; fetch('a');"), .script)
    }

    @Test func anAddressIsRefusedWhereverItStands() {
        has(DrawingPageFixture.page(script: DrawingPageFixture.script + "\nconst a = 'https://a.example';"), .address)
        has(DrawingPageFixture.page(script: DrawingPageFixture.script + "\nconst a = 'wss://a.example';"), .address)
        has(DrawingPageFixture.page(body: "<p>http://a.example</p>"), .address)
        has(DrawingPageFixture.page(script: DrawingPageFixture.script + "\nconst a = 'http://www.w3.org/2000/svg.evil.example';"), .address)
        #expect(refusals(DrawingPageFixture.page(
            script: DrawingPageFixture.script + "\ndocument.createElementNS('http://www.w3.org/2000/svg', 'g');")) == [])
    }

    /// Each of these is read one way by a simple scanner and another way by a browser.
    @Test(arguments: [
        "<!--><iframe></iframe>-->", "<!---><iframe></iframe>-->", "<!-- a --!><iframe></iframe> -->", "<!-- never closed",
        "<![CDATA[<iframe>]]>", "<?xml version=\"1.0\"?>", "<!ENTITY x>", "</>", "<div", "<div a=\"", "<div></span></div>", "<div/>",
        "</p>", "<div></div", "<p title=\"a\"b=\"c\"></p>", "<p a=b\"c></p>",
    ])
    func markupABrowserMayReadDifferentlyIsRefused(_ markup: String) {
        has(DrawingPageFixture.page(body: markup), .markup)
    }

    @Test func textElementsCannotHideMarkup() {
        has(DrawingPageFixture.page(drawing: "<g id=\"key\"></g><style><g onload=x()></style>"), .markup)
        has(DrawingPageFixture.page(drawing: "<g id=\"key\"></g><title><g onload=x()></g></title>"), .markup)
        has(DrawingPageFixture.page(script: DrawingPageFixture.script + "\n// <!-- <script>"), .markup)
        has(DrawingPageFixture.page(script: DrawingPageFixture.script + "\u{0}"), .markup)
        has(DrawingPageFixture.page(head: "<style>text { fill: red }"), .markup)
    }

    @Test func aMetaTagMayOnlyNameTheTextEncodingOrTheViewport() {
        has(DrawingPageFixture.page(head: "<meta http-equiv=\"refresh\" content=\"0;url=x\">"), .attribute)
        has(DrawingPageFixture.page(head: "<meta name=\"referrer\" content=\"unsafe-url\">"), .attribute)
        has(DrawingPageFixture.page(head: "<meta charset=\"utf-7\">"), .attribute)
        #expect(refusals(DrawingPageFixture.page(head: "<meta name=\"viewport\" content=\"width=device-width\">")) == [])
    }

    @Test func thePageMustHoldOneDrawingOfTheRightSizeAndAScriptThatCanBeDriven() {
        has(DrawingPageFixture.page(body: "<svg viewBox=\"0 0 1600 900\"></svg>"), .shape)
        has(DrawingPageFixture.page().replacingOccurrences(of: "0 0 1600 900", with: "0 0 800 600"), .shape)
        has(DrawingPageFixture.page(script: "window.duration = 3; window.beats = [];"), .shape)
        has(DrawingPageFixture.page(script: "window.seek = () => {}; window.beats = [];"), .shape)
        has(DrawingPageFixture.page(script: "window.seek = () => {}; window.duration = 3;"), .shape)
        has("<html></html>", .shape)
        has("", .shape)
        has("Here is your page: " + DrawingPageFixture.page(), .shape)
    }

    @Test func aPageOverTheSizeLimitIsRefusedWithoutBeingRead() {
        let pad = String(repeating: "é", count: DrawingPage.maxBytes / 2)
        #expect(refusals(DrawingPageFixture.page(body: "<p>\(pad)</p><iframe>")).map(\.rule) == [.size])
        let fits = String(repeating: "a", count: DrawingPage.maxBytes - DrawingPageFixture.page(body: "<p></p>").utf8.count)
        #expect(refusals(DrawingPageFixture.page(body: "<p>\(fits)</p>")) == [])
    }

    @Test func refusalsSayWhatToChangeAndStayShort() {
        let many = String(repeating: "<iframe></iframe><form></form>", count: 200)
        let list = refusals(DrawingPageFixture.page(body: many))
        #expect(!list.isEmpty && list.count <= DrawingPage.maxRefusals)
        #expect(Set(list.map(\.detail)).count == list.count, "each problem is named once")
        #expect(list.allSatisfy { !$0.detail.isEmpty && $0.detail.count <= 200 })
        #expect(list.contains { $0.detail.contains("iframe") })
    }

    @Test func aPageCutOffAnywhereIsRefused() {
        let whole = DrawingPageFixture.page()
        #expect(refusals(whole + "<").map(\.rule) == [.markup])
        #expect(refusals(whole + "</").map(\.rule) == [.markup])
        let end = whole.utf8.count - "</script></body></html>".utf8.count
        for length in stride(from: 0, to: end, by: 7) {
            #expect(!refusals(String(decoding: whole.utf8.prefix(length), as: UTF8.self)).isEmpty, "cut at \(length)")
        }
    }

    /// Pages that make a careless reader search the rest of the page again and again.
    @Test(arguments: ["<!---->", "<script></script>", "<p>url(</p>", "<p>://</p>", "<p style=\"a\"></p>", "<p style=\"animation\"></p>",
                      "<iframe></iframe>", "<p>< </p>", "<p title=\"&amp;\"></p>"])
    func aPageFullOfOneThingIsReadQuickly(_ piece: String) {
        let room = DrawingPage.maxBytes - DrawingPageFixture.page().utf8.count
        let page = DrawingPageFixture.page(body: String(repeating: piece, count: room / piece.utf8.count))
        #expect(page.utf8.count <= DrawingPage.maxBytes)
        let time = ContinuousClock().measure { _ = refusals(page) }
        #expect(time < .seconds(10), "took \(time)")
        let words = "<style>" + String(repeating: "animation", count: room / 9 - 2) + "</style>"
        #expect(ContinuousClock().measure { _ = refusals(DrawingPageFixture.page(head: words)) } < .seconds(10))
    }

    @Test func hostileNoiseNeverCrashesTheReader() {
        let base = Array(DrawingPageFixture.page().utf8)
        var state: UInt64 = 7
        func next(_ bound: Int) -> Int { state = state &* 6364136223846793005 &+ 1442695040888963407; return Int((state >> 33) % UInt64(bound)) }
        let marks = Array("<>\"'/!-=&\\`{}\u{0}".utf8)
        for _ in 0..<400 {
            var bytes = base
            for _ in 0...next(4) { bytes[next(bytes.count)] = marks[next(marks.count)] }
            if next(3) == 0 { bytes.removeLast(next(bytes.count)) }
            _ = refusals(String(decoding: bytes, as: UTF8.self))
        }
    }
}
