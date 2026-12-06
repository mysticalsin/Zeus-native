import Foundation

/// Live device walkthrough. One session runs from the first guidance to the last receipt.
///
/// A Mac accessibility observer delivers a notification name and the tree read after it.
/// This type does not call the Accessibility API, post a click, or start VoiceOver.
/// A pointer event name is not an accessibility notification, so it cannot advance a step.
/// The display is derived from the element frame and the display list. An origin may be negative.
/// A control that has moved to another display, or a capture that is not the grounded one,
/// is found again before a later notification can count.
public enum WalkthroughDeviceSession {
    public struct Point: Equatable, Sendable {
        public var x: Double
        public var y: Double

        public init(x: Double, y: Double) {
            self.x = x
            self.y = y
        }
    }

    /// Accessibility frame. Origin is the top-left of the main display, y down, in points.
    public struct Frame: Equatable, Sendable {
        public var x: Double
        public var y: Double
        public var width: Double
        public var height: Double

        public init(x: Double, y: Double, width: Double, height: Double) {
            self.x = x
            self.y = y
            self.width = width
            self.height = height
        }

        public var center: Point { Point(x: x + width / 2, y: y + height / 2) }
    }

    /// One display in AppKit global points. The origin can be negative.
    /// The display whose origin is (0, 0) is the main display.
    public struct Display: Equatable, Sendable {
        public var id: String
        public var originX: Double
        public var originY: Double
        public var width: Double
        public var height: Double
        public var scale: Double

        public init(id: String, originX: Double, originY: Double, width: Double, height: Double, scale: Double) {
            self.id = id
            self.originX = originX
            self.originY = originY
            self.width = width
            self.height = height
            self.scale = scale
        }
    }

    public struct Element: Equatable, Sendable {
        /// Stable id when the product has already grounded this control. Empty when only the accessibility ref is known.
        public var id: String
        public var axRef: String
        public var role: String
        public var label: String
        public var value: String?
        public var windowID: String
        public var frame: Frame
        public var enabled: Bool
        public var focused: Bool

        public init(id: String = "", axRef: String = "", role: String, label: String, value: String? = nil,
                    windowID: String, frame: Frame, enabled: Bool = true, focused: Bool = false) {
            self.id = id
            self.axRef = axRef
            self.role = role
            self.label = label
            self.value = value
            self.windowID = windowID
            self.frame = frame
            self.enabled = enabled
            self.focused = focused
        }
    }

    /// The accessibility tree after one observer callback. `trusted` is false when observation permission is off.
    public struct Tree: Equatable, Sendable {
        public var captureRevision: Int
        public var focusedWindowID: String
        public var displays: [Display]
        public var elements: [Element]
        public var trusted: Bool
        public var voiceOver: Bool
        public var reduceMotion: Bool

        public init(captureRevision: Int, focusedWindowID: String, displays: [Display], elements: [Element],
                    trusted: Bool = true, voiceOver: Bool = false, reduceMotion: Bool = false) {
            self.captureRevision = captureRevision
            self.focusedWindowID = focusedWindowID
            self.displays = displays
            self.elements = elements
            self.trusted = trusted
            self.voiceOver = voiceOver
            self.reduceMotion = reduceMotion
        }
    }

    /// One observer callback. `name` is the accessibility notification, such as `AXFocusedUIElementChanged`.
    public struct Notice: Equatable, Sendable {
        public var name: String
        public var elementRef: String?
        public var tree: Tree

        public init(name: String, elementRef: String? = nil, tree: Tree) {
            self.name = name
            self.elementRef = elementRef
            self.tree = tree
        }
    }

    public struct Ground: Equatable, Sendable {
        public var id: String
        public var role: String
        public var label: String
        public var windowID: String
        public var displayID: String
        public var captureRevision: Int
        public var frame: Frame

        public init(id: String, role: String, label: String, windowID: String, displayID: String,
                    captureRevision: Int, frame: Frame) {
            self.id = id
            self.role = role
            self.label = label
            self.windowID = windowID
            self.displayID = displayID
            self.captureRevision = captureRevision
            self.frame = frame
        }
    }

    public struct Session: Equatable, Sendable {
        public var machine: WalkthroughMachine.State
        public var ground: Ground?
        public var tree: Tree
        public var voiceOver: Bool

        public init(machine: WalkthroughMachine.State, ground: Ground?, tree: Tree, voiceOver: Bool) {
            self.machine = machine
            self.ground = ground
            self.tree = tree
            self.voiceOver = voiceOver
        }
    }

    public struct Outcome: Equatable, Sendable {
        public var session: Session
        public var effects: [WalkthroughMachine.Effect]
        public var voiceOverAnnouncement: String?
        public var reduceMotionImmediate: Bool

        public init(session: Session, effects: [WalkthroughMachine.Effect], voiceOverAnnouncement: String?,
                    reduceMotionImmediate: Bool) {
            self.session = session
            self.effects = effects
            self.voiceOverAnnouncement = voiceOverAnnouncement
            self.reduceMotionImmediate = reduceMotionImmediate
        }
    }

    private static let actionNames: Set<String> = [
        "AXFocusedUIElementChanged", "AXValueChanged", "AXSelectedChildrenChanged",
    ]
    private static let settleNames: Set<String> = [
        "AXLayoutChanged", "AXMoved", "AXResized", "AXWindowMoved", "AXWindowCreated", "AXFocusedWindowChanged",
    ]

    /// Starts the machine on the tree the device just read. Reduce Motion on that tree shows the step at once.
    public static func start(_ guide: WalkthroughMachine.Guide, observing tree: Tree) -> Outcome {
        var guide = guide
        if tree.reduceMotion { guide.reduceMotion = true }
        let reduced = WalkthroughMachine.reduce(WalkthroughMachine.State(guide: guide), .start)
        var session = Session(machine: reduced.state, ground: nil, tree: tree, voiceOver: tree.voiceOver)
        session.ground = ground(of: reduced.state, in: tree, previous: nil)
        return outcome(session, effects: reduced.effects)
    }

    /// Applies one accessibility notice. A verified change adds one receipt. The same notice cannot add another.
    public static func ingest(_ session: Session, _ notice: Notice) -> Outcome {
        let decision = classify(session, notice)
        switch decision {
        case .none:
            var next = session
            next.tree = notice.tree
            next.voiceOver = notice.tree.voiceOver
            return outcome(next, effects: [])
        case .event(let event):
            return apply(session, event, tree: notice.tree, follow: nil)
        case .advance(let action, let method):
            guard let target = session.machine.current?.target else {
                return apply(session, .pointerGuess(revision: session.machine.revision), tree: notice.tree, follow: nil)
            }
            if isSoft(session.machine.phase) {
                let revision = session.machine.revision
                return apply(session, .regrounded(targetID: target.id, captureRevision: notice.tree.captureRevision, revision: revision),
                             tree: notice.tree) { state in
                    guard state.phase == .guiding, let grounded = state.current?.target else { return nil }
                    return .verified(action: action, targetID: grounded.id, captureRevision: grounded.captureRevision,
                                     method: method, revision: state.revision)
                }
            }
            return apply(session, .verified(action: action, targetID: target.id, captureRevision: target.captureRevision,
                                            method: method, revision: session.machine.revision),
                         tree: notice.tree, follow: nil)
        }
    }

    /// Accessibility point to the display that contains it. Nil when no display has origin (0, 0),
    /// so a point cannot be trusted onto a side display by guessing the main height.
    public static func display(containing point: Point, displays: [Display]) -> Display? {
        guard point.x.isFinite, point.y.isFinite,
              let main = displays.first(where: { $0.originX == 0 && $0.originY == 0 && $0.width > 0 && $0.height > 0 && $0.scale.isFinite }) else {
            return nil
        }
        let appKitX = point.x
        let appKitY = main.originY + main.height - point.y
        return displays.first { display in
            display.width > 0 && display.height > 0 && display.scale.isFinite
                && appKitX >= display.originX && appKitX < display.originX + display.width
                && appKitY >= display.originY && appKitY < display.originY + display.height
        }
    }

    private enum Decision: Equatable {
        case none
        case event(WalkthroughMachine.Event)
        case advance(WalkthroughMachine.UserAction, WalkthroughMachine.Observation)
    }

    private enum Resolved: Equatable {
        case found(Element)
        case missing
        case ambiguous
    }

    private static func classify(_ session: Session, _ notice: Notice) -> Decision {
        let revision = session.machine.revision
        let tree = notice.tree
        if !session.tree.trusted || !tree.trusted {
            return .event(.permissionDenied(revision: revision))
        }
        guard let step = session.machine.current, let target = step.target else {
            return .none
        }
        let resolved = resolve(tree.elements, target: target, ground: session.ground)
        if isHard(session.machine.phase) {
            if actionNames.contains(notice.name) || notice.name == "AXUIElementDestroyed" {
                return .none
            }
            if settleNames.contains(notice.name), case .found(let element) = resolved {
                let window = session.ground?.windowID ?? target.windowID
                if tree.focusedWindowID == window && element.windowID == window {
                    return .event(.regrounded(targetID: target.id, captureRevision: tree.captureRevision, revision: revision))
                }
                if tree.focusedWindowID != window {
                    return .event(.windowChanged(windowID: tree.focusedWindowID, revision: revision))
                }
            }
            return .none
        }

        let window = session.ground?.windowID ?? target.windowID
        if tree.focusedWindowID != window {
            return .event(.windowChanged(windowID: tree.focusedWindowID, revision: revision))
        }
        if case .found(let element) = resolved, element.windowID != window {
            return .event(.windowChanged(windowID: element.windowID, revision: revision))
        }
        if case .ambiguous = resolved {
            return .event(.ambiguous(revision: revision))
        }
        if notice.name == "AXUIElementDestroyed" {
            return .event(.targetDisappeared(revision: revision))
        }
        guard case .found(let after) = resolved else {
            if actionNames.contains(notice.name) || settleNames.contains(notice.name) {
                return .event(.targetDisappeared(revision: revision))
            }
            return unknown(notice.name, revision: revision)
        }
        if tree.captureRevision != target.captureRevision || displayMismatch(after, session: session, tree: tree) {
            // The machine records a stale grounding when the capture does not match. It does not advance.
            return .event(.verified(action: step.expected, targetID: target.id, captureRevision: target.captureRevision &+ 1,
                                    method: .resultingState, revision: revision))
        }
        if movedOnThisDisplay(session, after, notice: notice), step.expected != .scroll {
            return .event(.scrolled(revision: revision))
        }
        if notice.name == "AXLayoutChanged" || notice.name == "AXMoved", step.expected == .scroll,
           movedOnThisDisplay(session, after, notice: notice) {
            return .advance(.scroll, .resultingState)
        }
        if actionNames.contains(notice.name) {
            return action(session, notice, step: step, target: target, after: after, revision: revision)
        }
        if settleNames.contains(notice.name) || notice.name == "AXAnnouncementRequested" {
            return .none
        }
        return unknown(notice.name, revision: revision)
    }

    private static func action(_ session: Session, _ notice: Notice, step: WalkthroughMachine.Step,
                               target: WalkthroughMachine.Target, after: Element, revision: Int) -> Decision {
        guard let ref = notice.elementRef, !ref.isEmpty else {
            return .event(.pointerGuess(revision: revision))
        }
        let hits = notice.tree.elements.filter { $0.id == ref || $0.axRef == ref }
        if hits.count > 1 { return .event(.ambiguous(revision: revision)) }
        guard let hit = hits.first else { return .event(.wrongAction(.click, revision: revision)) }
        guard same(hit, after) else { return .event(.wrongAction(.click, revision: revision)) }
        let before = previousElement(after, in: session.tree)
        guard after.enabled, changed(before, after, name: notice.name) else {
            return .event(.pointerGuess(revision: revision))
        }
        switch step.expected {
        case .click, .type:
            let method: WalkthroughMachine.Observation = notice.name == "AXFocusedUIElementChanged" ? .accessibilityEvent : .resultingState
            return .advance(step.expected, method)
        case .scroll, .hover, .confirm:
            return .event(.pointerGuess(revision: revision))
        }
    }

    private static func movedOnThisDisplay(_ session: Session, _ after: Element, notice: Notice) -> Bool {
        guard notice.name == "AXLayoutChanged" || notice.name == "AXMoved" else { return false }
        guard let before = previousElement(after, in: session.tree) else { return false }
        return before.frame.x != after.frame.x || before.frame.y != after.frame.y
    }

    private static func unknown(_ name: String, revision: Int) -> Decision {
        if name.isEmpty || name == "AXAnnouncementRequested" { return .none }
        return .event(.pointerGuess(revision: revision))
    }

    private static func apply(_ session: Session, _ event: WalkthroughMachine.Event, tree: Tree,
                              follow: ((WalkthroughMachine.State) -> WalkthroughMachine.Event?)?) -> Outcome {
        let first = WalkthroughMachine.reduce(session.machine, event)
        var state = first.state
        var effects = first.effects
        if let follow, let second = follow(state) {
            let next = WalkthroughMachine.reduce(state, second)
            state = next.state
            effects += next.effects
        }
        var updated = Session(machine: state, ground: session.ground, tree: tree, voiceOver: tree.voiceOver)
        updated.ground = nextGround(previous: session, next: state, tree: tree)
        return outcome(updated, effects: effects)
    }

    private static func resolve(_ elements: [Element], target: WalkthroughMachine.Target, ground: Ground?) -> Resolved {
        let byID = elements.filter { element in
            if !element.id.isEmpty && element.id == target.id { return true }
            if !element.axRef.isEmpty && element.axRef == target.id { return true }
            return false
        }
        if byID.count > 1 { return .ambiguous }
        if let one = byID.first { return .found(one) }
        guard let ground, !ground.role.isEmpty, !ground.label.isEmpty else { return .missing }
        let byName = elements.filter { $0.role == ground.role && $0.label == ground.label }
        if byName.count > 1 { return .ambiguous }
        if let one = byName.first { return .found(one) }
        return .missing
    }

    private static func previousElement(_ after: Element, in tree: Tree) -> Element? {
        if !after.id.isEmpty {
            let hits = tree.elements.filter { $0.id == after.id }
            if hits.count == 1 { return hits[0] }
        }
        if !after.axRef.isEmpty {
            let hits = tree.elements.filter { $0.axRef == after.axRef }
            if hits.count == 1 { return hits[0] }
        }
        let named = tree.elements.filter { $0.role == after.role && $0.label == after.label && !$0.label.isEmpty }
        return named.count == 1 ? named[0] : nil
    }

    private static func same(_ hit: Element, _ after: Element) -> Bool {
        if !hit.id.isEmpty && hit.id == after.id { return true }
        if !hit.axRef.isEmpty && hit.axRef == after.axRef { return true }
        return !hit.label.isEmpty && hit.role == after.role && hit.label == after.label
    }

    private static func changed(_ before: Element?, _ after: Element, name: String) -> Bool {
        switch name {
        case "AXFocusedUIElementChanged":
            return before?.focused != true && after.focused
        case "AXValueChanged", "AXSelectedChildrenChanged":
            return before?.value != after.value
        default:
            return false
        }
    }

    private static func displayMismatch(_ element: Element, session: Session, tree: Tree) -> Bool {
        guard let placed = displayID(of: element.frame, displays: tree.displays), let ground = session.ground else { return true }
        return placed != ground.displayID
    }

    private static func displayID(of frame: Frame, displays: [Display]) -> String? {
        display(containing: frame.center, displays: displays)?.id
    }

    private static func ground(of state: WalkthroughMachine.State, in tree: Tree, previous: Ground?) -> Ground? {
        guard let target = state.current?.target,
              tree.captureRevision == target.captureRevision,
              tree.focusedWindowID == target.windowID else { return nil }
        guard case .found(let element) = resolve(tree.elements, target: target, ground: previous),
              element.windowID == target.windowID,
              let display = displayID(of: element.frame, displays: tree.displays) else { return nil }
        return Ground(id: target.id, role: element.role, label: element.label, windowID: element.windowID,
                      displayID: display, captureRevision: tree.captureRevision, frame: element.frame)
    }

    private static func nextGround(previous: Session, next: WalkthroughMachine.State, tree: Tree) -> Ground? {
        if next.receipts.count > previous.machine.receipts.count {
            return ground(of: next, in: tree, previous: nil)
        }
        if let fresh = ground(of: next, in: tree, previous: previous.ground) {
            return fresh
        }
        if case .guiding = next.phase { return nil }
        return previous.ground
    }

    private static func isSoft(_ phase: WalkthroughMachine.Phase) -> Bool {
        switch phase {
        case .recovering(.wrongAction), .recovering(.scrolledAway), .recovering(.ambiguous):
            return true
        default:
            return false
        }
    }

    private static func isHard(_ phase: WalkthroughMachine.Phase) -> Bool {
        switch phase {
        case .recovering(.windowChanged), .recovering(.permissionDenied), .recovering(.staleCapture),
             .recovering(.targetGone), .recovering(.timedOut):
            return true
        default:
            return false
        }
    }

    private static func outcome(_ session: Session, effects: [WalkthroughMachine.Effect]) -> Outcome {
        let announcement: String?
        if session.voiceOver {
            announcement = effects.reversed().lazy.compactMap { effect in
                switch effect {
                case .showGuidance(_, _, let label, _): return label
                case .askConfirmation(_, _, let label): return label
                case .speak(let line): return line
                default: return nil
                }
            }.first
        } else {
            announcement = nil
        }
        let immediate = effects.contains { effect in
            if case .showGuidance(_, _, _, let now) = effect { return now }
            return false
        }
        return Outcome(session: session, effects: effects, voiceOverAnnouncement: announcement, reduceMotionImmediate: immediate)
    }
}
