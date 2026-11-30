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

    /// Spoken row titles. The sample is not an argument. A note is trimmed by `MachineGlanceReadout`.
    public func spoken(note: String = "") -> String {
        MachineGlanceReadout.title(rowTitles: rows.map(\.title), note: note)
    }
}

/// Spoken titles for the Machine tab.
///
/// An empty glance stays quiet. Titles are trimmed, then joined. A note is trimmed
/// to space, tab, newline, carriage return, and U+00A0. U+200B, U+000B, and U+3000 stay.
/// This type does not sample the machine.
public enum MachineGlanceReadout {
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

    /// Quiet when every title trims away. Otherwise the titles, then the trimmed note when it is not empty.
    public static func title(rowTitles: [String], note: String) -> String {
        let heads = rowTitles.map { trimmedNote($0) }.filter { !$0.isEmpty }
        guard !heads.isEmpty else { return "" }
        let head = heads.joined(separator: ", ")
        let extra = trimmedNote(note)
        if extra.isEmpty { return head }
        return "\(head) \(extra)"
    }
}
