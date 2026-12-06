import Foundation

/// Mixer, monitor, switcher and the shell that draws them on the one Zeus icon.
///
/// The caller supplies the desk, the meter reading and the app list. Nothing here
/// opens a device, samples the machine, captures a window, or adds a status item.
public enum MenuBarPatternKind: String, CaseIterable, Sendable {
    case mixer
    case monitor
    case switcher
    case shell
}

public struct MenuBarPatternRow: Equatable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var value: String
    public var enabled: Bool
    public var accessibilityLabel: String

    public init(id: String, title: String, value: String, enabled: Bool, accessibilityLabel: String) {
        self.id = id
        self.title = title
        self.value = value
        self.enabled = enabled
        self.accessibilityLabel = accessibilityLabel
    }
}

public struct MenuBarPatternFace: Equatable, Sendable {
    public var kind: MenuBarPatternKind
    public var title: String
    public var accessibilityLabel: String
    public var iconOnly: Bool
    public var rows: [MenuBarPatternRow]

    public init(kind: MenuBarPatternKind, title: String, accessibilityLabel: String, iconOnly: Bool, rows: [MenuBarPatternRow]) {
        self.kind = kind
        self.title = title
        self.accessibilityLabel = accessibilityLabel
        self.iconOnly = iconOnly
        self.rows = rows
    }

    public static func quiet(_ kind: MenuBarPatternKind) -> MenuBarPatternFace {
        MenuBarPatternFace(kind: kind, title: "", accessibilityLabel: "", iconOnly: true, rows: [])
    }
}

/// Per-app level and the microphone word, in the sound desk's words.
///
/// A level is shown when the desk already stored one. This pattern does not write it.
/// A mute is "Muted" only when the desk's word is muted. Zero gain is not that word.
public enum MenuBarMixerPattern {
    public static let appliesLevel = false
    public static let opensDevice = false
    /// Names on the icon. The rest are counted.
    public static let maxNamesInTitle = 2

    public static func face(_ state: SoundDesk.State) -> MenuBarPatternFace {
        var shown = state
        shown.lanes = state.lanes.filter { !state.hiding.contains($0.id) }
        let readout = SoundDeskReadout.make(shown)
        guard readout.visible else { return .quiet(.mixer) }
        let rows = readout.rows.map { row in
            MenuBarPatternRow(id: row.id, title: row.title, value: row.value, enabled: true,
                              accessibilityLabel: row.accessibilityLabel)
        }
        let title = iconTitle(micWord: state.micWord, rows: readout.rows)
        var spoken = rows.map(\.accessibilityLabel).joined(separator: ", ")
        if let warning = readout.warning {
            spoken += ", \(warning)"
        }
        return MenuBarPatternFace(kind: .mixer, title: title, accessibilityLabel: spoken,
                                  iconOnly: title.isEmpty, rows: rows)
    }

    private static func iconTitle(micWord: SoundDesk.MicWord, rows: [SoundDeskReadout.Row]) -> String {
        var parts: [String] = []
        switch micWord {
        case .muted: parts.append("Mic off")
        case .unconfirmed: parts.append("Not confirmed")
        case .live, .noSwitch, .unavailable, .waiting: break
        }
        let lanes = rows.filter { $0.id.hasPrefix("app:") }
        for row in lanes.prefix(maxNamesInTitle) {
            if row.value == "Muted" {
                parts.append("\(row.title) muted")
            } else if row.value == "100%" {
                parts.append(row.title)
            } else {
                parts.append("\(row.title) \(row.value)")
            }
        }
        var extra = lanes.count - min(lanes.count, maxNamesInTitle)
        if let more = rows.first(where: { $0.id == "more" }) {
            extra += Int(more.value.dropFirst()) ?? 0
        }
        if extra > 0 { parts.append("+\(extra)") }
        return parts.joined(separator: MenuBarShellPattern.titleSeparator)
    }
}

/// CPU, memory and battery, in the menu-bar meter's words.
///
/// A missing sample stays unavailable. There is no graph, GPU, fan or network row.
public enum MenuBarMonitorPattern {
    public static let meterIDs = ["cpu", "memory", "battery"]
    public static let drawsGraph = false

    public static func face(reading: MenuBarReading, switches: MenuBarMeterSwitches) -> MenuBarPatternFace {
        let readout = MenuBarReadout.make(reading: reading, switches: switches)
        let rows = readout.rows.map { row in
            MenuBarPatternRow(id: row.meter.rawValue, title: row.name, value: row.value, enabled: row.enabled,
                              accessibilityLabel: row.accessibilityLabel)
        }
        let title = readout.isPlaceholder ? "" : readout.title
        let prefix = "Zeus meters, "
        let spoken = readout.accessibilityLabel.hasPrefix(prefix)
            ? String(readout.accessibilityLabel.dropFirst(prefix.count))
            : ""
        return MenuBarPatternFace(kind: .monitor, title: title, accessibilityLabel: title.isEmpty ? "" : spoken,
                                  iconOnly: title.isEmpty, rows: rows)
    }
}

/// Front app on the icon, and the visible apps behind it.
///
/// A hidden app is not a row. This pattern does not capture a window or draw a preview.
public enum MenuBarSwitcherPattern {
    public static let capturesWindows = false
    public static let showsPreviews = false

    public static func face(apps: [MenuBarAppRecord], enabled: Bool) -> MenuBarPatternFace {
        let readout = MenuBarAppSwitcherReadout.make(apps: apps, enabled: enabled)
        let rows = readout.rows.map { row in
            MenuBarPatternRow(id: row.id, title: row.title, value: row.front ? "Front" : "",
                              enabled: row.enabled, accessibilityLabel: row.accessibilityLabel)
        }
        let prefix = "\(MenuBarAppSwitcher.iconLabel), "
        let spoken = readout.accessibilityLabel.hasPrefix(prefix)
            ? String(readout.accessibilityLabel.dropFirst(prefix.count))
            : ""
        return MenuBarPatternFace(kind: .switcher, title: readout.title, accessibilityLabel: spoken,
                                  iconOnly: readout.iconOnly, rows: rows)
    }
}

/// The one Zeus status item. Mixer, monitor and switcher are segments on it.
///
/// A second icon is refused. A QA startup keeps the bare icon. A digest row is not drawn.
public enum MenuBarShellPattern {
    public static let iconLabel = "ZEUS"
    public static let titleSeparator = " \u{00B7} "
    public static let usesExistingStatusItem = true
    public static let admitsSecondIcon = false
    public static let includesSoftDigests = false
    public static let separateProgram = false

    public enum Click: Equatable, Sendable {
        case left
        case right
    }

    public enum ClickEffect: Equatable, Sendable {
        case openZeusPanel
        case showMenu
    }

    public enum IconRequest: Equatable, Sendable {
        case existing
        case second
    }

    /// Left click stays the Zeus panel. Right click is the menu.
    public static func effect(of click: Click) -> ClickEffect {
        switch click {
        case .left: return .openZeusPanel
        case .right: return .showMenu
        }
    }

    public static func accepts(_ request: IconRequest) -> Bool {
        request == .existing
    }

    public static func admits(_ kind: MenuBarPatternKind, in policy: StartupPolicy) -> Bool {
        switch kind {
        case .shell: return policy.allows(.statusItem)
        case .mixer: return policy.allows(.menuBarSound)
        case .monitor: return policy.allows(.menuBarMeters)
        case .switcher: return policy.allows(.menuBarAppSwitcher)
        }
    }

    /// Rows that must not appear, even when a caller supplies them.
    static let refusedRowIDs: Set<String> = ["digest", "soft-digest", "zeus-desk"]

    public static func compose(mixer: MenuBarPatternFace, monitor: MenuBarPatternFace,
                               switcher: MenuBarPatternFace, policy: StartupPolicy) -> MenuBarPatternFace {
        guard admits(.shell, in: policy) else { return .quiet(.shell) }
        let slots: [(MenuBarPatternKind, MenuBarPatternFace)] = [
            (.mixer, mixer), (.monitor, monitor), (.switcher, switcher),
        ]
        let faces = slots.compactMap { kind, face in admits(kind, in: policy) ? face : nil }
        let title = faces.map(\.title).filter { !$0.isEmpty }.joined(separator: titleSeparator)
        let spoken = faces.filter { !$0.iconOnly }.map(\.accessibilityLabel).filter { !$0.isEmpty }
        let rows = faces.flatMap(\.rows).filter { !refusedRowIDs.contains($0.id) }
        return MenuBarPatternFace(kind: .shell, title: title,
                                  accessibilityLabel: ([iconLabel] + spoken).joined(separator: ", "),
                                  iconOnly: title.isEmpty, rows: rows)
    }
}
