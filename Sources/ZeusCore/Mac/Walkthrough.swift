import Foundation

/// `[ACTION:{"type":"mac.walkthrough",...}]`: ZEUS teaches instead of doing. Each step points at
/// something and says what to do. A step that waits moves on when an accessibility activation
/// is observed for that control, or when you say "next". A pointer position does not finish it.
public struct Walkthrough: Equatable, Sendable {
    public struct Step: Equatable, Sendable {
        public var say: String
        public var target: PointTarget?
        /// Accessibility label to snap the ring to (preferred over raw x/y).
        public var targetLabel: String?
        /// When true, the tour waits for a click on the target before "next" advances it.
        public var waitForClick: Bool

        public init(say: String, target: PointTarget? = nil, targetLabel: String? = nil, waitForClick: Bool = false) {
            self.say = say
            self.target = target
            self.targetLabel = targetLabel
            self.waitForClick = waitForClick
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
                    spoken: "\(progress). \(say) I couldn't find that on screen, so I'll keep going.",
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
            return Step(say: say, target: target, targetLabel: label, waitForClick: wait)
        }
        guard steps.count == raw.count else { return nil }
        return Walkthrough(title: payload["title"]?.stringValue ?? "", steps: steps)
    }
}

/// Where you are in a walkthrough. Pure state. The Mac tour moves it for an
/// accessibility activation, a spoken command, or Esc. A pointer position does not.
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
