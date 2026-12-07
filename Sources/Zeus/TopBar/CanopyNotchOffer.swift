import Foundation
#if canImport(ZeusCore)
import ZeusCore
#endif

/// The closed notch asks Canopy before an earbud cue is shown.
///
/// The app target imports ZeusCore. The Linux twin compiles this file beside the slot
/// sources, so that import is skipped there. A refusal leaves the remembered occupant
/// unchanged. This type draws nothing and opens no radio.
public struct CanopyNotchOffer {
    public private(set) var occupant: EarbudsCueOccupant = .none

    public init() {}

    /// `visible` is the cue already on the notch. A protected or other cue stays in front.
    /// A blank remembered id is an empty session and does not adopt a visible earbuds cue.
    /// A clear notch keeps the remembered device.
    public mutating func offer(_ cue: EarbudsCueShow, visible: EarbudsCueOccupant) -> CanopySlot.Decision {
        let current = Self.slot(visible: visible, remembered: occupant)
        let decision = CanopySlot.offer(cue, over: current)
        if decision.shown {
            occupant = decision.occupant
        }
        return decision
    }

    public static func slot(visible: EarbudsCueOccupant, remembered: EarbudsCueOccupant) -> EarbudsCueOccupant {
        EarbudsCuePolicy.sessionOccupant(visible: visible, remembered: remembered)
    }
}
