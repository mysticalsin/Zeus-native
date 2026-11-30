import Foundation

/// The notch events that consult the pin. Each one is routed through `PolyglotPinPolicy` by the app.
public enum PolyglotPinTrigger: Sendable, Equatable {
    /// The pointer is outside the open panel (the mouse-move monitor).
    case pointerExited
    /// Automatic dismissal, including a click elsewhere with auto-hide off.
    case clickedOutside
    /// The Dismiss button on the Polyglot bar.
    case explicitDismiss
}

/// The facts the pin decision needs. Pure data: no UI, no capture.
public struct PolyglotPinContext: Sendable, Equatable {
    public var isPolyglotTabSelected: Bool
    public var isPinned: Bool
    public var autoHideEnabled: Bool

    public init(isPolyglotTabSelected: Bool, isPinned: Bool, autoHideEnabled: Bool) {
        self.isPolyglotTabSelected = isPolyglotTabSelected
        self.isPinned = isPinned
        self.autoHideEnabled = autoHideEnabled
    }
}

public enum PolyglotPinDecision: Sendable, Equatable {
    /// Hide the bar now.
    case close
    /// Start (or keep) the automatic-hide countdown.
    case scheduleClose
    /// Leave the bar as it is and drop any pending automatic close.
    case keepOpen
}

/// Pin and automatic-hide rules for the Polyglot bar. A pin only holds on the Polyglot page;
/// only an explicit dismiss closes a pinned bar.
public enum PolyglotPinPolicy {
    public static func keepsOpen(_ context: PolyglotPinContext) -> Bool {
        context.isPolyglotTabSelected && context.isPinned
    }

    public static func decide(_ trigger: PolyglotPinTrigger, _ context: PolyglotPinContext) -> PolyglotPinDecision {
        switch trigger {
        case .explicitDismiss:
            return .close
        case .clickedOutside:
            return keepsOpen(context) ? .keepOpen : .close
        case .pointerExited:
            if keepsOpen(context) { return .keepOpen }
            return context.autoHideEnabled ? .scheduleClose : .keepOpen
        }
    }

    /// Words for a pin decision the policy already made. The page name is not an argument.
    public static func pinReadout(trigger: PolyglotPinTrigger, context: PolyglotPinContext, note: String = "") -> String {
        PolyglotPinReadout.title(trigger: trigger, context: context, note: note)
    }
}

/// Words for a pin decision the policy already made.
///
/// A bar that stays open stays quiet, the same branch `decide` takes when the pin holds
/// or automatic hide is off. An explicit dismiss speaks first, then a click outside,
/// then a pointer exit that schedules a close. The page name is not an argument.
/// A note is trimmed to space, tab, newline, carriage return, and U+00A0.
/// U+200B, U+000B, and U+3000 stay.
public enum PolyglotPinReadout {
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

    /// Empty when the bar stays open. Otherwise the closing word, then the trimmed note when it is not empty.
    public static func title(trigger: PolyglotPinTrigger, context: PolyglotPinContext, note: String) -> String {
        let head: String
        switch PolyglotPinPolicy.decide(trigger, context) {
        case .keepOpen:
            return ""
        case .close:
            head = trigger == .explicitDismiss ? "Dismissed" : "Outside"
        case .scheduleClose:
            head = "Soon"
        }
        let extra = trimmedNote(note)
        if extra.isEmpty { return head }
        return "\(head) \(extra)"
    }
}
