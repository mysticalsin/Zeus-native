import Foundation

// The live world model. One actor holds a revisioned, text-safe picture of the desktop: windows, the focused
// element, per-window element lists with stable ids, and the last K changes. It never touches Accessibility:
// the app feeds it walks and notifications, and asks it before it walks again. Pure Foundation, so it is tested
// on synthetic trees only.
//
// Privacy: every name and value passes `DesktopControlNameFilter` on the way in, secure fields are dropped before
// anything is stored (only a count remains), and nothing here ever holds a window title.

// MARK: - Values

/// The focused element, reduced to what a model may be told. A secure focus keeps no name and no id.
public struct WorldFocus: Equatable, Sendable {
    public var role: String
    public var name: String
    public var isSecure: Bool
    public var elementID: String?

    public init(role: String, name: String, isSecure: Bool, elementID: String? = nil) {
        self.role = role
        self.isSecure = isSecure
        self.name = isSecure ? "" : DesktopControlNameFilter.clean(name)
        self.elementID = isSecure ? nil : elementID
    }
}

/// An element as a walker reports it, before any filtering. A walker marks secure fields; the model drops them.
public struct WorldRawElement: Equatable, Sendable {
    public var id: String
    public var role: String
    public var name: String
    public var value: String?
    public var isSecure: Bool
    public var isActionable: Bool
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(
        id: String, role: String, name: String, value: String?, isSecure: Bool, isActionable: Bool,
        x: Double, y: Double, width: Double, height: Double
    ) {
        self.id = id
        self.role = role
        self.name = name
        self.value = value
        self.isSecure = isSecure
        self.isActionable = isActionable
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
}

/// An element the model holds. `id` is the walker's stable id (it survives re-walks while the element lives);
/// `ref` is the short alias a model prompt uses, assigned once per id.
public struct WorldElement: Equatable, Sendable {
    public var id: String
    public var ref: String
    public var role: String
    /// Filtered. Empty means the element has no usable accessibility name (a numbered-navigation candidate).
    public var name: String
    /// Filtered, never present for a secure field. Walkers only supply it for plain text fields.
    public var value: String?
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double
    public var isActionable: Bool

    public init(
        id: String, ref: String, role: String, name: String, value: String?,
        x: Double, y: Double, width: Double, height: Double, isActionable: Bool
    ) {
        self.id = id
        self.ref = ref
        self.role = role
        self.name = name
        self.value = value
        self.x = x
        self.y = y
        self.width = width
        self.height = height
        self.isActionable = isActionable
    }

    public var centerX: Double { x + width / 2 }
    public var centerY: Double { y + height / 2 }

    /// The control record today's executor understands, when this element is one of its roles.
    public var rawControl: DesktopRawControl? {
        guard isActionable, let controlRole = DesktopControlRole(rawValue: role) else { return nil }
        return DesktopRawControl(id: id, role: controlRole, name: name, x: x, y: y, width: width, height: height)
    }
}

public struct WorldWindow: Equatable, Sendable {
    public var id: String
    public var ref: String
    public var pid: Int32
    public var bounds: DesktopRect
    public var elements: [WorldElement]
    public var walkedAtMs: Double
    /// A notification, a press or a failed identity check said this walk can no longer be trusted.
    public var isInvalidated: Bool
    /// Secure fields the walk saw and dropped. A count only: nothing about them is kept.
    public var secureElementsDropped: Int

    public init(
        id: String, ref: String, pid: Int32, bounds: DesktopRect, elements: [WorldElement],
        walkedAtMs: Double, isInvalidated: Bool, secureElementsDropped: Int
    ) {
        self.id = id
        self.ref = ref
        self.pid = pid
        self.bounds = bounds
        self.elements = elements
        self.walkedAtMs = walkedAtMs
        self.isInvalidated = isInvalidated
        self.secureElementsDropped = secureElementsDropped
    }

    /// The same data in the shape `DesktopControlMap` consumes: named controls, and the nameless ones apart.
    public var controlSnapshot: DesktopControlSnapshot {
        var named: [DesktopRawControl] = []
        var unnamed: [DesktopRawControl] = []
        for element in elements {
            guard let control = element.rawControl else { continue }
            if element.name.isEmpty { unnamed.append(control) } else { named.append(control) }
        }
        return DesktopControlSnapshot(windowID: id, controls: named, unnamedControls: unnamed)
    }
}

public struct WorldState: Equatable, Sendable {
    public var revision: UInt64
    public var frontmostPID: Int32?
    public var focusedWindowID: String?
    /// `nil` means unknown, for example right after a focus notification and before the next walk.
    public var focus: WorldFocus?
    /// The front app's window first.
    public var windows: [WorldWindow]

    public init(revision: UInt64, frontmostPID: Int32?, focusedWindowID: String?, focus: WorldFocus?, windows: [WorldWindow]) {
        self.revision = revision
        self.frontmostPID = frontmostPID
        self.focusedWindowID = focusedWindowID
        self.focus = focus
        self.windows = windows
    }
}

/// What a walker hands over after one Accessibility walk of one window.
public struct WorldWalk: Sendable {
    public var pid: Int32
    public var windowID: String
    public var windowBounds: DesktopRect
    public var snapshot: DesktopControlSnapshot
    /// Elements beyond the button-like controls: text fields, headings. Secure ones are dropped on ingest.
    public var extraElements: [WorldRawElement]
    public var focus: WorldFocus?

    public init(
        pid: Int32, windowID: String, windowBounds: DesktopRect, snapshot: DesktopControlSnapshot,
        extraElements: [WorldRawElement] = [], focus: WorldFocus? = nil
    ) {
        self.pid = pid
        self.windowID = windowID
        self.windowBounds = windowBounds
        self.snapshot = snapshot
        self.extraElements = extraElements
        self.focus = focus
    }
}

public enum WorldStaleReason: Equatable, Sendable {
    case notFrontmost
    case notObserved
    case noWalk
    case invalidated
    case aged
}

public struct WorldRead: Sendable {
    public enum Source: Equatable, Sendable { case cache, walk }
    public var snapshot: DesktopControlSnapshot?
    public var source: Source
    public var revision: UInt64
}

public enum WorldDispatchRefusal: Equatable, Sendable {
    /// The id is not in the model, or belongs to another window: it came from an earlier walk.
    case unknownElement
    /// The window changed since the walk (a notification, another app in front, a press).
    case windowChanged
    /// The live element is no longer the one the id was issued for (`CFEqual` said no).
    case identityMismatch
}

public enum WorldDispatchDecision: Equatable, Sendable {
    case allowed(WorldElement)
    case refused(WorldDispatchRefusal)
}

/// The mandatory recheck at dispatch. The app implements it with a live `CFEqual` against the element it holds.
public protocol WorldIdentityChecker: Sendable {
    func isSameElement(_ element: WorldElement, windowID: String) async -> Bool
}

// MARK: - The actor

public actor WorldModel {
    public struct Limits: Equatable, Sendable {
        /// A walk older than this is never served: the model forces a re-walk.
        public var maxAgeMs: Double
        public var changeLogCapacity: Int
        public var maxWindows: Int
        public var maxElementsPerWindow: Int

        public init(maxAgeMs: Double = 3_000, changeLogCapacity: Int = 32, maxWindows: Int = 8, maxElementsPerWindow: Int = DesktopControlMap.maxSnapshotControls) {
            self.maxAgeMs = maxAgeMs
            self.changeLogCapacity = changeLogCapacity
            self.maxWindows = maxWindows
            self.maxElementsPerWindow = maxElementsPerWindow
        }
    }

    public private(set) var revision: UInt64 = 0

    private let limits: Limits
    private let nowMs: @Sendable () -> Double

    private var windows: [String: WorldWindow] = [:]
    private var focusedWindowByPID: [Int32: String] = [:]
    private var elementWindow: [String: String] = [:]
    private var refByID: [String: String] = [:]
    private var idByRef: [String: String] = [:]
    private var windowRefByID: [String: String] = [:]
    private var nextElementNumber = 1
    private var nextWindowNumber = 1
    private var observed: Set<Int32> = []
    private var frontmostPID: Int32?
    private var focus: WorldFocus?
    private var log: [WorldChange] = []
    /// The highest revision with a change already dropped from the log. A delta older than this has a gap.
    private var logFloor: UInt64 = 0
    /// The highest revision where a structural context shift (frontmost/window switch, termination, eviction,
    /// Space/display change) made incremental deltas incomplete; callers before this revision get full state.
    private var fullStateRequiredFloor: UInt64 = 0
    /// Bumped on every invalidation. A walk that sees it move knows its result may already be out of date.
    private var invalidationCounter: UInt64 = 0
    /// Monotonic generation assigned before each async walk so a slow older walk cannot overwrite a newer one.
    private var walkGeneration: UInt64 = 0
    private var appliedWalkGenerationByWindow: [String: UInt64] = [:]
    /// Per-PID termination counter so a walk in flight when an app quits can never re-populate the dead PID.
    private var terminatedGenerationByPID: [Int32: UInt64] = [:]
    /// Bumped whenever focus changes so a slow walk cannot overwrite a fresher focus state.
    private var focusGeneration: UInt64 = 0

    public init(limits: Limits = Limits(), nowMs: @escaping @Sendable () -> Double) {
        self.limits = limits
        self.nowMs = nowMs
    }

    // MARK: Reads

    public func state() -> WorldState {
        let front = frontmostPID
        let ordered = windows.values.sorted { lhs, rhs in
            let lhsFront = lhs.pid == front
            let rhsFront = rhs.pid == front
            if lhsFront != rhsFront { return lhsFront }
            if lhs.walkedAtMs != rhs.walkedAtMs { return lhs.walkedAtMs > rhs.walkedAtMs }
            return lhs.id < rhs.id
        }
        let focusedWindow = front.flatMap { focusedWindowByPID[$0] }
        return WorldState(revision: revision, frontmostPID: front, focusedWindowID: focusedWindow, focus: focus, windows: ordered)
    }

    public func lookup(id: String) -> WorldElement? {
        guard let windowID = elementWindow[id] else { return nil }
        return windows[windowID]?.elements.first { $0.id == id }
    }

    public func lookup(ref: String) -> WorldElement? {
        guard let id = idByRef[ref] else { return nil }
        return lookup(id: id)
    }

    /// True only when `ref` resolves to an element currently inside the focused window of `pid`.
    public func contains(ref: String, inFocusedWindowOfPID pid: Int32) -> Bool {
        guard let id = idByRef[ref],
              let focusedID = focusedWindowByPID[pid],
              let window = windows[focusedID],
              window.pid == pid else { return false }
        return elementWindow[id] == focusedID && window.elements.contains(where: { $0.id == id })
    }

    public func recentChanges() -> [WorldChange] { log }

    /// What changed after `since`, or `nil` when that is older than the log keeps or crossed a frontmost/window/
    /// eviction/termination boundary (send the full state instead).
    public func delta(since: UInt64) -> WorldDelta? {
        guard since <= revision, since >= logFloor, since >= fullStateRequiredFloor else { return nil }
        let changes = log.filter { $0.revision > since }
        var added: [WorldElement] = []
        var changed: [WorldElement] = []
        var removed: [String] = []
        var seenAdded = Set<String>()
        for change in changes {
            switch change.kind {
            case .windowAppeared:
                if let windowID = change.windowID, let window = windows[windowID] {
                    for element in window.elements where seenAdded.insert(element.ref).inserted { added.append(element) }
                }
            case .elementAdded:
                if let ref = change.ref, let element = lookup(ref: ref), seenAdded.insert(element.ref).inserted { added.append(element) }
            case .elementChanged:
                if let ref = change.ref, let element = lookup(ref: ref), !seenAdded.contains(element.ref), !changed.contains(where: { $0.ref == element.ref }) {
                    changed.append(element)
                }
            case .elementRemoved:
                if let ref = change.ref, lookup(ref: ref) == nil, !removed.contains(ref) { removed.append(ref) }
            default:
                break
            }
        }
        let focusChanged = changes.contains { $0.kind == .focusChanged }
        let deltaFocus = focusChanged ? focus : nil
        let resolvedFocusedRef: String? = deltaFocus.flatMap { current in
            guard !current.isSecure, let id = current.elementID else { return nil }
            return refByID[id]
        }
        return WorldDelta(
            fromRevision: since, toRevision: revision, changes: changes,
            added: added, removedRefs: removed, changed: changed, focus: deltaFocus,
            focusedRef: resolvedFocusedRef
        )
    }

    /// Why the cache cannot serve `pid` right now, or `nil` when it can.
    public func staleReason(forPID pid: Int32?) -> WorldStaleReason? {
        guard let pid, frontmostPID == pid else { return .notFrontmost }
        guard observed.contains(pid) else { return .notObserved }
        guard let windowID = focusedWindowByPID[pid], let window = windows[windowID], window.pid == pid else { return .noWalk }
        if window.isInvalidated { return .invalidated }
        if nowMs() - window.walkedAtMs > limits.maxAgeMs { return .aged }
        return nil
    }

    // MARK: Feeding the model

    public func setObserving(pid: Int32, _ isObserving: Bool) {
        if isObserving {
            // Changes before the observer existed were never reported, so what was walked earlier cannot be trusted.
            if observed.insert(pid).inserted { markInvalidated(pid: pid) }
        } else {
            observed.remove(pid)
            markInvalidated(pid: pid)
        }
    }

    public func setFrontmost(pid: Int32) {
        guard frontmostPID != pid else { return }
        frontmostPID = pid
        focusGeneration &+= 1
        if let wid = focusedWindowByPID[pid], windows[wid]?.pid != pid {
            focusedWindowByPID[pid] = nil
        }
        bump([WorldChange(revision: 0, kind: .frontmostChanged, ref: nil, windowID: nil)])
        fullStateRequiredFloor = max(fullStateRequiredFloor, revision)
    }

    /// Marks the walked windows of `pid` (all apps for `nil`) as untrustworthy. The next read re-walks.
    public func invalidate(pid: Int32?) {
        markInvalidated(pid: pid)
        bump([WorldChange(revision: 0, kind: .invalidated, ref: nil, windowID: nil)])
    }

    /// Zeus posted an input of its own (a click, a scroll, a key chord, typed text). Apps announce nothing for a
    /// scroll and little for a click, yet the controls move, so every walked window is untrustworthy now. The
    /// executor calls this through the host right after each executed input step, and the input poster can call it
    /// directly. One revision.
    public func noteSyntheticInput() {
        markInvalidated(pid: nil)
        bump([WorldChange(revision: 0, kind: .invalidated, ref: nil, windowID: nil)])
    }

    /// Applies one coalesced batch: one revision, however many notifications it holds.
    public func ingest(notifications: [WorldNotification]) {
        guard !notifications.isEmpty else { return }
        var changes: [WorldChange] = []
        var requiresFullState = false
        for notification in notifications {
            switch notification.kind {
            case .focusedElementChanged:
                focus = nil
                focusGeneration &+= 1
                changes.append(WorldChange(revision: 0, kind: .focusChanged, ref: nil, windowID: nil))
            case .valueChanged:
                // Structural: a scroll changes values and moves every rectangle under the pointer.
                markInvalidated(pid: notification.pid)
                changes.append(WorldChange(revision: 0, kind: .valueChanged, ref: nil, windowID: nil))
            case .appActivated:
                frontmostPID = notification.pid
                focusGeneration &+= 1
                if let wid = focusedWindowByPID[notification.pid], windows[wid]?.pid != notification.pid {
                    focusedWindowByPID[notification.pid] = nil
                }
                markInvalidated(pid: notification.pid)
                requiresFullState = true
                changes.append(WorldChange(revision: 0, kind: .frontmostChanged, ref: nil, windowID: nil))
            case .appTerminated:
                forget(pid: notification.pid)
                requiresFullState = true
                changes.append(WorldChange(revision: 0, kind: .invalidated, ref: nil, windowID: nil))
            case .displayConfigurationChanged, .activeSpaceChanged:
                markInvalidated(pid: nil)
                requiresFullState = true
                changes.append(WorldChange(revision: 0, kind: .invalidated, ref: nil, windowID: nil))
            default:
                markInvalidated(pid: notification.pid)
                changes.append(WorldChange(revision: 0, kind: .invalidated, ref: nil, windowID: nil))
            }
        }
        bump(changes)
        if requiresFullState { fullStateRequiredFloor = max(fullStateRequiredFloor, revision) }
    }

    /// Stores one walk. A walk that finds nothing new changes no revision.
    @discardableResult
    public func ingest(walk: WorldWalk) -> WorldDelta? {
        ingestWalk(walk, walkedAtMs: nowMs(), walkGen: nil, expectedFocusGen: nil)
    }

    @discardableResult
    private func ingestWalk(
        _ walk: WorldWalk,
        walkedAtMs: Double,
        walkGen: UInt64?,
        expectedFocusGen: UInt64?
    ) -> WorldDelta? {
        if let walkGen, let applied = appliedWalkGenerationByWindow[walk.windowID], walkGen < applied {
            return nil
        }
        if let walkGen {
            appliedWalkGenerationByWindow[walk.windowID] = walkGen
        }
        let previousRevision = revision
        let previous = windows[walk.windowID]
        let previousFocusedWindow = focusedWindowByPID[walk.pid]
        let elements = sanitizedElements(from: walk)
        let secureDropped = walk.extraElements.filter(Self.isSecure).count
        let windowRef = windowRefByID[walk.windowID] ?? {
            let ref = "w\(nextWindowNumber)"
            nextWindowNumber += 1
            windowRefByID[walk.windowID] = ref
            return ref
        }()
        let newWindow = WorldWindow(
            id: walk.windowID, ref: windowRef, pid: walk.pid, bounds: walk.windowBounds, elements: elements,
            walkedAtMs: walkedAtMs, isInvalidated: false, secureElementsDropped: secureDropped
        )

        var changes: [WorldChange] = []
        if let previous {
            changes += WorldDiff.changes(old: previous.elements, new: elements, windowID: walk.windowID)
            for gone in previous.elements where !elements.contains(where: { $0.id == gone.id }) {
                elementWindow[gone.id] = nil
                refByID[gone.id] = nil
                idByRef[gone.ref] = nil
            }
        } else {
            changes.append(WorldChange(revision: 0, kind: .windowAppeared, ref: windowRef, windowID: walk.windowID))
        }
        windows[walk.windowID] = newWindow
        focusedWindowByPID[walk.pid] = walk.windowID
        for element in elements { elementWindow[element.id] = walk.windowID }

        let canUpdateFocus = expectedFocusGen == nil || expectedFocusGen == focusGeneration
        if canUpdateFocus, walk.pid == frontmostPID || frontmostPID == nil {
            if focus != walk.focus {
                focus = walk.focus
                changes.append(WorldChange(revision: 0, kind: .focusChanged, ref: nil, windowID: nil))
            }
        }
        let evicted = evictWindowsIfNeeded(keeping: walk.windowID)
        let windowSwitched = previousFocusedWindow != nil && previousFocusedWindow != walk.windowID
        if evicted || windowSwitched {
            if changes.isEmpty {
                changes.append(WorldChange(revision: 0, kind: .invalidated, ref: nil, windowID: walk.windowID))
            }
        }
        guard !changes.isEmpty else { return nil }
        bump(changes)
        if evicted || windowSwitched {
            fullStateRequiredFloor = max(fullStateRequiredFloor, revision)
        }
        return delta(since: previousRevision)
    }

    /// The read-through every caller uses: serve the cache when it is fresh, otherwise run `walk` and store it.
    public func read(frontmostPID requestedPID: Int32?, walk: @Sendable () async -> WorldWalk?) async -> WorldRead {
        if staleReason(forPID: requestedPID) == nil,
           let pid = requestedPID, let windowID = focusedWindowByPID[pid], let window = windows[windowID] {
            return WorldRead(snapshot: window.controlSnapshot, source: .cache, revision: revision)
        }
        let counterBefore = invalidationCounter
        let focusGenBefore = focusGeneration
        walkGeneration &+= 1
        let myWalkGen = walkGeneration
        let walkStartedAt = nowMs()
        let termGenSnapshot = terminatedGenerationByPID
        guard let result = await walk() else {
            return WorldRead(snapshot: nil, source: .walk, revision: revision)
        }
        // If this process terminated while the walk was running, refuse to cache or return dead-process data.
        if terminatedGenerationByPID[result.pid] != termGenSnapshot[result.pid] {
            return WorldRead(snapshot: nil, source: .walk, revision: revision)
        }
        // If a newer walk already committed for this window, do not clobber it with an older slow walk.
        if let applied = appliedWalkGenerationByWindow[result.windowID], myWalkGen < applied {
            return WorldRead(snapshot: windows[result.windowID]?.controlSnapshot, source: .walk, revision: revision)
        }
        ingestWalk(result, walkedAtMs: walkStartedAt, walkGen: myWalkGen, expectedFocusGen: focusGenBefore)
        if invalidationCounter != counterBefore {
            // Something changed while the walk ran: hand the caller what it saw, but do not let anyone reuse it.
            markInvalidated(pid: result.pid)
        }
        let sanitizedSnapshot = windows[result.windowID]?.controlSnapshot
        return WorldRead(snapshot: sanitizedSnapshot, source: .walk, revision: revision)
    }

    // MARK: Dispatch

    /// The part of the dispatch check that needs no live element: is this id still the model's, in an untouched window.
    public func authorizeDispatch(elementID: String, windowID: String) -> WorldDispatchRefusal? {
        guard elementWindow[elementID] == windowID, let window = windows[windowID],
              window.elements.contains(where: { $0.id == elementID }) else {
            return .unknownElement
        }
        if window.isInvalidated { return .windowChanged }
        if let front = frontmostPID, front != window.pid { return .windowChanged }
        return nil
    }

    /// Allows an action on `elementID` only if the model still holds it AND the live identity recheck passes.
    /// The recheck is never skipped, a cache hit included.
    ///
    /// A refusal from the model itself (a notification landed during the walk, so the window reads as changed) is
    /// not final when the caller supplies `rewalk`: the model walks once, stores it and asks again. A change that
    /// the live check would have accepted then no longer refuses a target. A live identity mismatch is never
    /// retried: the live element said no, and a new walk cannot change that.
    public func resolveForDispatch(
        elementID: String, windowID: String, checker: any WorldIdentityChecker,
        rewalk: (@Sendable () async -> WorldWalk?)? = nil
    ) async -> WorldDispatchDecision {
        var refusal = authorizeDispatch(elementID: elementID, windowID: windowID)
        if refusal != nil, let rewalk {
            let counterBefore = invalidationCounter
            let focusGenBefore = focusGeneration
            walkGeneration &+= 1
            let myWalkGen = walkGeneration
            let walkStartedAt = nowMs()
            let termGenSnapshot = terminatedGenerationByPID
            if let walk = await rewalk(),
               terminatedGenerationByPID[walk.pid] == termGenSnapshot[walk.pid] {
                ingestWalk(walk, walkedAtMs: walkStartedAt, walkGen: myWalkGen, expectedFocusGen: focusGenBefore)
                // Something changed while the walk ran: the retry may still use what it saw, but nobody reuses it.
                if invalidationCounter != counterBefore { markInvalidated(pid: walk.pid) }
            }
            refusal = authorizeDispatch(elementID: elementID, windowID: windowID)
        }
        if let refusal { return .refused(refusal) }
        guard let element = lookup(id: elementID) else { return .refused(.unknownElement) }
        let pid = windows[windowID]?.pid
        let same = await checker.isSameElement(element, windowID: windowID)
        guard same else {
            markInvalidated(pid: pid)
            bump([WorldChange(revision: 0, kind: .invalidated, ref: nil, windowID: windowID)])
            return .refused(.identityMismatch)
        }
        // The world may have moved while the checker ran.
        if let refusal = authorizeDispatch(elementID: elementID, windowID: windowID) { return .refused(refusal) }
        return .allowed(element)
    }

    // MARK: Internals

    private static func isSecure(_ element: WorldRawElement) -> Bool {
        element.isSecure || element.role.lowercased().contains("secure")
    }

    private func ref(forElementID id: String) -> String {
        if let existing = refByID[id] { return existing }
        let ref = "e\(nextElementNumber)"
        nextElementNumber += 1
        refByID[id] = ref
        idByRef[ref] = id
        return ref
    }

    private func sanitizedElements(from walk: WorldWalk) -> [WorldElement] {
        var result: [WorldElement] = []
        var seen = Set<String>()
        func usable(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> Bool {
            x.isFinite && y.isFinite && w.isFinite && h.isFinite && w > 0 && h > 0
        }
        for control in walk.snapshot.controls + walk.snapshot.unnamedControls {
            guard result.count < limits.maxElementsPerWindow else { break }
            guard !control.id.isEmpty, usable(control.x, control.y, control.width, control.height) else { continue }
            guard seen.insert(control.id).inserted else { continue }
            result.append(WorldElement(
                id: control.id, ref: ref(forElementID: control.id), role: control.role.rawValue,
                name: DesktopControlNameFilter.clean(control.name), value: nil,
                x: control.x, y: control.y, width: control.width, height: control.height, isActionable: true
            ))
        }
        for raw in walk.extraElements {
            guard result.count < limits.maxElementsPerWindow else { break }
            guard !Self.isSecure(raw), !raw.id.isEmpty, usable(raw.x, raw.y, raw.width, raw.height) else { continue }
            guard seen.insert(raw.id).inserted else { continue }
            let value = raw.value.map(DesktopControlNameFilter.clean).flatMap { $0.isEmpty ? nil : $0 }
            result.append(WorldElement(
                id: raw.id, ref: ref(forElementID: raw.id), role: raw.role,
                name: DesktopControlNameFilter.clean(raw.name), value: value,
                x: raw.x, y: raw.y, width: raw.width, height: raw.height, isActionable: raw.isActionable
            ))
        }
        return result
    }

    private func markInvalidated(pid: Int32?) {
        invalidationCounter &+= 1
        for (id, window) in windows where pid == nil || window.pid == pid {
            windows[id]?.isInvalidated = true
        }
    }

    private func forget(pid: Int32) {
        terminatedGenerationByPID[pid, default: 0] &+= 1
        for (id, window) in windows where window.pid == pid {
            for element in window.elements {
                elementWindow[element.id] = nil
                refByID[element.id] = nil
                idByRef[element.ref] = nil
            }
            windows[id] = nil
            windowRefByID[id] = nil
            appliedWalkGenerationByWindow[id] = nil
        }
        focusedWindowByPID[pid] = nil
        observed.remove(pid)
        if frontmostPID == pid { frontmostPID = nil }
        invalidationCounter &+= 1
    }

    @discardableResult
    private func evictWindowsIfNeeded(keeping keptID: String) -> Bool {
        var evicted = false
        while windows.count > limits.maxWindows {
            guard let oldest = windows.values.filter({ $0.id != keptID }).min(by: { $0.walkedAtMs < $1.walkedAtMs }) else { return evicted }
            for element in oldest.elements {
                elementWindow[element.id] = nil
                refByID[element.id] = nil
                idByRef[element.ref] = nil
            }
            windows[oldest.id] = nil
            windowRefByID[oldest.id] = nil
            appliedWalkGenerationByWindow[oldest.id] = nil
            if focusedWindowByPID[oldest.pid] == oldest.id { focusedWindowByPID[oldest.pid] = nil }
            evicted = true
        }
        return evicted
    }

    /// One revision for the whole batch of changes, appended to the log and trimmed to the last K.
    private func bump(_ changes: [WorldChange]) {
        revision += 1
        for change in changes {
            var stamped = change
            stamped.revision = revision
            log.append(stamped)
        }
        // Drop whole revisions, oldest first, but never the newest one: a delta from the revision before it must
        // still be answerable (the serializer clips it), not reported as a gap.
        var dropped = 0
        while log.count - dropped > limits.changeLogCapacity, log[dropped].revision < revision {
            dropped += 1
        }
        if dropped > 0 {
            while dropped < log.count, log[dropped].revision == log[dropped - 1].revision { dropped += 1 }
            logFloor = max(logFloor, log[dropped - 1].revision)
            log.removeFirst(dropped)
        }
    }
}
