import Foundation

/// Per-app volume, a chosen output, and an honest microphone mute for the Music notch.
///
/// The desk remembers what the person asked. A later controller carries the effects out to the
/// Mac. Nothing here opens a device or reads a sample. A mute is confirmed only when the input's
/// own mute switch reads muted. A gain of zero is not that confirmation.
public enum SoundDesk {
    /// Untouched level.
    public static let unity: Double = 1
    /// Twice the untouched level. Louder than unity is allowed up to here.
    public static let boostCeiling: Double = 2
    /// Lanes drawn before the rest are counted.
    public static let readoutLimit = 6
    /// A reported gain at or under this is quiet. It still does not confirm a mute by itself.
    public static let quietGain: Double = 0.01

    public struct AppFact: Equatable, Sendable {
        public var id: String
        public var name: String
        public var playing: Bool

        public init(id: String, name: String, playing: Bool) {
            self.id = id
            self.name = name
            self.playing = playing
        }
    }

    public struct RouteFact: Equatable, Sendable, Identifiable {
        public var uid: String
        public var name: String
        public var isDefault: Bool
        public var id: String { uid }

        public init(uid: String, name: String, isDefault: Bool) {
            self.uid = uid
            self.name = name
            self.isDefault = isDefault
        }
    }

    /// What the default input last reported. `noSwitch` means the device has no mute control.
    public enum MicHardware: Equatable, Sendable {
        case muted
        case live
        case noSwitch
        case unreadable
    }

    public struct MicFacts: Equatable, Sendable {
        public var hardware: MicHardware
        /// True when the input exposes a gain the desk may set.
        public var gainAdjustable: Bool
        /// 0...1 when the input reported one. Nil when it did not.
        public var gain: Double?

        public init(hardware: MicHardware, gainAdjustable: Bool = false, gain: Double? = nil) {
            self.hardware = hardware
            self.gainAdjustable = gainAdjustable
            self.gain = gain
        }
    }

    /// What the person last asked of the microphone. `follow` means no request is in flight.
    public enum MicIntent: Equatable, Sendable {
        case follow
        case mute
        case live
    }

    /// The word the notch may say. `waiting` has a write in flight. `unconfirmed` means the
    /// request could not be checked, so the desk does not call the microphone muted.
    public enum MicWord: Equatable, Sendable {
        case muted
        case live
        case noSwitch
        case unavailable
        case waiting
        case unconfirmed
    }

    public struct Lane: Equatable, Sendable, Identifiable {
        public var id: String
        public var name: String
        public var playing: Bool
        /// 0...`boostCeiling`. Mute does not throw this away.
        public var volume: Double
        public var muted: Bool
        public var pinned: Bool
        public var pinOrder: Int
        /// Nil follows the system default. A uid names one route.
        public var outputUID: String?

        public init(id: String, name: String, playing: Bool, volume: Double = SoundDesk.unity, muted: Bool = false,
                    pinned: Bool = false, pinOrder: Int = 0, outputUID: String? = nil) {
            self.id = id
            self.name = name
            self.playing = playing
            self.volume = volume
            self.muted = muted
            self.pinned = pinned
            self.pinOrder = pinOrder
            self.outputUID = outputUID
        }
    }

    public struct State: Equatable, Sendable {
        public var open: Bool
        public var lanes: [Lane]
        public var routes: [RouteFact]
        public var mic: MicFacts
        public var micIntent: MicIntent
        public var micWord: MicWord
        /// Gain to put back when the person asks for the microphone live. Nil if none was saved.
        public var heldGain: Double?
        /// Bundle ids that belong to Zeus and never become lanes.
        public var hiding: Set<String>

        public init(open: Bool, lanes: [Lane], routes: [RouteFact], mic: MicFacts, micIntent: MicIntent,
                    micWord: MicWord, heldGain: Double?, hiding: Set<String>) {
            self.open = open
            self.lanes = lanes
            self.routes = routes
            self.mic = mic
            self.micIntent = micIntent
            self.micWord = micWord
            self.heldGain = heldGain
            self.hiding = hiding
        }

        public static func closed(hiding: Set<String> = []) -> State {
            State(open: false, lanes: [], routes: [], mic: MicFacts(hardware: .unreadable), micIntent: .follow,
                  micWord: .unavailable, heldGain: nil, hiding: hiding)
        }
    }

    public enum Event: Equatable, Sendable {
        case opened
        case closed
        case apps([AppFact])
        case routes([RouteFact])
        case setVolume(id: String, unit: Double)
        case toggleMute(id: String)
        case pin(id: String)
        case unpin(id: String)
        /// Move a pinned lane before another pinned lane. Nil places it last among the pins.
        case movePinned(id: String, before: String?)
        case chooseOutput(id: String, uid: String?)
        case mic(MicFacts)
        case requestMicMute
        case requestMicLive
    }

    public enum Effect: Equatable, Sendable {
        /// Relative gain for one app. Zero while that lane is muted.
        case applyGain(id: String, unit: Double)
        /// Nil sends the app back to the system default.
        case routeApp(id: String, uid: String?)
        case writeInputMute(Bool)
        case writeInputGain(Double)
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
        case .apps(let facts):
            let before = state.lanes
            state.lanes = merge(before, facts, hiding: state.hiding)
            guard state.open else { return (state, []) }
            return (state, effectsForNewlyPlaying(before: before, after: state.lanes))
        case .routes(let facts):
            state.routes = cleanedRoutes(facts)
            let effects = dropMissingRoutes(&state)
            return (state, effects)
        case .setVolume(let id, let unit):
            guard let unit = clampedUnit(unit), let index = index(of: id, in: state.lanes) else { return (state, []) }
            state.lanes[index].volume = unit
            guard state.open, !state.lanes[index].muted else { return (state, []) }
            return (state, [.applyGain(id: state.lanes[index].id, unit: unit)])
        case .toggleMute(let id):
            guard let index = index(of: id, in: state.lanes) else { return (state, []) }
            state.lanes[index].muted.toggle()
            guard state.open else { return (state, []) }
            let lane = state.lanes[index]
            return (state, [.applyGain(id: lane.id, unit: lane.muted ? 0 : lane.volume)])
        case .pin(let id):
            guard let index = index(of: id, in: state.lanes), !state.lanes[index].pinned else { return (state, []) }
            let next = (state.lanes.map(\.pinOrder).max() ?? -1) + 1
            state.lanes[index].pinned = true
            state.lanes[index].pinOrder = next
            state.lanes = ordered(state.lanes)
            return (state, [])
        case .unpin(let id):
            guard let index = index(of: id, in: state.lanes), state.lanes[index].pinned else { return (state, []) }
            state.lanes[index].pinned = false
            if !state.lanes[index].playing { state.lanes.remove(at: index) }
            state.lanes = ordered(state.lanes)
            return (state, [])
        case .movePinned(let id, let before):
            state.lanes = moved(state.lanes, id: id, before: before)
            return (state, [])
        case .chooseOutput(let id, let uid):
            guard let index = index(of: id, in: state.lanes) else { return (state, []) }
            let cleaned = uid.flatMap(trimmed)?.nilIfEmpty
            if let cleaned, !state.routes.contains(where: { $0.uid == cleaned }) { return (state, []) }
            guard state.lanes[index].outputUID != cleaned else { return (state, []) }
            state.lanes[index].outputUID = cleaned
            guard state.open else { return (state, []) }
            return (state, [.routeApp(id: state.lanes[index].id, uid: cleaned)])
        case .mic(let facts):
            state.mic = facts
            settleMic(&state)
            return (state, [])
        case .requestMicMute:
            let mute = requestMute(&state)
            return (state, mute)
        case .requestMicLive:
            let live = requestLive(&state)
            return (state, live)
        }
    }

    /// Whole percent of a lane volume. 100 is unity. Nil when the number is not finite.
    public static func percent(of unit: Double) -> Int? {
        guard unit.isFinite else { return nil }
        let clamped = min(boostCeiling, max(0, unit))
        return Int((clamped * 100).rounded(.toNearestOrAwayFromZero))
    }

    // MARK: - Apps

    private static func merge(_ existing: [Lane], _ facts: [AppFact], hiding: Set<String>) -> [Lane] {
        var kept: [String: Lane] = [:]
        for lane in existing { kept[lane.id] = lane }
        var seen: [String: Lane] = [:]
        var order: [String] = []
        for fact in facts {
            guard let id = trimmed(fact.id), !id.isEmpty, !hiding.contains(id) else { continue }
            var lane = kept[id] ?? seen[id] ?? Lane(id: id, name: displayName(fact.name), playing: fact.playing)
            lane.name = displayName(fact.name)
            lane.playing = fact.playing
            if seen[id] == nil { order.append(id) }
            seen[id] = lane
        }
        for lane in existing where lane.pinned && seen[lane.id] == nil {
            var parked = lane
            parked.playing = false
            seen[lane.id] = parked
            order.append(lane.id)
        }
        return ordered(order.compactMap { seen[$0] })
    }

    private static func ordered(_ lanes: [Lane]) -> [Lane] {
        lanes.sorted { lhs, rhs in
            if lhs.pinned != rhs.pinned { return lhs.pinned }
            if lhs.pinned, rhs.pinned, lhs.pinOrder != rhs.pinOrder { return lhs.pinOrder < rhs.pinOrder }
            let name = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
            if name != .orderedSame { return name == .orderedAscending }
            return lhs.id < rhs.id
        }
    }

    private static func moved(_ lanes: [Lane], id rawID: String, before: String?) -> [Lane] {
        let pins = lanes.filter(\.pinned).sorted { $0.pinOrder < $1.pinOrder }
        guard let id = trimmed(rawID), pins.contains(where: { $0.id == id }) else { return lanes }
        var ids = pins.map(\.id)
        ids.removeAll { $0 == id }
        if let before, let before = trimmed(before), let index = ids.firstIndex(of: before) {
            ids.insert(id, at: index)
        } else {
            ids.append(id)
        }
        let order = Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($1, $0) })
        return ordered(lanes.map { lane in
            var next = lane
            guard next.pinned, let pin = order[next.id] else { return lane }
            next.pinOrder = pin
            return next
        })
    }

    private static func effectsForNewlyPlaying(before: [Lane], after: [Lane]) -> [Effect] {
        let wasPlaying = Set(before.filter(\.playing).map(\.id))
        return after.filter { $0.playing && !wasPlaying.contains($0.id) }.flatMap(laneEffects)
    }

    private static func openEffects(_ state: State) -> [Effect] {
        state.lanes.filter(\.playing).flatMap(laneEffects)
    }

    private static func laneEffects(_ lane: Lane) -> [Effect] {
        var effects: [Effect] = []
        if lane.muted || lane.volume != unity {
            effects.append(.applyGain(id: lane.id, unit: lane.muted ? 0 : lane.volume))
        }
        if lane.outputUID != nil {
            effects.append(.routeApp(id: lane.id, uid: lane.outputUID))
        }
        return effects
    }

    // MARK: - Routes

    private static func cleanedRoutes(_ facts: [RouteFact]) -> [RouteFact] {
        var seen: [String: RouteFact] = [:]
        var order: [String] = []
        for fact in facts {
            guard let uid = trimmed(fact.uid), !uid.isEmpty else { continue }
            if seen[uid] == nil { order.append(uid) }
            seen[uid] = RouteFact(uid: uid, name: displayName(fact.name), isDefault: fact.isDefault)
        }
        return order.compactMap { seen[$0] }
    }

    private static func dropMissingRoutes(_ state: inout State) -> [Effect] {
        let known = Set(state.routes.map(\.uid))
        var effects: [Effect] = []
        for index in state.lanes.indices {
            guard let uid = state.lanes[index].outputUID, !known.contains(uid) else { continue }
            state.lanes[index].outputUID = nil
            if state.open {
                effects.append(.routeApp(id: state.lanes[index].id, uid: nil))
            }
        }
        return effects
    }

    // MARK: - Microphone

    private static func requestMute(_ state: inout State) -> [Effect] {
        state.micIntent = .mute
        if state.mic.gainAdjustable, let gain = state.mic.gain, gain.isFinite, gain > quietGain, state.heldGain == nil {
            state.heldGain = min(1, max(0, gain))
        }
        let effects = inputWrites(state.mic, mute: true, restore: nil)
        if effects.isEmpty {
            state.micWord = .unconfirmed
        } else if state.mic.hardware == .muted && gainIsQuiet(state.mic) {
            state.micWord = .muted
        } else {
            state.micWord = .waiting
        }
        return effects
    }

    private static func requestLive(_ state: inout State) -> [Effect] {
        state.micIntent = .live
        let effects = inputWrites(state.mic, mute: false, restore: state.heldGain)
        if effects.isEmpty {
            state.micIntent = .follow
            state.micWord = word(for: state.mic.hardware)
        } else {
            state.micWord = .waiting
        }
        return effects
    }

    private static func inputWrites(_ mic: MicFacts, mute: Bool, restore: Double?) -> [Effect] {
        var effects: [Effect] = []
        if mic.hardware == .muted || mic.hardware == .live {
            effects.append(.writeInputMute(mute))
        }
        if mic.gainAdjustable {
            if mute {
                effects.append(.writeInputGain(0))
            } else if let restore, restore.isFinite {
                effects.append(.writeInputGain(min(1, max(0, restore))))
            }
        }
        return effects
    }

    private static func settleMic(_ state: inout State) {
        switch state.micIntent {
        case .follow:
            state.micWord = word(for: state.mic.hardware)
        case .mute:
            if state.mic.hardware == .muted && gainIsQuiet(state.mic) {
                state.micWord = .muted
            } else if state.mic.hardware == .noSwitch || state.mic.hardware == .unreadable {
                state.micWord = .unconfirmed
            } else {
                state.micWord = .waiting
            }
        case .live:
            if state.mic.hardware == .live {
                state.micWord = .live
                state.micIntent = .follow
                state.heldGain = nil
            } else if state.mic.hardware == .noSwitch || state.mic.hardware == .unreadable {
                state.micWord = word(for: state.mic.hardware)
                state.micIntent = .follow
            } else {
                state.micWord = .waiting
            }
        }
    }

    private static func gainIsQuiet(_ mic: MicFacts) -> Bool {
        guard mic.gainAdjustable else { return true }
        guard let gain = mic.gain, gain.isFinite else { return false }
        return gain <= quietGain
    }

    private static func word(for hardware: MicHardware) -> MicWord {
        switch hardware {
        case .muted: .muted
        case .live: .live
        case .noSwitch: .noSwitch
        case .unreadable: .unavailable
        }
    }

    // MARK: - Text

    private static func index(of id: String, in lanes: [Lane]) -> Int? {
        guard let id = trimmed(id) else { return nil }
        return lanes.firstIndex { $0.id == id }
    }

    private static func clampedUnit(_ value: Double) -> Double? {
        guard value.isFinite else { return nil }
        return min(boostCeiling, max(0, value))
    }

    private static func trimmed(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func displayName(_ raw: String) -> String {
        let scalars = raw.unicodeScalars.compactMap { scalar -> Unicode.Scalar? in
            if CharacterSet.whitespacesAndNewlines.contains(scalar) { return Unicode.Scalar(0x20) }
            if CharacterSet.controlCharacters.contains(scalar) { return nil }
            return scalar
        }
        let words = String(String.UnicodeScalarView(scalars)).split(whereSeparator: { $0.isWhitespace }).map(String.init)
        let joined = words.joined(separator: " ")
        let name = joined.isEmpty ? "App" : joined
        guard name.count > 80 else { return name }
        return String(name.prefix(79)) + "\u{2026}"
    }

    /// Words when a mute was asked and the switch did not confirm it.
    /// Any other microphone word stays quiet. The app name is not an argument.
    public static func micConfirmReadout(word: MicWord, note: String = "") -> String {
        MicConfirmReadout.title(word: word, note: note)
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

/// Rows the Music notch can draw. The desk stays the source of the words.
public struct SoundDeskReadout: Equatable, Sendable {
    public struct Row: Equatable, Sendable, Identifiable {
        public var id: String
        public var title: String
        public var value: String
        public var accessibilityLabel: String

        public init(id: String, title: String, value: String, accessibilityLabel: String) {
            self.id = id
            self.title = title
            self.value = value
            self.accessibilityLabel = accessibilityLabel
        }
    }

    public var visible: Bool
    public var title: String
    public var rows: [Row]
    /// Shown when a mute was asked and the switch did not confirm it.
    public var warning: String?

    public init(visible: Bool, title: String, rows: [Row], warning: String?) {
        self.visible = visible
        self.title = title
        self.rows = rows
        self.warning = warning
    }

    public static let sectionTitle = "Sound"
    public static let unconfirmedWarning = "Mute was not confirmed."

    public static func make(_ state: SoundDesk.State, showAll: Bool = false) -> SoundDeskReadout {
        guard state.open else {
            return SoundDeskReadout(visible: false, title: "", rows: [], warning: nil)
        }
        var rows = [micRow(state)]
        let shown = showAll ? state.lanes : Array(state.lanes.prefix(SoundDesk.readoutLimit))
        if shown.isEmpty {
            rows.append(Row(id: "apps", title: "Apps", value: "None", accessibilityLabel: "No app is playing"))
        } else {
            rows.append(contentsOf: shown.map { laneRow($0, routes: state.routes) })
        }
        let extra = state.lanes.count - shown.count
        if extra > 0 {
            let word = extra == 1 ? "1 more app" : "\(extra) more apps"
            rows.append(Row(id: "more", title: "More", value: "+\(extra)", accessibilityLabel: word))
        }
        let warning = state.micWord == .unconfirmed ? unconfirmedWarning : nil
        return SoundDeskReadout(visible: true, title: sectionTitle, rows: rows, warning: warning)
    }

    private static func micRow(_ state: SoundDesk.State) -> Row {
        let value: String
        let spoken: String
        switch state.micWord {
        case .muted:
            value = "Muted"
            spoken = "muted"
        case .live:
            value = "Live"
            spoken = "live"
        case .noSwitch:
            value = "No mute switch"
            spoken = "no mute switch"
        case .unavailable:
            value = "Unavailable"
            spoken = "unavailable"
        case .waiting:
            value = "Waiting"
            spoken = "waiting"
        case .unconfirmed:
            value = "Not confirmed"
            spoken = "not confirmed"
        }
        return Row(id: "microphone", title: "Microphone", value: value, accessibilityLabel: "Microphone, \(spoken)")
    }

    private static func laneRow(_ lane: SoundDesk.Lane, routes: [SoundDesk.RouteFact]) -> Row {
        let percent = SoundDesk.percent(of: lane.volume) ?? 0
        let value = lane.muted ? "Muted" : "\(percent)%"
        let output = lane.outputUID.flatMap { uid in routes.first { $0.uid == uid }?.name } ?? "Default"
        let playing = lane.playing ? "playing" : "quiet"
        let level = lane.muted ? "muted, \(percent) percent remembered" : "\(percent) percent"
        return Row(id: "app:\(lane.id)", title: lane.name, value: value,
                   accessibilityLabel: "\(lane.name), \(playing), \(level), output \(output)")
    }
}

/// The system level to write when headphones leave, so the speakers that remain
/// do not stay at the headphone level.
///
/// The caller supplies the route symbol the Music list already chose, the route
/// name, and the current level as text. This type does not open a device.
public enum HeadphoneQuiet {
    /// Loudest level written after a headphone route leaves by default.
    public static let ceiling: Double = 0.4
    public static let ceilingSettingID = "audio.headphoneQuietLevel"
    public static let ceilingChoices: [String] = ["20%", "30%", "40%", "50%"]

    public static func parseCeiling(_ raw: String) -> Double {
        let digits = raw.filter(\.isNumber)
        guard let pct = Double(digits), pct >= 5, pct <= 80 else { return ceiling }
        return pct / 100.0
    }

    public struct Drop: Equatable, Sendable {
        public var unit: Double
        public var name: String

        public init(unit: Double, name: String) {
            self.unit = unit
            self.name = name
        }
    }

    /// Space, tab, newline, carriage return, and no-break space.
    /// A zero-width space, a vertical tab, and an ideographic space stay.
    /// Linux `CharacterSet.whitespacesAndNewlines` treats U+200B as blank, so a level is not asked of that set.
    public static let blankScalars: Set<Unicode.Scalar> = [
        " ",
        "\t",
        "\n",
        "\r",
        "\u{00A0}",
    ]

    /// Nil when the route that left is not a headphone symbol, or the level is
    /// not a finite number from 0 through 1 and strictly above `limit`.
    /// The symbol and the level are trimmed with `blankScalars` only, then the
    /// level is read as a number. A zero-width space stays, so it is not a number
    /// and it does not make a symbol match. The name is trimmed the same way and
    /// does not choose the symbol.
    public static func drop(symbol: String, name: String, current raw: String, ceiling limit: Double = HeadphoneQuiet.ceiling) -> Drop? {
        guard headphoneSymbols.contains(trimmedText(symbol)) else { return nil }
        let safeLimit = limit.isFinite ? min(0.8, max(0.05, limit)) : ceiling
        guard let current = Double(trimmedText(raw)), current.isFinite, current >= 0, current <= 1,
              current > safeLimit else { return nil }
        return Drop(unit: safeLimit, name: trimmedText(name))
    }

    /// Leading and trailing members of `blankScalars` only. A zero-width space stays.
    public static func trimmedText(_ text: String) -> String {
        let scalars = text.unicodeScalars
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

    /// Headphone symbols the Music list already draws. A speaker, a cable, and a display are not these.
    private static let headphoneSymbols: Set<String> = [
        "headphones",
        "airpods",
        "airpodspro",
        "airpodsmax",
        "beats.headphones",
    ]
}

/// Words when a mute was asked and the switch did not confirm it.
///
/// Any other microphone word stays quiet. The app name is not an argument.
/// A note is trimmed to space, tab, newline, carriage return, and U+00A0.
/// U+200B, U+000B, and U+3000 stay. This type does not open a device.
public enum MicConfirmReadout {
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

    /// Quiet unless the microphone word is unconfirmed.
    /// The spoken word is Not confirmed. A note that remains after the trim is spoken after that word.
    public static func title(word: SoundDesk.MicWord, note: String = "") -> String {
        guard word == .unconfirmed else { return "" }
        let extra = trimmedNote(note)
        if extra.isEmpty { return "Not confirmed" }
        return "Not confirmed \(extra)"
    }
}
