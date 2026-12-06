import Foundation

/// The Canopy earbud overlay's notch slot. Pure: it reads no radio, draws no pixels,
/// and keeps no queue. A refusal leaves the occupant unchanged.
/// A blank id or a dropped levels update names the reason. The device name is not in it.
public enum CanopySlot {
    public struct Decision: Equatable, Sendable {
        public var occupant: EarbudsCueOccupant
        public var shown: Bool
        public var duration: TimeInterval
        /// Refused cues are dropped. This is 0 on every decision.
        public var queued: Int
        /// Why a blank id or a levels update was dropped.
        /// Empty when the cue is shown. Empty when a connect or a disconnect was refused
        /// because a protected cue holds the slot. The device name and the device id are absent.
        public var reason: String

        public init(
            occupant: EarbudsCueOccupant,
            shown: Bool,
            duration: TimeInterval,
            queued: Int,
            reason: String = ""
        ) {
            self.occupant = occupant
            self.shown = shown
            self.duration = duration
            self.queued = queued
            self.reason = reason
        }
    }

    /// A connected presence cue with battery levels is a levels update. A disconnect stays a disconnect.
    public static func show(from cue: EarbudsCue) -> EarbudsCueShow {
        let kind: EarbudsCueShow.Kind
        switch cue.event {
        case .disconnected:
            kind = .disconnected
        case .connected:
            kind = cue.levels.isEmpty ? .connected : .levels
        }
        return EarbudsCueShow(id: cue.id.address, name: cue.name, kind: kind)
    }

    /// Words for a dropped blank id or a dropped levels update.
    /// A shown cue stays quiet. A refused connect or disconnect stays quiet here.
    /// The device name is not read.
    public static func dropReadout(
        _ cue: EarbudsCueShow,
        over occupant: EarbudsCueOccupant,
        note: String = ""
    ) -> String {
        CanopyDropReadout.title(id: cue.id, kind: cue.kind, over: occupant, note: note)
    }

    /// Admit `cue` over `occupant`, or drop it. Nothing is stored for later.
    /// `reason` explains a blank id or a dropped levels update, and is empty otherwise.
    public static func offer(_ cue: EarbudsCueShow, over occupant: EarbudsCueOccupant) -> Decision {
        let reason = dropReadout(cue, over: occupant)
        guard EarbudsCuePolicy.mayShow(cue, over: occupant) else {
            return Decision(occupant: occupant, shown: false, duration: 0, queued: 0, reason: reason)
        }
        let id = EarbudsCuePolicyBox.trimmedID(cue.id)
        let next: EarbudsCueOccupant
        switch cue.kind {
        case .connected:
            next = .earbuds(id: id, name: cue.name, connected: true)
        case .disconnected:
            next = .earbuds(id: id, name: cue.name, connected: false)
        case .levels:
            next = .earbuds(id: id, name: cue.name, connected: true)
        }
        return Decision(
            occupant: next,
            shown: true,
            duration: EarbudsCuePolicy.duration(cue.kind),
            queued: 0,
            reason: reason
        )
    }
}

/// Words for a Canopy drop. Pure: it reads no radio and draws no pixels.
///
/// A blank id says Blank, including a levels update and a protected slot.
/// A levels update over a protected cue names that cue.
/// A levels update with no connected device says Disconnected.
/// A levels update for another connected id says Different.
/// A shown cue says nothing. A refused connect or disconnect says nothing here.
/// The device name is not an argument. A note keeps a zero-width space.
public enum CanopyDropReadout {
    /// Space, tab, newline, carriage return, and no-break space. U+200B is not a member.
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

    /// Empty when this cue is not a blank id and not a dropped levels update.
    /// Otherwise the reason, then the trimmed note when it is not empty.
    public static func title(
        id: String,
        kind: EarbudsCueShow.Kind,
        over occupant: EarbudsCueOccupant,
        note: String = ""
    ) -> String {
        let trimmed = EarbudsCuePolicyBox.trimmedID(id)
        let head: String
        if trimmed.isEmpty {
            head = "Blank"
        } else if kind == .levels {
            if case .protected = occupant {
                guard let word = CanopyHoldReadout.title(over: occupant), !word.isEmpty else { return "" }
                head = word
            } else if case .earbuds(let currentID, _, true) = occupant {
                if EarbudsCuePolicyBox.trimmedID(currentID) == trimmed {
                    return ""
                }
                head = "Different"
            } else {
                head = "Disconnected"
            }
        } else {
            return ""
        }
        let extra = trimmedNote(note)
        if extra.isEmpty { return head }
        return "\(head) \(extra)"
    }
}
