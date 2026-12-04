import Foundation

/// Pure auto-trigger policy for Keep Awake: selected apps, AC power, and external displays.
///
/// Every trigger launches off and never overrides a manual timed session. Thermal and low-battery
/// guards from `KeepAwakeRules` remain authoritative at all times.
public enum KeepAwakeTriggersPolicy {
    public static let onSelectedAppsSettingID = "keepAwake.onSelectedApps"
    public static let triggerAppsSettingID = "keepAwake.triggerApps"
    public static let onACPowerSettingID = "keepAwake.onACPower"
    public static let onExternalDisplaySettingID = "keepAwake.onExternalDisplay"

    public struct Config: Equatable, Sendable {
        public var onSelectedApps: Bool
        public var triggerAppsRaw: String
        public var onACPower: Bool
        public var onExternalDisplay: Bool

        public init(
            onSelectedApps: Bool = false,
            triggerAppsRaw: String = "",
            onACPower: Bool = false,
            onExternalDisplay: Bool = false
        ) {
            self.onSelectedApps = onSelectedApps
            self.triggerAppsRaw = triggerAppsRaw
            self.onACPower = onACPower
            self.onExternalDisplay = onExternalDisplay
        }

        public var anyEnabled: Bool {
            onSelectedApps || onACPower || onExternalDisplay
        }
    }

    public struct Environment: Equatable, Sendable {
        public var runningBundleIDs: Set<String>
        public var runningAppNames: Set<String>
        public var onACPower: Bool
        public var hasExternalDisplay: Bool
        public var batteryPercent: Int?
        public var thermalCritical: Bool

        public init(
            runningBundleIDs: Set<String> = [],
            runningAppNames: Set<String> = [],
            onACPower: Bool = false,
            hasExternalDisplay: Bool = false,
            batteryPercent: Int? = nil,
            thermalCritical: Bool = false
        ) {
            self.runningBundleIDs = runningBundleIDs
            self.runningAppNames = runningAppNames
            self.onACPower = onACPower
            self.hasExternalDisplay = hasExternalDisplay
            self.batteryPercent = batteryPercent
            self.thermalCritical = thermalCritical
        }
    }

    public enum TriggerReason: Equatable, Sendable {
        case appRunning(String)
        case acPower
        case externalDisplay

        public var summary: String {
            switch self {
            case .appRunning(let app): "Auto-awake while \(app) is running"
            case .acPower: "Auto-awake while on AC power"
            case .externalDisplay: "Auto-awake while an external display is connected"
            }
        }
    }

    /// Evaluates whether an opt-in automatic keep-awake rule should hold the Mac awake right now.
    /// Returns `nil` when thermal safety trips, battery is under `batteryFloor`, or no enabled trigger matches.
    public static func activeTrigger(
        config: Config,
        env: Environment,
        batteryFloor: Int,
        endWhenHot: Bool
    ) -> TriggerReason? {
        guard config.anyEnabled else { return nil }
        if endWhenHot && env.thermalCritical { return nil }
        if !env.onACPower, batteryFloor > 0, let pct = env.batteryPercent, pct < batteryFloor {
            return nil
        }
        if config.onSelectedApps {
            let wanted = parseAppList(config.triggerAppsRaw)
            if !wanted.isEmpty {
                for name in env.runningAppNames.sorted() {
                    if wanted.contains(name.lowercased()) {
                        return .appRunning(name)
                    }
                }
                for bundle in env.runningBundleIDs.sorted() {
                    if wanted.contains(bundle.lowercased()) {
                        return .appRunning(bundle)
                    }
                }
            }
        }
        if config.onACPower && env.onACPower {
            return .acPower
        }
        if config.onExternalDisplay && env.hasExternalDisplay {
            return .externalDisplay
        }
        return nil
    }

    public static func parseAppList(_ raw: String) -> Set<String> {
        Set(
            raw
                .split(whereSeparator: { $0 == "," || $0 == "\n" || $0 == ";" })
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
                .filter { !$0.isEmpty }
        )
    }
}
