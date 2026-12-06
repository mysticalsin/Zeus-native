import Foundation

/// Six menu-bar utilities in Zeus's own notch and Settings.
///
/// A public feature list was the checklist. This model is original: it stores what the person
/// asked, speaks a readout, and emits effects. It does not open a device, sample the screen,
/// or add a menu-bar icon. Zeus already has its icon. Removing a pattern hides it and keeps
/// what was stored, so installing it again brings the same lanes, shelf and sections back.
///
/// Pass 2 keeps that reducer and closes the edges around it. A refused capture does not drop
/// a mode that was already armed. A meter row appears only for a number that can be shown.
/// Headphones leaving with no default still lower the speakers once. Follow reads the last
/// switch. A file URL parks as a file, and a pin can be released.
public enum MenuBarPatterns {
    /// Patterns never add a status item of their own.
    public static let statusItemCount = 0

    public enum Kind: String, CaseIterable, Codable, Sendable, Identifiable {
        case mixer, monitor, switcher, shelf, island, capture

        public var id: String { rawValue }

        public var settingID: String { "menuPattern." + rawValue }

        public var title: String {
            switch self {
            case .mixer: "Mixer"
            case .monitor: "Monitor"
            case .switcher: "Switcher"
            case .shelf: "Shelf"
            case .island: "Island"
            case .capture: "Capture"
            }
        }

        /// Where the pattern is drawn. None of these is a second menu-bar icon.
        public var home: String {
            switch self {
            case .mixer: "Music notch"
            case .monitor: "Machine tab"
            case .switcher: "Existing app list"
            case .shelf: "Shelf tab"
            case .island: "Notch sections"
            case .capture: "Record"
            }
        }
    }

    public enum Effect: Equatable, Sendable {
        case applyLaneGain(id: String, unit: Double)
        case routeLane(id: String, uid: String?)
        case writeMic(MicIntent)
        case lowerSpeakers(ceiling: Double)
        case bringAppForward(id: String)
        case focusWindow(appID: String, windowID: String)
        case raiseAlert(String)
        case armCapture(CaptureMode)
    }

    public enum MicIntent: Equatable, Sendable {
        case follow, mute, live
    }

    public enum MicWord: Equatable, Sendable {
        case muted, live, noSwitch, unavailable, waiting, unconfirmed
    }

    public enum CaptureMode: String, CaseIterable, Equatable, Sendable {
        case area, window, screen, record, text, qr, color

        public var title: String {
            switch self {
            case .area: "Area"
            case .window: "Window"
            case .screen: "Screen"
            case .record: "Record"
            case .text: "Text"
            case .qr: "QR"
            case .color: "Color"
            }
        }

        /// Color is a value the person copies. The other modes need screen recording first.
        public var needsScreenRecording: Bool { self != .color }
    }

    public struct Lane: Equatable, Sendable, Identifiable {
        public var id: String
        public var name: String
        public var playing: Bool
        public var volume: Double
        public var muted: Bool
        public var pinned: Bool
        public var pinOrder: Int
        public var outputUID: String?

        public init(id: String, name: String, playing: Bool, volume: Double = 1, muted: Bool = false,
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

    public struct Mixer: Equatable, Sendable {
        public enum RouteKind: Equatable, Sendable {
            case speakers, headphones, other
        }

        public struct App: Equatable, Sendable {
            public var id: String
            public var name: String
            public var playing: Bool

            public init(id: String, name: String, playing: Bool) {
                self.id = id
                self.name = name
                self.playing = playing
            }
        }

        public struct Route: Equatable, Sendable, Identifiable {
            public var uid: String
            public var name: String
            public var kind: RouteKind
            public var isDefault: Bool
            public var id: String { uid }

            public init(uid: String, name: String, kind: RouteKind, isDefault: Bool) {
                self.uid = uid
                self.name = name
                self.kind = kind
                self.isDefault = isDefault
            }
        }

        public struct SwitchReport: Equatable, Sendable {
            public enum Hardware: Equatable, Sendable {
                case muted, live, noSwitch, unreadable
            }

            public var hardware: Hardware
            /// A reported gain. Zero is quiet. It is not a mute confirmation.
            public var gain: Double?

            public init(hardware: Hardware, gain: Double? = nil) {
                self.hardware = hardware
                self.gain = gain
            }
        }

        public static let unity = 1.0
        public static let boostCeiling = 2.0
        public static let quietCeiling = 0.4
        public static let readoutLimit = 6

        public var open = false
        public var quietOnUnplug = false
        public var lanes: [Lane] = []
        public var routes: [Route] = []
        public var previousDefaultKind: RouteKind?
        public var micIntent: MicIntent = .follow
        public var micWord: MicWord = .unavailable
        public var micGain: Double?
        /// The last switch the Mac reported. Follow uses this instead of staying on Waiting.
        public var lastHardware: SwitchReport.Hardware?
        /// Lane ids a later writer can keep out of the mixer. This reducer does not fill the set.
        public var hiding: Set<String> = []
        public var nextPin = 0

        public init() {}
    }

    public struct Monitor: Equatable, Sendable {
        public struct Sample: Equatable, Sendable {
            public var cpuPercent: Int?
            public var memoryPercent: Int?
            public var batteryPercent: Int?
            public var gpuPercent: Int?
            public var temperatureCelsius: Double?
            public var fanRPM: Int?
            public var downBytesPerSec: Double?
            public var upBytesPerSec: Double?

            public init(cpuPercent: Int? = nil, memoryPercent: Int? = nil, batteryPercent: Int? = nil,
                        gpuPercent: Int? = nil, temperatureCelsius: Double? = nil, fanRPM: Int? = nil,
                        downBytesPerSec: Double? = nil, upBytesPerSec: Double? = nil) {
                self.cpuPercent = cpuPercent
                self.memoryPercent = memoryPercent
                self.batteryPercent = batteryPercent
                self.gpuPercent = gpuPercent
                self.temperatureCelsius = temperatureCelsius
                self.fanRPM = fanRPM
                self.downBytesPerSec = downBytesPerSec
                self.upBytesPerSec = upBytesPerSec
            }
        }

        public static let historyLimit = 8
        public static let sustainNeeded = 3
        public static let cooldown: TimeInterval = 60
        public static let cpuLine = 90
        public static let memoryLine = 90
        public static let batteryFloor = 15

        public var extras = false
        public var alerts = false
        public var latest: Sample?
        public var history: [Sample] = []
        public var sustain: [String: Int] = [:]
        public var lastAlert: [String: Date] = [:]

        public init() {}
    }

    public struct Switcher: Equatable, Sendable {
        public struct Window: Equatable, Sendable, Identifiable {
            public var id: String
            public var title: String

            public init(id: String, title: String) {
                self.id = id
                self.title = title
            }
        }

        public struct App: Equatable, Sendable, Identifiable {
            public var id: String
            public var name: String
            public var display: String
            public var windows: [Window]

            public init(id: String, name: String, display: String, windows: [Window]) {
                self.id = id
                self.name = name
                self.display = display
                self.windows = windows
            }
        }

        public var apps: [App] = []
        public var query = ""
        public var displayFilter: String?
        public var previews = false
        public var screenConsent = false
        public var note = ""

        public init() {}

        public static let previewRefusal = "Previews stay off until screen recording is allowed."
    }

    public struct Shelf: Equatable, Sendable {
        public enum ItemKind: Equatable, Sendable {
            case file, text, link
        }

        public struct Item: Equatable, Sendable, Identifiable {
            public var id: UUID
            public var kind: ItemKind
            public var title: String
            public var payload: String
            public var pinned: Bool

            public init(id: UUID, kind: ItemKind, title: String, payload: String, pinned: Bool = false) {
                self.id = id
                self.kind = kind
                self.title = title
                self.payload = payload
                self.pinned = pinned
            }
        }

        public static let capacity = 12

        public var items: [Item] = []

        public init() {}
    }

    public struct Island: Equatable, Sendable {
        public enum Section: String, CaseIterable, Equatable, Sendable {
            case music, notices, calendar, timers, downloads

            public var title: String {
                switch self {
                case .music: "Music"
                case .notices: "Notices"
                case .calendar: "Calendar"
                case .timers: "Timers"
                case .downloads: "Downloads"
                }
            }
        }

        public static let cameraRefusal = "The camera stays off until it is allowed."

        public var sections: [Section] = [.music, .notices, .calendar]
        public var camera = false
        public var cameraConsent = false
        public var lyrics = false
        public var note = ""

        public init() {}
    }

    public struct Capture: Equatable, Sendable {
        public static let choose = "Choose a capture."
        public static let screenRefusal = "Screen recording is off."

        public var armed: CaptureMode?
        public var screenConsent = false
        public var magnifier = false
        public var note = Capture.choose

        public init() {}
    }

    public struct Desk: Equatable, Sendable {
        public var installed: Set<Kind>
        public var mixer: Mixer
        public var monitor: Monitor
        public var switcher: Switcher
        public var shelf: Shelf
        public var island: Island
        public var capture: Capture

        public init(
            installed: Set<Kind> = [],
            mixer: Mixer = Mixer(),
            monitor: Monitor = Monitor(),
            switcher: Switcher = Switcher(),
            shelf: Shelf = Shelf(),
            island: Island = Island(),
            capture: Capture = Capture()
        ) {
            self.installed = installed
            self.mixer = mixer
            self.monitor = monitor
            self.switcher = switcher
            self.shelf = shelf
            self.island = island
            self.capture = capture
        }

        public func shows(_ kind: Kind) -> Bool { installed.contains(kind) }
    }

    public enum Action: Equatable, Sendable {
        case install(Kind)
        case remove(Kind)
        case mixerOpened
        case mixerClosed
        case mixerApps([Mixer.App])
        case mixerRoutes([Mixer.Route])
        case mixerSetVolume(id: String, unit: Double)
        case mixerToggleMute(id: String)
        case mixerPin(id: String)
        case mixerUnpin(id: String)
        case mixerChooseOutput(id: String, uid: String?)
        case mixerQuietOnUnplug(Bool)
        case mixerMic(Mixer.SwitchReport)
        case mixerAskMic(MicIntent)
        case monitorSample(Monitor.Sample, at: Date)
        case monitorExtras(Bool)
        case monitorAlerts(Bool)
        case switcherApps([Switcher.App])
        case switcherQuery(String)
        case switcherDisplay(String?)
        case switcherPreviews(Bool)
        case switcherScreenConsent(Bool)
        case switcherChoose(appID: String, windowID: String?)
        case shelfPark(String, id: UUID)
        case shelfPin(UUID)
        case shelfUnpin(UUID)
        case shelfDrop(UUID)
        case islandOrder([Island.Section])
        case islandCameraConsent(Bool)
        case islandAskCamera(Bool)
        case islandLyrics(Bool)
        case captureScreenConsent(Bool)
        case captureArm(CaptureMode)
        case captureCancel
        case captureMagnifier(Bool)
    }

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

    public struct Readout: Equatable, Sendable, Identifiable {
        public var id: Kind
        public var title: String
        public var home: String
        public var visible: Bool
        public var note: String
        public var rows: [Row]

        public init(id: Kind, title: String, home: String, visible: Bool, note: String, rows: [Row]) {
            self.id = id
            self.title = title
            self.home = home
            self.visible = visible
            self.note = note
            self.rows = rows
        }
    }

    public static func reduce(_ desk: Desk, _ action: Action) -> (Desk, [Effect]) {
        var desk = desk
        switch action {
        case .install(let kind):
            desk.installed.insert(kind)
            return (desk, [])
        case .remove(let kind):
            desk.installed.remove(kind)
            return (desk, [])
        case .mixerOpened, .mixerClosed, .mixerApps, .mixerRoutes, .mixerSetVolume, .mixerToggleMute,
             .mixerPin, .mixerUnpin, .mixerChooseOutput, .mixerQuietOnUnplug, .mixerMic, .mixerAskMic:
            guard desk.shows(.mixer) else { return (desk, []) }
            let mixerEffects = MixerRules.apply(&desk.mixer, action)
            return (desk, mixerEffects)
        case .monitorSample, .monitorExtras, .monitorAlerts:
            guard desk.shows(.monitor) else { return (desk, []) }
            let monitorEffects = MonitorRules.apply(&desk.monitor, action)
            return (desk, monitorEffects)
        case .switcherApps, .switcherQuery, .switcherDisplay, .switcherPreviews, .switcherScreenConsent, .switcherChoose:
            guard desk.shows(.switcher) else { return (desk, []) }
            let switcherEffects = SwitcherRules.apply(&desk.switcher, action)
            return (desk, switcherEffects)
        case .shelfPark, .shelfPin, .shelfUnpin, .shelfDrop:
            guard desk.shows(.shelf) else { return (desk, []) }
            ShelfRules.apply(&desk.shelf, action)
            return (desk, [])
        case .islandOrder, .islandCameraConsent, .islandAskCamera, .islandLyrics:
            guard desk.shows(.island) else { return (desk, []) }
            IslandRules.apply(&desk.island, action)
            return (desk, [])
        case .captureScreenConsent, .captureArm, .captureCancel, .captureMagnifier:
            guard desk.shows(.capture) else { return (desk, []) }
            let captureEffects = CaptureRules.apply(&desk.capture, action)
            return (desk, captureEffects)
        }
    }

    public static func readouts(_ desk: Desk) -> [Readout] {
        Kind.allCases.map { kind in
            guard desk.shows(kind) else {
                return Readout(id: kind, title: kind.title, home: kind.home, visible: false, note: "Not installed.", rows: [])
            }
            switch kind {
            case .mixer: return MixerRules.readout(desk.mixer)
            case .monitor: return MonitorRules.readout(desk.monitor)
            case .switcher: return SwitcherRules.readout(desk.switcher)
            case .shelf: return ShelfRules.readout(desk.shelf)
            case .island: return IslandRules.readout(desk.island)
            case .capture: return CaptureRules.readout(desk.capture)
            }
        }
    }

    public static func clampedVolume(_ unit: Double) -> Double? {
        guard unit.isFinite else { return nil }
        return min(Mixer.boostCeiling, max(0, unit))
    }

    public static func percent(of unit: Double) -> Int {
        Int((unit * 100).rounded())
    }
}

enum MixerRules {
    static func apply(_ mixer: inout MenuBarPatterns.Mixer, _ action: MenuBarPatterns.Action) -> [MenuBarPatterns.Effect] {
        switch action {
        case .mixerOpened:
            mixer.open = true
            return mixer.lanes.flatMap { lane in
                var effects: [MenuBarPatterns.Effect] = [.applyLaneGain(id: lane.id, unit: lane.muted ? 0 : lane.volume)]
                if lane.outputUID != nil { effects.append(.routeLane(id: lane.id, uid: lane.outputUID)) }
                return effects
            }
        case .mixerClosed:
            mixer.open = false
            return []
        case .mixerApps(let apps):
            sync(&mixer, apps: apps)
            return []
        case .mixerRoutes(let routes):
            mixer.routes = routes
            return routesChanged(&mixer)
        case .mixerSetVolume(let id, let unit):
            guard let volume = MenuBarPatterns.clampedVolume(unit), let index = mixer.lanes.firstIndex(where: { $0.id == id }) else { return [] }
            mixer.lanes[index].volume = volume
            let played = mixer.lanes[index].muted ? 0 : volume
            return [.applyLaneGain(id: id, unit: played)]
        case .mixerToggleMute(let id):
            guard let index = mixer.lanes.firstIndex(where: { $0.id == id }) else { return [] }
            mixer.lanes[index].muted.toggle()
            let lane = mixer.lanes[index]
            return [.applyLaneGain(id: id, unit: lane.muted ? 0 : lane.volume)]
        case .mixerPin(let id):
            guard let index = mixer.lanes.firstIndex(where: { $0.id == id }), !mixer.lanes[index].pinned else { return [] }
            mixer.lanes[index].pinned = true
            mixer.lanes[index].pinOrder = mixer.nextPin
            mixer.nextPin += 1
            return []
        case .mixerUnpin(let id):
            guard let index = mixer.lanes.firstIndex(where: { $0.id == id }) else { return [] }
            mixer.lanes[index].pinned = false
            if !mixer.lanes[index].playing { mixer.lanes.remove(at: index) }
            return []
        case .mixerChooseOutput(let id, let uid):
            guard let index = mixer.lanes.firstIndex(where: { $0.id == id }) else { return [] }
            let known = uid.flatMap { wanted in mixer.routes.contains(where: { $0.uid == wanted }) ? wanted : nil }
            mixer.lanes[index].outputUID = known
            return [.routeLane(id: id, uid: known)]
        case .mixerQuietOnUnplug(let on):
            mixer.quietOnUnplug = on
            return []
        case .mixerMic(let report):
            mixer.micGain = report.gain
            mixer.lastHardware = report.hardware
            mixer.micWord = word(intent: mixer.micIntent, hardware: report.hardware)
            return []
        case .mixerAskMic(let intent):
            mixer.micIntent = intent
            if intent == .follow {
                if let hardware = mixer.lastHardware {
                    mixer.micWord = word(intent: .follow, hardware: hardware)
                } else {
                    mixer.micWord = .unavailable
                }
                return []
            }
            mixer.micWord = .waiting
            return [.writeMic(intent)]
        default:
            return []
        }
    }

    static func readout(_ mixer: MenuBarPatterns.Mixer) -> MenuBarPatterns.Readout {
        guard mixer.open else {
            return MenuBarPatterns.Readout(id: .mixer, title: "Mixer", home: MenuBarPatterns.Kind.mixer.home,
                                           visible: false, note: "Closed.", rows: [])
        }
        let ordered = mixer.lanes.sorted { lhs, rhs in
            if lhs.pinned != rhs.pinned { return lhs.pinned && !rhs.pinned }
            if lhs.pinned && rhs.pinned && lhs.pinOrder != rhs.pinOrder { return lhs.pinOrder < rhs.pinOrder }
            return false
        }
        let shown = Array(ordered.prefix(MenuBarPatterns.Mixer.readoutLimit))
        let hidden = ordered.count - shown.count
        let rows = shown.map { lane -> MenuBarPatterns.Row in
            let output = mixer.routes.first { $0.uid == lane.outputUID }?.name ?? "Default"
            let value = lane.muted ? "Muted" : "\(MenuBarPatterns.percent(of: lane.volume))%"
            let pin = lane.pinned ? ", pinned" : ""
            return MenuBarPatterns.Row(
                id: "lane:\(lane.id)",
                title: lane.name,
                value: value,
                accessibilityLabel: "\(lane.name), \(value), \(MenuBarPatterns.percent(of: lane.volume)) percent remembered\(pin), output \(output)"
            )
        }
        let mic = MenuBarPatterns.Row(id: "mic", title: "Microphone", value: micValue(mixer.micWord),
                                      accessibilityLabel: "Microphone, \(micValue(mixer.micWord))")
        let note = hidden > 0 ? "\(hidden) more." : ""
        return MenuBarPatterns.Readout(id: .mixer, title: "Mixer", home: MenuBarPatterns.Kind.mixer.home,
                                       visible: true, note: note, rows: rows + [mic])
    }

    private static func sync(_ mixer: inout MenuBarPatterns.Mixer, apps: [MenuBarPatterns.Mixer.App]) {
        var next: [MenuBarPatterns.Lane] = []
        for lane in mixer.lanes where lane.pinned && !mixer.hiding.contains(lane.id) {
            var copy = lane
            if let app = apps.first(where: { $0.id == lane.id }) {
                copy.name = app.name
                copy.playing = app.playing
            } else {
                copy.playing = false
            }
            next.append(copy)
        }
        for app in apps where !mixer.hiding.contains(app.id) && !next.contains(where: { $0.id == app.id }) {
            if let existing = mixer.lanes.first(where: { $0.id == app.id }) {
                var copy = existing
                copy.name = app.name
                copy.playing = app.playing
                if app.playing || copy.pinned { next.append(copy) }
            } else if app.playing {
                next.append(MenuBarPatterns.Lane(id: app.id, name: app.name, playing: true))
            }
        }
        mixer.lanes = next
    }

    private static func routesChanged(_ mixer: inout MenuBarPatterns.Mixer) -> [MenuBarPatterns.Effect] {
        let current = mixer.routes.first { $0.isDefault }
        var effects: [MenuBarPatterns.Effect] = []
        let stillHeadphones = current?.kind == .headphones
        if mixer.quietOnUnplug, mixer.previousDefaultKind == .headphones, !stillHeadphones {
            effects.append(.lowerSpeakers(ceiling: MenuBarPatterns.Mixer.quietCeiling))
        }
        for index in mixer.lanes.indices {
            if let uid = mixer.lanes[index].outputUID, !mixer.routes.contains(where: { $0.uid == uid }) {
                mixer.lanes[index].outputUID = nil
                effects.append(.routeLane(id: mixer.lanes[index].id, uid: nil))
            }
        }
        mixer.previousDefaultKind = current?.kind
        return effects
    }

    private static func word(intent: MenuBarPatterns.MicIntent, hardware: MenuBarPatterns.Mixer.SwitchReport.Hardware) -> MenuBarPatterns.MicWord {
        switch intent {
        case .follow:
            switch hardware {
            case .muted: return .muted
            case .live: return .live
            case .noSwitch: return .noSwitch
            case .unreadable: return .unavailable
            }
        case .mute:
            return hardware == .muted ? .muted : .unconfirmed
        case .live:
            return hardware == .live ? .live : .unconfirmed
        }
    }

    private static func micValue(_ word: MenuBarPatterns.MicWord) -> String {
        switch word {
        case .muted: "Muted"
        case .live: "Live"
        case .noSwitch: "No switch"
        case .unavailable: "Unavailable"
        case .waiting: "Waiting"
        case .unconfirmed: "Unconfirmed"
        }
    }
}

enum MonitorRules {
    static func apply(_ monitor: inout MenuBarPatterns.Monitor, _ action: MenuBarPatterns.Action) -> [MenuBarPatterns.Effect] {
        switch action {
        case .monitorExtras(let on):
            monitor.extras = on
            if !on { monitor.history = [] }
            return []
        case .monitorAlerts(let on):
            monitor.alerts = on
            if !on {
                monitor.sustain = [:]
                monitor.lastAlert = [:]
            }
            return []
        case .monitorSample(let sample, let now):
            monitor.latest = sample
            if monitor.extras {
                monitor.history.append(sample)
                if monitor.history.count > MenuBarPatterns.Monitor.historyLimit {
                    monitor.history.removeFirst(monitor.history.count - MenuBarPatterns.Monitor.historyLimit)
                }
            }
            guard monitor.alerts else { return [] }
            return alerts(&monitor, sample: sample, now: now)
        default:
            return []
        }
    }

    static func readout(_ monitor: MenuBarPatterns.Monitor) -> MenuBarPatterns.Readout {
        let sample = monitor.latest
        var rows = [
            meter("cpu", "CPU", shownPercent(sample?.cpuPercent)),
            meter("memory", "Memory", shownPercent(sample?.memoryPercent)),
            meter("battery", "Battery", shownPercent(sample?.batteryPercent)),
        ]
        if monitor.extras {
            if let gpu = shownPercent(sample?.gpuPercent) { rows.append(meter("gpu", "GPU", gpu)) }
            if let temp = sample?.temperatureCelsius, let shown = whole(temp) {
                rows.append(MenuBarPatterns.Row(id: "temp", title: "Temperature", value: "\(shown)°C",
                                                accessibilityLabel: "Temperature, \(shown) degrees"))
            }
            if let fan = sample?.fanRPM, fan >= 0 {
                rows.append(MenuBarPatterns.Row(id: "fan", title: "Fan", value: "\(fan) rpm",
                                                accessibilityLabel: "Fan, \(fan) revolutions per minute"))
            }
            if let network = networkRow(sample) { rows.append(network) }
        }
        let note = monitor.extras ? "Extras use only numbers the Mac supplied." : "CPU, memory and battery."
        return MenuBarPatterns.Readout(id: .monitor, title: "Monitor", home: MenuBarPatterns.Kind.monitor.home,
                                       visible: true, note: note, rows: rows)
    }

    private static func meter(_ id: String, _ title: String, _ percent: Int?) -> MenuBarPatterns.Row {
        let value = percent.map { "\($0)%" } ?? "Unavailable"
        return MenuBarPatterns.Row(id: id, title: title, value: value, accessibilityLabel: "\(title), \(value)")
    }

    /// A percent outside 0...100 is not a reading.
    private static func shownPercent(_ value: Int?) -> Int? {
        guard let value, (0...100).contains(value) else { return nil }
        return value
    }

    /// A finite, non-negative number that fits in a row. Anything else is omitted.
    private static func whole(_ value: Double) -> Int? {
        guard value.isFinite, value >= 0 else { return nil }
        return Int(exactly: value.rounded())
    }

    private static func networkRow(_ sample: MenuBarPatterns.Monitor.Sample?) -> MenuBarPatterns.Row? {
        let down = sample?.downBytesPerSec
        let up = sample?.upBytesPerSec
        if down == nil, up == nil { return nil }
        let downShown: Int
        if let down {
            guard let shown = whole(down) else { return nil }
            downShown = shown
        } else {
            downShown = 0
        }
        let upShown: Int
        if let up {
            guard let shown = whole(up) else { return nil }
            upShown = shown
        } else {
            upShown = 0
        }
        return MenuBarPatterns.Row(id: "network", title: "Network", value: "\(downShown) down, \(upShown) up",
                                   accessibilityLabel: "Network, \(downShown) bytes down, \(upShown) bytes up")
    }

    private static func alerts(_ monitor: inout MenuBarPatterns.Monitor, sample: MenuBarPatterns.Monitor.Sample, now: Date) -> [MenuBarPatterns.Effect] {
        var effects: [MenuBarPatterns.Effect] = []
        consider(&monitor, &effects, key: "cpu", over: shownPercent(sample.cpuPercent).map { $0 >= MenuBarPatterns.Monitor.cpuLine } ?? false, now: now)
        consider(&monitor, &effects, key: "memory", over: shownPercent(sample.memoryPercent).map { $0 >= MenuBarPatterns.Monitor.memoryLine } ?? false, now: now)
        consider(&monitor, &effects, key: "battery", over: shownPercent(sample.batteryPercent).map { $0 <= MenuBarPatterns.Monitor.batteryFloor } ?? false, now: now)
        return effects
    }

    private static func consider(_ monitor: inout MenuBarPatterns.Monitor, _ effects: inout [MenuBarPatterns.Effect], key: String, over: Bool, now: Date) {
        if over {
            monitor.sustain[key, default: 0] += 1
        } else {
            monitor.sustain[key] = 0
        }
        guard monitor.sustain[key, default: 0] >= MenuBarPatterns.Monitor.sustainNeeded else { return }
        if let last = monitor.lastAlert[key], now.timeIntervalSince(last) < MenuBarPatterns.Monitor.cooldown { return }
        effects.append(.raiseAlert(key))
        monitor.lastAlert[key] = now
        monitor.sustain[key] = 0
    }
}

enum SwitcherRules {
    static func apply(_ switcher: inout MenuBarPatterns.Switcher, _ action: MenuBarPatterns.Action) -> [MenuBarPatterns.Effect] {
        switch action {
        case .switcherApps(let apps):
            switcher.apps = apps
            return []
        case .switcherQuery(let query):
            switcher.query = query
            return []
        case .switcherDisplay(let display):
            let trimmed = display?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            switcher.displayFilter = trimmed.isEmpty ? nil : trimmed
            return []
        case .switcherPreviews(let on):
            if on && !switcher.screenConsent {
                switcher.previews = false
                switcher.note = MenuBarPatterns.Switcher.previewRefusal
                return []
            }
            switcher.previews = on
            switcher.note = ""
            return []
        case .switcherScreenConsent(let on):
            switcher.screenConsent = on
            if !on, switcher.previews {
                switcher.previews = false
                switcher.note = MenuBarPatterns.Switcher.previewRefusal
            }
            return []
        case .switcherChoose(let appID, let windowID):
            guard let app = visible(switcher).first(where: { $0.id == appID }) else { return [] }
            if let windowID, app.windows.contains(where: { $0.id == windowID }) {
                return [.focusWindow(appID: appID, windowID: windowID)]
            }
            return [.bringAppForward(id: appID)]
        default:
            return []
        }
    }

    static func readout(_ switcher: MenuBarPatterns.Switcher) -> MenuBarPatterns.Readout {
        let apps = visible(switcher)
        let rows = apps.map { app in
            let windows = app.windows.map(\.title).filter { !$0.isEmpty }.joined(separator: ", ")
            let value = windows.isEmpty ? app.display : "\(app.display): \(windows)"
            return MenuBarPatterns.Row(id: app.id, title: app.name, value: value,
                                       accessibilityLabel: "\(app.name), \(value)")
        }
        let note: String
        if !switcher.note.isEmpty {
            note = switcher.note
        } else if rows.isEmpty {
            note = switcher.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Nothing to switch." : "No match."
        } else if switcher.previews {
            note = "Previews are allowed."
        } else {
            note = "Names only."
        }
        return MenuBarPatterns.Readout(id: .switcher, title: "Switcher", home: MenuBarPatterns.Kind.switcher.home,
                                       visible: true, note: note, rows: rows)
    }

    private static func visible(_ switcher: MenuBarPatterns.Switcher) -> [MenuBarPatterns.Switcher.App] {
        let needle = switcher.query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return switcher.apps.compactMap { app in
            if let display = switcher.displayFilter,
               app.display.compare(display, options: [.caseInsensitive, .diacriticInsensitive]) != .orderedSame {
                return nil
            }
            if needle.isEmpty { return app }
            if app.name.lowercased().contains(needle) { return app }
            let windows = app.windows.filter { $0.title.lowercased().contains(needle) }
            guard !windows.isEmpty else { return nil }
            return MenuBarPatterns.Switcher.App(id: app.id, name: app.name, display: app.display, windows: windows)
        }
    }
}

enum ShelfRules {
    static func apply(_ shelf: inout MenuBarPatterns.Shelf, _ action: MenuBarPatterns.Action) {
        switch action {
        case .shelfPark(let raw, let id):
            guard let item = classify(raw, id: id) else { return }
            if let index = shelf.items.firstIndex(where: { $0.id == id }) {
                var next = item
                next.pinned = shelf.items[index].pinned
                shelf.items[index] = next
                return
            }
            shelf.items.append(item)
            trim(&shelf)
        case .shelfPin(let id):
            guard let index = shelf.items.firstIndex(where: { $0.id == id }) else { return }
            shelf.items[index].pinned = true
        case .shelfUnpin(let id):
            guard let index = shelf.items.firstIndex(where: { $0.id == id }) else { return }
            shelf.items[index].pinned = false
        case .shelfDrop(let id):
            shelf.items.removeAll { $0.id == id }
        default:
            break
        }
    }

    static func readout(_ shelf: MenuBarPatterns.Shelf) -> MenuBarPatterns.Readout {
        let rows = shelf.items.map { item in
            let kind: String
            switch item.kind {
            case .file: kind = "File"
            case .text: kind = "Text"
            case .link: kind = "Link"
            }
            return MenuBarPatterns.Row(id: item.id.uuidString, title: item.title, value: kind,
                                       accessibilityLabel: "\(kind), \(item.title)")
        }
        let note = rows.isEmpty ? "Nothing parked." : "Parked on this Mac."
        return MenuBarPatterns.Readout(id: .shelf, title: "Shelf", home: MenuBarPatterns.Kind.shelf.home,
                                       visible: true, note: note, rows: rows)
    }

    private static func classify(_ raw: String, id: UUID) -> MenuBarPatterns.Shelf.Item? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let url = URL(string: trimmed), let scheme = url.scheme?.lowercased() {
            if scheme == "file" {
                let path = url.path
                let title = URL(fileURLWithPath: path).lastPathComponent
                if path.hasPrefix("/"), path != "/", !title.isEmpty, title != "/" {
                    return MenuBarPatterns.Shelf.Item(id: id, kind: .file, title: title, payload: path)
                }
            } else if scheme == "http" || scheme == "https", let host = url.host, !host.isEmpty {
                return MenuBarPatterns.Shelf.Item(id: id, kind: .link, title: host, payload: trimmed)
            }
        }
        if trimmed.hasPrefix("/") {
            let title = URL(fileURLWithPath: trimmed).lastPathComponent
            return MenuBarPatterns.Shelf.Item(id: id, kind: .file, title: title.isEmpty ? trimmed : title, payload: trimmed)
        }
        let first = trimmed.split(whereSeparator: \.isNewline).first.map(String.init) ?? trimmed
        let title = first.count > 36 ? String(first.prefix(33)) + "…" : first
        return MenuBarPatterns.Shelf.Item(id: id, kind: .text, title: title, payload: trimmed)
    }

    private static func trim(_ shelf: inout MenuBarPatterns.Shelf) {
        while shelf.items.count > MenuBarPatterns.Shelf.capacity {
            guard let index = shelf.items.firstIndex(where: { !$0.pinned }) else { return }
            shelf.items.remove(at: index)
        }
    }
}

enum IslandRules {
    static func apply(_ island: inout MenuBarPatterns.Island, _ action: MenuBarPatterns.Action) {
        switch action {
        case .islandOrder(let sections):
            var seen = Set<MenuBarPatterns.Island.Section>()
            let next = sections.filter { seen.insert($0).inserted }
            if !next.isEmpty { island.sections = next }
        case .islandCameraConsent(let on):
            island.cameraConsent = on
            if !on {
                island.camera = false
                island.note = MenuBarPatterns.Island.cameraRefusal
            } else if !island.camera {
                island.note = ""
            }
        case .islandAskCamera(let on):
            if !on {
                island.camera = false
                island.note = ""
                return
            }
            guard island.cameraConsent else {
                island.camera = false
                island.note = MenuBarPatterns.Island.cameraRefusal
                return
            }
            island.camera = true
            island.note = ""
        case .islandLyrics(let on):
            island.lyrics = on
        default:
            break
        }
    }

    static func readout(_ island: MenuBarPatterns.Island) -> MenuBarPatterns.Readout {
        let rows = island.sections.map { section in
            MenuBarPatterns.Row(id: section.rawValue, title: section.title, value: "Shown",
                                accessibilityLabel: "\(section.title), shown")
        }
        var note = island.note
        if note.isEmpty {
            var parts: [String] = []
            if island.camera { parts.append("Camera mirror is on.") }
            if island.lyrics { parts.append("Lyrics are on.") }
            note = parts.isEmpty ? "The notch keeps these sections." : parts.joined(separator: " ")
        }
        return MenuBarPatterns.Readout(id: .island, title: "Island", home: MenuBarPatterns.Kind.island.home,
                                       visible: true, note: note, rows: rows)
    }
}

enum CaptureRules {
    static func apply(_ capture: inout MenuBarPatterns.Capture, _ action: MenuBarPatterns.Action) -> [MenuBarPatterns.Effect] {
        switch action {
        case .captureScreenConsent(let on):
            capture.screenConsent = on
            if !on, let armed = capture.armed, armed.needsScreenRecording {
                capture.armed = nil
                capture.note = MenuBarPatterns.Capture.screenRefusal
            }
            return []
        case .captureArm(let mode):
            if mode.needsScreenRecording && !capture.screenConsent {
                capture.note = MenuBarPatterns.Capture.screenRefusal
                return []
            }
            capture.armed = mode
            capture.note = ""
            return [.armCapture(mode)]
        case .captureCancel:
            capture.armed = nil
            capture.note = MenuBarPatterns.Capture.choose
            return []
        case .captureMagnifier(let on):
            capture.magnifier = on
            return []
        default:
            return []
        }
    }

    static func readout(_ capture: MenuBarPatterns.Capture) -> MenuBarPatterns.Readout {
        let rows = MenuBarPatterns.CaptureMode.allCases.map { mode in
            let armed = capture.armed == mode
            let blocked = mode.needsScreenRecording && !capture.screenConsent
            let value = armed ? "Armed" : (blocked ? "Blocked" : "Off")
            let spoken = armed ? "armed" : (blocked ? "blocked" : "off")
            return MenuBarPatterns.Row(id: mode.rawValue, title: mode.title, value: value,
                                       accessibilityLabel: "\(mode.title), \(spoken)")
        }
        return MenuBarPatterns.Readout(id: .capture, title: "Capture", home: MenuBarPatterns.Kind.capture.home,
                                       visible: true, note: capture.note, rows: rows)
    }
}
