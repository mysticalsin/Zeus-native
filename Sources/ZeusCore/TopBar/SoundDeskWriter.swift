import Foundation

/// Carries sound-desk effects to a port and reads the microphone back.
///
/// The desk decides the words. This file does not open a device. A mute is confirmed only when a later
/// `readMicrophone()` says the switch is muted. A gain of zero is never that confirmation.
public protocol SoundDeskPort {
    func perform(_ effect: SoundDesk.Effect) -> SoundDeskPortAnswer
    func readMicrophone() -> SoundDesk.MicFacts
}

public struct SoundDeskPortAnswer: Equatable, Sendable {
    public var accepted: Bool

    public init(accepted: Bool) {
        self.accepted = accepted
    }
}

public struct SoundDeskWriteReport: Equatable, Sendable {
    public var accepted: [SoundDesk.Effect]
    public var refused: [SoundDesk.Effect]
    /// The switch reading after an input write. Nil when this carry did not touch the input.
    public var microphone: SoundDesk.MicFacts?

    public init(accepted: [SoundDesk.Effect], refused: [SoundDesk.Effect], microphone: SoundDesk.MicFacts?) {
        self.accepted = accepted
        self.refused = refused
        self.microphone = microphone
    }
}

public enum SoundDeskWriter {
    public static let levelNotApplied = "The level was not applied."
    public static let routeNotApplied = "The output was not changed."

    public static func carry(_ effects: [SoundDesk.Effect], on port: some SoundDeskPort) -> SoundDeskWriteReport {
        var accepted: [SoundDesk.Effect] = []
        var refused: [SoundDesk.Effect] = []
        var touchedInput = false
        for effect in effects {
            if port.perform(effect).accepted {
                accepted.append(effect)
            } else {
                refused.append(effect)
            }
            if isInput(effect) { touchedInput = true }
        }
        let microphone = touchedInput ? port.readMicrophone() : nil
        return SoundDeskWriteReport(accepted: accepted, refused: refused, microphone: microphone)
    }

    /// A sentence for a refused level or route. Nil when nothing was refused.
    public static func deviceNote(for report: SoundDeskWriteReport) -> String? {
        if report.refused.contains(where: isGain) { return levelNotApplied }
        if report.refused.contains(where: isRoute) { return routeNotApplied }
        return nil
    }

    /// Words for a refused level or route. Quiet when the carry refused neither.
    /// The app name stays on the effect and is not an argument of these words.
    public static func refusalReadout(for report: SoundDeskWriteReport, note: String = "") -> String {
        SoundDeskRefusalReadout.title(
            refusedLevel: report.refused.contains(where: isGain),
            refusedRoute: report.refused.contains(where: isRoute),
            note: note
        )
    }

    private static func isInput(_ effect: SoundDesk.Effect) -> Bool {
        switch effect {
        case .writeInputMute, .writeInputGain: true
        case .applyGain, .routeApp: false
        }
    }

    private static func isGain(_ effect: SoundDesk.Effect) -> Bool {
        if case .applyGain = effect { return true }
        return false
    }

    private static func isRoute(_ effect: SoundDesk.Effect) -> Bool {
        if case .routeApp = effect { return true }
        return false
    }
}

/// One step: the desk reduces, the writer carries the effects, and an input read settles the microphone word.
public enum SoundDeskSession {
    public static func step(_ state: SoundDesk.State, _ event: SoundDesk.Event, port: some SoundDeskPort) -> (SoundDesk.State, SoundDeskWriteReport) {
        let (next, effects) = SoundDesk.reduce(state, event)
        let report = SoundDeskWriter.carry(effects, on: port)
        guard let microphone = report.microphone else { return (next, report) }
        return (SoundDesk.reduce(next, .mic(microphone)).0, report)
    }
}

/// What the Music section may draw. Titles, values and spoken labels come from `SoundDeskReadout`.
public struct SoundDeskNotch: Equatable, Sendable {
    public struct Lane: Equatable, Sendable, Identifiable {
        public var id: String
        public var title: String
        public var value: String
        public var accessibilityLabel: String
        public var volume: Double
        public var muted: Bool
        public var pinned: Bool
        public var outputUID: String?
        public var outputName: String

        public init(id: String, title: String, value: String, accessibilityLabel: String, volume: Double, muted: Bool,
                    pinned: Bool, outputUID: String?, outputName: String) {
            self.id = id
            self.title = title
            self.value = value
            self.accessibilityLabel = accessibilityLabel
            self.volume = volume
            self.muted = muted
            self.pinned = pinned
            self.outputUID = outputUID
            self.outputName = outputName
        }
    }

    public var visible: Bool
    public var title: String
    public var microphone: SoundDeskReadout.Row?
    public var lanes: [Lane]
    public var more: SoundDeskReadout.Row?
    /// The readout's empty line. Nil when an app row is showing.
    public var empty: SoundDeskReadout.Row?
    public var warning: String?
    public var routes: [SoundDesk.RouteFact]

    public init(visible: Bool, title: String, microphone: SoundDeskReadout.Row?, lanes: [Lane], more: SoundDeskReadout.Row?,
                empty: SoundDeskReadout.Row?, warning: String?, routes: [SoundDesk.RouteFact]) {
        self.visible = visible
        self.title = title
        self.microphone = microphone
        self.lanes = lanes
        self.more = more
        self.empty = empty
        self.warning = warning
        self.routes = routes
    }

    public static func make(_ state: SoundDesk.State, showAll: Bool = false) -> SoundDeskNotch {
        let readout = SoundDeskReadout.make(state, showAll: showAll)
        let rows = Dictionary(uniqueKeysWithValues: readout.rows.map { ($0.id, $0) })
        guard readout.visible else {
            return SoundDeskNotch(visible: false, title: "", microphone: nil, lanes: [], more: nil, empty: nil,
                                  warning: nil, routes: state.routes)
        }
        let sourceLanes = showAll ? state.lanes : Array(state.lanes.prefix(SoundDesk.readoutLimit))
        let lanes = sourceLanes.compactMap { lane -> Lane? in
            guard let row = rows["app:\(lane.id)"] else { return nil }
            let outputName = lane.outputUID.flatMap { uid in state.routes.first { $0.uid == uid }?.name } ?? "Default"
            return Lane(id: lane.id, title: row.title, value: row.value, accessibilityLabel: row.accessibilityLabel,
                        volume: lane.volume, muted: lane.muted, pinned: lane.pinned, outputUID: lane.outputUID,
                        outputName: outputName)
        }
        return SoundDeskNotch(visible: true, title: readout.title, microphone: rows["microphone"], lanes: lanes,
                              more: rows["more"], empty: rows["apps"], warning: readout.warning, routes: state.routes)
    }
}

/// A control in the Music section. The view turns it into a desk event and does not invent another one.
public enum SoundDeskRowAction: Equatable, Sendable {
    case setVolume(id: String, unit: Double)
    case toggleMute(id: String)
    case pin(id: String)
    case unpin(id: String)
    case movePinned(id: String, before: String?)
    case chooseOutput(id: String, uid: String?)
    case requestMicMute
    case requestMicLive
}

public enum SoundDeskRows {
    public static func event(for action: SoundDeskRowAction) -> SoundDesk.Event {
        switch action {
        case .setVolume(let id, let unit): .setVolume(id: id, unit: unit)
        case .toggleMute(let id): .toggleMute(id: id)
        case .pin(let id): .pin(id: id)
        case .unpin(let id): .unpin(id: id)
        case .movePinned(let id, let before): .movePinned(id: id, before: before)
        case .chooseOutput(let id, let uid): .chooseOutput(id: id, uid: uid)
        case .requestMicMute: .requestMicMute
        case .requestMicLive: .requestMicLive
        }
    }
}

/// Words for a write the desk already refused.
///
/// A carry that refused nothing stays quiet. A refused level speaks first, then a
/// refused route. The app name is not an argument. A note is trimmed to space, tab,
/// newline, carriage return, and U+00A0. U+200B, U+000B, and U+3000 stay.
public enum SoundDeskRefusalReadout {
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

    /// Empty when neither a level nor a route was refused.
    /// Otherwise that sentence, then the trimmed note when it is not empty.
    public static func title(refusedLevel: Bool, refusedRoute: Bool, note: String) -> String {
        let head: String
        if refusedLevel {
            head = SoundDeskWriter.levelNotApplied
        } else if refusedRoute {
            head = SoundDeskWriter.routeNotApplied
        } else {
            return ""
        }
        let extra = trimmedNote(note)
        if extra.isEmpty { return head }
        return "\(head) \(extra)"
    }
}
