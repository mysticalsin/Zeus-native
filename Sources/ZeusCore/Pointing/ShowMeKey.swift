import Foundation

extension Shortcut {
    /// The show-me hold ("draw on screen"): the left Control key on its own. One place for the key.
    public static let showMe = Shortcut(modifiers: .control, side: .left)
}

/// The rules of the show-me hold, pure so they are tested without the app.
/// Control-click is a right click on macOS, so the hold only takes the mouse after `holdDelayMilliseconds`
/// and only while no mouse button is down: a quick Control-click reaches the app underneath.
public enum ShowMeKey {
    /// Virtual key code of the left Control key.
    public static let keyCode: UInt16 = 59
    /// The name used in settings and warnings.
    public static let displayName = "left Control"
    /// Hold this long before the overlay takes the mouse.
    public static let holdDelayMilliseconds = 350

    /// A modifiers-changed event that begins the hold: left Control pressed with no other modifier.
    public static func startsHold(modifiers: ShortcutModifiers, keyCode: UInt16) -> Bool {
        keyCode == Self.keyCode && modifiers == Shortcut.showMe.modifiers
    }

    /// Checked when the delay is up: Control alone is still held and no mouse button is down.
    public static func mayArm(modifiers: ShortcutModifiers, pressedMouseButtons: Int) -> Bool {
        modifiers == Shortcut.showMe.modifiers && pressedMouseButtons == 0
    }

    /// Control let go: a drawing in progress is finished.
    public static func endsHold(modifiers: ShortcutModifiers) -> Bool {
        !modifiers.contains(Shortcut.showMe.modifiers)
    }

    /// Control with another modifier (the talk chord, a shortcut): not a drawing.
    public static func cancelsHold(modifiers: ShortcutModifiers) -> Bool {
        modifiers.contains(Shortcut.showMe.modifiers) && modifiers != Shortcut.showMe.modifiers
    }

    /// Words for what this hold will do. A key code is dropped before the words are chosen.
    public static func holdReadout(modifiers: ShortcutModifiers, keyCode: UInt16, pressedMouseButtons: Int, note: String = "") -> String {
        ShowMeHoldReadout.title(modifiers: modifiers, keyCode: keyCode, pressedMouseButtons: pressedMouseButtons, note: note)
    }
}

/// Words for what the show-me hold will do.
///
/// Left Control alone, with no mouse button down, speaks Show me. A mouse button
/// speaks Button. Control with another modifier speaks Chord. A release, the right
/// Control key, and any other key stay quiet. A key code is not spoken.
/// A note is trimmed to space, tab, newline, carriage return, and U+00A0.
/// U+200B, U+000B, and U+3000 stay.
public enum ShowMeHoldReadout {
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

    /// Empty when the hold will not draw. Otherwise the decision, then the trimmed note when it is not empty.
    public static func title(modifiers: ShortcutModifiers, keyCode: UInt16, pressedMouseButtons: Int, note: String) -> String {
        let head: String
        if ShowMeKey.cancelsHold(modifiers: modifiers) {
            head = "Chord"
        } else if ShowMeKey.startsHold(modifiers: modifiers, keyCode: keyCode),
                  ShowMeKey.mayArm(modifiers: modifiers, pressedMouseButtons: pressedMouseButtons) {
            head = "Show me"
        } else if ShowMeKey.startsHold(modifiers: modifiers, keyCode: keyCode) {
            head = "Button"
        } else {
            return ""
        }
        let extra = trimmedNote(note)
        if extra.isEmpty { return head }
        return "\(head) \(extra)"
    }
}
