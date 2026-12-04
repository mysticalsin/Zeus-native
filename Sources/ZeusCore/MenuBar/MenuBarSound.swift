import Foundation

/// Microphone mute and the apps that are playing, drawn on the existing Zeus status item.
///
/// The Mac reads three public facts: the default input's mute switch, the default output's
/// volume and mute, and which apps are producing sound. This file only turns those facts
/// into the short title beside the Zeus icon and the rows behind it. It does not read
/// audio samples. A per-app level is shown only when one is supplied. No level is invented.
public enum MenuBarSoundLane: String, CaseIterable, Identifiable, Sendable {
    case microphone
    case apps

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .microphone: "Microphone"
        case .apps: "Apps"
        }
    }

    /// Missing means the lane stays on. Present stores the owner's choice.
    public var storageKey: String {
        switch self {
        case .microphone: "sound.menuBar.microphone"
        case .apps: "sound.menuBar.apps"
        }
    }
}

/// Which sound facts may appear on the Zeus icon.
public struct MenuBarSoundSwitches: Equatable, Sendable {
    public var microphone: Bool
    public var apps: Bool

    public static let allOn = MenuBarSoundSwitches(microphone: true, apps: true)
    public static let allOff = MenuBarSoundSwitches(microphone: false, apps: false)

    public init(microphone: Bool, apps: Bool) {
        self.microphone = microphone
        self.apps = apps
    }

    /// A missing stored value leaves that lane off until turned on.
    public static func resolved(microphone: Bool?, apps: Bool?) -> MenuBarSoundSwitches {
        MenuBarSoundSwitches(microphone: microphone ?? false, apps: apps ?? false)
    }

    public var anyOn: Bool { microphone || apps }

    public func isOn(_ lane: MenuBarSoundLane) -> Bool {
        switch lane {
        case .microphone: microphone
        case .apps: apps
        }
    }

    public func setting(_ lane: MenuBarSoundLane, on: Bool) -> MenuBarSoundSwitches {
        var next = self
        switch lane {
        case .microphone: next.microphone = on
        case .apps: next.apps = on
        }
        return next
    }
}

/// The default input's mute switch, as read. Live and "no switch" are not muted.
public enum MenuBarMicReading: Equatable, Sendable {
    case muted
    case live
    case noSwitch
    case unreadable
}

/// One app that may be producing sound. `level` is 0...1 when the Mac measured one, and nil when it did not.
public struct MenuBarSoundApp: Equatable, Sendable {
    public var id: String
    public var name: String
    public var playing: Bool
    public var level: Double?

    public init(id: String, name: String, playing: Bool, level: Double? = nil) {
        self.id = id
        self.name = name
        self.playing = playing
        self.level = level
    }
}

/// One glance at sound. The Mac fills it. Nil output means the volume could not be read.
public struct MenuBarSoundSample: Equatable, Sendable {
    public var microphone: MenuBarMicReading
    /// Default output volume, 0...1. Nil when it could not be read.
    public var outputUnit: Double?
    public var outputMuted: Bool
    public var apps: [MenuBarSoundApp]

    public init(microphone: MenuBarMicReading, outputUnit: Double? = nil, outputMuted: Bool = false, apps: [MenuBarSoundApp] = []) {
        self.microphone = microphone
        self.outputUnit = outputUnit
        self.outputMuted = outputMuted
        self.apps = apps
    }
}

/// Words for the Zeus status item. The icon stays. An empty title leaves the item as the icon alone.
public enum MenuBarSound {
    /// How often a live Mac refreshes the item. Long enough for a glance, and off the display link.
    public static let refreshInterval: TimeInterval = 2
    public static let titleSeparator = " \u{00B7} "
    /// Names on the icon. The rest are counted.
    public static let maxAppsInTitle = 2
    public static let iconLabel = "ZEUS"

    public static func readout(sample: MenuBarSoundSample, switches: MenuBarSoundSwitches, hiding: Set<String> = []) -> MenuBarSoundReadout {
        MenuBarSoundReadout.make(sample: sample, switches: switches, hiding: hiding)
    }
}

/// The title beside the Zeus icon, and the rows a menu can list.
public struct MenuBarSoundReadout: Equatable, Sendable {
    public struct Row: Equatable, Sendable, Identifiable {
        public var id: String
        public var name: String
        public var value: String
        public var enabled: Bool
        public var accessibilityLabel: String

        public init(id: String, name: String, value: String, enabled: Bool, accessibilityLabel: String) {
            self.id = id
            self.name = name
            self.value = value
            self.enabled = enabled
            self.accessibilityLabel = accessibilityLabel
        }
    }

    /// Drawn beside the Zeus icon. Empty leaves the icon on its own.
    public var title: String
    /// Spoken for the status item. It starts with ZEUS.
    public var accessibilityLabel: String
    /// True when the title is empty and the icon is unchanged.
    public var iconOnly: Bool
    public var rows: [Row]

    public init(title: String, accessibilityLabel: String, iconOnly: Bool, rows: [Row]) {
        self.title = title
        self.accessibilityLabel = accessibilityLabel
        self.iconOnly = iconOnly
        self.rows = rows
    }

    public static func make(sample: MenuBarSoundSample, switches: MenuBarSoundSwitches, hiding: Set<String> = []) -> MenuBarSoundReadout {
        let apps = Self.listed(sample.apps, hiding: hiding)
        var segments: [String] = []
        var spoken: [String] = []
        if switches.microphone, sample.microphone == .muted {
            segments.append("Mic off")
            spoken.append("microphone muted")
        }
        if switches.apps {
            let shown = Array(apps.prefix(MenuBarSound.maxAppsInTitle))
            let shareLevels = !sample.outputMuted && shown.contains { $0.level != nil }
            if sample.outputMuted {
                segments.append("Muted")
                spoken.append("output muted")
            } else if !shareLevels, !apps.isEmpty, let percent = Self.percent(of: sample.outputUnit) {
                segments.append("\(percent)%")
                spoken.append("output \(percent) percent")
            }
            for app in shown {
                if shareLevels, let level = app.level, let percent = Self.percent(of: level) {
                    segments.append("\(app.shortName) \(percent)%")
                    spoken.append("\(app.name) \(percent) percent")
                } else {
                    segments.append(app.shortName)
                    spoken.append("\(app.name) playing")
                }
            }
            let extra = apps.count - shown.count
            if extra > 0 {
                segments.append("+\(extra)")
                spoken.append(extra == 1 ? "and 1 more" : "and \(extra) more")
            }
        }
        let title = segments.joined(separator: MenuBarSound.titleSeparator)
        let accessibility = spoken.isEmpty ? MenuBarSound.iconLabel : "\(MenuBarSound.iconLabel), \(spoken.joined(separator: ", "))"
        return MenuBarSoundReadout(
            title: title,
            accessibilityLabel: accessibility,
            iconOnly: title.isEmpty,
            rows: rows(sample: sample, switches: switches, apps: apps)
        )
    }

    // MARK: Rows

    private static func rows(sample: MenuBarSoundSample, switches: MenuBarSoundSwitches, apps: [Prepared]) -> [Row] {
        var rows = [microphoneRow(sample.microphone, on: switches.microphone)]
        if switches.apps {
            rows.append(outputRow(sample))
            if apps.isEmpty {
                rows.append(Row(id: "apps", name: "Apps", value: "None", enabled: true, accessibilityLabel: "No app is playing"))
            } else {
                rows.append(contentsOf: apps.map(appRow))
            }
        } else {
            rows.append(Row(id: "output", name: "Output", value: "Off", enabled: false, accessibilityLabel: "Output, off"))
            rows.append(Row(id: "apps", name: "Apps", value: "Off", enabled: false, accessibilityLabel: "Apps, off"))
        }
        return rows
    }

    private static func microphoneRow(_ reading: MenuBarMicReading, on: Bool) -> Row {
        guard on else {
            return Row(id: "microphone", name: "Microphone", value: "Off", enabled: false, accessibilityLabel: "Microphone, off")
        }
        let value: String
        let spoken: String
        switch reading {
        case .muted:
            value = "Muted"
            spoken = "muted"
        case .live:
            value = "Live"
            spoken = "live"
        case .noSwitch:
            value = "No mute switch"
            spoken = "no mute switch"
        case .unreadable:
            value = "Unavailable"
            spoken = "unavailable"
        }
        return Row(id: "microphone", name: "Microphone", value: value, enabled: true, accessibilityLabel: "Microphone, \(spoken)")
    }

    private static func outputRow(_ sample: MenuBarSoundSample) -> Row {
        if sample.outputMuted {
            return Row(id: "output", name: "Output", value: "Muted", enabled: true, accessibilityLabel: "Output, muted")
        }
        guard let percent = percent(of: sample.outputUnit) else {
            return Row(id: "output", name: "Output", value: "Unavailable", enabled: true, accessibilityLabel: "Output, unavailable")
        }
        return Row(id: "output", name: "Output", value: "\(percent)%", enabled: true, accessibilityLabel: "Output, \(percent) percent")
    }

    private static func appRow(_ app: Prepared) -> Row {
        if let level = app.level, let percent = percent(of: level) {
            return Row(id: "app:\(app.id)", name: app.name, value: "\(percent)%", enabled: true,
                       accessibilityLabel: "\(app.name), \(percent) percent")
        }
        return Row(id: "app:\(app.id)", name: app.name, value: "Playing", enabled: true,
                   accessibilityLabel: "\(app.name), playing")
    }

    // MARK: Apps

    private struct Prepared: Equatable {
        var id: String
        var name: String
        var shortName: String
        var level: Double?
    }

    /// Playing apps, Zeus itself removed, one row per id. A later reading with a level replaces one without.
    private static func listed(_ apps: [MenuBarSoundApp], hiding: Set<String>) -> [Prepared] {
        var byID: [String: Prepared] = [:]
        var order: [String] = []
        for app in apps {
            let id = app.id.trimmingCharacters(in: .whitespacesAndNewlines)
            guard app.playing, !id.isEmpty, !hiding.contains(id) else { continue }
            let name = fullName(app.name)
            let next = Prepared(id: id, name: name, shortName: shortName(name), level: unit(app.level))
            if let existing = byID[id] {
                if existing.level == nil, next.level != nil { byID[id] = next }
                continue
            }
            byID[id] = next
            order.append(id)
        }
        return order.compactMap { byID[$0] }.sorted { lhs, rhs in
            let left = lhs.level ?? -1
            let right = rhs.level ?? -1
            if left != right { return left > right }
            let order = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
            if order != .orderedSame { return order == .orderedAscending }
            return lhs.id < rhs.id
        }
    }

    /// Whole percent of a 0...1 value. Nil when the value is missing or not a number. Outside 0...1 is clamped.
    static func percent(of unit: Double?) -> Int? {
        guard let unit, unit.isFinite else { return nil }
        let clamped = min(1, max(0, unit))
        return Int((clamped * 100).rounded(.toNearestOrAwayFromZero))
    }

    private static func unit(_ value: Double?) -> Double? {
        guard let value, value.isFinite else { return nil }
        return min(1, max(0, value))
    }

    private static func fullName(_ raw: String) -> String {
        let name = cleaned(raw)
        guard name.count > 80 else { return name }
        return String(name.prefix(79)) + "\u{2026}"
    }

    private static func shortName(_ name: String) -> String {
        guard name.count > 12 else { return name }
        return String(name.prefix(11)) + "\u{2026}"
    }

    private static func cleaned(_ raw: String) -> String {
        let scalars = raw.unicodeScalars.compactMap { scalar -> Unicode.Scalar? in
            if CharacterSet.whitespacesAndNewlines.contains(scalar) { return Unicode.Scalar(0x20) }
            if CharacterSet.controlCharacters.contains(scalar) { return nil }
            return scalar
        }
        let words = String(String.UnicodeScalarView(scalars)).split(whereSeparator: { $0.isWhitespace }).map(String.init)
        let joined = words.joined(separator: " ")
        return joined.isEmpty ? "App" : joined
    }
}
