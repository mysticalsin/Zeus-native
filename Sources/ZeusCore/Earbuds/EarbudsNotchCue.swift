import Foundation

/// The line the closed notch shows for one earbud cue, and the sentence to speak.
///
/// Hide details keeps the notch on "Connected" or "Disconnected" and the voice on
/// "Earbuds connected." A shown charge uses the same words as the cue list.
/// The notch keeps the cue for the earbud policy's connect or disconnect time.
public struct EarbudsNotchCue: Equatable, Sendable {
    public var text: String
    public var connected: Bool
    public var spoken: String
    public var duration: TimeInterval

    public init(text: String, connected: Bool, spoken: String, duration: TimeInterval) {
        self.text = text
        self.connected = connected
        self.spoken = spoken
        self.duration = duration
    }

    public static func make(_ facts: EarbudsCueFacts, hideDetails: Bool) -> EarbudsNotchCue {
        let lines = EarbudsWords.cueStatus(facts, hideDetails: hideDetails).map(\.text).filter { !$0.isEmpty }
        let text = lines.isEmpty ? (facts.connected ? "Connected" : "Disconnected") : lines.joined(separator: " · ")
        let kind: EarbudsCueShow.Kind = facts.connected ? .connected : .disconnected
        return EarbudsNotchCue(
            text: text,
            connected: facts.connected,
            spoken: EarbudsWords.spoken(facts, hideDetails: hideDetails),
            duration: EarbudsCuePolicy.duration(kind)
        )
    }

    /// The closed-notch words after a Canopy decision. A refusal stays quiet.
    /// The device name is not part of these words.
    public static func canopyReadout(shown: Bool, kind: EarbudsCueShow.Kind, charge: String = "") -> String? {
        CanopyNotchReadout.title(shown: shown, kind: kind, charge: charge)
    }
}

/// Words for a Canopy notch decision. Pure: it reads no radio and draws no pixels.
/// A refusal stays quiet. A levels charge keeps a zero-width space.
public enum CanopyNotchReadout {
    /// Space, tab, newline, carriage return, and no-break space. U+200B is not a member.
    /// Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank, so a charge is not asked of that set.
    public static let blankScalars: Set<Unicode.Scalar> = [
        " ",
        "\t",
        "\n",
        "\r",
        "\u{00A0}",
    ]

    /// Leading and trailing members of `blankScalars` only. A zero-width space stays.
    public static func trimmedCharge(_ raw: String) -> String {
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

    /// Quiet when the slot did not show the cue.
    /// A shown connect says Connected. A shown disconnect says Disconnected.
    /// A shown levels update says Levels, then the trimmed charge when one remains.
    public static func title(shown: Bool, kind: EarbudsCueShow.Kind, charge: String = "") -> String? {
        guard shown else { return nil }
        switch kind {
        case .connected:
            return "Connected"
        case .disconnected:
            return "Disconnected"
        case .levels:
            let trimmed = trimmedCharge(charge)
            return trimmed.isEmpty ? "Levels" : "Levels \(trimmed)"
        }
    }
}
