import Foundation

/// Live walkthrough gate. The app supplies control facts and display frames from a snapshot it
/// already took. This type does not call Accessibility, capture the screen, post a notice, or
/// control an app.
///
/// A click step advances once when both of these are true: the step's notice was read back as the
/// text this step posted, and a later read still names that same enabled control on the same
/// display. A timer, a dwell, a pointer with no read, and a read on another display do not advance
/// and do not invent a click receipt. Display frames may start at a negative origin.
public enum WalkthroughLiveAX {
    public struct Spot: Equatable, Sendable {
        public var x: Double
        public var y: Double

        public init(x: Double, y: Double) {
            self.x = x
            self.y = y
        }
    }

    /// AppKit global points. A display to the left or below the main display has a negative origin.
    public struct Box: Equatable, Sendable {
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
    }

    public struct Display: Equatable, Sendable {
        public var id: Int
        public var frame: Box

        public init(id: Int, frame: Box) {
            self.id = id
            self.frame = frame
        }
    }

    public struct Control: Equatable, Sendable {
        public var id: String
        public var role: String
        public var label: String
        public var windowID: String
        public var captureRevision: Int
        public var displayID: Int
        public var frame: Box
        public var enabled: Bool
        public var secure: Bool
        public var value: String

        public init(id: String, role: String, label: String, windowID: String, captureRevision: Int,
                    displayID: Int, frame: Box, enabled: Bool = true, secure: Bool = false, value: String = "") {
            self.id = id
            self.role = role
            self.label = label
            self.windowID = windowID
            self.captureRevision = captureRevision
            self.displayID = displayID
            self.frame = frame
            self.enabled = enabled
            self.secure = secure
            self.value = value
        }
    }

    /// A fresh Accessibility read. `id` may differ: a new snapshot renumbers refs.
    public struct Read: Equatable, Sendable {
        public var id: String
        public var role: String
        public var label: String
        public var windowID: String
        public var captureRevision: Int
        public var displayID: Int
        public var frame: Box
        public var enabled: Bool
        public var secure: Bool

        public init(id: String, role: String, label: String, windowID: String, captureRevision: Int,
                    displayID: Int, frame: Box, enabled: Bool, secure: Bool) {
            self.id = id
            self.role = role
            self.label = label
            self.windowID = windowID
            self.captureRevision = captureRevision
            self.displayID = displayID
            self.frame = frame
            self.enabled = enabled
            self.secure = secure
        }
    }

    public struct Grounding: Equatable, Sendable {
        public var accessibilityTrusted: Bool
        public var reduceMotion: Bool
        public var captureRevision: Int
        public var displays: [Display]
        public var controls: [Control]

        public init(accessibilityTrusted: Bool, reduceMotion: Bool, captureRevision: Int,
                    displays: [Display], controls: [Control]) {
            self.accessibilityTrusted = accessibilityTrusted
            self.reduceMotion = reduceMotion
            self.captureRevision = captureRevision
            self.displays = displays
            self.controls = controls
        }
    }

    public struct LiveStep: Equatable, Sendable {
        public var say: String
        public var targetLabel: String?
        public var waitForClick: Bool
        /// 1-based display, when the step names one. Nil lets one exact label choose.
        public var displayID: Int?
        /// AppKit global point used when the step does not name a display.
        public var targetPoint: Spot?

        public init(say: String, targetLabel: String?, waitForClick: Bool, displayID: Int? = nil, targetPoint: Spot? = nil) {
            self.say = say
            self.targetLabel = targetLabel
            self.waitForClick = waitForClick
            self.displayID = displayID
            self.targetPoint = targetPoint
        }
    }

    public enum Reason: String, Equatable, Sendable {
        case notNamed, notFound, ambiguous, untrusted, secure
    }

    public enum Wait: Equatable, Sendable {
        case click
        case narration
        case confirm(Reason)
    }

    public enum Key: String, Equatable, Sendable {
        case confirm, pause, resume, skip, back, cancel
    }

    public enum Signal: Equatable, Sendable {
        /// Screen coordinates with no Accessibility read.
        case pointerOnly
        /// The old 400 ms click delay. It is not a completed step.
        case dwellElapsed
        /// The old speech-length clock (`4 + characters / 15`). It is not a completed step.
        case speechEstimateElapsed
        /// Real playback ended. A narration step may continue after its notice. A click step stays.
        case speechFinished
        /// The accessibility notice for this step was read back as `text`. This does not advance.
        case noticeRead(String)
        /// The person clicked, and the app read Accessibility again. `at` is the click in AppKit points.
        case clickedInside(read: Read?, at: Spot)
        case keyboard(Key)
        case voice(String)
        case timeout
        case permissionDenied
        case windowChanged(String)
        case scrolled
    }

    public struct Announcement: Equatable, Sendable {
        public var spoken: String
        public var accessibilityLabel: String
        public var focusOrder: [String]
        public var keyboardActions: [String]
        public var immediate: Bool
        public var asksConfirmation: Bool
        public var ringLabel: String

        public init(spoken: String, accessibilityLabel: String, focusOrder: [String], keyboardActions: [String],
                    immediate: Bool, asksConfirmation: Bool, ringLabel: String) {
            self.spoken = spoken
            self.accessibilityLabel = accessibilityLabel
            self.focusOrder = focusOrder
            self.keyboardActions = keyboardActions
            self.immediate = immediate
            self.asksConfirmation = asksConfirmation
            self.ringLabel = ringLabel
        }
    }

    public struct State: Equatable, Sendable {
        public var machine: WalkthroughMachine.State
        public var says: [String]
        public var waits: [String: Wait]
        public var grounded: [String: Control]
        public var displays: [Display]
        /// The notice this step posted. A click cannot advance until a read echoes it.
        public var noticeText: String
        public var noticeVerified: Bool

        public init(machine: WalkthroughMachine.State, says: [String], waits: [String: Wait],
                    grounded: [String: Control], displays: [Display], noticeText: String, noticeVerified: Bool) {
            self.machine = machine
            self.says = says
            self.waits = waits
            self.grounded = grounded
            self.displays = displays
            self.noticeText = noticeText
            self.noticeVerified = noticeVerified
        }

        public var running: Bool {
            switch machine.phase {
            case .guiding, .awaitingConfirmation, .recovering, .paused: return true
            case .idle, .finished, .cancelled: return false
            }
        }
    }

    public struct Outcome: Equatable, Sendable {
        public var state: State
        public var effects: [WalkthroughMachine.Effect]
        public var announcement: Announcement?

        public init(state: State, effects: [WalkthroughMachine.Effect], announcement: Announcement?) {
            self.state = state
            self.effects = effects
            self.announcement = announcement
        }
    }

    public static let finishedLine = "That's it, you're done."
    public static let cancelledLine = "Okay, tour stopped."

    /// Half-open on the max edges, so a shared edge belongs to the display that starts there.
    /// A negative origin is a normal display, not a miss.
    public static func contains(_ point: Spot, _ box: Box) -> Bool {
        guard point.x.isFinite, point.y.isFinite, box.x.isFinite, box.y.isFinite,
              box.width.isFinite, box.height.isFinite, box.width > 0, box.height > 0 else { return false }
        return point.x >= box.x && point.x < box.x + box.width && point.y >= box.y && point.y < box.y + box.height
    }

    public static func center(_ box: Box) -> Spot {
        Spot(x: box.x + box.width / 2, y: box.y + box.height / 2)
    }

    /// The overlap of two frames. Nil when they only touch at an edge.
    public static func intersection(_ a: Box, _ b: Box) -> Box? {
        guard a.width > 0, a.height > 0, b.width > 0, b.height > 0 else { return nil }
        let x1 = max(a.x, b.x)
        let y1 = max(a.y, b.y)
        let x2 = min(a.x + a.width, b.x + b.width)
        let y2 = min(a.y + a.height, b.y + b.height)
        guard x2 > x1, y2 > y1 else { return nil }
        return Box(x: x1, y: y1, width: x2 - x1, height: y2 - y1)
    }

    /// Exact accessible name. A newline or a blank is not a name.
    public static func labelsMatch(_ label: String, _ wanted: String) -> Bool {
        let have = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let need = wanted.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !have.isEmpty, !need.isEmpty, !have.contains("\n"), !need.contains("\n") else { return false }
        return have.compare(need, options: .caseInsensitive) == .orderedSame
    }

    public static func start(_ steps: [LiveStep], grounding: Grounding) -> Outcome {
        let guide = WalkthroughMachine.Guide(id: "live-walkthrough", steps: [], reduceMotion: grounding.reduceMotion)
        let empty = State(machine: WalkthroughMachine.State(guide: guide), says: [], waits: [:], grounded: [:],
                          displays: grounding.displays, noticeText: "", noticeVerified: false)
        guard !steps.isEmpty, steps.allSatisfy({ !$0.say.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
            return Outcome(state: empty, effects: [.blocked("A walkthrough needs a step.")], announcement: nil)
        }
        var says: [String] = []
        var waits: [String: Wait] = [:]
        var grounded: [String: Control] = [:]
        var machineSteps: [WalkthroughMachine.Step] = []
        for (offset, step) in steps.enumerated() {
            let say = step.say.trimmingCharacters(in: .whitespacesAndNewlines)
            let id = "live-\(offset)"
            let decision = decide(step, say: say, grounding: grounding)
            says.append(say)
            waits[id] = decision.wait
            if let control = decision.control { grounded[id] = control }
            machineSteps.append(machineStep(id: id, say: say, control: decision.control, wait: decision.wait))
        }
        let running = WalkthroughMachine.Guide(id: "live-walkthrough", steps: machineSteps, reduceMotion: grounding.reduceMotion)
        var state = State(machine: WalkthroughMachine.State(guide: running), says: says, waits: waits, grounded: grounded,
                          displays: grounding.displays, noticeText: "", noticeVerified: false)
        return apply(&state, .start)
    }

    public static func reduce(_ state: State, _ signal: Signal) -> Outcome {
        var state = state
        switch signal {
        case .pointerOnly, .dwellElapsed, .speechEstimateElapsed, .scrolled, .timeout:
            return Outcome(state: state, effects: [], announcement: nil)
        case .speechFinished:
            guard state.noticeVerified, state.machine.phase == .awaitingConfirmation, let step = state.machine.current,
                  state.waits[step.id] == .narration else {
                return Outcome(state: state, effects: [], announcement: nil)
            }
            return apply(&state, .userConfirmed(revision: state.machine.revision))
        case .noticeRead(let text):
            return notice(&state, text)
        case .clickedInside(let read, let point):
            return click(&state, read, at: point)
        case .keyboard(let key):
            return keyDown(&state, key)
        case .voice(let transcript):
            guard let command = command(for: transcript) else {
                return Outcome(state: state, effects: [], announcement: nil)
            }
            switch command {
            case "next":
                if state.machine.phase == .awaitingConfirmation {
                    guard state.noticeVerified else { return Outcome(state: state, effects: [], announcement: nil) }
                    return apply(&state, .userConfirmed(revision: state.machine.revision))
                }
                return apply(&state, .skip)
            case "back":
                return apply(&state, .back)
            default:
                return apply(&state, .cancel)
            }
        case .permissionDenied:
            return apply(&state, .permissionDenied(revision: state.machine.revision))
        case .windowChanged(let windowID):
            return apply(&state, .windowChanged(windowID: windowID, revision: state.machine.revision))
        }
    }

    /// Same words as `WalkthroughSession.command`. The trim does not treat U+200B as blank.
    public static func command(for transcript: String) -> String? {
        let text = CommandTrim.trimmed(transcript)
        if ["next", "done", "ok next", "got it", "okay", "ok"].contains(text) { return "next" }
        if ["back", "go back", "previous"].contains(text) { return "back" }
        if ["stop", "cancel", "stop the tour", "end tour"].contains(text) { return "cancel" }
        return nil
    }

    private struct Decision {
        var wait: Wait
        var control: Control?
    }

    private static func decide(_ step: LiveStep, say: String, grounding: Grounding) -> Decision {
        guard step.waitForClick else { return Decision(wait: .narration, control: nil) }
        let label = step.targetLabel?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !label.isEmpty else { return Decision(wait: .confirm(.notNamed), control: nil) }
        guard grounding.accessibilityTrusted else { return Decision(wait: .confirm(.untrusted), control: nil) }
        let usable = grounding.controls.filter { control in
            control.enabled && !control.secure && placed(control.displayID, frame: control.frame, displays: grounding.displays) != nil
                && names(control.label, wanted: label)
        }
        var pool = usable
        if let id = step.displayID {
            guard grounding.displays.contains(where: { $0.id == id }) else {
                return Decision(wait: .confirm(.notFound), control: nil)
            }
            pool = pool.filter { $0.displayID == id }
        } else if let point = step.targetPoint {
            guard let display = grounding.displays.first(where: { contains(point, $0.frame) }) else {
                return Decision(wait: .confirm(.notFound), control: nil)
            }
            pool = pool.filter { $0.displayID == display.id }
        }
        let exact = pool.filter { labelsMatch($0.label, label) }
        let chosen = exact.isEmpty ? pool : exact
        if chosen.count == 1, let control = chosen.first {
            return Decision(wait: .click, control: control)
        }
        if chosen.count > 1 { return Decision(wait: .confirm(.ambiguous), control: nil) }
        let secure = grounding.controls.contains { control in
            control.secure && names(control.label, wanted: label)
                && (step.displayID == nil || control.displayID == step.displayID)
        }
        if secure { return Decision(wait: .confirm(.secure), control: nil) }
        return Decision(wait: .confirm(.notFound), control: nil)
    }

    private static func machineStep(id: String, say: String, control: Control?, wait: Wait) -> WalkthroughMachine.Step {
        let grounded = wait == .click
        let target = control.map {
            WalkthroughMachine.Target(id: $0.id, captureRevision: $0.captureRevision, windowID: $0.windowID)
        }
        return WalkthroughMachine.Step(
            id: id,
            instruction: say,
            target: grounded ? target : nil,
            expected: grounded ? .click : .confirm,
            observation: grounded ? .accessibilityEvent : .unavailable,
            timeoutMs: 30_000,
            recovery: .askToConfirm,
            success: grounded ? .verifiedObservation : .userConfirmation,
            needsAccessibility: grounded,
            textAlternative: say)
    }

    private static func notice(_ state: inout State, _ text: String) -> Outcome {
        guard state.running, !text.isEmpty, text == state.noticeText else {
            return Outcome(state: state, effects: [], announcement: nil)
        }
        switch state.machine.phase {
        case .guiding, .awaitingConfirmation:
            state.noticeVerified = true
        case .idle, .finished, .cancelled, .paused, .recovering:
            break
        }
        return Outcome(state: state, effects: [], announcement: nil)
    }

    private static func click(_ state: inout State, _ read: Read?, at point: Spot) -> Outcome {
        guard state.machine.phase == .guiding, let step = state.machine.current, let control = state.grounded[step.id],
              let controlDisplay = placed(control.displayID, frame: control.frame, displays: state.displays) else {
            return Outcome(state: state, effects: [], announcement: nil)
        }
        guard let read, identity(read, control: control),
              let readDisplay = placed(read.displayID, frame: read.frame, displays: state.displays) else {
            return miss(&state)
        }
        if readDisplay.id == controlDisplay.id, read.windowID == control.windowID {
            guard state.noticeVerified, read.captureRevision > control.captureRevision, contains(point, controlDisplay.frame) else {
                return Outcome(state: state, effects: [], announcement: nil)
            }
            guard let target = step.target else { return miss(&state) }
            // The machine stores the target it grounded. Display, notice, and a newer snapshot are
            // checked above. Passing that stored id keeps one receipt from completing the next step.
            return apply(&state, .verified(action: .click, targetID: target.id, captureRevision: target.captureRevision,
                                           method: .resultingState, revision: state.machine.revision))
        }
        guard read.windowID == control.windowID, readDisplay.id != controlDisplay.id,
              contains(point, readDisplay.frame) || contains(point, controlDisplay.frame) else {
            return Outcome(state: state, effects: [], announcement: nil)
        }
        var moved = control
        moved.displayID = readDisplay.id
        moved.frame = read.frame
        moved.captureRevision = read.captureRevision
        moved.id = read.id
        state.grounded[step.id] = moved
        state.noticeVerified = false
        let announcement = movedAnnouncement(state)
        state.noticeText = announcement.accessibilityLabel
        return Outcome(state: state, effects: [], announcement: announcement)
    }

    private static func identity(_ read: Read, control: Control) -> Bool {
        read.enabled && !read.secure && read.role == control.role && labelsMatch(read.label, control.label)
    }

    private static func miss(_ state: inout State) -> Outcome {
        let result = WalkthroughMachine.reduce(state.machine, .pointerGuess(revision: state.machine.revision))
        state.machine = result.state
        return Outcome(state: state, effects: result.effects, announcement: nil)
    }

    private static func keyDown(_ state: inout State, _ key: Key) -> Outcome {
        switch key {
        case .confirm:
            guard state.noticeVerified, state.machine.phase == .awaitingConfirmation else {
                return Outcome(state: state, effects: [], announcement: nil)
            }
            return apply(&state, .userConfirmed(revision: state.machine.revision))
        case .pause:
            return apply(&state, .pause)
        case .resume:
            return apply(&state, .resume)
        case .skip:
            return apply(&state, .skip)
        case .back:
            return apply(&state, .back)
        case .cancel:
            return apply(&state, .cancel)
        }
    }

    private static func apply(_ state: inout State, _ event: WalkthroughMachine.Event) -> Outcome {
        let revision = state.machine.revision
        let result = WalkthroughMachine.reduce(state.machine, event)
        state.machine = result.state
        if state.machine.revision != revision {
            state.noticeVerified = false
        }
        let announcement = announcement(for: state, effects: result.effects, moved: false)
        if state.machine.revision != revision, let announcement, state.running, announcement.spoken != "Paused." {
            state.noticeText = announcement.accessibilityLabel
        }
        return Outcome(state: state, effects: result.effects, announcement: announcement)
    }

    private static func placed(_ displayID: Int, frame: Box, displays: [Display]) -> Display? {
        guard let display = displays.first(where: { $0.id == displayID }) else { return nil }
        guard contains(center(frame), display.frame) else { return nil }
        return display
    }

    private static func announcement(for state: State, effects: [WalkthroughMachine.Effect], moved: Bool) -> Announcement? {
        if state.machine.phase == .finished {
            return terminal(state, spoken: finishedLine, label: "Walkthrough finished.", ring: "Done")
        }
        if state.machine.phase == .cancelled {
            return terminal(state, spoken: cancelledLine, label: "Walkthrough cancelled.", ring: "Stopped")
        }
        if effects.contains(.speak("Paused.")) {
            return terminal(state, spoken: "Paused.", label: "Paused.", ring: "Paused")
        }
        let presented = effects.contains { effect in
            switch effect {
            case .showGuidance, .askConfirmation, .speak: return true
            default: return false
            }
        }
        guard presented, let step = state.machine.current, state.says.indices.contains(state.machine.index) else { return nil }
        return stepAnnouncement(state, say: state.says[state.machine.index], step: step, moved: moved,
                                blocked: blockedText(effects))
    }

    private static func movedAnnouncement(_ state: State) -> Announcement {
        let say = state.says.indices.contains(state.machine.index) ? state.says[state.machine.index] : ""
        let step = state.machine.current
        return stepAnnouncement(state, say: say, step: step, moved: true, blocked: nil)
    }

    private static func stepAnnouncement(_ state: State, say: String, step: WalkthroughMachine.Step?, moved: Bool,
                                         blocked: String?) -> Announcement {
        let progress = "Step \(state.machine.index + 1) of \(state.machine.guide.steps.count)"
        let wait = step.flatMap { state.waits[$0.id] } ?? .narration
        let motion = state.machine.guide.reduceMotion ? "Shown at once." : "Guidance only."
        let access = GuidancePrivacyLog.stepAccess(textAlternative: say)
        let label = moved
            ? "\(access?.voiceOverLabel ?? say) On another display. \(motion) Pause, skip, back, or cancel from the keyboard."
            : "\(access?.voiceOverLabel ?? say) \(motion) Pause, skip, back, or cancel from the keyboard."
        let asking = state.machine.phase == .awaitingConfirmation
        let spoken: String
        let ring: String
        if moved {
            spoken = "\(progress). \(say) That control is on another display. The step stays here."
            ring = state.machine.current.flatMap { state.grounded[$0.id] }.map { clip($0.label) } ?? clip(say)
        } else {
            switch (asking, wait) {
            case (true, .narration):
                spoken = "\(progress). \(say) Press Return to continue, or Escape to stop."
                ring = clip(say)
            case (true, .confirm(let reason)):
                spoken = "\(progress). \(say) \(prompt(reason))"
                ring = ringLabel(reason)
            case (true, .click), (false, _):
                if let blocked, case .recovering = state.machine.phase {
                    spoken = "\(progress). \(say) \(blocked)"
                } else if state.machine.guide.reduceMotion {
                    spoken = "\(progress). \(say) Shown at once."
                } else {
                    spoken = "\(progress). \(say)"
                }
                ring = state.machine.current.flatMap { state.grounded[$0.id] }.map { clip($0.label) } ?? clip(say)
            }
        }
        return Announcement(
            spoken: spoken,
            accessibilityLabel: label,
            focusOrder: access?.focusOrder ?? [],
            keyboardActions: access?.keyboardActions ?? [],
            immediate: state.machine.guide.reduceMotion,
            asksConfirmation: asking,
            ringLabel: ring)
    }

    private static func terminal(_ state: State, spoken: String, label: String, ring: String) -> Announcement {
        Announcement(spoken: spoken, accessibilityLabel: label, focusOrder: [], keyboardActions: [],
                     immediate: state.machine.guide.reduceMotion, asksConfirmation: false, ringLabel: ring)
    }

    private static func prompt(_ reason: Reason) -> String {
        switch reason {
        case .notNamed: "Press Return when that is done, or Escape to stop."
        case .notFound: "I couldn't find that control. Press Return to continue, or Escape to stop."
        case .ambiguous: "More than one control matches. Press Return to continue, or Escape to stop."
        case .untrusted: "Accessibility is off, so I can't see that control. Press Return to continue, or Escape to stop."
        case .secure: "That field is hidden. Press Return to continue, or Escape to stop."
        }
    }

    private static func ringLabel(_ reason: Reason) -> String {
        switch reason {
        case .notNamed: "Press Return"
        case .notFound: "Not found"
        case .ambiguous: "Which one?"
        case .untrusted: "Accessibility off"
        case .secure: "Hidden field"
        }
    }

    private static func blockedText(_ effects: [WalkthroughMachine.Effect]) -> String? {
        for effect in effects {
            if case .blocked(let text) = effect { return text }
        }
        return nil
    }

    /// Grounding may use the only control whose label contains the request. A fresh read must be exact.
    private static func names(_ label: String, wanted: String) -> Bool {
        if labelsMatch(label, wanted) { return true }
        let have = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let need = wanted.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !have.isEmpty, !need.isEmpty, !have.contains("\n"), !need.contains("\n") else { return false }
        return have.localizedCaseInsensitiveContains(need)
    }

    private static func clip(_ text: String) -> String {
        let line = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? text
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "Here" }
        guard trimmed.count > 40 else { return trimmed }
        return String(trimmed.prefix(40))
    }
}

/// The spoken-command trim. U+200B is not blank and is not punctuation, matching `WalkthroughCommandBox`.
private enum CommandTrim {
    static let blanks: Set<Unicode.Scalar> = [" ", "\t", "\n", "\r", "\u{00A0}"]

    static func trimmed(_ transcript: String) -> String {
        let scalars = transcript.lowercased().unicodeScalars
        var start = scalars.startIndex
        var end = scalars.endIndex
        while start < end, drops(scalars[start]) { start = scalars.index(after: start) }
        while end > start {
            let previous = scalars.index(before: end)
            if drops(scalars[previous]) { end = previous } else { break }
        }
        return String(String.UnicodeScalarView(scalars[start..<end]))
    }

    private static func drops(_ scalar: Unicode.Scalar) -> Bool {
        blanks.contains(scalar) || CharacterSet.punctuationCharacters.contains(scalar)
    }
}
