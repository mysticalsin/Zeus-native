import Foundation

/// `[ACTION:{"type":"mac.walkthrough",...}]`: ZEUS teaches instead of doing. Each step points at
/// something and says what to do; it moves on when you click there (or say "next").
public struct Walkthrough: Equatable, Sendable {
    public struct Step: Equatable, Sendable {
        public var say: String
        public var target: PointTarget?
        /// Accessibility label to snap the ring to (preferred over raw x/y).
        public var targetLabel: String?
        /// When true, the tour waits for a click on the target before "next" advances it.
        public var waitForClick: Bool
        /// 1-based display this step stays on. Nil leaves the choice to the control that is found.
        /// A number this turn does not have is not moved onto another display.
        public var screen: Int?

        public init(say: String, target: PointTarget? = nil, targetLabel: String? = nil, waitForClick: Bool = false, screen: Int? = nil) {
            self.say = say
            self.target = target
            self.targetLabel = targetLabel
            self.waitForClick = waitForClick
            self.screen = screen ?? target?.screen
        }

        /// A click wait needs a ring on screen. A missing control does not hold the tour.
        public func holdsForClick(found: Bool) -> Bool {
            found && waitForClick && (target != nil || targetLabel != nil)
        }

        /// What to say, and the spark line when the control is not on screen.
        /// A found control keeps its own ring label, so `bolt` is nil.
        public struct Cue: Equatable, Sendable {
            public var spoken: String
            public var bolt: String?

            public init(spoken: String, bolt: String?) {
                self.spoken = spoken
                self.bolt = bolt
            }
        }

        public func cue(progress: String, found: Bool) -> Cue {
            let missing = !holdsForClick(found: found) && waitForClick && (target != nil || targetLabel != nil)
            if missing {
                return Cue(
                    spoken: "\(progress). \(say) I couldn't find that on screen. Say next to continue, or press Escape to stop.",
                    bolt: "Not found"
                )
            }
            return Cue(spoken: "\(progress). \(say)", bolt: nil)
        }
    }

    public static let maxSteps = 15

    public var title: String
    public var steps: [Step]

    public init(title: String, steps: [Step]) {
        self.title = title
        self.steps = steps
    }

    public static func parse(_ payload: [String: JSONValue]) -> Walkthrough? {
        guard let raw = payload["steps"]?.arrayValue, !raw.isEmpty, raw.count <= maxSteps else { return nil }
        let steps = raw.compactMap { item -> Step? in
            guard let say = item["say"]?.stringValue, !say.isEmpty else { return nil }
            var target: PointTarget?
            var screen: Int?
            if let value = item["screen"] {
                guard let parsed = MacActionNumbers.screen(value) else { return nil }
                screen = parsed
            }
            if item["x"] != nil || item["y"] != nil {
                guard let rawX = item["x"], let rawY = item["y"],
                      let x = MacActionNumbers.integer(rawX), let y = MacActionNumbers.integer(rawY) else { return nil }
                target = PointTarget(x: x, y: y, label: item["label"]?.stringValue, screen: screen)
            }
            let label = item["target"]?.stringValue ?? item["label"]?.stringValue
            let wait = item["wait"]?.boolValue ?? item["waitForClick"]?.boolValue ?? (target != nil)
            return Step(say: say, target: target, targetLabel: label, waitForClick: wait, screen: screen)
        }
        guard steps.count == raw.count else { return nil }
        return Walkthrough(title: payload["title"]?.stringValue ?? "", steps: steps)
    }
}

/// Where you are in a walkthrough. Pure state, driven by clicks, voice and Esc.
public struct WalkthroughSession: Equatable, Sendable {
    public enum State: Equatable, Sendable { case running, finished, cancelled }

    public let walkthrough: Walkthrough
    public private(set) var index = 0
    public private(set) var state: State = .running
    /// Delayed clicks and timers belong to this exact presentation, including after going back.
    public private(set) var revision = UUID()

    public init(_ walkthrough: Walkthrough) {
        self.walkthrough = walkthrough
        if walkthrough.steps.isEmpty { state = .finished }
    }

    public var current: Walkthrough.Step? { state == .running ? walkthrough.steps[index] : nil }
    public var progress: String { "Step \(index + 1) of \(walkthrough.steps.count)" }

    public mutating func next() {
        guard state == .running else { return }
        revision = UUID()
        if index + 1 < walkthrough.steps.count { index += 1 } else { state = .finished }
    }

    /// An old click/timer can never advance a replacement tour or the next step twice.
    @discardableResult
    public mutating func next(ifRevision expected: UUID) -> Bool {
        guard state == .running, revision == expected else { return false }
        next()
        return true
    }

    public mutating func back() {
        guard state == .running, index > 0 else { return }
        revision = UUID()
        index -= 1
    }

    public mutating func cancel() {
        if state == .running { state = .cancelled; revision = UUID() }
    }

    /// Spoken words that move the tour along.
    public static func command(for transcript: String) -> String? {
        let t = WalkthroughCommandBox.trimmedCommand(transcript)
        if ["next", "done", "ok next", "got it", "okay", "ok"].contains(t) { return "next" }
        if ["back", "go back", "previous"].contains(t) { return "back" }
        if ["pause", "pause tour", "pause the tour", "hold on"].contains(t) { return "pause" }
        if ["resume", "resume tour", "resume the tour", "continue"].contains(t) { return "resume" }
        if ["skip", "skip step", "skip this step"].contains(t) { return "skip" }
        if ["stop", "cancel", "stop the tour", "end tour"].contains(t) { return "cancel" }
        return nil
    }
}

/// Which display a walkthrough step is on. The far edges belong to the next display.
public struct WalkthroughDisplay: Equatable, Sendable {
    public var id: Int
    public var minX: Double
    public var minY: Double
    public var width: Double
    public var height: Double

    public init(id: Int, minX: Double, minY: Double, width: Double, height: Double) {
        self.id = id
        self.minX = minX
        self.minY = minY
        self.width = width
        self.height = height
    }
}

/// A labeled control already placed on one display.
public struct WalkthroughLabelMatch: Equatable, Sendable {
    public var displayID: Int
    /// True when the label matches exactly. A partial match is used only when no exact label is on that display.
    public var exact: Bool

    public init(displayID: Int, exact: Bool) {
        self.displayID = displayID
        self.exact = exact
    }
}

public enum WalkthroughDisplayAdvance {
    /// A step that names no display still accepts the click. A named display accepts only that display.
    public static func admits(clickDisplay: Int?, stepDisplay: Int?) -> Bool {
        guard let stepDisplay else { return true }
        return clickDisplay == stepDisplay
    }

    /// Half-open frame. A point on the far edge is on the next display, not this one.
    public static func contains(x: Double, y: Double, display: WalkthroughDisplay) -> Bool {
        guard x.isFinite, y.isFinite, display.width > 0, display.height > 0,
              display.minX.isFinite, display.minY.isFinite else { return false }
        return x >= display.minX && x < display.minX + display.width
            && y >= display.minY && y < display.minY + display.height
    }

    public static func displayID(x: Double, y: Double, among displays: [WalkthroughDisplay]) -> Int? {
        displays.first { contains(x: x, y: y, display: $0) }?.id
    }

    public static func admits(x: Double, y: Double, stepDisplay: Int?, among displays: [WalkthroughDisplay]) -> Bool {
        admits(clickDisplay: displayID(x: x, y: y, among: displays), stepDisplay: stepDisplay)
    }

    /// Index of the one control on the named display. Two exact labels are not a choice.
    /// A partial label is used only when that display has no exact label. Another display is not chosen.
    /// When the step names no display, one exact label anywhere wins. Two exact labels do not.
    public static func chosenIndex(_ matches: [WalkthroughLabelMatch], namedDisplay: Int?) -> Int? {
        func indexes(exact: Bool, display: Int?) -> [Int] {
            matches.indices.filter { index in
                let match = matches[index]
                return match.exact == exact && (display == nil || match.displayID == display)
            }
        }
        let exact = indexes(exact: true, display: namedDisplay)
        if exact.count == 1 { return exact[0] }
        if exact.count > 1 { return nil }
        let partial = indexes(exact: false, display: namedDisplay)
        if partial.count == 1 { return partial[0] }
        return nil
    }
}

/// The spoken-command trim in `WalkthroughSession.command`.
/// This type does not read a vault, a file, or a clock.
public enum WalkthroughCommandBox {
    /// Space, tab, newline, carriage return, and no-break space. U+200B is not a member.
    /// Linux `CharacterSet.whitespaces` treats U+200B as blank, so a command is not asked of that set.
    /// A punctuation mark is still dropped. U+200B is not punctuation.
    public static let blankScalars: Set<Unicode.Scalar> = [
        " ",
        "\t",
        "\n",
        "\r",
        "\u{00A0}",
    ]

    /// Lowercased, then leading and trailing blanks and punctuation. A zero-width space stays.
    public static func trimmedCommand(_ transcript: String) -> String {
        let scalars = transcript.lowercased().unicodeScalars
        var start = scalars.startIndex
        var end = scalars.endIndex
        while start < end, drops(scalars[start]) {
            start = scalars.index(after: start)
        }
        while end > start {
            let previous = scalars.index(before: end)
            if drops(scalars[previous]) {
                end = previous
            } else {
                break
            }
        }
        return String(String.UnicodeScalarView(scalars[start..<end]))
    }

    private static func drops(_ scalar: Unicode.Scalar) -> Bool {
        blankScalars.contains(scalar) || CharacterSet.punctuationCharacters.contains(scalar)
    }
}

/// Which display one walkthrough step belongs to.
///
/// A named screen stays on that screen. A screen this turn does not have is not moved.
/// A point on a shared edge stays with the display whose minimum edge it is, so the step is not drawn twice.
/// This type does not read a screen, a window, or a clock.
public enum WalkthroughStepDisplay {
    public struct Frame: Equatable, Sendable {
        public var id: Int
        public var minX: Double
        public var minY: Double
        public var maxX: Double
        public var maxY: Double

        public init(id: Int, minX: Double, minY: Double, maxX: Double, maxY: Double) {
            self.id = id
            self.minX = minX
            self.minY = minY
            self.maxX = maxX
            self.maxY = maxY
        }
    }

    /// The 1-based display a step named. Nil when the step did not name one.
    /// A number outside `1...displayCount` is nil, and is not remapped onto display 1.
    public static func named(_ screen: Int?, displayCount: Int) -> Int? {
        guard let screen, displayCount > 0, (1...displayCount).contains(screen) else { return nil }
        return screen
    }

    /// The one display that owns this point. Nil when none do, or when more than one does.
    public static func owner(x: Double, y: Double, among frames: [Frame]) -> Int? {
        guard x.isFinite, y.isFinite else { return nil }
        let hits = frames.filter { covers($0, x: x, y: y, among: frames) }
        guard hits.count == 1 else { return nil }
        return hits[0].id
    }

    /// True when this window is the step's display. A half-point gap still matches; another display does not.
    public static func shows(
        windowMinX: Double, windowMinY: Double, windowMaxX: Double, windowMaxY: Double,
        stepMinX: Double, stepMinY: Double, stepMaxX: Double, stepMaxY: Double
    ) -> Bool {
        abs(windowMinX - stepMinX) < 0.5 && abs(windowMinY - stepMinY) < 0.5
            && abs(windowMaxX - stepMaxX) < 0.5 && abs(windowMaxY - stepMaxY) < 0.5
    }

    private static func covers(_ frame: Frame, x: Double, y: Double, among frames: [Frame]) -> Bool {
        guard frame.maxX > frame.minX, frame.maxY > frame.minY else { return false }
        guard x >= frame.minX, x <= frame.maxX, y >= frame.minY, y <= frame.maxY else { return false }
        let onFarEdge = x == frame.maxX || y == frame.maxY
        guard onFarEdge else { return true }
        return !frames.contains { other in
            other.id != frame.id && x >= other.minX && x < other.maxX && y >= other.minY && y < other.maxY
        }
    }
}

/// An accessibility activation of the control the live tour is showing.
///
/// The same revision advances once. A second activation, another display, or another label does not.
/// This type does not press a control, post an event, or read a screen.
public enum WalkthroughAccessibilityAdvance {
    /// Space, tab, newline, carriage return, and no-break space.
    /// A zero-width space stays. Linux `CharacterSet.whitespaces` treats U+200B as blank, so a label is not asked of that set.
    public static let blankScalars: Set<Unicode.Scalar> = [" ", "\t", "\n", "\r", "\u{00A0}"]

    /// True when this activation is the step on screen and that step has not already started to advance.
    public static func accepts(
        display: Int,
        label: String,
        stepDisplay: Int,
        stepLabel: String,
        revision: UUID,
        currentRevision: UUID,
        alreadyAdvancing: Bool
    ) -> Bool {
        guard !alreadyAdvancing, revision == currentRevision, display == stepDisplay else { return false }
        let asked = trimmed(label)
        let shown = trimmed(stepLabel)
        guard !asked.isEmpty, !shown.isEmpty else { return false }
        return asked.caseInsensitiveCompare(shown) == .orderedSame
    }

    /// Leading and trailing members of `blankScalars` only. A zero-width space stays.
    public static func trimmed(_ raw: String) -> String {
        let scalars = raw.unicodeScalars
        var start = scalars.startIndex
        var end = scalars.endIndex
        while start < end, blankScalars.contains(scalars[start]) {
            start = scalars.index(after: start)
        }
        while end > start {
            let previous = scalars.index(before: end)
            if blankScalars.contains(scalars[previous]) {
                end = previous
            } else {
                break
            }
        }
        return String(String.UnicodeScalarView(scalars[start..<end]))
    }
}
