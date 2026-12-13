import Foundation

// Indexed browser actions. The idea comes from browser-use (MIT, Gregor Zunic): the page lists
// its interactive elements with numbers, the model acts by number, and a page-state id makes a
// number from an older list fail instead of hitting the wrong thing. No browser-use code is used.

/// One interactive element of the active tab, numbered for the current page state.
public struct PageElement: Codable, Equatable, Sendable {
    /// 1-based, stable while the page state stays the same.
    public let index: Int
    /// "link", "button", "textbox", "select", "checkbox", or the element's own ARIA role.
    public let role: String
    /// Visible text or accessible label, trimmed.
    public let text: String
    /// Links only: a short form of the target (path on the same site, host and path elsewhere).
    public let href: String?
    /// Whether any of it is inside the visible part of the page right now.
    public let inViewport: Bool
    /// Selects only: the first few option labels.
    public let options: [String]?

    public init(index: Int, role: String, text: String, href: String? = nil, inViewport: Bool = true, options: [String]? = nil) {
        self.index = index
        self.role = role
        self.text = text
        self.href = href
        self.inViewport = inViewport
        self.options = options
    }

    /// One line of the list the brain sees, e.g. `[3] link "Pricing" -> /pricing`.
    public var promptLine: String {
        var line = "[\(index)] \(role)"
        if !text.isEmpty { line += " \"\(text)\"" }
        if let href, !href.isEmpty { line += " -> \(href)" }
        if let options, !options.isEmpty { line += " options: " + options.joined(separator: " | ") }
        if !inViewport { line += " (off screen)" }
        return line
    }
}

/// Page text handed to the brain.
public enum PageText {
    public static let defaultExtractLimit = 4_000
    public static let extractLimits = 200...20_000

    /// At most `limit` characters. A cut ends with "…", at a word break when one is close.
    public static func truncate(_ text: String, to limit: Int) -> String {
        guard limit > 0 else { return "" }
        guard text.count > limit else { return text }
        guard limit > 1 else { return "…" }
        var cut = String(text.prefix(limit - 1))
        if let space = cut.lastIndex(where: \.isWhitespace),
           cut.distance(from: cut.startIndex, to: space) >= limit * 4 / 5 {
            cut = String(cut[..<space])
        }
        while cut.last?.isWhitespace == true { cut.removeLast() }
        return cut + "…"
    }

    /// Visible words from HTML. Scripts and tags are dropped in O(N) linear time so adversarial HTML cannot ReDoS.
    public static func plain(_ html: String) -> String {
        let stripped = stripHTMLTagsLinear(html, preserveBlockNewlines: false)
        // Ordered array so &amp; always decodes last and &amp;lt; never double-decodes non-deterministically.
        let entities: [(String, String)] = [
            ("&nbsp;", " "),
            ("&lt;", "<"),
            ("&gt;", ">"),
            ("&quot;", "\""),
            ("&#39;", "'"),
            ("&apos;", "'"),
            ("&amp;", "&"),
        ]
        var decoded = stripped
        for (entity, mark) in entities { decoded = decoded.replacingOccurrences(of: entity, with: mark) }
        var collapsed = String()
        collapsed.reserveCapacity(decoded.count)
        var lastWasSpace = false
        for ch in decoded {
            if ch.isWhitespace && ch != "\u{200B}" {
                if !lastWasSpace {
                    collapsed.append(" ")
                    lastWasSpace = true
                }
            } else {
                collapsed.append(ch)
                lastWasSpace = false
            }
        }
        return PageTextPlainBox.trimmedText(collapsed)
    }

    /// Single-pass O(N) HTML stripper that drops comments, raw-text blocks (`script`, `style`,
    /// `svg`, `noscript`, `head`), and markup tags without backtracking regexes.
    public static func stripHTMLTagsLinear(_ html: String, preserveBlockNewlines: Bool) -> String {
        let bytes = Array(html.utf8)
        let count = bytes.count
        var out: [UInt8] = []
        out.reserveCapacity(min(count, 131_072))
        var i = 0

        @inline(__always)
        func asciiLower(_ b: UInt8) -> UInt8 { (b >= 65 && b <= 90) ? (b + 32) : b }

        @inline(__always)
        func isIdent(_ b: UInt8) -> Bool {
            (b >= 97 && b <= 122) || (b >= 65 && b <= 90) || (b >= 48 && b <= 57) || b == 45
        }

        func matchesLiteralCI(_ pos: Int, _ target: [UInt8]) -> Bool {
            guard pos + target.count <= count else { return false }
            for k in 0..<target.count {
                if asciiLower(bytes[pos + k]) != target[k] { return false }
            }
            return true
        }

        let skipTags: [[UInt8]] = [
            Array("script".utf8),
            Array("style".utf8),
            Array("svg".utf8),
            Array("noscript".utf8),
            Array("head".utf8),
        ]
        let blockTags: Set<String> = [
            "br", "/p", "/div", "/li", "/tr", "/h1", "/h2", "/h3", "/h4", "/h5", "/h6",
            "/section", "/article", "/ul", "/ol", "/table",
        ]

        let lastGT = bytes.lastIndex(of: 62) ?? -1

        while i < count {
            if bytes[i] == 60 && i < lastGT { // '<' with at least one '>' ahead
                // HTML comment <!-- ... -->
                if i + 3 < count, bytes[i + 1] == 33, bytes[i + 2] == 45, bytes[i + 3] == 45 {
                    var j = i + 4
                    var foundEnd = false
                    while j + 2 < count {
                        if bytes[j] == 45 && bytes[j + 1] == 45 && bytes[j + 2] == 62 {
                            i = j + 3
                            foundEnd = true
                            break
                        }
                        j += 1
                    }
                    out.append(32)
                    if !foundEnd { break }
                    continue
                }
                let nextByte = bytes[i + 1]
                let isTagStart = (nextByte >= 65 && nextByte <= 90) || (nextByte >= 97 && nextByte <= 122)
                    || nextByte == 47 || nextByte == 33 || nextByte == 63
                if !isTagStart {
                    out.append(bytes[i])
                    i += 1
                    continue
                }
                // Parse optional single leading '/' followed by identifier bytes (never consuming '/' inside tag names,
                // so `<script/src=x>` parses as "script" and `<br/>` parses as "br").
                var nameStart = i + 1
                let hasLeadingSlash = nextByte == 47
                if hasLeadingSlash { nameStart += 1 }
                var nameEnd = nameStart
                while nameEnd < count && isIdent(bytes[nameEnd]) && (nameEnd - nameStart) < 24 {
                    nameEnd += 1
                }
                var tagBytes: [UInt8] = []
                if hasLeadingSlash { tagBytes.append(47) }
                if nameStart < nameEnd {
                    tagBytes.append(contentsOf: bytes[nameStart..<nameEnd].map(asciiLower))
                }
                // Advance to closing '>' of opening tag. Stopping on unquoted '<' ensures strict O(N) worst case.
                let scanLimit = min(count, nameEnd + 4_096)
                var closeTag = nameEnd
                var quote: UInt8 = 0
                var foundClose = false
                while closeTag < scanLimit {
                    let b = bytes[closeTag]
                    if quote != 0 {
                        if b == quote { quote = 0 }
                    } else if b == 34 || b == 39 {
                        quote = b
                    } else if b == 60 { // unquoted '<' means previous '<' was unclosed
                        break
                    } else if b == 62 { // '>'
                        foundClose = true
                        break
                    }
                    closeTag += 1
                }
                if !foundClose {
                    // Unclosed '<' or malformed tag: treat literally and move past it.
                    out.append(bytes[i])
                    i += 1
                    continue
                }
                // Check raw skip blocks (script, style, svg, noscript, head)
                if let matchedSkip = skipTags.first(where: { $0 == tagBytes }) {
                    // Self-closing e.g. <svg/>
                    let selfClosing = closeTag > i + 1 && bytes[closeTag - 1] == 47
                    i = closeTag + 1
                    if !selfClosing {
                        let closingSeq: [UInt8] = [60, 47] + matchedSkip
                        var k = i
                        var closedBlock = false
                        while k < count {
                            if bytes[k] == 60 && matchesLiteralCI(k, closingSeq) {
                                var endIdx = k + closingSeq.count
                                // Ensure boundary after tag name
                                if endIdx == count || !isIdent(bytes[endIdx]) {
                                    while endIdx < count && bytes[endIdx] != 62 { endIdx += 1 }
                                    i = min(endIdx + 1, count)
                                    closedBlock = true
                                    break
                                }
                            }
                            k += 1
                        }
                        if !closedBlock { i = count }
                    }
                    out.append(32)
                    continue
                }
                if preserveBlockNewlines, !tagBytes.isEmpty,
                   let tagName = String(bytes: tagBytes, encoding: .ascii),
                   blockTags.contains(tagName) {
                    out.append(10) // '\n'
                } else {
                    out.append(32) // ' '
                }
                i = closeTag + 1
            } else {
                out.append(bytes[i])
                i += 1
            }
        }
        return String(decoding: out, as: UTF8.self)
    }
}

/// A typed `browser.*` indexed action, read from an `[ACTION:{…}]` tag and turned into an
/// extension request.
public enum BrowserCommand: Equatable, Sendable {
    public enum Scroll: Equatable, Sendable {
        case up(pages: Double)
        case down(pages: Double)
        /// Brings element N into view.
        case toElement(index: Int)
    }

    public enum TabMatch: Equatable, Sendable {
        case id(Int)
        /// Case-insensitive: exact title, then title containing it, then URL containing it.
        case title(String)
    }

    case clickIndex(index: Int, state: String?)
    case typeIndex(index: Int, text: String, submit: Bool, state: String?)
    case selectOption(index: Int, option: String, state: String?)
    case scroll(Scroll, state: String?)
    case back
    case forward
    case switchTab(TabMatch)
    /// nil closes the active tab.
    case closeTab(TabMatch?)
    case extract(limit: Int)

    public init?(_ action: ZeusAction) {
        let payload = action.payload
        let state = payload["state"]?.stringValue.flatMap { $0.isEmpty ? nil : $0 }
        let index = Self.index(payload["index"])
        switch action.kind {
        case .browserClickIndex:
            guard let index else { return nil }
            self = .clickIndex(index: index, state: state)
        case .browserTypeIndex:
            guard let index, let text = payload["text"]?.stringValue else { return nil }
            self = .typeIndex(index: index, text: text, submit: payload["submit"]?.boolValue ?? false, state: state)
        case .browserSelect:
            guard let index, let option = payload["option"]?.stringValue, !option.isEmpty else { return nil }
            self = .selectOption(index: index, option: option, state: state)
        case .browserScroll:
            if payload["index"] != nil {
                guard let index else { return nil }
                self = .scroll(.toElement(index: index), state: state)
            } else {
                let pages = min(max(payload["pages"]?.numberValue ?? 1, 0.1), 10)
                switch payload["direction"]?.stringValue?.lowercased() ?? "down" {
                case "up": self = .scroll(.up(pages: pages), state: nil)
                case "down": self = .scroll(.down(pages: pages), state: nil)
                default: return nil
                }
            }
        case .browserBack:
            self = .back
        case .browserForward:
            self = .forward
        case .browserSwitchTab:
            guard let match = Self.tabMatch(payload) else { return nil }
            self = .switchTab(match)
        case .browserCloseTab:
            if payload["tabId"] != nil || payload["title"] != nil {
                guard let match = Self.tabMatch(payload) else { return nil }
                self = .closeTab(match)
            } else {
                self = .closeTab(nil)
            }
        case .browserExtract:
            let limit: Int
            if let raw = payload["limit"]?.numberValue, raw.isFinite {
                let clamped = min(max(raw, Double(PageText.extractLimits.lowerBound)), Double(PageText.extractLimits.upperBound))
                limit = Int(clamped)
            } else {
                limit = PageText.defaultExtractLimit
            }
            self = .extract(limit: limit)
        default:
            return nil
        }
    }

    /// The action tag for this command (`init?(_:)` reads it back).
    public var action: ZeusAction {
        var payload: [String: JSONValue] = [:]
        func put(_ state: String?) { if let state { payload["state"] = .string(state) } }
        let kind: ZeusAction.Kind
        switch self {
        case .clickIndex(let index, let state):
            kind = .browserClickIndex
            payload["index"] = .number(Double(index))
            put(state)
        case .typeIndex(let index, let text, let submit, let state):
            kind = .browserTypeIndex
            payload["index"] = .number(Double(index))
            payload["text"] = .string(text)
            payload["submit"] = .bool(submit)
            put(state)
        case .selectOption(let index, let option, let state):
            kind = .browserSelect
            payload["index"] = .number(Double(index))
            payload["option"] = .string(option)
            put(state)
        case .scroll(let scroll, let state):
            kind = .browserScroll
            switch scroll {
            case .up(let pages):
                payload["direction"] = .string("up")
                payload["pages"] = .number(pages)
            case .down(let pages):
                payload["direction"] = .string("down")
                payload["pages"] = .number(pages)
            case .toElement(let index):
                payload["index"] = .number(Double(index))
                put(state)
            }
        case .back:
            kind = .browserBack
        case .forward:
            kind = .browserForward
        case .switchTab(let match):
            kind = .browserSwitchTab
            payload.merge(match.params) { $1 }
        case .closeTab(let match):
            kind = .browserCloseTab
            if let match { payload.merge(match.params) { $1 } }
        case .extract(let limit):
            kind = .browserExtract
            payload["limit"] = .number(Double(limit))
        }
        payload["type"] = .string(kind.rawValue)
        return ZeusAction(kind: kind, payload: payload)
    }

    /// The extension request type (handled in extension/src/sw.ts).
    public var bridgeType: String {
        switch self {
        case .clickIndex: "page.click_index"
        case .typeIndex: "page.type_index"
        case .selectOption: "page.select"
        case .scroll: "page.scroll"
        case .back: "tab.back"
        case .forward: "tab.forward"
        case .switchTab: "tab.switch"
        case .closeTab: "tab.close"
        case .extract: "page.extract"
        }
    }

    public var bridgeParams: [String: JSONValue] {
        var params = action.payload
        params["type"] = nil
        return params
    }

    /// Changes a page, so it goes through the per-site consent. Scrolling, switching tabs and
    /// reading don't change anything on a site.
    public var changesPage: Bool {
        switch self {
        case .clickIndex, .typeIndex, .selectOption, .back, .forward, .closeTab: true
        case .scroll, .switchTab, .extract: false
        }
    }

    /// What the consent card says. `label` is the element's or tab's text, when known.
    public func summary(label: String?) -> String {
        let named = label.flatMap { $0.isEmpty ? nil : "“\($0)”" }
        switch self {
        case .clickIndex(let index, _):
            return "Click \(named ?? "item \(index)")"
        case .typeIndex(let index, let text, let submit, _):
            return "Type “\(text)” into \(named ?? "item \(index)")" + (submit ? " and submit" : "")
        case .selectOption(let index, let option, _):
            return "Choose “\(option)” in \(named ?? "item \(index)")"
        case .scroll(.up, _):
            return "Scroll up"
        case .scroll(.down, _):
            return "Scroll down"
        case .scroll(.toElement(let index), _):
            return "Scroll to \(named ?? "item \(index)")"
        case .back:
            return "Go back"
        case .forward:
            return "Go forward"
        case .switchTab(let match):
            return "Switch to \(named ?? match.description)"
        case .closeTab(let match):
            return "Close \(named ?? match?.description ?? "this tab")"
        case .extract:
            return "Read this page"
        }
    }

    /// The element number this command acts on, if any.
    public var elementIndex: Int? {
        switch self {
        case .clickIndex(let index, _), .typeIndex(let index, _, _, _), .selectOption(let index, _, _),
             .scroll(.toElement(let index), _):
            index
        default:
            nil
        }
    }

    static func index(_ value: JSONValue?) -> Int? {
        guard let number = value?.numberValue, number.isFinite, number >= 1, number.rounded() == number, number < 100_000 else { return nil }
        return Int(number)
    }

    static func tabMatch(_ payload: [String: JSONValue]) -> TabMatch? {
        if let id = payload["tabId"]?.numberValue, id.isFinite, id.rounded() == id, id >= 0, id < 1_000_000 { return .id(Int(id)) }
        if let title = payload["title"]?.stringValue.map(TabMatchBox.trimmedTitle), !title.isEmpty { return .title(title) }
        return nil
    }
}

extension BrowserCommand.TabMatch: CustomStringConvertible {
    /// Extension request parameters (`tab.find`, `tab.switch`, `tab.close`).
    public var params: [String: JSONValue] {
        switch self {
        case .id(let id): ["tabId": .number(Double(id))]
        case .title(let title): ["title": .string(title)]
        }
    }

    public var description: String {
        switch self {
        case .id(let id): "tab \(id)"
        case .title(let title): "the “\(title)” tab"
        }
    }
}
