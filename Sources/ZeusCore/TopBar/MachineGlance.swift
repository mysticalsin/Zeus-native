import Foundation

/// CPU, memory and battery for a notch tab beside Usage.
///
/// The words are the menu-bar meter's words. This glance does not add a graph, a GPU, a fan,
/// a temperature or a network figure. The Mac fills `MenuBarReading`. Nothing here samples the machine.
public struct MachineGlance: Equatable, Sendable {
    public struct Row: Equatable, Sendable, Identifiable {
        public var id: String
        public var title: String
        public var value: String
        public var detail: String
        public var accessibilityLabel: String

        public init(id: String, title: String, value: String, detail: String, accessibilityLabel: String) {
            self.id = id
            self.title = title
            self.value = value
            self.detail = detail
            self.accessibilityLabel = accessibilityLabel
        }
    }

    public static let title = "Machine"

    public var title: String
    public var rows: [Row]

    public init(title: String, rows: [Row]) {
        self.title = title
        self.rows = rows
    }

    public static func make(_ reading: MenuBarReading) -> MachineGlance {
        let readout = MenuBarReadout.make(reading: reading, switches: .allOn)
        let rows = readout.rows.map { row in
            Row(id: row.meter.rawValue, title: row.name, value: row.value, detail: row.detail,
                accessibilityLabel: row.accessibilityLabel)
        }
        return MachineGlance(title: title, rows: rows)
    }
}
