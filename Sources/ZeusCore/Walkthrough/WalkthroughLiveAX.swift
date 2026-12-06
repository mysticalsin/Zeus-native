import Foundation

/// Live walkthrough accessibility. The app supplies control facts from a snapshot it already took.
/// This type does not call Accessibility, capture the screen, or control an app.
///
/// A click step that matches one enabled, non-secret control advances once when a later read still
/// names that control. A dwell, a speech-length estimate, and a pointer with no read do not advance
/// and do not invent a click receipt. Anything else waits for the person.
public enum WalkthroughLiveAX {
    public struct Control: Equatable, Sendable {
        public var id: String
        public var role: String
        public var label: String
        public var windowID: String
        public var captureRevision: Int
        public var enabled: Bool
        public var secure: Bool
        public var value: String

        public init(id: String, role: String, label: String, windowID: String, captureRevision: Int,
                    enabled: Bool = true, secure: Bool = false, value: String = "") {
            self.id = id
            self.role = role
            self.label = label
            self.windowID = windowID
            self.captureRevision = captureRevision
            self.enabled = enabled
            self.secure = secure
            self.value = value
        }
    }

    /// A fresh Accessibility read after the person clicks. `id` may differ: a new snapshot renumbers refs.
    public struct Read: Equatable, Sendable {
        public var id: String
        public var role: String
        public var label: String
        public var windowID: String
        public var captureRevision: Int
        public var valueChanged: Bool
        public var focused: Bool
        public var secure: Bool

        public init(id: String, role: String, label: String, windowID: String, captureRevision: Int,
                    valueChanged: Bool, focused: Bool, secure: Bool) {
            self.id = id
            self.role = role
            self.label = label
            self.windowID = windowID
            self.captureRevision = captureRevision
            self.valueChanged = valueChanged
            self.focused = focused
            self.secure = secure
        }
    }

    public struct Grounding: Equatable, Sendable {
        public var accessibilityTrusted: Bool
        public var reduceMotion: Bool
        public var captureRevision: Int
        public var controls: [Control]

        public init(accessibilityTrusted: Bool, reduceMotion: Bool, captureRevision: Int, controls: [Control]) {
            self.accessibilityTrusted = accessibilityTrusted
            self.reduceMotion = reduceMotion
            self.captureRevision = captureRevision
            self.controls = controls
        }
    }

    public struct LiveStep: Equatable, Sendable {
        public var say: String
        public var targetLabel: String?
        public var waitForClick: Bool

        public init(say: String, targetLabel: String?, waitForClick: Bool) {
            self.say = say
            self.targetLabel = targetLabel
            self.waitForClick = waitForClick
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
        /// Real playback ended. A narration step may continue. A click step stays.
        case speechFinished
        /// The person clicked inside the ring and the app read Accessibility again.
        case clickedInside(read: Read?)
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

        public init(machine: WalkthroughMachine.State, says: [String], waits: [String: Wait], grounded: [String: Control]) {
            self.machine = machine
            self.says = says
            self.waits = waits
            self.grounded = grounded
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

    public static func start(_ steps: [LiveStep], grounding: Grounding) -> Outcome {
        guard !steps.isEmpty else {
            let guide = WalkthroughMachine.Guide(id: "live-walkthrough", steps: [], reduceMotion: grounding.reduceMotion)
            let state = State(machine: WalkthroughMachine.State(guide: guide), says: [], waits: [:], grounded: [:])
            return Outcome(state: state, effects: [.blocked("A walkthrough needs a step.")], announcement: nil)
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
        let guide = WalkthroughMachine.Guide(id: "live-walkthrough", steps: machineSteps, reduceMotion: grounding.reduceMotion)
        var state = State(machine: WalkthroughMachine.State(guide: guide), says: says, waits: waits, grounded: grounded)
        return apply(&state, .start)
    }

    public static func reduce(_ state: State, _ signal: Signal) -> Outcome {
        var state = state
        switch signal {
        case .pointerOnly, .dwellElapsed, .speechEstimateElapsed:
            return Outcome(state: state, effects: [], announcement: nil)
        case .speechFinished:
            guard state.machine.phase == .awaitingConfirmation, let step = state.machine.current,
                  state.waits[step.id] == .narration else {
                return Outcome(state: state, effects: [], announcement: nil)
            }
            return apply(&state, .userConfirmed(revision: state.machine.revision))
        case .clickedInside(let read):
            return click(&state, read)
        case .keyboard(let key):
            return keyDown(&state, key)
        case .voice(let transcript):
            guard let command = command(for: transcript) else {
                return Outcome(state: state, effects: [], announcement: nil)
            }
            switch command {
            case "next":
                if state.machine.phase == .awaitingConfirmation {
                    return apply(&state, .userConfirmed(revision: state.machine.revision))
                }
                return apply(&state, .skip)
            case "back":
                return apply(&state, .back)
            default:
                return apply(&state, .cancel)
            }
        case .timeout:
            return apply(&state, .timeout(revision: state.machine.revision))
        case .permissionDenied:
            return apply(&state, .permissionDenied(revision: state.machine.revision))
        case .windowChanged(let windowID):
            return apply(&state, .windowChanged(windowID: windowID, revision: state.machine.revision))
        case .scrolled:
            return apply(&state, .scrolled(revision: state.machine.revision))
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
        let named = grounding.controls.filter { names($0.label, wanted: label) && $0.enabled }
        let usable = named.filter { !$0.secure }
        if usable.count == 1, let control = usable.first {
            return Decision(wait: .click, control: control)
        }
        if usable.count > 1 { return Decision(wait: .confirm(.ambiguous), control: nil) }
        if named.contains(where: \.secure) { return Decision(wait: .confirm(.secure), control: nil) }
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

    private static func click(_ state: inout State, _ read: Read?) -> Outcome {
        guard state.machine.phase == .guiding, let step = state.machine.current, let control = state.grounded[step.id] else {
            return Outcome(state: state, effects: [], announcement: nil)
        }
        guard let read, !read.secure else {
            return silenced(apply(&state, .pointerGuess(revision: state.machine.revision)))
        }
        guard sameControl(read.label, wanted: control.label), read.role == control.role else {
            return apply(&state, .wrongAction(.click, revision: state.machine.revision))
        }
        guard read.windowID == control.windowID else {
            return apply(&state, .windowChanged(windowID: read.windowID, revision: state.machine.revision))
        }
        guard let target = step.target else {
            return silenced(apply(&state, .pointerGuess(revision: state.machine.revision)))
        }
        return apply(&state, .verified(action: .click, targetID: target.id, captureRevision: target.captureRevision,
                                      method: .resultingState, revision: state.machine.revision))
    }

    private static func keyDown(_ state: inout State, _ key: Key) -> Outcome {
        switch key {
        case .confirm:
            guard state.machine.phase == .awaitingConfirmation else {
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
        let result = WalkthroughMachine.reduce(state.machine, event)
        state.machine = result.state
        let announcement = announcement(for: state, effects: result.effects)
        return Outcome(state: state, effects: result.effects, announcement: announcement)
    }

    /// A pointer guess must not be spoken as a new step.
    private static func silenced(_ outcome: Outcome) -> Outcome {
        guard outcome.effects.contains(.blocked("A pointer position is not a completed step.")) else { return outcome }
        return Outcome(state: outcome.state, effects: outcome.effects, announcement: nil)
    }

    private static func announcement(for state: State, effects: [WalkthroughMachine.Effect]) -> Announcement? {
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
        let say = state.says[state.machine.index]
        let progress = "Step \(state.machine.index + 1) of \(state.machine.guide.steps.count)"
        let wait = state.waits[step.id] ?? .narration
        let access = GuidancePrivacyLog.stepAccess(textAlternative: say)
        let motion = state.machine.guide.reduceMotion ? "Shown at once." : "Guidance only."
        let label = "\(access?.voiceOverLabel ?? say) \(motion) Pause, skip, back, or cancel from the keyboard."
        let asking = state.machine.phase == .awaitingConfirmation
        let spoken: String
        let ring: String
        switch (asking, wait) {
        case (true, .narration):
            spoken = "\(progress). \(say) Press Return to continue, or Escape to stop."
            ring = clip(say)
        case (true, .confirm(let reason)):
            spoken = "\(progress). \(say) \(prompt(reason))"
            ring = ringLabel(reason)
        case (true, .click):
            spoken = "\(progress). \(say) Press Return to continue, or Escape to stop."
            ring = clip(say)
        case (false, _):
            if case .recovering = state.machine.phase, let reason = blockedText(effects) {
                spoken = "\(progress). \(say) \(reason)"
            } else if state.machine.guide.reduceMotion {
                spoken = "\(progress). \(say) Shown at once."
            } else {
                spoken = "\(progress). \(say)"
            }
            ring = state.grounded[step.id].map { clip($0.label) } ?? clip(say)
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
        if sameControl(label, wanted: wanted) { return true }
        let have = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let need = wanted.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !have.isEmpty, !need.isEmpty, !have.contains("\n"), !need.contains("\n") else { return false }
        return have.localizedCaseInsensitiveContains(need)
    }

    private static func sameControl(_ label: String, wanted: String) -> Bool {
        let have = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let need = wanted.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !have.isEmpty, !need.isEmpty, !have.contains("\n"), !need.contains("\n") else { return false }
        return have.compare(need, options: .caseInsensitive) == .orderedSame
    }

    private static func clip(_ text: String) -> String {
        let line = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? text
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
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
