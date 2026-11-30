import Foundation

public enum SelectionKind: String, Equatable, Sendable {
    case replace, draft, insert
}

public struct TextDiffLine: Equatable, Sendable, Identifiable {
    public enum Kind: String, Equatable, Sendable { case same, removed, added }
    public var id: Int
    public var kind: Kind
    public var text: String

    public init(id: Int, kind: Kind, text: String) {
        self.id = id
        self.kind = kind
        self.text = text
    }
}

/// A selection edit. A draft never sends. The clipboard value handed back is the one we borrowed.
public struct SelectionEdit: Equatable, Sendable {
    public var kind: SelectionKind
    public var before: String
    public var after: String
    public var diff: [TextDiffLine]
    public var sends: Bool
    public var accepted: Bool

    public init(kind: SelectionKind, before: String, after: String, sends: Bool = false, accepted: Bool = false) {
        self.kind = kind
        self.before = before
        self.after = after
        self.diff = Self.lines(before: before, after: after)
        self.sends = sends
        self.accepted = accepted
    }

    public static func lines(before: String, after: String) -> [TextDiffLine] {
        if before == after { return [TextDiffLine(id: 0, kind: .same, text: before)] }
        return [
            TextDiffLine(id: 0, kind: .removed, text: before),
            TextDiffLine(id: 1, kind: .added, text: after),
        ]
    }
}

public struct ClipboardGuard: Equatable, Sendable {
    public var saved: String?

    public init(current: String?) { saved = current }

    /// Whatever a paste-only field borrowed, the clipboard goes back to this.
    public func restored() -> String? { saved }
}

public struct SelectionEditSession: Equatable, Sendable {
    public var edit: SelectionEdit
    public var clipboard: ClipboardGuard
    public var sendPressed: Bool

    public init(edit: SelectionEdit, clipboard: String?) {
        self.edit = edit
        self.clipboard = ClipboardGuard(current: clipboard)
        self.sendPressed = false
    }

    public mutating func accept() {
        edit.accepted = true
        sendPressed = false
    }

    /// The field after Return. A draft inserts the new text and still does not send.
    public var appliedText: String? {
        guard edit.accepted else { return nil }
        switch edit.kind {
        case .replace: return edit.after
        case .draft, .insert: return edit.after
        }
    }
}

/// Spoken edits of the current selection. A draft never sends.
/// Each answer is read from `SelectionEditBox`.
public enum SelectionRewrite {
    public static func plan(utterance: String, selection: String) -> SelectionEdit? {
        SelectionEditBox.plan(utterance: utterance, selection: selection)
    }

    /// Keeps the first half of the words. No model call.
    public static func shorter(_ text: String) -> String {
        SelectionEditBox.shorter(text)
    }

    /// The notch line for an edit that is already planned. The before and after text are not arguments.
    public static func editReadout(shown: Bool, kind: SelectionKind, accepted: Bool, note: String) -> String {
        SelectionEditReadout.title(shown: shown, kind: kind, accepted: accepted, note: note)
    }
}

public enum SelectionAcceptance {
    public static func report() -> (text: String, passed: Bool) {
        var problems: [String] = []
        let clip = "copied-note"
        guard let shorter = SelectionRewrite.plan(utterance: "make this shorter", selection: "hello there friend") else {
            return ("FAIL shorter", false)
        }
        var replace = SelectionEditSession(edit: shorter, clipboard: clip)
        if shorter.kind != .replace || shorter.after != "hello" || shorter.sends { problems.append("shorter") }
        if shorter.diff.contains(where: { $0.kind == .removed && $0.text == "hello there friend" }) == false { problems.append("diff") }
        replace.accept()
        if replace.appliedText != "hello" || replace.clipboard.restored() != clip || replace.sendPressed { problems.append("restore") }

        guard let reply = SelectionRewrite.plan(utterance: "Reply to this. Thursday works", selection: "Can you do Thursday?") else {
            return ("FAIL draft", false)
        }
        var draft = SelectionEditSession(edit: reply, clipboard: clip)
        let sendBefore = draft.sendPressed
        draft.accept()
        if reply.kind != .draft || reply.sends || reply.after != "Thursday works" || draft.sendPressed != sendBefore || draft.sendPressed {
            problems.append("draft")
        }
        let text = problems.isEmpty ? "PASS replace=hello draft=Thursday works clipboard=\(clip) sends=false" : "FAIL \(problems.joined(separator: ", "))"
        return (text, problems.isEmpty)
    }
}

/// Words for the selection edit the notch is showing.
///
/// Nothing is spoken until an edit is on the notch. Return keeps the new text.
/// A draft never says it will send. A note is trimmed to space, tab, newline,
/// carriage return, and U+00A0. U+200B, U+000B, and U+3000 stay.
/// The before and after text are not arguments.
public enum SelectionEditReadout {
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

    /// Empty when the notch is not showing an edit. Otherwise the step, then the trimmed note.
    public static func title(shown: Bool, kind: SelectionKind, accepted: Bool, note: String) -> String {
        guard shown else { return "" }
        let head: String
        if accepted {
            head = "Accepted"
        } else {
            switch kind {
            case .replace: head = "Replace"
            case .draft: head = "Draft"
            case .insert: head = "Insert"
            }
        }
        let extra = trimmedNote(note)
        if extra.isEmpty { return head }
        return "\(head) \(extra)"
    }
}
