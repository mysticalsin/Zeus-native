import Foundation
import Testing
import WebKit
@testable import ZeusCore

/// The frame's own script, run by the real browser engine in a web view that is never shown. The pages are fixtures.
@MainActor
@Suite("Drawing frame in a web view", .serialized)
struct DrawingFrameBrowserTests {
    nonisolated private static let turn = "const beats = [{say:\"The key lifts each pin.\", seconds:5, from:{a:0}, to:{a:1}, focus:\"pin\", label:\"Pin\", labelAt:[900,200]}];"
    nonisolated private static let box = "<rect id=\"body\" x=\"400\" y=\"320\" width=\"40\" height=\"120\" fill=\"#d9822b\"></rect>"
    nonisolated private static let slide = "function pose(q) { move(\"body\", 0, mix(0, 60, q.a)); }"

    private func open(beats: String = turn, svg: String = "", art: String = "<g id=\"pin\">\(box)</g>", pose: String = slide) async throws -> Browser {
        let reply = "<title>How a lock works</title><script>\(beats)</script><svg\(svg)>\(art)</svg><script>\(pose)</script>"
        return try await Browser(html: try DrawingFrame.page(reply: reply).sealedHTML)
    }

    @Test func aPartThatSwingsOutAndBackStaysInThePicture() async throws {
        let page = try await open(
            beats: "const beats = [{say:\"The crank turns once.\", seconds:5, from:{a:0}, to:{a:360}, focus:\"pin\"}];",
            art: "<g id=\"case\"><rect x=\"300\" y=\"500\" width=\"1000\" height=\"270\"></rect></g><g id=\"pin\"><rect id=\"body\" x=\"700\" y=\"440\" width=\"200\" height=\"60\"></rect></g>",
            pose: "function pose(q) { move(\"body\", 0, -300 * (1 - Math.cos(q.a * Math.PI / 180)) / 2); }")
        for time in stride(from: 0.0, through: 5, by: 0.25) {
            let edges = try await page.edges(of: "body", at: time)
            #expect(edges.top > 85 && edges.bottom < 800, "\(time): \(edges)")
        }
    }

    @Test func theFitLooksAtWhatCanBeSeen() async throws {
        // A tank whose water is far taller than the window it is seen through.
        let tank = try await open(art: """
        <defs><clipPath id="window"><rect x="200" y="200" width="1200" height="500"></rect></clipPath></defs>
        <g id="case"><rect id="tank" x="200" y="200" width="1200" height="500"></rect></g>
        <g id="pin"><g clip-path="url(#window)"><rect id="body" x="200" y="400" width="1200" height="1600"></rect></g></g>
        """)
        let edges = try await tank.edges(of: "tank", at: 0)
        #expect(edges.top > 85 && edges.bottom < 800, "\(edges)")
        #expect(edges.bottom - edges.top > 495, "the tank is not shrunk for water nobody sees: \(edges)")
        // A turning wheel is no bigger than a still one.
        let wheel = try await open(art: "<g id=\"pin\"><g id=\"body\"><circle cx=\"800\" cy=\"445\" r=\"335\"></circle></g></g>",
                                   pose: "function pose(q) { move(\"body\", 0, 0, 45 * q.a, 800, 445); }")
        #expect(try await wheel.number("document.getElementById('z-art').transform.baseVal.getItem(1).matrix.a") > 0.97)
    }

    @Test(arguments: ["<rect x=\"500\" y=\"320\" width=\"40\" height=\"40\" display=\"none\"></rect>", "<path d=\"\"></path>"])
    func aShapeThatIsNotThereDoesNotStopTheDrawing(shape: String) async throws {
        let page = try await open(art: "<g id=\"pin\">\(DrawingFrameBrowserTests.box)\(shape)</g>")
        #expect(try await page.label() == "Pin")
    }

    @Test func theLeaderEndsOnThePartAndNotOnItsWindow() async throws {
        let page = try await open(art: """
        <g id="pin"><clipPath id="window"><rect x="0" y="120" width="1600" height="900"></rect></clipPath>
        <rect id="body" x="400" y="320" width="40" height="120" clip-path="url(#window)"></rect></g>
        """)
        let part = try await page.edges(of: "body", at: 2.5)
        let dot = try await page.number("Number(document.getElementById('z-dot').getAttribute('cy'))")
        #expect(dot >= part.top - 1 && dot <= part.bottom + 1, "\(dot) against \(part)")
    }

    @Test(arguments: ["const beats =", "let beats =", "var beats =", "window.beats =", "beats ="])
    func theLabelShowsHoweverTheBeatsAreDeclared(start: String) async throws {
        let page = try await open(beats: DrawingFrameBrowserTests.turn.replacingOccurrences(of: "const beats =", with: start))
        #expect(try await page.label() == "Pin")
        #expect(try await page.number("window.beats.length") == 1)
        #expect(try await page.number("Object.keys(window.beats[0]).length") == 5)
    }

    @Test(arguments: [
        "const mix = (a, b, t) => a + (b - a) * t; \(slide)",
        "function set(id, o) { const e = document.getElementById(id); for (const k in o) e.setAttribute(k, o[k]); } function pose(q) { set(\"body\", {y: 320 + q.a}); }",
        "const $ = 1; const move = () => {}; function pose(q) { }",
    ])
    func aModelMayBringItsOwnHelpers(pose: String) async throws {
        let page = try await open(pose: pose)
        #expect(try await page.number("window.duration") == 5)
        #expect(try await page.label() == "Pin")
    }

    @Test func looksSetOnTheWholeDrawingOrOnAPartAreKept() async throws {
        let page = try await open(svg: " viewBox=\"0 0 1600 900\" fill=\"none\" stroke='#222222' stroke-width=\"6\"", art: """
        <defs><filter id="shadow"><feDropShadow dx="4" dy="4"></feDropShadow></filter></defs>
        <g id="pin" filter="url(#shadow)"><path id="body" d="M400 300 L900 300 L900 600"></path></g>
        """)
        #expect(try await page.text("getComputedStyle(document.getElementById('body')).fill") == "none")
        #expect(try await page.text("getComputedStyle(document.getElementById('body')).strokeWidth") == "6px")
        #expect(try await page.text("document.getElementById('pin').getAttribute('filter')") == "url(#shadow)")
    }

    @Test func theSameTimeGivesTheSamePictureWhateverCameBefore() async throws {
        let page = try await open()
        let there = "window.seek(1.7); document.querySelector('svg').outerHTML"
        let first = try await page.text(there)
        _ = try await page.text("window.seek(4.9); window.seek(0.2); ''")
        #expect(try await page.text(there) == first)
    }

    @Test func aPartWithManyShapesAndALongSentenceStayQuick() async throws {
        let dots = (0..<1500).map { "<circle cx=\"\(200 + $0 % 60 * 20)\" cy=\"\(200 + $0 / 60 * 20)\" r=\"8\"></circle>" }.joined()
        let page = try await open(art: "<g id=\"pin\"><rect id=\"body\" x=\"1\" y=\"1\" width=\"9\" height=\"9\"></rect>\(dots)</g>")
        let each = try await page.number("(() => { const s = performance.now(); for (let i = 0; i < 20; i++) window.seek(i / 5); return (performance.now() - s) / 20 })()")
        #expect(each < 60, "\(each) ms for one picture")
        let words = String(repeating: "pin ", count: 30_000)
        let long = try await open(beats: DrawingFrameBrowserTests.turn.replacingOccurrences(of: "The key lifts each pin.", with: words))
        #expect(try await long.number("window.duration") == 5)
    }
}

/// One page in a web view that is never shown.
@MainActor
private final class Browser: NSObject, WKNavigationDelegate {
    struct Edges { var top: Double, bottom: Double }

    private let view: WKWebView
    private var loaded = false

    init(html: String) async throws {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.defaultWebpagePreferences.isLockdownModeEnabled = true
        view = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 450), configuration: configuration)
        super.init()
        view.navigationDelegate = self
        view.loadHTMLString(html, baseURL: nil)
        let end = ContinuousClock.now + .seconds(30)
        while !loaded, ContinuousClock.now < end { try await Task.sleep(for: .milliseconds(10)) }
        try #require(loaded, "the page did not load in 30 seconds")
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { loaded = true }

    func text(_ script: String) async throws -> String { try #require(try await view.evaluateJavaScript(script) as? String) }
    func number(_ script: String) async throws -> Double { try #require(try await view.evaluateJavaScript(script) as? Double) }

    /// What the label says in the middle of the first beat, or nothing when it is hidden.
    func label() async throws -> String {
        try await text("window.seek(2.5); (e => e.getAttribute('visibility') === 'visible' ? e.textContent : '')(document.getElementById('z-label'))")
    }

    /// Top and bottom of a shape in the 1600 by 900 picture.
    func edges(of id: String, at time: Double) async throws -> Edges {
        let scale = 2.0
        let top = try await number("window.seek(\(time)); document.getElementById('\(id)').getBoundingClientRect().top")
        let bottom = try await number("document.getElementById('\(id)').getBoundingClientRect().bottom")
        return Edges(top: top * scale, bottom: bottom * scale)
    }
}
