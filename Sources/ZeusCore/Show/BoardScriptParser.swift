import Foundation

/// Reads a board script as a model streams it: one JSON object per line, a header first, then beats.
///
/// Model text is untrusted and rarely clean, so this scans for objects rather than lines. It ignores
/// code fences and prose, accepts a pretty-printed object or one wrapped `{"title":..,"beats":[..]}`,
/// survives chunks split anywhere and drops a truncated tail. Every beat is reported as soon as its
/// closing brace arrives. All buffers, counts and nesting are bounded.
public struct BoardScriptParser: Sendable {
    /// Largest single object kept while it is being read.
    public static let maxObjectBytes = 64 * 1024
    /// Everything past this many bytes of one reply is ignored.
    public static let maxStreamBytes = 512 * 1024
    public static let maxDepth = 16
    public static let maxIssues = 24

    private var object: [UInt8] = []
    private var element: [UInt8] = []
    private var line: [UInt8] = []
    private var stack: [UInt8] = []
    private var inString = false
    private var escaped = false
    private var expectingKey = false
    private var lastString: [UInt8] = []
    private var lastSignificant: UInt8 = 0
    /// True while reading the elements of a wrapping object's "beats" array.
    private var inBeatList = false
    private var lineStartedInside = false
    private var received = 0
    private var overflowReported = false

    private var header: (title: String, subtitle: String, language: String)?
    private var beats: [BoardBeat] = []
    private var issueCount = 0
    private var events: [BoardScriptEvent] = []

    /// Every part of the reply that was rejected so far.
    public private(set) var issues: [ShowIssue] = []

    public init() {}

    /// Takes the next piece of the reply and returns what became complete in it.
    public mutating func feed(_ s: String) -> [BoardScriptEvent] {
        events = []
        for byte in s.utf8 {
            guard received < Self.maxStreamBytes else {
                if !overflowReported {
                    overflowReported = true
                    reject(.oversized, "The reply is too long.")
                }
                break
            }
            received += 1
            consume(byte)
        }
        return events
    }

    /// Ends the reply. Returns nil when no beat was complete. The title is empty when none arrived.
    public mutating func finish() -> BoardScript? {
        events = []
        recoverLine()
        if !stack.isEmpty {
            reject(.malformed, "The reply stopped part way through.")
            reset()
        }
        line = []
        guard !beats.isEmpty else { return nil }
        return BoardScript(title: header?.title ?? "", subtitle: header?.subtitle ?? "",
                           language: header?.language ?? "en", beats: beats)
    }

    // MARK: - Scanning

    private mutating func consume(_ byte: UInt8) {
        if byte == 10 {
            recoverLine()
            line = []
            // A JSON string cannot hold a raw line break, so the object being read is broken.
            if inString {
                reject(.malformed, "A line of the reply was cut off.")
                reset()
            }
            lineStartedInside = !stack.isEmpty
        } else if line.count < Self.maxObjectBytes {
            line.append(byte)
        }

        if stack.isEmpty {
            if byte == UInt8(ascii: "{") {
                reset()
                stack = [byte]
                object = [byte]
                expectingKey = true
                lastSignificant = byte
            }
            return
        }
        // A brace in prose is not an object: a real one starts with a key or closes at once.
        if expectingKey, !Self.isSpace(byte) {
            expectingKey = false
            if byte != UInt8(ascii: "\""), byte != UInt8(ascii: "}") {
                reset()
                consume(byte)
                return
            }
        }
        keep(byte)
        guard !stack.isEmpty else { return }

        if inString {
            if escaped {
                escaped = false
            } else if byte == UInt8(ascii: "\\") {
                escaped = true
            } else if byte == UInt8(ascii: "\"") {
                inString = false
                lastSignificant = byte
                return
            }
            if stack.count == 1, lastString.count < 16 { lastString.append(byte) }
            return
        }
        switch byte {
        case UInt8(ascii: "\""):
            inString = true
            if stack.count == 1 { lastString = [] }
        case UInt8(ascii: "{"), UInt8(ascii: "["):
            open(byte)
        case UInt8(ascii: "}"), UInt8(ascii: "]"):
            close(byte)
        default:
            break
        }
        if !Self.isSpace(byte) { lastSignificant = byte }
    }

    private mutating func keep(_ byte: UInt8) {
        if inBeatList {
            // Between elements nothing is kept; the closing bracket goes back to the wrapper.
            if stack.count > 2 { element.append(byte) }
        } else {
            object.append(byte)
        }
        if object.count > Self.maxObjectBytes || element.count > Self.maxObjectBytes {
            reject(.oversized, "Part of the reply is too long.")
            reset()
        }
    }

    private mutating func open(_ byte: UInt8) {
        guard stack.count < Self.maxDepth else {
            reject(.oversized, "Part of the reply is nested too deeply.")
            reset()
            return
        }
        let startsBeatList = byte == UInt8(ascii: "[") && stack.count == 1 && !inBeatList
            && lastSignificant == UInt8(ascii: ":") && lastString == Array("beats".utf8)
        stack.append(byte)
        if startsBeatList {
            inBeatList = true
            takeHeader(object + Array("]}".utf8))
        } else if inBeatList, stack.count == 3 {
            element = [byte]
        }
    }

    private mutating func close(_ byte: UInt8) {
        let opener: UInt8 = byte == UInt8(ascii: "}") ? UInt8(ascii: "{") : UInt8(ascii: "[")
        guard stack.last == opener else {
            reject(.malformed, "Part of the reply is not valid.")
            reset()
            return
        }
        stack.removeLast()
        if inBeatList {
            if stack.count == 2 {
                take(element)
                element = []
            } else if stack.count == 1 {
                inBeatList = false
                object.append(byte)
            }
        } else if stack.isEmpty {
            take(object)
            reset()
        }
    }

    /// A broken object must not swallow the good lines after it: a line that is a whole beat or
    /// header on its own is taken even while an earlier object is still open.
    private mutating func recoverLine() {
        guard lineStartedInside, !inBeatList, !stack.isEmpty else { return }
        var text = line[...]
        while let first = text.first, Self.isSpace(first) { text = text.dropFirst() }
        while let last = text.last, Self.isSpace(last) || last == UInt8(ascii: ",") { text = text.dropLast() }
        guard text.first == UInt8(ascii: "{"), text.last == UInt8(ascii: "}"), Self.isShallow(text) else { return }
        let data = Data(text)
        if let beat = try? JSONDecoder().decode(BoardBeat.self, from: data) {
            add(beat)
            reset()
        }
    }

    private static func isShallow(_ bytes: ArraySlice<UInt8>) -> Bool {
        var opened = 0
        for byte in bytes where byte == UInt8(ascii: "{") || byte == UInt8(ascii: "[") {
            opened += 1
            if opened > 128 { return false }
        }
        return true
    }

    private static func isSpace(_ byte: UInt8) -> Bool { byte == 32 || byte == 9 || byte == 10 || byte == 13 }

    private mutating func reset() {
        object = []
        element = []
        stack = []
        inString = false
        escaped = false
        expectingKey = false
        inBeatList = false
        lastString = []
    }

    // MARK: - Objects

    private struct Header: Decodable {
        var title: String
        var subtitle: String?
        var language: String?
    }

    private mutating func takeHeader(_ bytes: [UInt8]) {
        guard header == nil, let found = try? JSONDecoder().decode(Header.self, from: Data(bytes)) else { return }
        guard !found.title.isEmpty, found.title.count <= ShowLimits.title,
              (found.subtitle ?? "").count <= ShowLimits.subtitle,
              (found.language ?? "en").count <= ShowLimits.language else {
            reject(.oversized, "The title is missing or too long.")
            return
        }
        let value = (title: found.title, subtitle: found.subtitle ?? "", language: found.language ?? "en")
        header = value
        events.append(.header(title: value.title, subtitle: value.subtitle, language: value.language))
    }

    private mutating func take(_ bytes: [UInt8]) {
        let data = Data(bytes)
        guard let raw = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            reject(.malformed, "Part of the reply is not valid.")
            return
        }
        if raw["say"] != nil {
            if let beat = try? JSONDecoder().decode(BoardBeat.self, from: data) {
                add(beat)
            } else {
                let id = (raw["id"] as? String).map { String($0.prefix(ShowLimits.identifier)) }
                reject(.malformed, "This beat is not in the expected form.", beatID: id)
            }
        } else if raw["title"] != nil {
            takeHeader(bytes)
        }
    }

    private mutating func add(_ beat: BoardBeat) {
        guard beats.count < ShowLimits.beats else {
            reject(.oversized, "The reply has too many beats.")
            return
        }
        // The same line sent twice is one beat.
        guard beats.last != beat else { return }
        beats.append(beat)
        events.append(.beat(beat))
    }

    private mutating func reject(_ code: ShowIssue.Code, _ message: String, beatID: String? = nil) {
        guard issueCount < Self.maxIssues else { return }
        issueCount += 1
        let issue = ShowIssue(code: code, beatID: beatID, message: message)
        issues.append(issue)
        events.append(.issue(issue))
    }
}
