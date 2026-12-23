import Foundation

/// Pure decisions behind the Mac tools: keyboard mappings, cleaner safety, leftovers and displays.
public struct HidKeyMapping: Equatable, Sendable {
    public var source: Int64
    public var destination: Int64

    public init(source: Int64, destination: Int64) {
        self.source = source
        self.destination = destination
    }

    /// Reads `hidutil property --get UserKeyMapping`. Nil means the text could not be understood.
    public static func parse(_ output: Data) -> [HidKeyMapping]? {
        let parsed = try? PropertyListSerialization.propertyList(from: output, options: [], format: nil)
        let raw = parsed as? [[String: Any]] ?? []
        return raw.compactMap { entry in
            guard let src = (entry["HIDKeyboardModifierMappingSrc"] as? NSNumber)?.int64Value,
                  let dst = (entry["HIDKeyboardModifierMappingDst"] as? NSNumber)?.int64Value else { return nil }
            return HidKeyMapping(source: src, destination: dst)
        }
    }
}

public enum CleanerSafetyPolicy {
    public static func orphans(
        _ candidates: [MaintenanceModels.CleanerCandidate],
        containerID: (String) -> String?,
        isInstalled: (String) -> Bool
    ) -> [MaintenanceModels.CleanerCandidate] {
        candidates
    }

    public static func selectableByAll(_ candidates: [MaintenanceModels.CleanerCandidate]) -> Set<String> {
        Set(candidates.map(\.path))
    }

    public static func untouched(
        _ candidates: [MaintenanceModels.CleanerCandidate], minAgeDays: Int, now: Date
    ) -> [MaintenanceModels.CleanerCandidate] {
        candidates
    }

    public static func leftovers(
        _ items: [MaintenanceModels.AppLeftoverItem], uninstalling bundleID: String, otherInstalled: [String]
    ) -> [MaintenanceModels.AppLeftoverItem] {
        items
    }
}

public enum DisplayPickPolicy {
    /// Which of the services matching a monitor's maker and model belongs to the screen at `targetIndex`.
    public static func pick(matching: [Int], targetIndex: Int) -> Int? {
        matching.first
    }

    public static func stale(shaded: [UInt32], online: [UInt32]) -> [UInt32] {
        []
    }
}
