import Foundation

/// Decides whether a live walkthrough step moves on. The Mac observer feeds it
/// accessibility notifications. A pointer position is never a completed step.
/// One activation for the armed element and generation advances once. A second
/// notification, a late generation, another element, or a move or focus notice stays.
/// This type does not read the screen, prompt for Accessibility, or perform an action.
public struct LiveWalkthroughAccessibility: Equatable, Sendable {
    public struct Arm: Equatable, Sendable {
        public var stepID: String
        public var elementID: String
        public var generation: String

        public init(stepID: String, elementID: String, generation: String) {
            self.stepID = stepID
            self.elementID = elementID
            self.generation = generation
        }
    }

    public enum Notice: Equatable, Sendable {
        case accessibility(elementID: String, name: String, generation: String)
        case pointer(generation: String)
    }

    public enum Decision: Equatable, Sendable {
        case advance(stepID: String, generation: String)
        case stay
    }

    /// Notifications that mean the person changed the armed control.
    /// Focus, movement, resize, and destruction do not.
    public static let activationNotifications: [String] = [
        "AXMenuItemSelected",
        "AXValueChanged",
        "AXSelectedChildrenChanged",
        "AXSelectedRowsChanged",
    ]

    public private(set) var armed: Arm?
    private var advancedGenerations: [String] = []

    public init() {}

    public mutating func arm(_ arm: Arm) {
        guard !arm.stepID.isEmpty, !arm.elementID.isEmpty, !arm.generation.isEmpty else {
            armed = nil
            return
        }
        armed = arm
    }

    public mutating func disarm() {
        armed = nil
    }

    public mutating func decide(_ notice: Notice) -> Decision {
        guard let armed else { return .stay }
        switch notice {
        case .pointer:
            return .stay
        case .accessibility(let elementID, let name, let generation):
            guard generation == armed.generation,
                  elementID == armed.elementID,
                  Self.activationNotifications.contains(name),
                  !advancedGenerations.contains(generation) else { return .stay }
            advancedGenerations.append(generation)
            return .advance(stepID: armed.stepID, generation: generation)
        }
    }
}
