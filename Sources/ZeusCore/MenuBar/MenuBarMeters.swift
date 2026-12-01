import Foundation

/// Compact CPU, memory and battery for a Zeus menu-bar status item.
///
/// The Mac takes the samples. This file only decides which meters are on, the short title in the
/// menu bar, and the rows in the panel that opens under it. Each meter turns on and off on its own.
/// With every meter off, the item stays as the word Zeus so the panel can turn one back on.
public enum MenuBarMeter: String, CaseIterable, Identifiable, Sendable {
    case cpu
    case memory
    case battery

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .cpu: "CPU"
        case .memory: "Memory"
        case .battery: "Battery"
        }
    }

    /// Missing means the meter stays on. Present stores the owner's choice.
    public var storageKey: String {
        switch self {
        case .cpu: "meters.menuBar.cpu"
        case .memory: "meters.menuBar.memory"
        case .battery: "meters.menuBar.battery"
        }
    }
}

/// Which meters draw in the menu bar.
public struct MenuBarMeterSwitches: Equatable, Sendable {
    public var cpu: Bool
    public var memory: Bool
    public var battery: Bool

    public static let allOn = MenuBarMeterSwitches(cpu: true, memory: true, battery: true)
    public static let allOff = MenuBarMeterSwitches(cpu: false, memory: false, battery: false)

    public init(cpu: Bool, memory: Bool, battery: Bool) {
        self.cpu = cpu
        self.memory = memory
        self.battery = battery
    }

    /// A missing stored value leaves that meter off until turned on.
    public static func resolved(cpu: Bool?, memory: Bool?, battery: Bool?) -> MenuBarMeterSwitches {
        MenuBarMeterSwitches(cpu: cpu ?? false, memory: memory ?? false, battery: battery ?? false)
    }

    public func isOn(_ meter: MenuBarMeter) -> Bool {
        switch meter {
        case .cpu: cpu
        case .memory: memory
        case .battery: battery
        }
    }

    public func setting(_ meter: MenuBarMeter, on: Bool) -> MenuBarMeterSwitches {
        var next = self
        switch meter {
        case .cpu: next.cpu = on
        case .memory: next.memory = on
        case .battery: next.battery = on
        }
        return next
    }

    public var anyOn: Bool { cpu || memory || battery }
}

/// One glance at the machine. Nil means that reading is not available.
public struct MenuBarReading: Equatable, Sendable {
    /// Busy share of the whole machine, 0...100. Nil until two samples exist, or when the read failed.
    public var cpuPercent: Double?
    public var memoryUsedBytes: UInt64?
    public var memoryTotalBytes: UInt64?
    /// Internal battery, 0...100. Nil on a desktop, or when the read failed.
    public var batteryPercent: Int?
    public var batteryCharging: Bool
    /// True when the Mac is drawing from the battery.
    public var onBattery: Bool

    public init(cpuPercent: Double? = nil, memoryUsedBytes: UInt64? = nil, memoryTotalBytes: UInt64? = nil,
                batteryPercent: Int? = nil, batteryCharging: Bool = false, onBattery: Bool = false) {
        self.cpuPercent = cpuPercent
        self.memoryUsedBytes = memoryUsedBytes
        self.memoryTotalBytes = memoryTotalBytes
        self.batteryPercent = batteryPercent
        self.batteryCharging = batteryCharging
        self.onBattery = onBattery
    }
}

/// Cumulative CPU ticks from the host. The percent is the change between two reads.
public struct MenuBarCPUTicks: Equatable, Sendable {
    public var user: UInt64
    public var system: UInt64
    public var idle: UInt64
    public var nice: UInt64

    public init(user: UInt64, system: UInt64, idle: UInt64, nice: UInt64) {
        self.user = user
        self.system = system
        self.idle = idle
        self.nice = nice
    }

    public var busy: UInt64 {
        user &+ system &+ nice
    }

    public var total: UInt64 {
        busy &+ idle
    }

    /// Busy percent of one interval. Nil when the counters did not advance, or a counter moved backwards.
    public static func percent(from previous: MenuBarCPUTicks, to current: MenuBarCPUTicks) -> Double? {
        guard current.total >= previous.total, current.busy >= previous.busy else { return nil }
        let span = current.total - previous.total
        guard span > 0 else { return nil }
        let busy = current.busy - previous.busy
        let percent = Double(busy) / Double(span) * 100
        guard percent.isFinite else { return nil }
        return min(100, max(0, percent))
    }
}

/// Page counts the host reports for memory that is in use.
public struct MenuBarMemoryCounts: Equatable, Sendable {
    public var activePages: UInt64
    public var wiredPages: UInt64
    public var compressorPages: UInt64
    public var pageSize: UInt64

    public init(activePages: UInt64, wiredPages: UInt64, compressorPages: UInt64, pageSize: UInt64) {
        self.activePages = activePages
        self.wiredPages = wiredPages
        self.compressorPages = compressorPages
        self.pageSize = pageSize
    }

    /// Active, wired and compressor pages, in bytes. Nil when the page size is zero or the product overflows.
    public static func usedBytes(_ counts: MenuBarMemoryCounts) -> UInt64? {
        guard counts.pageSize > 0 else { return nil }
        let pages: UInt64
        if let sum = adding(counts.activePages, counts.wiredPages, counts.compressorPages) {
            pages = sum
        } else {
            return nil
        }
        let (bytes, overflow) = pages.multipliedReportingOverflow(by: counts.pageSize)
        guard !overflow else { return nil }
        return bytes
    }

    private static func adding(_ a: UInt64, _ b: UInt64, _ c: UInt64) -> UInt64? {
        let (first, overflow1) = a.addingReportingOverflow(b)
        guard !overflow1 else { return nil }
        let (sum, overflow2) = first.addingReportingOverflow(c)
        guard !overflow2 else { return nil }
        return sum
    }
}

/// Words for the status item and the panel under it.
public enum MenuBarMeters {
    /// How often a live Mac refreshes the item. Long enough for a glance, and off the display link.
    public static let refreshInterval: TimeInterval = 2
    public static let unavailableMark = "\u{2014}"
    public static let placeholderTitle = "Zeus"
    public static let titleSeparator = " \u{00B7} "

    public static func readout(reading: MenuBarReading, switches: MenuBarMeterSwitches) -> MenuBarReadout {
        MenuBarReadout.make(reading: reading, switches: switches)
    }

    /// Words for the menu `MenuBarReadout.make` already judged.
    /// Every meter off stays quiet, the same gate `make` uses before the Zeus word.
    /// No finite sample speaks Unread. Some samples speak Mixed. Every switched meter
    /// with a sample speaks Shown. The machine name is not an argument.
    public static func menuReadout(reading: MenuBarReading, switches: MenuBarMeterSwitches, note: String = "") -> String {
        MenuBarMenuReadout.title(reading: reading, switches: switches, note: note)
    }
}

public struct MenuBarReadout: Equatable, Sendable {
    public struct Row: Equatable, Sendable {
        public var meter: MenuBarMeter
        public var name: String
        public var value: String
        public var detail: String
        public var enabled: Bool
        public var accessibilityLabel: String

        public init(meter: MenuBarMeter, name: String, value: String, detail: String, enabled: Bool, accessibilityLabel: String) {
            self.meter = meter
            self.name = name
            self.value = value
            self.detail = detail
            self.enabled = enabled
            self.accessibilityLabel = accessibilityLabel
        }
    }

    /// Drawn in the status item.
    public var title: String
    /// Spoken for the status item. It names Zeus and only the meters that are on.
    public var accessibilityLabel: String
    /// True when every meter is off and the item shows the word Zeus.
    public var isPlaceholder: Bool
    public var rows: [Row]

    public init(title: String, accessibilityLabel: String, isPlaceholder: Bool, rows: [Row]) {
        self.title = title
        self.accessibilityLabel = accessibilityLabel
        self.isPlaceholder = isPlaceholder
        self.rows = rows
    }

    public static func make(reading: MenuBarReading, switches: MenuBarMeterSwitches) -> MenuBarReadout {
        let pieces = [
            cpuRow(reading, on: switches.cpu),
            memoryRow(reading, on: switches.memory),
            batteryRow(reading, on: switches.battery),
        ]
        let rows = pieces.map(\.row)
        let shown = pieces.filter(\.row.enabled)
        if shown.isEmpty {
            return MenuBarReadout(title: MenuBarMeters.placeholderTitle, accessibilityLabel: "Zeus meters",
                                  isPlaceholder: true, rows: rows)
        }
        let title = shown.map(\.titleSegment).joined(separator: MenuBarMeters.titleSeparator)
        let spoken = shown.map(\.spoken).joined(separator: ", ")
        return MenuBarReadout(title: title, accessibilityLabel: "Zeus meters, \(spoken)",
                              isPlaceholder: false, rows: rows)
    }

    // MARK: Rows

    private struct Piece {
        var row: Row
        var titleSegment: String
        var spoken: String
    }

    private static func cpuRow(_ reading: MenuBarReading, on: Bool) -> Piece {
        guard on else { return off(.cpu) }
        guard let whole = wholePercent(reading.cpuPercent) else {
            return unknown(.cpu, spoken: "CPU unavailable")
        }
        let text = "\(whole)%"
        return Piece(
            row: Row(meter: .cpu, name: "CPU", value: text, detail: "", enabled: true,
                     accessibilityLabel: "CPU, \(whole) percent"),
            titleSegment: text,
            spoken: "CPU \(whole) percent"
        )
    }

    private static func memoryRow(_ reading: MenuBarReading, on: Bool) -> Piece {
        guard on else { return off(.memory) }
        guard let used = reading.memoryUsedBytes, let label = memoryWords(used) else {
            return unknown(.memory, spoken: "memory unavailable")
        }
        let total = reading.memoryTotalBytes.flatMap(memoryWords)
        let detail = total.map { "of \($0.panel)" } ?? ""
        let spoken: String
        let access: String
        if let total {
            spoken = "memory \(label.spoken) of \(total.spoken)"
            access = "Memory, \(label.spoken) of \(total.spoken)"
        } else {
            spoken = "memory \(label.spoken)"
            access = "Memory, \(label.spoken)"
        }
        return Piece(
            row: Row(meter: .memory, name: "Memory", value: label.panel, detail: detail, enabled: true,
                     accessibilityLabel: access),
            titleSegment: label.compact,
            spoken: spoken
        )
    }

    private static func batteryRow(_ reading: MenuBarReading, on: Bool) -> Piece {
        guard on else { return off(.battery) }
        guard let whole = wholeBattery(reading.batteryPercent) else {
            return Piece(
                row: Row(meter: .battery, name: "Battery", value: "No battery", detail: "", enabled: true,
                         accessibilityLabel: "Battery, no battery"),
                titleSegment: MenuBarMeters.unavailableMark,
                spoken: "battery no battery"
            )
        }
        let value = "\(whole)%"
        let title = reading.batteryCharging ? "\(whole)%+" : value
        let detail: String
        let tail: String
        if reading.batteryCharging {
            detail = "Charging"
            tail = ", charging"
        } else if reading.onBattery {
            detail = "On battery"
            tail = ", on battery"
        } else {
            detail = "Plugged in"
            tail = ", plugged in"
        }
        return Piece(
            row: Row(meter: .battery, name: "Battery", value: value, detail: detail, enabled: true,
                     accessibilityLabel: "Battery, \(whole) percent\(tail)"),
            titleSegment: title,
            spoken: "battery \(whole) percent\(tail)"
        )
    }

    private static func off(_ meter: MenuBarMeter) -> Piece {
        Piece(
            row: Row(meter: meter, name: meter.name, value: "Off", detail: "", enabled: false,
                     accessibilityLabel: "\(meter.name), off"),
            titleSegment: "",
            spoken: ""
        )
    }

    private static func unknown(_ meter: MenuBarMeter, spoken: String) -> Piece {
        Piece(
            row: Row(meter: meter, name: meter.name, value: "Unavailable", detail: "", enabled: true,
                     accessibilityLabel: "\(meter.name), unavailable"),
            titleSegment: MenuBarMeters.unavailableMark,
            spoken: spoken
        )
    }

    // MARK: Numbers

    /// Whole percent as shown, nil when the sample is missing or not a number.
    static func wholePercent(_ percent: Double?) -> Int? {
        guard let percent, percent.isFinite else { return nil }
        return Int(min(100, max(0, percent)).rounded(.toNearestOrAwayFromZero))
    }

    static func wholeBattery(_ percent: Int?) -> Int? {
        guard let percent else { return nil }
        return min(100, max(0, percent))
    }

    private struct MemoryWords: Equatable {
        var compact: String
        var panel: String
        var spoken: String
    }

    /// Binary units. A whole unit drops the decimal. 1024 megabytes is shown as 1 gigabyte.
    private static func memoryWords(_ bytes: UInt64) -> MemoryWords? {
        let mebi = 1024.0 * 1024.0
        let gibi = mebi * 1024.0
        let asDouble = Double(bytes)
        guard asDouble.isFinite else { return nil }
        let roundedMebibytes = Int((asDouble / mebi).rounded(.toNearestOrAwayFromZero))
        if bytes >= UInt64(gibi) || roundedMebibytes >= 1024 {
            let tenths = Int((asDouble / gibi * 10).rounded(.toNearestOrAwayFromZero))
            let whole = tenths / 10
            let fraction = tenths % 10
            let number = fraction == 0 ? "\(whole)" : "\(whole).\(fraction)"
            let unit = whole == 1 && fraction == 0 ? "gigabyte" : "gigabytes"
            let compact = fraction == 0 ? "\(whole)G" : "\(whole).\(fraction)G"
            let panel = fraction == 0 ? "\(whole) GB" : "\(whole).\(fraction) GB"
            return MemoryWords(compact: compact, panel: panel, spoken: "\(number) \(unit)")
        }
        let unit = roundedMebibytes == 1 ? "megabyte" : "megabytes"
        return MemoryWords(compact: "\(roundedMebibytes)M", panel: "\(roundedMebibytes) MB",
                           spoken: "\(roundedMebibytes) \(unit)")
    }
}

/// Words for the menu the meters already judged.
///
/// Every meter off stays quiet, the same gate `MenuBarReadout.make` uses before it
/// draws the Zeus word and turns every row off. No finite sample speaks Unread.
/// Some of the switched meters speak Mixed. Every switched meter with a sample
/// speaks Shown. The machine name is not an argument. A note is trimmed to space,
/// tab, newline, carriage return, and U+00A0. U+200B, U+000B, and U+3000 stay.
public enum MenuBarMenuReadout {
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

    /// Empty when no meter is switched on. Otherwise the menu, then the trimmed note when it is not empty.
    public static func title(enabledCount: Int, readableCount: Int, note: String) -> String {
        guard enabledCount > 0 else { return "" }
        let head: String
        if readableCount <= 0 {
            head = "Unread"
        } else if readableCount < enabledCount {
            head = "Mixed"
        } else {
            head = "Shown"
        }
        let extra = trimmedNote(note)
        if extra.isEmpty { return head }
        return "\(head) \(extra)"
    }

    /// Counts from the same bounds the meter rows use. CPU uses `wholePercent`,
    /// memory uses a present byte count, and battery uses `wholeBattery`.
    public static func title(reading: MenuBarReading, switches: MenuBarMeterSwitches, note: String) -> String {
        var enabled = 0
        var readable = 0
        if switches.cpu {
            enabled += 1
            if MenuBarReadout.wholePercent(reading.cpuPercent) != nil { readable += 1 }
        }
        if switches.memory {
            enabled += 1
            if reading.memoryUsedBytes != nil { readable += 1 }
        }
        if switches.battery {
            enabled += 1
            if MenuBarReadout.wholeBattery(reading.batteryPercent) != nil { readable += 1 }
        }
        return title(enabledCount: enabled, readableCount: readable, note: note)
    }
}
