import Foundation

/// The Canopy earbud overlay's notch slot. Pure: it reads no radio, draws no pixels,
/// and keeps no queue. A refusal leaves the occupant unchanged.
public enum CanopySlot {
    public struct Decision: Equatable, Sendable {
        public var occupant: EarbudsCueOccupant
        public var shown: Bool
        public var duration: TimeInterval
        /// Refused cues are dropped. This is 0 on every decision.
        public var queued: Int

        public init(occupant: EarbudsCueOccupant, shown: Bool, duration: TimeInterval, queued: Int) {
            self.occupant = occupant
            self.shown = shown
            self.duration = duration
            self.queued = queued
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

    /// Admit `cue` over `occupant`, or drop it. Nothing is stored for later.
    public static func offer(_ cue: EarbudsCueShow, over occupant: EarbudsCueOccupant) -> Decision {
        let refused = Decision(occupant: occupant, shown: false, duration: 0, queued: 0)
        guard EarbudsCuePolicy.mayShow(cue, over: occupant) else { return refused }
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
            queued: 0
        )
    }

    /// Why this offer was dropped. A shown offer stays quiet. A protected hold stays quiet
    /// here, because that sentence belongs to the hold readout. The device name is not read.
    public static func dropReadout(
        _ cue: EarbudsCueShow, over occupant: EarbudsCueOccupant, note: String = ""
    ) -> String {
        EarbudsCuePolicy.canopyDropReadout(cue, over: occupant, note: note)
    }
}
