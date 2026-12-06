import Foundation

/// One phase from the product spec. `contractTested` means a deterministic check
/// on this branch passed. `siblingReported` means a pull request reported its
/// own tests and this branch did not re-run them. A landed pull stays in that
/// state until this harness runs those tests.
public struct AssistantPhaseSnapshot: Equatable, Sendable {
    public var id: Int
    public var name: String
    public var state: String
    public var note: String

    public init(id: Int, name: String, state: String, note: String) {
        self.id = id
        self.name = name
        self.state = state
        self.note = note
    }
}

public enum AssistantPhasePlan {
    public static let contractTested = "contractTested"
    public static let siblingReported = "siblingReported"
    public static let blocked = "blocked"

    public static func snapshot(parityUnmeasured: Bool) -> [AssistantPhaseSnapshot] {
        let hardening = parityUnmeasured ? blocked : contractTested
        let hardeningNote = parityUnmeasured
            ? "Reference parity is unmeasured. Device, permission, and recording checks were not run."
            : "Parity recordings were compared. This still does not make an exact-clone claim."
        return [
            AssistantPhaseSnapshot(id: 1, name: "Baseline", state: contractTested,
                                   note: "Inventory and the master matrix are on this branch."),
            AssistantPhaseSnapshot(id: 2, name: "Contracts", state: siblingReported,
                                   note: "PR 947 landed on main at 634a75d1. This harness did not re-run the scene protocol tests."),
            AssistantPhaseSnapshot(id: 3, name: "Screen guidance", state: siblingReported,
                                   note: "PR 951 owns the composer outline. Those tests were not executed here."),
            AssistantPhaseSnapshot(id: 4, name: "Voice and timing", state: siblingReported,
                                   note: "PR 948 owns the speech clock. Live playback was not run."),
            AssistantPhaseSnapshot(id: 5, name: "Rich visuals", state: siblingReported,
                                   note: "PR 950 landed on main at f808aa66. Its playback clock stub is not the delivery clock. Those tests were not re-run here."),
            AssistantPhaseSnapshot(id: 6, name: "Interaction and persistence", state: siblingReported,
                                   note: "PR 949 landed on main at c5f5263e. This harness did not re-run the walkthrough, approval, and snapshot tests."),
            AssistantPhaseSnapshot(id: 7, name: "Product surfaces", state: blocked,
                                   note: "Onboarding, notch, dictation, and settings exist on main and are not re-proven as one journey."),
            AssistantPhaseSnapshot(id: 8, name: "Hardening", state: hardening, note: hardeningNote),
        ]
    }

    /// Phases for the delivery record. This harness does not open recording files,
    /// so it passes `filesOpened: false`. Beat math can be measured and phase 8
    /// still stays blocked. `filesOpened` is true only for a runner that read both files.
    public static func deliveryPhases(filesOpened: Bool, comparisonRecorded: Bool) -> [AssistantPhaseSnapshot] {
        snapshot(parityUnmeasured: !filesOpened || !comparisonRecorded)
    }

    /// A proposed pass on phase 8 is rejected while reference parity is unmeasured.
    public static func accepting(_ proposed: [AssistantPhaseSnapshot], parityUnmeasured: Bool) -> [AssistantPhaseSnapshot] {
        proposed.map { phase in
            guard phase.id == 8, parityUnmeasured, phase.state == contractTested else { return phase }
            return AssistantPhaseSnapshot(
                id: 8, name: phase.name, state: blocked,
                note: "Reference parity is unmeasured, so hardening is not complete.")
        }
    }

    public static func hardeningPassed(_ phases: [AssistantPhaseSnapshot], parityUnmeasured: Bool) -> Bool {
        if parityUnmeasured { return false }
        return phases.first { $0.id == 8 }?.state == contractTested
    }
}
