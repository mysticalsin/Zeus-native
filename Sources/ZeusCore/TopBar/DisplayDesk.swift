import Foundation

/// Per-display hardware level and an extra software shade.
///
/// The caller supplies each display and each point. This type does not read a screen,
/// a clock, or a stored setting, and it does not write a status-item title. Effects are
/// requests for a later Mac writer. A shade is extra dimming on top of the hardware
/// level. It does not change that level. Writes wait until the desk is open.
public enum DisplayDesk {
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
    }

    /// One display as last reported. `hardware` is 0...1 when the display reported a level.
    public struct Fact: Equatable, Sendable, Identifiable {
        public var id: String
        public var name: String
        public var frame: Frame
        public var builtIn: Bool
        public var main: Bool
        public var hardware: Double?

        public init(id: String, name: String, frame: Frame, builtIn: Bool, main: Bool, hardware: Double?) {
            self.id = id
            self.name = name
            self.frame = frame
            self.builtIn = builtIn
            self.main = main
            self.hardware = hardware
        }
    }

    public struct Panel: Equatable, Sendable, Identifiable {
        public var id: String
        public var name: String
        public var frame: Frame
        public var builtIn: Bool
        public var main: Bool
        /// Last reported hardware level. Nil when the display did not report one.
        public var reported: Double?
        /// The level the person asked for. Nil follows the report and writes nothing.
        public var asked: Double?
        /// Extra dimming, 0...1. Zero is clear.
        public var shade: Double

        public init(id: String, name: String, frame: Frame, builtIn: Bool, main: Bool, reported: Double?,
                    asked: Double?, shade: Double) {
            self.id = id
            self.name = name
            self.frame = frame
            self.builtIn = builtIn
            self.main = main
            self.reported = reported
            self.asked = asked
            self.shade = shade
        }
    }

    public struct State: Equatable, Sendable {
        public var open: Bool
        public var panels: [Panel]

        public init(open: Bool, panels: [Panel]) {
            self.open = open
            self.panels = panels
        }

        public static func closed() -> State {
            State(open: false, panels: [])
        }
    }

    public enum Event: Equatable, Sendable {
        case opened
        case closed
        case displays([Fact])
        case setHardware(id: String, unit: Double)
        case setShade(id: String, unit: Double)
    }

    public enum Effect: Equatable, Sendable {
        case writeHardware(id: String, unit: Double)
        case writeShade(id: String, unit: Double)
    }

    public struct Readout: Equatable, Sendable {
        public struct Row: Equatable, Sendable, Identifiable {
            public var id: String
            public var name: String
            /// "72%" or "Unread".
            public var level: String
            /// Empty when the shade is clear. Otherwise "Shade 25%".
            public var shade: String
            public var main: Bool
            public var accessibilityLabel: String

            public init(id: String, name: String, level: String, shade: String, main: Bool, accessibilityLabel: String) {
                self.id = id
                self.name = name
                self.level = level
                self.shade = shade
                self.main = main
                self.accessibilityLabel = accessibilityLabel
            }
        }

        /// Rows follow the panel order. The level is the asked value when one exists, otherwise the report.
        public static func make(_ panels: [Panel]) -> [Row] {
            panels.map { panel in
                let unit = panel.asked ?? panel.reported
                let level = unit.map { "\(percent($0))%" } ?? "Unread"
                let shade = panel.shade > 0 ? "Shade \(percent(panel.shade))%" : ""
                var parts = [panel.name]
                if let unit {
                    parts.append("\(percent(unit)) percent")
                } else {
                    parts.append("brightness unread")
                }
                if panel.shade > 0 {
                    parts.append("shade \(percent(panel.shade)) percent")
                }
                if panel.main {
                    parts.append("main display")
                }
                return Row(id: panel.id, name: panel.name, level: level, shade: shade, main: panel.main,
                           accessibilityLabel: parts.joined(separator: ", "))
            }
        }
    }

    public static func reduce(_ state: State, _ event: Event) -> (State, [Effect]) {
        var state = state
        switch event {
        case .opened:
            state.open = true
            return (state, openEffects(state))
        case .closed:
            state.open = false
            return (state, [])
        case .displays(let facts):
            state.panels = merge(state.panels, facts)
            return (state, [])
        case .setHardware(let id, let unit):
            guard let unit = unitLevel(unit), let index = index(of: id, in: state.panels) else { return (state, []) }
            guard state.panels[index].asked != unit else { return (state, []) }
            state.panels[index].asked = unit
            guard state.open else { return (state, []) }
            return (state, [.writeHardware(id: state.panels[index].id, unit: unit)])
        case .setShade(let id, let unit):
            guard let unit = unitLevel(unit), let index = index(of: id, in: state.panels) else { return (state, []) }
            guard state.panels[index].shade != unit else { return (state, []) }
            state.panels[index].shade = unit
            guard state.open else { return (state, []) }
            return (state, [.writeShade(id: state.panels[index].id, unit: unit)])
        }
    }

    /// The smallest panel that contains the point. A tie uses the earlier id.
    /// The minimum edges are inside. The maximum edges are outside.
    public static func hit(_ panels: [Panel], x: Double, y: Double) -> String? {
        guard x.isFinite, y.isFinite else { return nil }
        let matches = panels.filter { contains($0.frame, x: x, y: y) }
        return matches.min { lhs, rhs in
            let left = lhs.frame.width * lhs.frame.height
            let right = rhs.frame.width * rhs.frame.height
            if left != right { return left < right }
            return lhs.id < rhs.id
        }?.id
    }

    private static func openEffects(_ state: State) -> [Effect] {
        state.panels.flatMap { panel in
            var effects: [Effect] = []
            if let asked = panel.asked {
                effects.append(.writeHardware(id: panel.id, unit: asked))
            }
            if panel.shade > 0 {
                effects.append(.writeShade(id: panel.id, unit: panel.shade))
            }
            return effects
        }
    }

    private static func merge(_ panels: [Panel], _ facts: [Fact]) -> [Panel] {
        let facts = cleaned(facts)
        let previous = Dictionary(uniqueKeysWithValues: panels.map { ($0.id, $0) })
        return facts.map { fact in
            if let old = previous[fact.id] {
                return Panel(id: fact.id, name: fact.name, frame: fact.frame, builtIn: fact.builtIn, main: fact.main,
                             reported: fact.hardware, asked: old.asked, shade: old.shade)
            }
            return Panel(id: fact.id, name: fact.name, frame: fact.frame, builtIn: fact.builtIn, main: fact.main,
                         reported: fact.hardware, asked: nil, shade: 0)
        }
    }

    private static func cleaned(_ facts: [Fact]) -> [Fact] {
        var seen: Set<String> = []
        var kept: [Fact] = []
        for fact in facts {
            let id = trimmed(fact.id)
            guard !id.isEmpty, seen.insert(id).inserted, let frame = cleanedFrame(fact.frame) else { continue }
            let name = trimmed(fact.name)
            kept.append(Fact(id: id, name: name.isEmpty ? "Display" : name, frame: frame, builtIn: fact.builtIn,
                             main: fact.main, hardware: unitLevel(fact.hardware)))
        }
        kept.sort { lhs, rhs in
            if lhs.frame.x != rhs.frame.x { return lhs.frame.x < rhs.frame.x }
            if lhs.frame.y != rhs.frame.y { return lhs.frame.y < rhs.frame.y }
            return lhs.id < rhs.id
        }
        return assignMain(kept)
    }

    private static func assignMain(_ facts: [Fact]) -> [Fact] {
        guard !facts.isEmpty else { return [] }
        let chosen = facts.first { $0.main }?.id ?? facts[0].id
        return facts.map { fact in
            var fact = fact
            fact.main = fact.id == chosen
            return fact
        }
    }

    private static func cleanedFrame(_ frame: Frame) -> Frame? {
        guard frame.x.isFinite, frame.y.isFinite, frame.width.isFinite, frame.height.isFinite,
              frame.width > 0, frame.height > 0 else { return nil }
        return frame
    }

    private static func unitLevel(_ value: Double?) -> Double? {
        guard let value, value.isFinite, value >= 0, value <= 1 else { return nil }
        return value
    }

    private static func index(of id: String, in panels: [Panel]) -> Int? {
        let id = trimmed(id)
        guard !id.isEmpty else { return nil }
        return panels.firstIndex { $0.id == id }
    }

    /// Space, tab, newline, carriage return, and no-break space. A zero-width space stays.
    private static let blankScalars: Set<Unicode.Scalar> = [" ", "\t", "\n", "\r", "\u{00A0}"]

    private static func trimmed(_ raw: String) -> String {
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

    private static func contains(_ frame: Frame, x: Double, y: Double) -> Bool {
        x >= frame.x && x < frame.x + frame.width && y >= frame.y && y < frame.y + frame.height
    }

    private static func percent(_ unit: Double) -> Int {
        min(100, max(0, Int((unit * 100).rounded())))
    }

    /// Words for a hardware or shade ask the desk already judged.
    /// A unit that is not a finite 0...1, or a display the desk does not know, stays quiet,
    /// the same guard `reduce` uses for `setHardware` and `setShade`.
    /// An ask that matches the stored value speaks Same. A closed desk speaks Held.
    /// An open desk speaks Write. The display id and name are not arguments.
    public static func writeReadout(open: Bool, known: Bool, unit: Double?, current: Double?, note: String = "") -> String {
        DisplayDeskWriteReadout.title(open: open, known: known, unit: unit, current: current, note: note)
    }
}

/// Words for a hardware or shade ask the desk already judged.
///
/// A unit that is not a finite 0...1, or a display the desk does not know, stays quiet.
/// An ask that matches the stored value speaks Same before the desk's open state is read.
/// A closed desk speaks Held. An open desk speaks Write. The display id and name are not
/// arguments. A note is trimmed to space, tab, newline, carriage return, and U+00A0.
/// U+200B, U+000B, and U+3000 stay.
public enum DisplayDeskWriteReadout {
    /// Space, tab, newline, carriage return, and no-break space.
    /// A zero-width space, a vertical tab, and an ideographic space stay.
    /// Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank, so a note is not asked of that set.
    public static let blankScalars: Set<Unicode.Scalar> = [
        " ",
        "\t",
        "\n",
        "\r",
        "\u{00A0}",
    ]

    /// Leading and trailing members of `blankScalars` only. A zero-width space stays.
    public static func trimmedNote(_ raw: String) -> String {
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

    /// Empty when the ask is refused. Otherwise the judgment, then the trimmed note when it is not empty.
    public static func title(open: Bool, known: Bool, unit: Double?, current: Double?, note: String) -> String {
        guard known, let unit = acceptedUnit(unit) else { return "" }
        let head: String
        if current == unit {
            head = "Same"
        } else if open {
            head = "Write"
        } else {
            head = "Held"
        }
        let extra = trimmedNote(note)
        if extra.isEmpty { return head }
        return "\(head) \(extra)"
    }

    /// Finite 0...1, the same bound `unitLevel` uses before a hardware or shade write.
    private static func acceptedUnit(_ value: Double?) -> Double? {
        guard let value, value.isFinite, value >= 0, value <= 1 else { return nil }
        return value
    }
}
