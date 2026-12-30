import Foundation

/// A drawing page written by a model, accepted only when Zeus can read it exactly the way a browser does.
///
/// This is the first of two locks. It refuses, in words the model can act on, anything a drawing has no use for: other
/// elements, addresses, event handlers, network and storage calls, a clock of its own. It cannot prove what a script
/// will do, so it is not what keeps a hostile page in: the web view that plays the page (no bridge, no data, no
/// navigation) and the network lock in `sealedHTML` do that.
///
/// Markup that a simple reader and a browser could read differently is refused, never guessed at.
public struct DrawingPage: Equatable, Sendable {
    public enum Rule: String, Equatable, Sendable {
        case size, shape, markup, element, attribute, style, script, clock, address
    }

    public struct Refusal: Equatable, Sendable {
        public var rule: Rule
        /// One plain sentence that tells the model what to change.
        public var detail: String
    }

    public struct Rejection: Error, Equatable, Sendable {
        public var refusals: [Refusal]
    }

    public static let maxBytes = 200 * 1024
    /// A page with more wrong than this is not going to be repaired from a longer list.
    public static let maxRefusals = 12

    /// Nothing loads and nothing connects. Inline script and style are allowed because the page is one file; `eval` is not.
    public static let contentSecurityPolicy = [
        "default-src 'none'", "script-src 'unsafe-inline'", "style-src 'unsafe-inline'", "img-src 'none'", "font-src 'none'",
        "media-src 'none'", "connect-src 'none'", "frame-src 'none'", "child-src 'none'", "worker-src 'none'", "object-src 'none'",
        "manifest-src 'none'", "form-action 'none'", "base-uri 'none'",
    ].joined(separator: "; ")

    /// The page to load. The network lock is the first thing the browser reads: by the time it meets the model's own
    /// doctype, `html` and `head` it is already inside a head, and ignores them.
    public let sealedHTML: String

    public init(modelHTML: String) throws(Rejection) {
        guard modelHTML.utf8.count <= Self.maxBytes else {
            throw Rejection(refusals: [Refusal(rule: .size, detail: "The page is over \(Self.maxBytes / 1024) KB. Draw it with less markup.")])
        }
        var reader = DrawingPageReader(modelHTML)
        reader.read()
        guard reader.refusals.isEmpty else { throw Rejection(refusals: reader.refusals) }
        sealedHTML = "<!doctype html><html><head><meta http-equiv=\"Content-Security-Policy\" content=\"\(Self.contentSecurityPolicy)\">" + modelHTML
    }
}

// MARK: - Reading the markup

/// A strict reader for the small part of HTML and SVG a drawing needs.
private struct DrawingPageReader {
    private(set) var refusals: [DrawingPage.Refusal] = []

    private let bytes: [UInt8]
    private let text: String
    private var at = 0
    /// Open elements, innermost last. `inDrawing` is true from an `svg` down.
    private var open: [(name: String, inDrawing: Bool, id: String)] = []
    /// Parts that hold a `use`, and parts a `use` points at. A part in both is a copy of copies.
    private var copying: Set<String> = []
    private var copied: Set<String> = []
    private var drawings = 0
    private var script = ""

    private static let page: Set<String> = [
        "html", "head", "title", "meta", "style", "body", "main", "div", "span", "p", "h1", "h2", "h3", "b", "i", "em", "strong", "br",
        "script", "svg",
    ]
    private static let drawing: Set<String> = [
        "svg", "g", "defs", "symbol", "use", "path", "rect", "circle", "ellipse", "line", "polyline", "polygon", "text", "tspan",
        "textpath", "title", "desc", "lineargradient", "radialgradient", "stop", "clippath", "mask", "pattern", "marker", "filter",
        "fegaussianblur", "feoffset", "feblend", "femerge", "femergenode", "feflood", "fecomposite", "fecolormatrix", "fedropshadow",
        "style",
    ]
    private static let void: Set<String> = ["meta", "br"]
    /// Far more than a drawing needs. A browser stops nesting near 512 and moves what follows somewhere else.
    private static let deepest = 100
    /// Their content is read as text here. A browser reads it as text or as markup depending on where the element
    /// stands, so it may not hold a `<` at all.
    private static let textOnly: Set<String> = ["title", "desc", "style"]
    private static let loading: Set<String> = [
        "src", "srcset", "srcdoc", "action", "formaction", "data", "ping", "background", "poster", "http-equiv", "xml:base", "manifest",
        "target", "download", "cite", "longdesc", "profile", "usemap", "codebase", "archive", "classid", "is",
    ]

    init(_ html: String) {
        text = html
        bytes = Array(html.utf8)
    }

    mutating func read() {
        let start = "<!doctype html>"
        at = bytes.firstIndex { !Self.isSpace($0) } ?? bytes.count
        guard matches(start, at: at) else {
            refuse(.shape, "Reply with the page only: it must start with <!doctype html>.")
            return
        }
        at += start.utf8.count
        checkAddresses()
        if bytes.contains(where: { ($0 < 0x20 && !Self.isSpace($0)) || $0 == 0x7F }) {
            refuse(.markup, "The page holds control characters. Remove them.")
            return
        }
        while at < bytes.count {
            if bytes[at] == UInt8(ascii: "<") {
                guard readMark() else { return }
            } else {
                at += 1
            }
        }
        if let left = open.last(where: { !["html", "head", "body"].contains($0.name) }) {
            refuse(.markup, "<\(Self.short(left.name))> is never closed.")
            return
        }
        checkScript()
        if let part = copying.intersection(copied).min() {
            refuse(.shape, "A <use> points at #\(Self.short(part)), which holds another <use>. Copy only plain shapes.")
        }
        if drawings != 1 { refuse(.shape, "The page must hold exactly one <svg>, not \(drawings).") }
    }

    /// Reads what starts at a `<`. False when the reader and a browser could part ways, which ends the reading.
    private mutating func readMark() -> Bool {
        guard at + 1 < bytes.count else { return stop("The page ends in the middle of an element.") }
        let next = bytes[at + 1]
        if matches("<!--", at: at) { return readComment() }
        if next == UInt8(ascii: "!") || next == UInt8(ascii: "?") {
            return stop("Only elements and ordinary comments may follow a <: remove the <\(Character(Unicode.Scalar(next))) declaration.")
        }
        if next == UInt8(ascii: "/") { return readEnd() }
        guard Self.isLetter(next) else {
            at += 1
            return true
        }
        return readStart()
    }

    private mutating func readComment() -> Bool {
        let body = at + 4
        guard let end = find("-->", from: body), !matches(">", at: body), !matches("->", at: body),
              find("--!>", from: body, before: end + 3) == nil
        else { return stop("A comment is not closed with a plain -->. Remove it.") }
        at = end + 3
        return true
    }

    private mutating func readEnd() -> Bool {
        at += 2
        let name = readName()
        skipSpace()
        guard !name.isEmpty, at < bytes.count, bytes[at] == UInt8(ascii: ">") else { return stop("A closing tag is malformed.") }
        at += 1
        guard let last = open.last, last.name == name else {
            return stop("</\(Self.short(name))> does not close the element that is open. Close every element in order.")
        }
        open.removeLast()
        return true
    }

    private mutating func readStart() -> Bool {
        at += 1
        let name = readName()
        guard at < bytes.count, Self.isSpace(bytes[at]) || bytes[at] == UInt8(ascii: "/") || bytes[at] == UInt8(ascii: ">") else {
            return stop("An element name is malformed.")
        }
        guard let (attributes, selfClosed) = readAttributes() else { return stop("The attributes of <\(Self.short(name))> are malformed.") }

        let inside = open.last?.inDrawing ?? false
        let allowed = inside ? Self.drawing : Self.page
        guard allowed.contains(name) else {
            // Nothing after an unknown element can be read with confidence: it may change how a browser reads the rest.
            refuse(.element, "<\(Self.short(name))> is not allowed \(inside ? "inside the drawing" : "on the page"). Use plain SVG shapes and text.")
            return skipUnknown(name, selfClosed: selfClosed, inside: inside)
        }
        check(attributes, of: name)

        if name == "svg", !inside {
            drawings += 1
            let box = attributes.first { $0.name == "viewbox" }?.value ?? ""
            if box.split(whereSeparator: { " ,\t\r\n".contains($0) }) != ["0", "0", "1600", "900"] {
                refuse(.shape, "The <svg> must have viewBox=\"0 0 1600 900\".")
            }
        }
        let id = attributes.first { $0.name == "id" }?.value ?? ""
        if name == "use" {
            copying.formUnion(open.map(\.id))
            copying.insert(id)
            copied.formUnion(attributes.filter { $0.name.hasSuffix("href") }.map { String($0.value.dropFirst()) })
        }
        if Self.void.contains(name) { return true }
        if selfClosed {
            guard inside || name == "svg" else { return stop("<\(name)/> does not close itself in HTML. Write <\(name)></\(name)>.") }
            return true
        }
        if name == "script" { return readScript() }
        if Self.textOnly.contains(name) { return readText(of: name) }
        return enter(name, inDrawing: inside || name == "svg", id: id)
    }

    /// Keeps reading after an unknown element so that one reply can name several problems. The page is already refused,
    /// so a wrong guess here only changes which problems are listed.
    private mutating func skipUnknown(_ name: String, selfClosed: Bool, inside: Bool) -> Bool {
        let void: Set<String> = ["img", "input", "embed", "link", "base", "source", "track", "wbr", "hr", "area", "col", "param"]
        if name == "script" { return readScript() }
        return selfClosed || void.contains(name) ? true : enter(name, inDrawing: inside, id: "")
    }

    private mutating func enter(_ name: String, inDrawing: Bool, id: String) -> Bool {
        guard open.count < Self.deepest else { return stop("Elements are nested more than \(Self.deepest) deep. Flatten them.") }
        open.append((name, inDrawing, id))
        return true
    }

    private mutating func readText(of name: String) -> Bool {
        let start = at
        guard let end = find("<", from: start), matches("</" + name, at: end) else {
            return stop("<\(name)> must hold plain text and be closed.")
        }
        at = end
        if name == "style" {
            let css = string(start..<end)
            if css.utf8.contains(UInt8(ascii: "&")) { refuse(.style, "Remove the & from <style>.") }
            checkStyle(css, sheet: true)
        }
        open.append((name, false, ""))
        return readEnd()
    }

    private mutating func readScript() -> Bool {
        let start = at
        guard let end = find("</script", from: start) else { return stop("<script> is never closed.") }
        // Either of these changes where a browser thinks the script ends.
        for mark in ["<!--", "<script"] where find(mark, from: start, before: end) != nil {
            return stop("The script holds \(mark). Remove it.")
        }
        script += string(start..<end) + "\n"
        at = end
        open.append(("script", false, ""))
        return readEnd()
    }

    // MARK: Attributes

    private typealias Attribute = (name: String, value: String)

    private mutating func readAttributes() -> (list: [Attribute], selfClosed: Bool)? {
        var list: [Attribute] = []
        while true {
            skipSpace()
            guard at < bytes.count else { return nil }
            if bytes[at] == UInt8(ascii: ">") {
                at += 1
                return (list, false)
            }
            if bytes[at] == UInt8(ascii: "/") {
                at += 1
                if at < bytes.count, bytes[at] == UInt8(ascii: ">") {
                    at += 1
                    return (list, true)
                }
                continue
            }
            let start = at
            while at < bytes.count, Self.isNamePart(bytes[at]) { at += 1 }
            guard at > start else { return nil }
            let name = string(start..<at).lowercased()
            let afterName = at
            skipSpace()
            guard at < bytes.count, bytes[at] == UInt8(ascii: "=") else {
                guard at > afterName || (at < bytes.count && (bytes[at] == UInt8(ascii: ">") || bytes[at] == UInt8(ascii: "/"))) else { return nil }
                list.append((name, ""))
                continue
            }
            at += 1
            skipSpace()
            guard let value = readValue() else { return nil }
            list.append((name, value))
        }
    }

    private mutating func readValue() -> String? {
        guard at < bytes.count else { return nil }
        let quote = bytes[at]
        if quote == UInt8(ascii: "\"") || quote == UInt8(ascii: "'") {
            guard let end = bytes[(at + 1)...].firstIndex(of: quote) else { return nil }
            let value = string((at + 1)..<end)
            at = end + 1
            guard at < bytes.count, Self.isSpace(bytes[at]) || bytes[at] == UInt8(ascii: ">") || bytes[at] == UInt8(ascii: "/") else { return nil }
            return value
        }
        let start = at
        while at < bytes.count, !Self.isSpace(bytes[at]), bytes[at] != UInt8(ascii: ">") {
            if "\"'<=`".utf8.contains(bytes[at]) { return nil }
            at += 1
        }
        return at > start ? string(start..<at) : nil
    }

    private mutating func check(_ attributes: [Attribute], of element: String) {
        let tag = Self.short(element)
        if element == "script", !attributes.isEmpty { refuse(.attribute, "<script> takes no attributes.") }
        if element == "meta" {
            let named = Dictionary(attributes.map { ($0.name, $0.value.lowercased()) }, uniquingKeysWith: { first, _ in first })
            let encoding = named == ["charset": "utf-8"]
            let viewport = named["name"] == "viewport" && Set(named.keys) == ["name", "content"]
            if !encoding, !viewport || named.count != attributes.count {
                refuse(.attribute, "<meta> may only set charset=\"utf-8\" or the viewport.")
            }
        }
        for (name, value) in attributes {
            let shown = Self.short(name)
            if name.hasPrefix("on") {
                refuse(.attribute, "Remove \(shown) from <\(tag)>: a drawing has no event handlers.")
            } else if Self.loading.contains(name) {
                if element != "meta" { refuse(.attribute, "Remove \(shown) from <\(tag)>: a drawing loads nothing.") }
            } else if name == "href" || name.hasSuffix(":href") {
                if value.range(of: "^#[A-Za-z][A-Za-z0-9_-]*$", options: .regularExpression) == nil {
                    refuse(.attribute, "\(shown) on <\(tag)> may only point at a part of this drawing, like \"#gear\".")
                }
            } else {
                if Self.hidesCharacters(value) {
                    refuse(name == "style" ? .style : .attribute, "Write \(shown) on <\(tag)> without character codes.")
                }
                checkStyle(value, sheet: name == "style")
            }
        }
    }

    /// True when the value holds a character reference other than the five plain ones.
    private static func hidesCharacters(_ value: String) -> Bool {
        value.utf8.contains(UInt8(ascii: "&")) && value.range(of: "&(?!amp;|lt;|gt;|quot;|apos;|#39;|\\s|$)", options: .regularExpression) != nil
    }

    // MARK: Style, script and addresses

    /// Attributes such as `fill` are read as CSS too, so every value is held to the loading rules. `sheet` adds the
    /// rule on motion, which only style sheets and `style` attributes can break.
    private mutating func checkStyle(_ css: String, sheet: Bool) {
        let css = css.lowercased()
        if css.utf8.contains(UInt8(ascii: "\\")) { refuse(.style, "Remove the backslash from the styles.") }
        if css.utf8.contains(UInt8(ascii: "(")), css.count(of: "url\\s*\\(") != css.count(of: "url\\(\\s*(['\"]?)#[a-z][a-z0-9_-]*\\1\\s*\\)") {
            refuse(.style, "url() may only point at a part of this drawing, like url(#steel).")
        }
        for word in ["@import", "@font-face", "@namespace", "image-set", "expression("] where css.contains(word) {
            refuse(.style, "Remove \(word) from the styles: a drawing loads nothing.")
        }
        guard sheet else { return }
        // A comment or a run of spaces may stand between a property and its colon.
        let plain = css.replacingOccurrences(of: "/\\*[\\s\\S]*?\\*/", with: " ", options: .regularExpression)
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let off = "(?! ?none ?(!important ?)?(;|\\}|$))"
        if plain.count(of: "@(-[a-z]+-)?keyframes") > 0 || plain.count(of: "(animation|transition)[a-z-]{0,40} ?:\(off)") > 0 {
            refuse(.clock, "Remove CSS animations and transitions: only window.seek(t) moves the drawing.")
        }
    }

    private static let reaching: [(pattern: String, name: String)] = [
        ("\\bfetch\\s*\\(", "fetch"), ("\\bXMLHttpRequest\\b", "XMLHttpRequest"), ("\\bWebSocket", "WebSocket"),
        ("\\bWebTransport\\b", "WebTransport"), ("\\bEventSource\\b", "EventSource"), ("\\b(webkit)?RTC[A-Z]\\w*", "RTCPeerConnection"),
        ("\\bsendBeacon\\b", "sendBeacon"), ("\\bimport\\b(\\s*[({*'\"]|\\s+\\w)", "import"), ("\\bnew\\s+\\w*Worker\\b", "workers"), ("\\bserviceWorker\\b", "workers"),
        ("\\beval\\s*\\(", "eval"), ("\\bFunction\\s*\\(", "Function()"), ("\\b(local|session)Storage\\b", "storage"),
        ("\\bindexedDB\\b", "storage"), ("\\bcaches\\s*\\.", "storage"), ("\\bdocument\\s*\\.\\s*cookie\\b", "cookies"),
        ("\\bwindow\\s*\\.\\s*(open|print)\\s*\\(", "window.open and window.print"),
        ("\\b(window|document|self|top|parent)\\s*\\.\\s*location\\b", "location"),
        ("(?<![.\\w$])(?<!const |let |var )location\\s*(=[^=>]|\\.\\s*(href|assign|replace|reload|hash)\\b)", "location"),
        ("\\bnavigator\\s*\\.", "navigator"), ("\\bwebkit\\s*\\.", "webkit"), ("\\bpostMessage\\b", "postMessage"),
        ("\\bdocument\\s*\\.\\s*write", "document.write"), ("\\bnew\\s+(Image|Audio|Option)\\b", "new Image or new Audio"),
        ("\\battachShadow\\b", "attachShadow"), ("\\bcreateElement\\s*\\(", "createElement (use createElementNS with the SVG namespace)"),
        ("\\b(innerHTML|outerHTML|insertAdjacentHTML|setHTMLUnsafe|srcdoc)\\b", "innerHTML (use createElementNS or textContent)"),
        ("\\bDOMParser\\b", "DOMParser"), ("(?<![.\\w$])(alert|confirm|prompt)\\s*\\(", "dialogs"),
    ]
    private static let timing: [(pattern: String, name: String)] = [
        ("\\bMath\\s*\\.\\s*random\\b", "Math.random"), ("\\bDate\\b", "Date"), ("\\bperformance\\s*\\.\\s*(now|timeOrigin|mark|measure)\\b", "performance"),
        ("\\brequest(AnimationFrame|IdleCallback)\\b", "requestAnimationFrame"), ("\\bsetTimeout\\b", "setTimeout"),
        ("\\bsetInterval\\b", "setInterval"), ("\\.\\s*animate\\s*\\(", "animate()"),
    ]

    private mutating func checkScript() {
        let code = DrawingScript.withoutWords(script)
        for (pattern, name) in Self.reaching where code.count(of: pattern) > 0 {
            refuse(.script, "Remove \(name) from the script: a drawing talks to nothing outside itself.")
        }
        for (pattern, name) in Self.timing where code.count(of: pattern) > 0 {
            refuse(.clock, "Remove \(name) from the script: only window.seek(t) moves the drawing, and the same t always draws the same picture.")
        }
        for name in ["seek", "duration", "beats"] where code.count(of: "\\bwindow\\s*\\.\\s*\(name)\\s*=[^=]") == 0 {
            refuse(.shape, "The script must set window.\(name).")
        }
    }

    /// The namespace names an SVG file needs look like addresses and load nothing.
    private mutating func checkAddresses() {
        let page = text.lowercased()
        let names = "http://www\\.w3\\.org/(2000/svg|1999/xlink)(?![a-z0-9._~/?#%:@-])"
        if page.count(of: "://") != page.count(of: names) {
            refuse(.address, "Remove every web address from the page, except the SVG namespace.")
        }
    }

    // MARK: Small steps

    private mutating func refuse(_ rule: DrawingPage.Rule, _ detail: String) {
        guard refusals.count < DrawingPage.maxRefusals, !refusals.contains(where: { $0.detail == detail }) else { return }
        refusals.append(.init(rule: rule, detail: detail))
    }

    /// Always reported, even when the list is full: it is why the rest of the page was not read.
    private mutating func stop(_ detail: String) -> Bool {
        if refusals.count == DrawingPage.maxRefusals { refusals.removeLast() }
        refuse(.markup, detail)
        return false
    }

    private mutating func readName() -> String {
        let start = at
        while at < bytes.count, Self.isLetter(bytes[at]) || (0x30...0x39).contains(bytes[at]) { at += 1 }
        return string(start..<at).lowercased()
    }

    private mutating func skipSpace() {
        while at < bytes.count, Self.isSpace(bytes[at]) { at += 1 }
    }

    /// Compares ASCII without regard to case, as a browser does for names.
    private func matches(_ word: String, at index: Int) -> Bool {
        let word = word.utf8
        guard index + word.count <= bytes.count else { return false }
        return zip(word, bytes[index...]).allSatisfy { Self.lower($0) == Self.lower($1) }
    }

    /// `before` keeps a page with thousands of comments or scripts from being searched to its end for each one.
    private func find(_ word: String, from start: Int, before limit: Int = .max) -> Int? {
        guard let first = word.utf8.first else { return nil }
        var index = start
        while index < min(limit, bytes.count) {
            if Self.lower(bytes[index]) == Self.lower(first), matches(word, at: index) { return index }
            index += 1
        }
        return nil
    }

    private func string(_ range: Range<Int>) -> String { String(decoding: bytes[range], as: UTF8.self) }
    private static func short(_ name: String) -> String { String(name.prefix(30)) }
    private static func lower(_ byte: UInt8) -> UInt8 { (0x41...0x5A).contains(byte) ? byte + 32 : byte }
    private static func isLetter(_ byte: UInt8) -> Bool { (0x61...0x7A).contains(lower(byte)) }
    private static func isSpace(_ byte: UInt8) -> Bool { byte == 0x20 || byte == 0x09 || byte == 0x0A || byte == 0x0D }
    private static func isNamePart(_ byte: UInt8) -> Bool {
        isLetter(byte) || (0x30...0x39).contains(byte) || ":_-.".utf8.contains(byte)
    }
}

// MARK: - Script words

enum DrawingScript {
    /// The script with the insides of strings, comments and regular expressions blanked, so a sentence such as "import
    /// the date" is not taken for code. Code inside a template string stays. A slash is judged by what stands before it,
    /// which is right for ordinary code and can be fooled; this decides what is worth telling the model, not what the
    /// page is able to do.
    static func withoutWords(_ script: String) -> String {
        let source = Array(script.utf8)
        var result = source
        var index = 0
        /// For each open template string, how many braces are open in the `${` being read, or -1 in its text.
        var templates: [Int] = []

        func at(_ position: Int) -> UInt8? { position < source.count ? source[position] : nil }

        while let byte = at(index) {
            if templates.last == -1 {
                if byte == UInt8(ascii: "\\") {
                    result[index] = 0x20
                    index += 1
                    if index < source.count { result[index] = 0x20 }
                } else if byte == UInt8(ascii: "`") {
                    templates.removeLast()
                } else if byte == UInt8(ascii: "$"), at(index + 1) == UInt8(ascii: "{") {
                    templates[templates.count - 1] = 0
                    index += 1
                } else {
                    result[index] = 0x20
                }
                index += 1
                continue
            }
            switch byte {
            case UInt8(ascii: "\""), UInt8(ascii: "'"):
                index += 1
                while let inner = at(index), inner != byte, inner != 0x0A {
                    result[index] = 0x20
                    if inner == UInt8(ascii: "\\"), index + 1 < source.count {
                        index += 1
                        result[index] = 0x20
                    }
                    index += 1
                }
            case UInt8(ascii: "/") where at(index + 1) == UInt8(ascii: "/"):
                while let inner = at(index), inner != 0x0A {
                    result[index] = 0x20
                    index += 1
                }
            case UInt8(ascii: "/") where at(index + 1) == UInt8(ascii: "*"):
                while let inner = at(index), !(inner == UInt8(ascii: "*") && at(index + 1) == UInt8(ascii: "/")) {
                    result[index] = 0x20
                    index += 1
                }
                for end in index..<min(index + 2, source.count) { result[end] = 0x20 }
                index += 1
            case UInt8(ascii: "/"):
                if let end = expressionEnd(in: source, from: index), startsExpression(after: result[..<index]) {
                    for inner in (index + 1)..<end { result[inner] = 0x20 }
                    index = end
                }
            case UInt8(ascii: "`"):
                templates.append(-1)
            case UInt8(ascii: "{"):
                if let depth = templates.last { templates[templates.count - 1] = depth + 1 }
            case UInt8(ascii: "}"):
                if let depth = templates.last { templates[templates.count - 1] = depth - 1 }
            default:
                break
            }
            index += 1
        }
        return String(decoding: result, as: UTF8.self)
    }

    /// The closing slash of a regular expression that opens at `start`, if there is one on the same line.
    private static func expressionEnd(in source: [UInt8], from start: Int) -> Int? {
        var index = start + 1
        var inSet = false
        while index < source.count, source[index] != 0x0A {
            switch source[index] {
            case UInt8(ascii: "\\"): index += 1
            case UInt8(ascii: "["): inSet = true
            case UInt8(ascii: "]"): inSet = false
            case UInt8(ascii: "/") where !inSet: return index
            default: break
            }
            index += 1
        }
        return nil
    }

    /// After a value a slash divides; anywhere else it opens a regular expression.
    private static func startsExpression(after code: ArraySlice<UInt8>) -> Bool {
        guard let last = code.lastIndex(where: { ![0x20, 0x09, 0x0A, 0x0D].contains($0) }) else { return true }
        func isWord(_ byte: UInt8) -> Bool {
            (0x30...0x39).contains(byte) || (0x41...0x5A).contains(byte) || (0x61...0x7A).contains(byte) || byte >= 0x80 || "_$".utf8.contains(byte)
        }
        if isWord(code[last]) {
            let word = code[...last].suffix(12).reversed().prefix(while: isWord).reversed()
            return ["return", "typeof", "case", "in", "of", "void", "else", "do"].contains(String(decoding: Array(word), as: UTF8.self))
        }
        return !")]}\"'`".utf8.contains(code[last])
    }
}

private extension String {
    /// How many times a pattern of our own is found, in one pass over the text.
    func count(of pattern: String) -> Int {
        guard let expression = try? NSRegularExpression(pattern: pattern) else { return 0 }
        return expression.numberOfMatches(in: self, range: NSRange(startIndex..., in: self))
    }
}
