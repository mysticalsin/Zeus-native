import Foundation

/// Pure decisions behind the Mac tools: keyboard mappings, cleaner safety, leftovers and displays.
public struct HidKeyMapping: Equatable, Sendable {
    public var source: Int64
    public var destination: Int64

    public init(source: Int64, destination: Int64) {
        self.source = source
        self.destination = destination
    }

    /// Reads `hidutil property --get UserKeyMapping`, an old-style property list whose numbers read back
    /// as strings. Nil means the text could not be understood, which is never the same as "no mappings".
    public static func parse(_ output: Data) -> [HidKeyMapping]? {
        let text = String(decoding: output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        if text == "(null)" { return [] }
        guard !text.isEmpty,
              let list = (try? PropertyListSerialization.propertyList(from: output, options: [], format: nil)) as? [Any]
        else { return nil }
        var mappings: [HidKeyMapping] = []
        for item in list {
            guard let entry = item as? [String: Any],
                  let source = number(entry["HIDKeyboardModifierMappingSrc"]),
                  let destination = number(entry["HIDKeyboardModifierMappingDst"]) else { return nil }
            mappings.append(HidKeyMapping(source: source, destination: destination))
        }
        return mappings
    }

    private static func number(_ value: Any?) -> Int64? {
        if let number = value as? NSNumber { return number.int64Value }
        guard let text = value as? String else { return nil }
        if text.lowercased().hasPrefix("0x") { return Int64(text.dropFirst(2), radix: 16) }
        return Int64(text)
    }
}

public enum CleanerSafetyPolicy {
    /// Entries looked at in one folder before it is treated as too busy to judge.
    static let maximumEntries = 50_000

    /// Containers that no installed app claims. A container named by a UUID is judged by the bundle ID
    /// in its metadata, and is left out when that cannot be read.
    public static func orphans(
        _ candidates: [MaintenanceModels.CleanerCandidate],
        containerID: (String) -> String?,
        isInstalled: (String) -> Bool
    ) -> [MaintenanceModels.CleanerCandidate] {
        candidates.filter { candidate in
            guard candidate.category == .orphanContainer else { return true }
            var id = candidate.name
            if UUID(uuidString: id) != nil {
                guard let real = containerID(candidate.path) else { return false }
                id = real
            }
            // The app itself, or the app an extension ID (`com.vendor.app.share` or `app.zeus.share`) hangs from.
            var parts = id.split(separator: ".")
            while !parts.isEmpty {
                if isInstalled(parts.joined(separator: ".")) { return false }
                if parts.count <= 2 { break }
                parts.removeLast()
            }
            return true
        }
    }

    /// Orphaned containers can hold documents, so "Select All" never ticks them.
    public static func selectableByAll(_ candidates: [MaintenanceModels.CleanerCandidate]) -> Set<String> {
        Set(candidates.filter { $0.category != .orphanContainer }.map(\.path))
    }

    /// Keeps the folders in which nothing, at any depth, changed within `minAgeDays`.
    public static func untouched(
        _ candidates: [MaintenanceModels.CleanerCandidate], minAgeDays: Int, now: Date
    ) -> [MaintenanceModels.CleanerCandidate] {
        guard minAgeDays > 0 else { return candidates }
        let cutoff = now.addingTimeInterval(-Double(minAgeDays) * 86_400)
        return candidates.filter { !changed(since: cutoff, under: URL(fileURLWithPath: $0.path)) }
    }

    private static func changed(since cutoff: Date, under root: URL) -> Bool {
        let key: Set<URLResourceKey> = [.contentModificationDateKey]
        // Anything that cannot be read may have changed, so it counts as recent.
        guard let rootDate = (try? root.resourceValues(forKeys: key))?.contentModificationDate else { return true }
        if rootDate > cutoff { return true }
        var unreadable = false
        guard let walker = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: Array(key), options: [],
            errorHandler: { _, _ in
                unreadable = true
                return false
            }
        ) else { return true }
        var seen = 0
        for case let url as URL in walker {
            seen += 1
            if seen > maximumEntries { return true }
            guard let date = (try? url.resourceValues(forKeys: key))?.contentModificationDate else { return true }
            if date > cutoff { return true }
        }
        return unreadable
    }

    /// IDs longer than this app's that the file names could belong to, to look up one by one.
    public static func siblingCandidates(
        _ items: [MaintenanceModels.AppLeftoverItem], uninstalling bundleID: String
    ) -> [String] {
        let prefix = bundleID.lowercased() + "."
        var found = Set<String>()
        for item in items {
            let name = stem(item.name)
            // Group containers carry a team or "group." in front of the ID.
            guard let start = name.range(of: prefix) else { continue }
            var parts = name[start.lowerBound...].split(separator: ".")
            while parts.count > bundleID.split(separator: ".").count {
                found.insert(parts.joined(separator: "."))
                parts.removeLast()
            }
        }
        return found.sorted()
    }

    private static func stem(_ fileName: String) -> String {
        var name = fileName.lowercased()
        for suffix in [".plist", ".savedstate", ".binarycookies"] where name.hasSuffix(suffix) {
            name.removeLast(suffix.count)
        }
        return name
    }

    /// Drops files that belong to another installed app whose ID starts with this one's
    /// (`com.google.Chrome.canary` while uninstalling `com.google.Chrome`).
    public static func leftovers(
        _ items: [MaintenanceModels.AppLeftoverItem], uninstalling bundleID: String, otherInstalled: [String]
    ) -> [MaintenanceModels.AppLeftoverItem] {
        let prefix = bundleID.lowercased() + "."
        let siblings = otherInstalled.map { $0.lowercased() }.filter { $0.hasPrefix(prefix) }
        guard !siblings.isEmpty else { return items }
        return items.filter { item in
            let name = stem(item.name)
            return !siblings.contains {
                name == $0 || name.hasPrefix($0 + ".") || name.hasSuffix("." + $0) || name.contains("." + $0 + ".")
            }
        }
    }
}
public enum DisplayPickPolicy {
    /// Which of the services matching a monitor's maker and model belongs to the screen at `targetIndex`.
    public static func pick(matching: [Int], targetIndex: Int) -> Int? {
        matching.contains(targetIndex) ? targetIndex : matching.first
    }

    public static func stale(shaded: [UInt32], online: [UInt32]) -> [UInt32] {
        shaded.filter { !online.contains($0) }.sorted()
    }
}
