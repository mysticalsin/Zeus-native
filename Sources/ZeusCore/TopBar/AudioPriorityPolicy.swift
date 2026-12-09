import Foundation

/// Pure priority-ordered audio output and input device selection policy.
///
/// Launches off by default (`audio.priorityEnabled`). When enabled and devices change,
/// Zeus selects the highest-priority currently connected output and input device.
public enum AudioPriorityPolicy {
    public static let enabledSettingID = "audio.priorityEnabled"
    public static let outputPrioritySettingID = "audio.outputPriority"
    public static let inputPrioritySettingID = "audio.inputPriority"
    public static let preferredInputSettingID = "audio.preferredInputUID"

    public struct Device: Equatable, Sendable, Identifiable {
        public var uid: String
        public var name: String
        public var objectID: UInt32?

        public var id: String { uid }

        public init(uid: String, name: String, objectID: UInt32? = nil) {
            self.uid = uid
            self.name = name
            self.objectID = objectID
        }
    }

    /// Parses a newline- or comma-separated priority list of device UIDs or display names.
    public static func parseOrder(_ raw: String) -> [String] {
        var seen: Set<String> = []
        var result: [String] = []
        for token in raw.split(whereSeparator: { $0 == "\n" || $0 == "," }) {
            let clean = token.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty else { continue }
            let key = clean.lowercased()
            guard seen.insert(key).inserted else { continue }
            result.append(clean)
        }
        return result
    }

    public static func serializeOrder(_ entries: [String]) -> String {
        entries
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }

    /// Returns the highest-priority connected device if it differs from `currentDefaultUID`, or `nil` when
    /// empty, no preferred device is connected, or the preferred device is already active.
    public static func targetDevice(
        connected: [Device],
        priorityOrder: [String],
        currentDefaultUID: String?
    ) -> Device? {
        guard !connected.isEmpty, !priorityOrder.isEmpty else { return nil }
        for entry in priorityOrder {
            let needle = entry.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !needle.isEmpty else { continue }
            if let exactUID = connected.first(where: { $0.uid.lowercased() == needle }) {
                return exactUID.uid == currentDefaultUID ? nil : exactUID
            }
            if let exactName = connected.first(where: { $0.name.lowercased() == needle }) {
                return exactName.uid == currentDefaultUID ? nil : exactName
            }
        }
        return nil
    }

    /// Moves an entry by `delta` (-1 up, +1 down) within the priority list safely.
    public static func moveEntry(in order: [String], from sourceIndex: Int, delta: Int) -> [String] {
        let destinationIndex = sourceIndex + delta
        guard order.indices.contains(sourceIndex),
              order.indices.contains(destinationIndex),
              sourceIndex != destinationIndex else {
            return order
        }
        var copy = order
        let item = copy.remove(at: sourceIndex)
        copy.insert(item, at: destinationIndex)
        return copy
    }

    /// Appends any connected devices not yet listed so users can reorder them in Settings.
    public static func mergedOrder(saved: [String], connected: [Device]) -> [String] {
        var result = saved
        var lowerExisting = Set(saved.map { $0.lowercased() })
        for device in connected {
            let uidLower = device.uid.lowercased()
            let nameLower = device.name.lowercased()
            if !lowerExisting.contains(uidLower) && !lowerExisting.contains(nameLower) {
                result.append(device.name)
                lowerExisting.insert(uidLower)
                lowerExisting.insert(nameLower)
            }
        }
        return result
    }
}
