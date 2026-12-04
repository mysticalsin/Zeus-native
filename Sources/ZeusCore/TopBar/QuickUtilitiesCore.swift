import Foundation

/// Pure policies for Quit All, Radial Menu geometry, and Cleaning Lock fail-safe state machine.
public enum QuitAllPolicy {
    public static let excludedAppsSettingID = "utilities.quitExcludedApps"

    /// Core macOS processes that are never quit by Quit All.
    public static let alwaysProtected: Set<String> = [
        "com.apple.finder",
        "com.apple.dock",
        "com.apple.SystemUIServer",
        "com.apple.WindowManager",
        "com.apple.controlcenter",
        "com.apple.notificationcenterui",
    ]

    public struct AppInfo: Equatable, Sendable {
        public var bundleID: String
        public var name: String
        public var isRegular: Bool

        public init(bundleID: String, name: String, isRegular: Bool = true) {
            self.bundleID = bundleID
            self.name = name
            self.isRegular = isRegular
        }
    }

    public static func parseExcluded(_ raw: String) -> Set<String> {
        Set(
            raw.split(whereSeparator: { $0 == "," || $0 == "\n" || $0 == ";" })
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        )
    }

    public static func targets(
        running: [AppInfo],
        ownBundleID: String,
        userExcluded: Set<String> = [],
        frontmostBundleID: String? = nil,
        excludeFrontmost: Bool = false
    ) -> [AppInfo] {
        var protected = alwaysProtected
        if !ownBundleID.isEmpty { protected.insert(ownBundleID) }
        if excludeFrontmost, let front = frontmostBundleID, !front.isEmpty {
            protected.insert(front)
        }
        protected.formUnion(userExcluded)
        return running.filter {
            $0.isRegular && !$0.bundleID.isEmpty
                && !protected.contains($0.bundleID)
                && !protected.contains($0.name)
        }
    }
}

/// Pure polar hit-testing for the opt-in radial quick-action menu.
public enum RadialMenuGeometry {
    public static let settingID = "utilities.radialMenu"
    public static let profileSettingID = "utilities.radialProfile"

    /// Returns the sector index (`0..<count`) for pointer offset `(dx, dy)` from the menu center
    /// (top = 0, clockwise), or `nil` when inside the cancel dead-zone or invalid.
    public static func sectorIndex(dx: Double, dy: Double, count: Int, deadZone: Double = 24) -> Int? {
        guard count > 0, dx.isFinite, dy.isFinite, deadZone >= 0 else { return nil }
        let dist = hypot(dx, dy)
        guard dist >= deadZone else { return nil }
        // In AppKit screen coordinates (+y is up), atan2(dx, dy) puts 0 rad at 12 o'clock and increases clockwise.
        var angle = atan2(dx, dy)
        if angle < 0 { angle += 2 * .pi }
        let slice = (2 * .pi) / Double(count)
        // Center sector 0 symmetrically around 12 o'clock.
        let shifted = (angle + slice / 2).truncatingRemainder(dividingBy: 2 * .pi)
        let index = Int(floor(shifted / slice))
        return max(0, min(count - 1, index))
    }
}

/// Cleaning Mode overlay presentation style.
public enum CleaningLockOverlayStyle: String, CaseIterable, Sendable {
    case opaqueBlack = "Opaque Black"
    case compactIndicator = "Compact Indicator"

    public static let settingID = "cleaning.overlayStyle"
    public static let choices: [String] = allCases.map(\.rawValue)

    public static func resolve(_ raw: String) -> Self {
        Self(rawValue: raw) ?? .opaqueBlack
    }
}

/// Pure fail-safe state machine for keyboard & trackpad Cleaning Lock.
///
/// Always provides a bounded hard timeout (default 120 s) plus a 2-second Escape hold to unlock.
public struct CleaningLockMachine: Equatable, Sendable {
    public static let defaultMaxDuration: TimeInterval = 120
    public static let escapeHoldSeconds: TimeInterval = 2.0

    public private(set) var isLocked = false
    public private(set) var lockedAt: Date?
    public private(set) var escapeHeldSince: Date?
    public var maxDuration: TimeInterval

    public init(maxDuration: TimeInterval = defaultMaxDuration) {
        self.maxDuration = max(10, maxDuration)
    }

    public mutating func lock(at now: Date) {
        isLocked = true
        lockedAt = now
        escapeHeldSince = nil
    }

    public mutating func unlock() {
        isLocked = false
        lockedAt = nil
        escapeHeldSince = nil
    }

    public mutating func escapeDown(at now: Date) {
        guard isLocked else { return }
        if escapeHeldSince == nil { escapeHeldSince = now }
    }

    public mutating func escapeUp() {
        escapeHeldSince = nil
    }

    /// Evaluates whether the lock should automatically release (Escape held >= 2 s or hard timeout reached).
    public mutating func tick(at now: Date) -> Bool {
        guard isLocked, let lockedAt else { return false }
        if now.timeIntervalSince(lockedAt) >= maxDuration {
            unlock()
            return true
        }
        if let held = escapeHeldSince, now.timeIntervalSince(held) >= Self.escapeHoldSeconds {
            unlock()
            return true
        }
        return false
    }

    public func remainingSeconds(at now: Date) -> Int {
        guard isLocked, let lockedAt else { return 0 }
        return max(0, Int(ceil(maxDuration - now.timeIntervalSince(lockedAt))))
    }

    public func escapeProgress(at now: Date) -> Double {
        guard isLocked, let held = escapeHeldSince else { return 0 }
        return min(1, max(0, now.timeIntervalSince(held) / Self.escapeHoldSeconds))
    }
}
