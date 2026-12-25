import Foundation

/// One entry in the model's change log. Carries refs and kinds only, never a name or a value: the delta looks the
/// current (already filtered) element up when it is serialized.
public struct WorldChange: Equatable, Sendable {
    public enum Kind: String, Sendable {
        case windowAppeared
        case elementAdded
        case elementRemoved
        case elementChanged
        case focusChanged
        case valueChanged
        case frontmostChanged
        case invalidated
    }

    public var revision: UInt64
    public var kind: Kind
    public var ref: String?
    public var windowID: String?

    public init(revision: UInt64, kind: Kind, ref: String?, windowID: String?) {
        self.revision = revision
        self.kind = kind
        self.ref = ref
        self.windowID = windowID
    }
}

/// What changed between two revisions, as current element data: what is new, what changed, what is gone.
public struct WorldDelta: Equatable, Sendable {
    public var fromRevision: UInt64
    public var toRevision: UInt64
    public var changes: [WorldChange]
    public var added: [WorldElement]
    public var removedRefs: [String]
    public var changed: [WorldElement]
    /// Present only when the focus changed in this span.
    public var focus: WorldFocus?
    /// Short ref of the focused element (when non-secure and known), even if that element itself did not change.
    public var focusedRef: String?

    public init(
        fromRevision: UInt64, toRevision: UInt64, changes: [WorldChange],
        added: [WorldElement], removedRefs: [String], changed: [WorldElement], focus: WorldFocus?,
        focusedRef: String? = nil
    ) {
        self.fromRevision = fromRevision
        self.toRevision = toRevision
        self.changes = changes
        self.added = added
        self.removedRefs = removedRefs
        self.changed = changed
        self.focus = focus
        self.focusedRef = focusedRef
    }

    public var isEmpty: Bool { added.isEmpty && removedRefs.isEmpty && changed.isEmpty && focus == nil }
}

/// Element-level diff between two walks of one window. Compares by stable id.
enum WorldDiff {
    static func changes(old: [WorldElement], new: [WorldElement], windowID: String) -> [WorldChange] {
        var oldByID: [String: WorldElement] = [:]
        for element in old { oldByID[element.id] = element }
        var changes: [WorldChange] = []
        var newIDs = Set<String>()
        for element in new {
            newIDs.insert(element.id)
            if let previous = oldByID[element.id] {
                if previous != element {
                    changes.append(WorldChange(revision: 0, kind: .elementChanged, ref: element.ref, windowID: windowID))
                }
            } else {
                changes.append(WorldChange(revision: 0, kind: .elementAdded, ref: element.ref, windowID: windowID))
            }
        }
        for element in old where !newIDs.contains(element.id) {
            changes.append(WorldChange(revision: 0, kind: .elementRemoved, ref: element.ref, windowID: windowID))
        }
        return changes
    }
}
