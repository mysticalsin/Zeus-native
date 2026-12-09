import Foundation

/// Pure models and low-battery threshold filtering for connected USB, Thunderbolt,
/// Bluetooth HID accessories, and audio peripherals.
public enum ConnectedDevicesPolicy {
    public static let lowBatteryThresholdSettingID = "notch.accessoryLowBattery"
    public static let lowBatteryChoices: [String] = ["Off", "10%", "15%", "20%", "25%"]
    public static let defaultLowBatteryChoice = "15%"

    public enum Kind: String, CaseIterable, Equatable, Sendable, Codable {
        case bluetooth = "Bluetooth"
        case usb = "USB"
        case thunderbolt = "Thunderbolt"
        case audio = "Audio"

        public var symbol: String {
            switch self {
            case .bluetooth: "dot.radiowaves.left.and.right"
            case .usb: "cable.connector"
            case .thunderbolt: "bolt.horizontal"
            case .audio: "headphones"
            }
        }
    }

    public struct Device: Equatable, Sendable, Identifiable, Codable {
        public var id: String
        public var name: String
        public var kind: Kind
        public var vendor: String?
        public var batteryPercent: Int?
        public var details: String?

        public init(
            id: String,
            name: String,
            kind: Kind,
            vendor: String? = nil,
            batteryPercent: Int? = nil,
            details: String? = nil
        ) {
            self.id = id
            self.name = name
            self.kind = kind
            self.vendor = vendor
            self.batteryPercent = batteryPercent.map { min(100, max(0, $0)) }
            self.details = details
        }

        public func isLowBattery(threshold: Int) -> Bool {
            guard threshold > 0, let pct = batteryPercent else { return false }
            return pct <= threshold
        }
    }

    /// Parses a threshold label such as `"15%"` into an integer percentage, or `0` when `"Off"`.
    public static func parseThreshold(_ choice: String) -> Int {
        let trimmed = choice.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.lowercased() != "off" else { return 0 }
        let digits = trimmed.prefix(while: { $0.isNumber })
        guard let value = Int(digits), value > 0 else { return 15 }
        return min(50, max(5, value))
    }

    /// Returns devices currently at or below the low-battery threshold, sorted by lowest battery first.
    public static func lowBatteryDevices(in devices: [Device], threshold: Int) -> [Device] {
        guard threshold > 0 else { return [] }
        return devices
            .filter { $0.isLowBattery(threshold: threshold) }
            .sorted { ($0.batteryPercent ?? 100, $0.name.lowercased()) < ($1.batteryPercent ?? 100, $1.name.lowercased()) }
    }

    /// Sorts connected peripherals with battery-bearing Bluetooth devices first, then Thunderbolt/USB/Audio.
    public static func sorted(_ devices: [Device]) -> [Device] {
        let rank: (Kind) -> Int = { kind in
            switch kind {
            case .bluetooth: 0
            case .thunderbolt: 1
            case .usb: 2
            case .audio: 3
            }
        }
        return devices.sorted { lhs, rhs in
            let lHasBat = lhs.batteryPercent != nil ? 0 : 1
            let rHasBat = rhs.batteryPercent != nil ? 0 : 1
            if lHasBat != rHasBat { return lHasBat < rHasBat }
            let lr = rank(lhs.kind)
            let rr = rank(rhs.kind)
            if lr != rr { return lr < rr }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }
}
