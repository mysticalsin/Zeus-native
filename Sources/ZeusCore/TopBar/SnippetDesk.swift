import Foundation

/// Short triggers that expand to text, for the spark and the notch.
///
/// The caller supplies the clipboard text and the date and time words. This file does not read
/// the pasteboard or the clock. Expansion works while the list is closed, so a shortcut can use
/// the same book.
public enum SnippetDesk {
    public static let maxTrigger = 40
    public static let maxBody = 4_000
    public static let readoutLimit = 8

    public struct Snippet: Equatable, Sendable, Identifiable {
        public var id: String { trigger }
        public var trigger: String
        public var body: String
        public var pinned: Bool

        public init(trigger: String, body: String, pinned: Bool = false) {
            self.trigger = trigger
            self.body = body
            self.pinned = pinned
        }
    }

    /// Words the caller already formatted. Empty clipboard text expands to an empty string.
    public struct Context: Equatable, Sendable {
        public var clipboard: String
        public var dateText: String
        public var timeText: String

        public init(clipboard: String, dateText: String, timeText: String) {
            self.clipboard = clipboard
            self.dateText = dateText
            self.timeText = timeText
        }
    }

    public struct State: Equatable, Sendable {
        public var open: Bool
        public var snippets: [Snippet]
        public var query: String

        public init(open: Bool, snippets: [Snippet], query: String) {
            self.open = open
            self.snippets = snippets
            self.query = query
        }

        public static let closed = State(open: false, snippets: [], query: "")
    }

    public enum Event: Equatable, Sendable {
        case opened
        case closed
        case query(String)
        case save(trigger: String, body: String)
        case remove(trigger: String)
        case pin(trigger: String)
        case unpin(trigger: String)
    }

    public static func reduce(_ state: State, _ event: Event) -> State {
        var state = state
        switch event {
        case .opened:
            state.open = true
        case .closed:
            state.open = false
            state.query = ""
        case .query(let query):
            state.query = query
        case .save(let trigger, let body):
            guard let trigger = acceptedTrigger(trigger), let body = acceptedBody(body) else { return state }
            if let index = state.snippets.firstIndex(where: { $0.trigger == trigger }) {
                state.snippets[index].body = body
            } else {
                state.snippets.append(Snippet(trigger: trigger, body: body))
            }
            state.snippets = ordered(state.snippets)
        case .remove(let trigger):
            guard let trigger = acceptedTrigger(trigger) else { return state }
            state.snippets.removeAll { $0.trigger == trigger }
        case .pin(let trigger):
            guard let trigger = acceptedTrigger(trigger),
                  let index = state.snippets.firstIndex(where: { $0.trigger == trigger }) else { return state }
            state.snippets[index].pinned = true
            state.snippets = ordered(state.snippets)
        case .unpin(let trigger):
            guard let trigger = acceptedTrigger(trigger),
                  let index = state.snippets.firstIndex(where: { $0.trigger == trigger }) else { return state }
            state.snippets[index].pinned = false
            state.snippets = ordered(state.snippets)
        }
        return state
    }

    /// The expanded text, or nil when no saved trigger matches. Matching is exact.
    public static func expand(_ trigger: String, in state: State, context: Context) -> String? {
        guard let trigger = acceptedTrigger(trigger),
              let snippet = state.snippets.first(where: { $0.trigger == trigger }) else { return nil }
        return filled(snippet.body, context: context)
    }

    public static func listed(_ state: State) -> [Snippet] {
        let query = state.query.trimmingCharacters(in: .whitespacesAndNewlines)
        let matched = state.snippets.filter { snippet in
            query.isEmpty || snippet.trigger.localizedCaseInsensitiveContains(query)
                || snippet.body.localizedCaseInsensitiveContains(query)
        }
        return ordered(matched)
    }

    // MARK: - Text

    static func acceptedTrigger(_ raw: String) -> String? {
        let trigger = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trigger.isEmpty, trigger.count <= maxTrigger else { return nil }
        guard !trigger.contains(where: { $0.isWhitespace }) else { return nil }
        return trigger
    }

    static func acceptedBody(_ raw: String) -> String? {
        let body = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty, body.count <= maxBody else { return nil }
        return body
    }

    private static func ordered(_ snippets: [Snippet]) -> [Snippet] {
        snippets.sorted { lhs, rhs in
            if lhs.pinned != rhs.pinned { return lhs.pinned }
            return lhs.trigger.localizedCaseInsensitiveCompare(rhs.trigger) == .orderedAscending
        }
    }

    private static func filled(_ body: String, context: Context) -> String {
        var text = body
        let pairs = [
            ("{{clipboard}}", context.clipboard),
            ("{{date}}", context.dateText),
            ("{{time}}", context.timeText),
        ]
        for (token, value) in pairs {
            text = text.replacingOccurrences(of: token, with: value)
        }
        return text
    }

    /// Words for a save the desk already judged. The paste is not an argument.
    /// A save that lands stays quiet, the same path `reduce` takes when both parts are accepted.
    public static func saveReadout(trigger: String, body: String, note: String = "") -> String {
        SnippetSaveReadout.title(trigger: trigger, body: body, note: note)
    }
}

/// Rows for the notch list. Expansion does not depend on the list being open.
public struct SnippetDeskReadout: Equatable, Sendable {
    public struct Row: Equatable, Sendable, Identifiable {
        public var id: String
        public var title: String
        public var value: String
        public var accessibilityLabel: String

        public init(id: String, title: String, value: String, accessibilityLabel: String) {
            self.id = id
            self.title = title
            self.value = value
            self.accessibilityLabel = accessibilityLabel
        }
    }

    public var visible: Bool
    public var title: String
    public var rows: [Row]

    public init(visible: Bool, title: String, rows: [Row]) {
        self.visible = visible
        self.title = title
        self.rows = rows
    }

    public static func make(_ state: SnippetDesk.State) -> SnippetDeskReadout {
        guard state.open else { return SnippetDeskReadout(visible: false, title: "", rows: []) }
        let shown = Array(SnippetDesk.listed(state).prefix(SnippetDesk.readoutLimit))
        let rows = shown.map { snippet in
            let preview = snippet.body.split(whereSeparator: \.isNewline).first.map(String.init) ?? snippet.body
            let pin = snippet.pinned ? "pinned" : "saved"
            return Row(id: snippet.trigger, title: snippet.trigger, value: preview,
                       accessibilityLabel: "\(snippet.trigger), \(pin)")
        }
        return SnippetDeskReadout(visible: true, title: "Snippets", rows: rows)
    }
}

/// Words for a save the desk already judged.
///
/// A save that lands stays quiet, the same path `reduce` takes when both parts are accepted.
/// A name that is empty or only space, tab, newline, carriage return, and U+00A0 speaks first,
/// then any other refused name, then a refused body. The paste is not an argument.
/// A note is trimmed to space, tab, newline, carriage return, and U+00A0.
/// U+200B, U+000B, and U+3000 stay.
public enum SnippetSaveReadout {
    /// Space, tab, newline, carriage return, and no-break space.
    /// A zero-width space, a vertical tab, and an ideographic space stay.
    /// Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank, so a note is not asked of that set.
    public static let blankScalars: Set<Unicode.Scalar> = [
        " ",
        "\t",
        "\n",
        "\r",
        "\u{00A0}",
    ]

    /// Leading and trailing members of `blankScalars` only. A zero-width space stays.
    public static func trimmedNote(_ raw: String) -> String {
        let scalars = raw.unicodeScalars
        var start = scalars.startIndex
        var end = scalars.endIndex
        while start < end, blankScalars.contains(scalars[start]) {
            start = scalars.index(after: start)
        }
        while end > start {
            let previous = scalars.index(before: end)
            if blankScalars.contains(scalars[previous]) {
                end = previous
            } else {
                break
            }
        }
        return String(String.UnicodeScalarView(scalars[start..<end]))
    }

    /// Empty when the save lands. Otherwise the refusal, then the trimmed note when it is not empty.
    public static func title(trigger: String, body: String, note: String) -> String {
        let head: String
        if SnippetDesk.acceptedTrigger(trigger) == nil {
            if trigger.unicodeScalars.allSatisfy(nameBlank) {
                head = "No name"
            } else {
                head = "Split"
            }
        } else if SnippetDesk.acceptedBody(body) == nil {
            head = "Empty"
        } else {
            return ""
        }
        let extra = trimmedNote(note)
        if extra.isEmpty { return head }
        return "\(head) \(extra)"
    }

    /// Space, tab, newline, carriage return, and no-break space. U+200B, U+000B, and U+3000 are not members.
    private static func nameBlank(_ scalar: Unicode.Scalar) -> Bool {
        scalar == " " || scalar == "\t" || scalar == "\n" || scalar == "\r" || scalar == "\u{00A0}"
    }
}
