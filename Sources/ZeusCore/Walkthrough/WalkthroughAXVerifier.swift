import Foundation

/// Device-facing check in front of `WalkthroughMachine`.
///
/// The machine decides whether a step may advance. This type decides whether an
/// accessibility event or a resulting UI-state change is that action. A pointer
/// sitting on a control is not a click. A wrong click, a scroll, or a window
/// change does not advance. A stale capture, or the same control on another
/// display, is grounded again before a later action can count.
///
/// This type does not read the Accessibility API, post a click, or run VoiceOver.
/// A Mac adapter fills `Snapshot` from a real tree. Tests fill it from a synthetic one.
/// A live Totos run is not performed here.
public enum WalkthroughAXVerifier {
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

        public func contains(_ point: Point, slop: Double) -> Bool {
            guard width > 0, height > 0, point.x.isFinite, point.y.isFinite, slop.isFinite, slop >= 0 else { return false }
            return point.x >= x - slop && point.x <= x + width + slop
                && point.y >= y - slop && point.y <= y + height + slop
        }
    }

    /// One display in AppKit global points. The origin can be negative. The display whose
    /// origin is (0, 0) is the main display, and accessibility y is measured down from its top.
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

    public struct Control: Equatable, Sendable {
        /// Stable id shared with the walkthrough step. An accessibility ref is not stable.
        public var id: String
        public var axRef: String?
        public var role: String
        public var label: String
        public var value: String?
        public var windowID: String
        public var displayID: String
        public var frame: Frame
        public var enabled: Bool
        public var focused: Bool

        public init(id: String, axRef: String? = nil, role: String, label: String, value: String? = nil,
                    windowID: String, displayID: String, frame: Frame, enabled: Bool = true, focused: Bool = false) {
            self.id = id
            self.axRef = axRef
            self.role = role
            self.label = label
            self.value = value
            self.windowID = windowID
            self.displayID = displayID
            self.frame = frame
            self.enabled = enabled
            self.focused = focused
        }
    }

    public struct Snapshot: Equatable, Sendable {
        public var captureRevision: Int
        public var windowID: String
        public var displays: [Display]
        public var controls: [Control]
        public var voiceOver: Bool
        public var reduceMotion: Bool
        public var permissionDenied: Bool

        public init(captureRevision: Int, windowID: String, displays: [Display], controls: [Control],
                    voiceOver: Bool = false, reduceMotion: Bool = false, permissionDenied: Bool = false) {
            self.captureRevision = captureRevision
            self.windowID = windowID
            self.displays = displays
            self.controls = controls
            self.voiceOver = voiceOver
            self.reduceMotion = reduceMotion
            self.permissionDenied = permissionDenied
        }
    }

    public enum Stimulus: Equatable, Sendable {
        case click(controlID: String?, point: Point)
        case scroll
        case windowChanged(String)
        case hover(Point)
        case axPress(controlID: String)
        case stateChanged(controlID: String, value: String?, focused: Bool)
        case disappeared
        case ambiguous
        case timeout
        /// A fresh look at the screen, with no new action.
        case settle
        case confirm
        case decline
    }

    public struct Observation: Equatable, Sendable {
        public var before: Snapshot
        public var after: Snapshot
        public var stimulus: Stimulus
        /// Machine revision this observation was taken against.
        public var stepRevision: Int

        public init(before: Snapshot, after: Snapshot, stimulus: Stimulus, stepRevision: Int) {
            self.before = before
            self.after = after
            self.stimulus = stimulus
            self.stepRevision = stepRevision
        }
    }

    /// Where the current step's control was last accepted.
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
        public var voiceOver: Bool

        public init(machine: WalkthroughMachine.State, ground: Ground?, voiceOver: Bool) {
            self.machine = machine
            self.ground = ground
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

    /// Starts the machine. Reduce Motion on the device shows the step at once, even when the
    /// guide was authored with motion. VoiceOver does not run; the announcement is the text
    /// alternative the screen reader would speak.
    public static func start(_ guide: WalkthroughMachine.Guide, device: Snapshot) -> Outcome {
        var guide = guide
        if device.reduceMotion { guide.reduceMotion = true }
        let reduced = WalkthroughMachine.reduce(WalkthroughMachine.State(guide: guide), .start)
        var session = Session(machine: reduced.state, ground: nil, voiceOver: device.voiceOver)
        session.ground = ground(of: reduced.state, in: device)
        return outcome(session, effects: reduced.effects, voiceOver: device.voiceOver)
    }

    /// Applies one observation. A verified action adds one receipt. The same revision cannot add another.
    public static func observe(_ session: Session, _ observation: Observation) -> Outcome {
        guard let event = classify(session, observation) else {
            var next = session
            next.voiceOver = observation.after.voiceOver
            return outcome(next, effects: [], voiceOver: false)
        }
        let reduced = WalkthroughMachine.reduce(session.machine, event)
        var next = Session(machine: reduced.state, ground: session.ground, voiceOver: observation.after.voiceOver)
        next.ground = nextGround(previous: session, next: reduced.state, observation: observation, event: event)
        return outcome(next, effects: reduced.effects, voiceOver: observation.after.voiceOver)
    }

    private enum Resolved: Equatable {
        case found(Control)
        case missing
        case ambiguous
    }

    private static func classify(_ session: Session, _ observation: Observation) -> WalkthroughMachine.Event? {
        let revision = observation.stepRevision
        if observation.before.permissionDenied || observation.after.permissionDenied {
            return .permissionDenied(revision: revision)
        }
        switch observation.stimulus {
        case .timeout:
            return .timeout(revision: revision)
        case .ambiguous:
            return .ambiguous(revision: revision)
        case .confirm:
            return .userConfirmed(revision: revision)
        case .decline:
            return .userDeclined(revision: revision)
        case .disappeared:
            return .targetDisappeared(revision: revision)
        case .windowChanged(let windowID):
            return .windowChanged(windowID: windowID, revision: revision)
        default:
            break
        }

        guard let step = session.machine.current, let target = step.target else {
            return .pointerGuess(revision: revision)
        }
        let beforeResolved = resolve(observation.before.controls, target: target, ground: session.ground)
        let afterResolved = resolve(observation.after.controls, target: target, ground: session.ground)
        if beforeResolved == .ambiguous || afterResolved == .ambiguous {
            return .ambiguous(revision: revision)
        }

        if isRecovering(session.machine.phase), case .settle = observation.stimulus {
            return settleWhileRecovering(session, observation, target: target, afterResolved: afterResolved)
        }

        let groundedWindow = session.ground?.windowID ?? target.windowID
        if observation.after.windowID != groundedWindow {
            return .windowChanged(windowID: observation.after.windowID, revision: revision)
        }
        if case .found(let afterControl) = afterResolved, afterControl.windowID != groundedWindow {
            return .windowChanged(windowID: afterControl.windowID, revision: revision)
        }

        if stale(session, observation, target: target, beforeResolved: beforeResolved, afterResolved: afterResolved) {
            return staleOrReground(session, observation, step: step, target: target, afterResolved: afterResolved)
        }

        guard case .found(let beforeControl) = beforeResolved, case .found(let afterControl) = afterResolved else {
            return .targetDisappeared(revision: revision)
        }
        return action(observation, step: step, target: target, before: beforeControl, after: afterControl)
    }

    private static func settleWhileRecovering(_ session: Session, _ observation: Observation,
                                               target: WalkthroughMachine.Target, afterResolved: Resolved) -> WalkthroughMachine.Event? {
        switch session.machine.phase {
        case .recovering(.wrongAction), .recovering(.scrolledAway), .recovering(.ambiguous):
            return nil
        default:
            break
        }
        guard case .found = afterResolved else { return .targetDisappeared(revision: observation.stepRevision) }
        return .regrounded(targetID: target.id, captureRevision: observation.after.captureRevision,
                           windowID: observation.after.windowID, revision: observation.stepRevision)
    }

    private static func stale(_ session: Session, _ observation: Observation, target: WalkthroughMachine.Target,
                              beforeResolved: Resolved, afterResolved: Resolved) -> Bool {
        if observation.before.captureRevision != target.captureRevision || observation.after.captureRevision != target.captureRevision {
            return true
        }
        guard case .found(let beforeControl) = beforeResolved, case .found(let afterControl) = afterResolved else { return false }
        if beforeControl.displayID != afterControl.displayID { return true }
        if let ground = session.ground, afterControl.displayID != ground.displayID { return true }
        return false
    }

    private static func staleOrReground(_ session: Session, _ observation: Observation, step: WalkthroughMachine.Step,
                                        target: WalkthroughMachine.Target, afterResolved: Resolved) -> WalkthroughMachine.Event {
        let revision = observation.stepRevision
        if isRecovering(session.machine.phase), case .found = afterResolved {
            return .regrounded(targetID: target.id, captureRevision: observation.after.captureRevision,
                               windowID: observation.after.windowID, revision: revision)
        }
        let observed = observation.after.captureRevision
        let mismatch = observed == target.captureRevision ? target.captureRevision &+ 1 : observed
        return .verified(action: step.expected, targetID: target.id, captureRevision: mismatch,
                         method: .resultingState, revision: revision)
    }

    private static func action(_ observation: Observation, step: WalkthroughMachine.Step,
                               target: WalkthroughMachine.Target, before: Control, after: Control) -> WalkthroughMachine.Event? {
        let revision = observation.stepRevision
        switch observation.stimulus {
        case .scroll:
            if step.expected == .scroll, changed(before, after) {
                return verified(.scroll, target: target, method: .resultingState, revision: revision)
            }
            return .scrolled(revision: revision)
        case .hover:
            return .pointerGuess(revision: revision)
        case .settle:
            return nil
        case .axPress(let controlID):
            guard names(after, targetID: target.id, stimulusID: controlID), after.enabled, step.expected == .click else {
                return .wrongAction(.click, revision: revision)
            }
            return verified(.click, target: target, method: .accessibilityEvent, revision: revision)
        case .stateChanged(let controlID, let value, let focused):
            guard names(after, targetID: target.id, stimulusID: controlID) else {
                return .wrongAction(step.expected, revision: revision)
            }
            guard after.value == value, after.focused == focused, changed(before, after) else {
                return .pointerGuess(revision: revision)
            }
            guard step.expected == .click || step.expected == .scroll else { return .pointerGuess(revision: revision) }
            return verified(step.expected, target: target, method: .resultingState, revision: revision)
        case .click(let controlID, let point):
            if let controlID, !names(after, targetID: target.id, stimulusID: controlID) {
                return .wrongAction(.click, revision: revision)
            }
            let hits = observation.after.controls.filter { pointLandsOn($0, point, displays: observation.after.displays) }
            if hits.count > 1 { return .ambiguous(revision: revision) }
            if let hit = hits.first, !names(hit, targetID: target.id, stimulusID: hit.id) {
                return .wrongAction(.click, revision: revision)
            }
            if hits.isEmpty {
                return .pointerGuess(revision: revision)
            }
            guard step.expected == .click, changed(before, after) else { return .pointerGuess(revision: revision) }
            return verified(.click, target: target, method: .resultingState, revision: revision)
        case .windowChanged, .disappeared, .ambiguous, .timeout, .confirm, .decline:
            return nil
        }
    }

    private static func verified(_ action: WalkthroughMachine.UserAction, target: WalkthroughMachine.Target,
                                 method: WalkthroughMachine.Observation, revision: Int) -> WalkthroughMachine.Event {
        .verified(action: action, targetID: target.id, captureRevision: target.captureRevision, method: method, revision: revision, displayID: target.displayID)
    }

    private static func resolve(_ controls: [Control], target: WalkthroughMachine.Target, ground: Ground?) -> Resolved {
        let exact = controls.filter { $0.id == target.id || $0.axRef == target.id }
        if exact.count > 1 { return .ambiguous }
        if let one = exact.first { return .found(one) }
        guard let ground, !ground.role.isEmpty, !ground.label.isEmpty else { return .missing }
        let relocated = controls.filter { $0.role == ground.role && $0.label == ground.label }
        if relocated.count > 1 { return .ambiguous }
        if let one = relocated.first { return .found(one) }
        return .missing
    }

    private static func names(_ control: Control, targetID: String, stimulusID: String) -> Bool {
        if stimulusID == targetID || stimulusID == control.id { return true }
        if let axRef = control.axRef, stimulusID == axRef { return true }
        return false
    }

    private static func changed(_ before: Control, _ after: Control) -> Bool {
        before.value != after.value || before.focused != after.focused
    }

    private static func pointLandsOn(_ control: Control, _ point: Point, displays: [Display]) -> Bool {
        guard let display = display(containing: point, displays: displays), display.id == control.displayID else { return false }
        return control.frame.contains(point, slop: ringPoints(scale: display.scale, width: display.width))
    }

    /// Accessibility point to the display that contains it. Nil when no display has origin (0, 0),
    /// so a point cannot be trusted onto a side display by guessing the main height.
    static func display(containing point: Point, displays: [Display]) -> Display? {
        guard point.x.isFinite, point.y.isFinite,
              let main = displays.first(where: { $0.originX == 0 && $0.originY == 0 && $0.width > 0 && $0.height > 0 }) else {
            return nil
        }
        let appKitX = point.x
        let appKitY = main.originY + main.height - point.y
        return displays.first { display in
            display.width > 0 && display.height > 0
                && appKitX >= display.originX && appKitX < display.originX + display.width
                && appKitY >= display.originY && appKitY < display.originY + display.height
        }
    }

    /// 24 pt on 1080p and on 2x Retina. 48 pt on a 4K panel at scale 1.
    static func ringPoints(scale: Double, width: Double) -> Double {
        let safe = scale > 0 ? scale : 1
        let pixels = width * safe
        let ringPixels = (safe >= 2 || pixels >= 3840) ? 48.0 : 24.0
        return ringPixels / safe
    }

    private static func ground(of state: WalkthroughMachine.State, in snapshot: Snapshot) -> Ground? {
        guard let target = state.current?.target,
              snapshot.captureRevision == target.captureRevision,
              snapshot.windowID == target.windowID else { return nil }
        let matches = snapshot.controls.filter { $0.id == target.id && $0.windowID == target.windowID }
        guard matches.count == 1, let control = matches.first,
              snapshot.displays.contains(where: { $0.id == control.displayID }) else { return nil }
        return Ground(id: target.id, role: control.role, label: control.label, windowID: control.windowID,
                      displayID: control.displayID, captureRevision: snapshot.captureRevision, frame: control.frame)
    }

    private static func nextGround(previous: Session, next: WalkthroughMachine.State, observation: Observation,
                                   event: WalkthroughMachine.Event) -> Ground? {
        if case .regrounded(let targetID, let captureRevision, let windowID, _) = event {
            let probe = WalkthroughMachine.Target(
                id: targetID, captureRevision: captureRevision, windowID: windowID)
            if case .found(let control) = resolve(observation.after.controls, target: probe, ground: previous.ground) {
                return Ground(id: targetID, role: control.role, label: control.label, windowID: control.windowID,
                              displayID: control.displayID, captureRevision: captureRevision, frame: control.frame)
            }
        }
        // A new step must not keep the previous control's role and label, or a stale ref would
        // attach the old button to the next step.
        if next.receipts.count > previous.machine.receipts.count {
            return ground(of: next, in: observation.after)
        }
        if next.phase == .guiding, let fresh = ground(of: next, in: observation.after) {
            return fresh
        }
        return previous.ground
    }

    private static func isRecovering(_ phase: WalkthroughMachine.Phase) -> Bool {
        if case .recovering = phase { return true }
        return false
    }

    private static func outcome(_ session: Session, effects: [WalkthroughMachine.Effect], voiceOver: Bool) -> Outcome {
        let announcement: String?
        if voiceOver {
            announcement = effects.lazy.compactMap { effect in
                switch effect {
                case .showGuidance(_, _, let label, _, _): return label
                case .askConfirmation(_, _, let label): return label
                case .speak(let line): return line
                default: return nil
                }
            }.first
        } else {
            announcement = nil
        }
        let immediate = effects.contains { effect in
            if case .showGuidance(_, _, _, let now, _) = effect { return now }
            return false
        }
        return Outcome(session: session, effects: effects, voiceOverAnnouncement: announcement, reduceMotionImmediate: immediate)
    }
}
