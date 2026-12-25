import Foundation

/// A thing the agent means to act on. `elementRef` is the world model's short ref when the target has an
/// Accessibility identity, and `nil` when it only exists as pixels.
public struct WorldPromptTarget: Equatable, Sendable {
    public var label: String
    public var elementRef: String?

    public init(label: String, elementRef: String?) {
        self.label = label
        self.elementRef = elementRef
    }
}

/// What a model prompt should carry about the screen this round.
public enum WorldPromptContext: Equatable, Sendable {
    public enum FrameReason: Equatable, Sendable {
        /// Nothing to resolve yet: the model has to look at the screen to pick a target.
        case noTargets
        /// At least one target has no Accessibility identity (or the model no longer holds it).
        case targetWithoutIdentity
        /// The cache cannot vouch for the world: not observed, aged, invalidated or another app in front.
        case worldNotFresh
    }

    /// The full compact state: the first prompt, or when the delta has a gap.
    case state(text: String, revision: UInt64)
    /// Only what changed since the revision the model last saw.
    case delta(text: String, from: UInt64, to: UInt64)
    /// A frame is still needed. `cropTargetIndexes` lists targets (by index) that need a crop instead of an id.
    case frame(reason: FrameReason, cropTargetIndexes: [Int])

    public var needsFrame: Bool {
        if case .frame = self { return true }
        return false
    }
}

public enum WorldPrompt {
    /// Decides what the next model prompt carries. When every target has an Accessibility identity and the world is
    /// fresh, the prompt is the state (first time) or a delta (after that) and no frame; otherwise a frame, with a
    /// crop only for the targets that lack an identity. Pure of side effects: it reads the model and returns text.
    public static func context(
        model: WorldModel,
        frontmostPID: Int32?,
        bounds: DesktopRect,
        targets: [WorldPromptTarget],
        lastSentRevision: UInt64?
    ) async -> WorldPromptContext {
        guard !targets.isEmpty else { return .frame(reason: .noTargets, cropTargetIndexes: []) }
        if await model.staleReason(forPID: frontmostPID) != nil {
            return .frame(reason: .worldNotFresh, cropTargetIndexes: [])
        }
        var withoutIdentity: [Int] = []
        for (index, target) in targets.enumerated() {
            guard let ref = target.elementRef,
                  let pid = frontmostPID,
                  await model.contains(ref: ref, inFocusedWindowOfPID: pid) else {
                withoutIdentity.append(index)
                continue
            }
        }
        guard withoutIdentity.isEmpty else {
            return .frame(reason: .targetWithoutIdentity, cropTargetIndexes: withoutIdentity)
        }
        if let last = lastSentRevision, let delta = await model.delta(since: last) {
            return .delta(text: WorldSerializer.serialize(delta, bounds: bounds), from: last, to: delta.toRevision)
        }
        let state = await model.state()
        return .state(text: WorldSerializer.serialize(state, bounds: bounds), revision: state.revision)
    }
}
