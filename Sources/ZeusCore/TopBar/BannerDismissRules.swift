import Foundation

/// URL helper for macOS Notification Settings panes.
public enum NotificationSettingsURL {
    public static func url(for bundleID: String) -> URL? {
        BannerDismissRulesBox.url(for: bundleID)
    }
}

/// Decision rules for auto-dismissing system notification banners.
/// Gated strictly by:
/// 1. Auto-dismiss preference being ON.
/// 2. Accessibility trust being granted.
/// 3. The target app being ticked by the user.
/// 4. Zeus having already mirrored and displayed the notification.
public struct BannerDismissDecision: Equatable, Sendable {
    public static func shouldDismiss(
        app: String,
        autoDismissEnabled: Bool,
        accessibilityTrusted: Bool,
        tickedApps: Set<String>,
        mirroredIDs: Set<Int64>,
        notificationID: Int64?
    ) -> Bool {
        BannerDismissRulesBox.shouldDismiss(
            app: app,
            autoDismissEnabled: autoDismissEnabled,
            accessibilityTrusted: accessibilityTrusted,
            tickedApps: tickedApps,
            mirroredIDs: mirroredIDs,
            notificationID: notificationID)
    }

    public static func parseTickedApps(_ raw: String) -> Set<String> {
        BannerDismissRulesBox.parseTickedApps(raw)
    }

    public static func formatTickedApps(_ apps: Set<String>) -> String {
        BannerDismissRulesBox.formatTickedApps(apps)
    }
}

/// Fail-closed matcher connecting AX text fragments from a macOS Notification Center banner window
/// to a recently mirrored notification from a user-ticked app.
/// Never guesses: returns nil when the app or content cannot be verified against a recent mirrored record.
public enum BannerDismissMatcher {
    public struct MirroredCandidate: Equatable, Sendable {
        public var id: Int64
        public var app: String
        public var appDisplayName: String
        public var title: String
        public var subtitle: String?
        public var body: String
        public var date: Date

        public init(
            id: Int64,
            app: String,
            appDisplayName: String,
            title: String,
            subtitle: String?,
            body: String,
            date: Date
        ) {
            self.id = id
            self.app = app
            self.appDisplayName = appDisplayName
            self.title = title
            self.subtitle = subtitle
            self.body = body
            self.date = date
        }
    }

    public static func match(
        fragments: [String],
        candidates: [MirroredCandidate],
        tickedApps: Set<String>,
        now: Date,
        maxAge: TimeInterval = 60
    ) -> MirroredCandidate? {
        let normalizedFragments = fragments
            .map { normalize($0) }
            .filter { $0.count >= 2 }
        guard !normalizedFragments.isEmpty, !tickedApps.isEmpty else { return nil }
        let tickedLower = Set(tickedApps.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() })

        let eligible = candidates
            .filter { candidate in
                let age = now.timeIntervalSince(candidate.date)
                guard age >= -5, age <= maxAge else { return false }
                return tickedLower.contains(candidate.app.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
            }
            .sorted { $0.date > $1.date }

        for candidate in eligible {
            guard matchesApp(candidate, in: normalizedFragments) else { continue }
            guard matchesContent(candidate, in: normalizedFragments) else { continue }
            return candidate
        }
        return nil
    }

    private static func matchesApp(_ candidate: MirroredCandidate, in fragments: [String]) -> Bool {
        let names = [
            normalize(candidate.appDisplayName),
            normalize(NotificationMirror.shortName(candidate.app)),
            normalize(candidate.app),
        ].filter { $0.count >= 2 }
        guard !names.isEmpty else { return false }
        return fragments.contains { fragment in
            names.contains { name in fragment == name || fragment.contains(name) }
        }
    }

    private static func matchesContent(_ candidate: MirroredCandidate, in fragments: [String]) -> Bool {
        let title = normalize(candidate.title)
        let subtitle = normalize(candidate.subtitle ?? "")
        let body = normalize(candidate.body)
        let contentNeedles = [title, subtitle, body].filter { $0.count >= 2 }
        if contentNeedles.isEmpty {
            let exactNames = Set([
                normalize(candidate.appDisplayName),
                normalize(NotificationMirror.shortName(candidate.app)),
            ].filter { $0.count >= 2 })
            return fragments.contains { exactNames.contains($0) }
        }
        return fragments.contains { fragment in
            contentNeedles.contains { needle in
                if needle.count < 6 {
                    if fragment == needle { return true }
                    return fragment.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).contains(where: { $0 == needle })
                }
                if fragment.contains(needle) || (fragment.count >= 12 && needle.contains(fragment)) {
                    return true
                }
                if needle.count >= 16 {
                    let prefix = String(needle.prefix(16))
                    return fragment.contains(prefix)
                }
                return false
            }
        }
    }

    private static func normalize(_ value: String) -> String {
        value
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
    }
}

