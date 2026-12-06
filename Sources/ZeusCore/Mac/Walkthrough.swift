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
        /// 1-based display for this step. A label without coordinates can still name a screen.
        public var screen: Int?

        public init(say: String, target: PointTarget? = nil, targetLabel: String? = nil, waitForClick: Bool = false, screen: Int? = nil) {
            self.say = say
            self.target = target
            self.targetLabel = targetLabel
            self.waitForClick = waitForClick
            self.screen = screen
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
                    spoken: "\(progress). \(say) I couldn't find that on screen. Press Return to continue, or Escape to stop.",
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
