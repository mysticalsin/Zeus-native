import Foundation

/// Drops tracking parameters from an http or https link.
///
/// A string that is not that kind of link is left alone (the result is nil). The fragment and
/// every other query item stay, in their original order.
public enum LinkClean {
    /// Names removed wherever they appear. A name that starts with `utm_` is removed too.
    public static let named: Set<String> = ["fbclid", "gclid", "mc_cid", "mc_eid", "igshid"]

    public static func cleaned(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var parts = URLComponents(string: trimmed),
              let scheme = parts.scheme?.lowercased(), scheme == "http" || scheme == "https",
              parts.host != nil else { return nil }
        let items = parts.queryItems ?? []
        let kept = items.filter { !isTracking($0.name) }
        if kept.count == items.count, !items.isEmpty { return trimmed }
        parts.queryItems = kept.isEmpty ? nil : kept
        return parts.string
    }

    private static func isTracking(_ name: String) -> Bool {
        let lower = name.lowercased()
        return lower.hasPrefix("utm_") || named.contains(lower)
    }
}
