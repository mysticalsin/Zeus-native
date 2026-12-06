import Foundation

/// Pure policy, presets, and safety bounds for opt-in Mac fan control.
///
/// Fan control launches off (`fan.controlEnabled` default false) and never installs or invokes
/// a privileged helper until the person explicitly clicks Install. Any safety trip, sleep, or
/// app exit restores Apple's automatic hardware fan management.
public enum FanControlPolicy {
    public static let enabledSettingID = "fan.controlEnabled"
    public static let modeSettingID = "fan.mode"
    public static let presetSettingID = "fan.curvePreset"
    public static let manualRPMSettingID = "fan.manualRPM"
    public static let safetyCutoffSettingID = "fan.safetyCutoffC"

    public enum Mode: String, CaseIterable, Equatable, Sendable {
        case auto = "Auto (macOS)"
        case manual = "Manual RPM"
        case curve = "Temperature curve"

        public var ffiCode: Int32 {
            switch self {
            case .auto: 0
            case .manual: 1
            case .curve: 2
            }
        }
    }

    public enum Preset: String, CaseIterable, Equatable, Sendable {
        case silent = "Silent"
        case balanced = "Balanced"
        case performance = "Performance"

        public var points: [(tempC: Double, fraction: Double)] {
            switch self {
            case .silent:
                [(55, 0.0), (72, 0.25), (84, 0.65), (92, 1.0)]
            case .balanced:
                [(45, 0.0), (65, 0.35), (80, 0.75), (90, 1.0)]
            case .performance:
                [(40, 0.15), (58, 0.50), (74, 0.85), (85, 1.0)]
            }
        }
    }

    public struct FanReading: Equatable, Sendable, Identifiable {
        public var id: Int { index }
        public var index: Int
        public var label: String
        public var currentRPM: Int
        public var minRPM: Int
        public var maxRPM: Int
        public var isForced: Bool

        public init(index: Int, label: String, currentRPM: Int, minRPM: Int, maxRPM: Int, isForced: Bool = false) {
            self.index = index
            self.label = label
            self.currentRPM = currentRPM
            self.minRPM = minRPM
            self.maxRPM = maxRPM
            self.isForced = isForced
        }
    }

    public static let modeChoices: [String] = Mode.allCases.map(\.rawValue)
    public static let presetChoices: [String] = Preset.allCases.map(\.rawValue)
    public static let manualRPMChoices: [String] = ["1500", "2200", "3000", "3800", "4500", "5500"]
    public static let safetyCutoffChoices: [String] = ["88°C", "92°C", "95°C", "98°C"]

    public static func parseRPM(_ raw: String, fallback: Double = 3000) -> Double {
        let digits = raw.filter(\.isNumber)
        guard let value = Double(digits), value >= 500, value <= 10_000 else { return fallback }
        return value
    }

    public static func parseSafetyCutoffC(_ raw: String) -> Double {
        let digits = raw.filter(\.isNumber)
        guard let value = Double(digits), value >= 80, value <= 100 else { return 95 }
        return value
    }

    /// Strict command validator used before invoking the privileged helper.
    /// Allows ONLY `set-auto <fanIndex>` or `set-rpm <fanIndex> <clampedRPM>`.
    public static func validatedHelperArguments(
        fanIndex: Int,
        targetRPM: Int?,
        minRPM: Int,
        maxRPM: Int
    ) -> [String]? {
        guard fanIndex >= 0, fanIndex < 8 else { return nil }
        guard let targetRPM else {
            return automaticRestoreArguments(fanIndex: fanIndex)
        }
        let lo = max(0, minRPM)
        let hi = max(lo, maxRPM)
        guard hi > 0 else { return nil }
        let clamped = min(hi, max(lo, targetRPM))
        return ["set-rpm", String(fanIndex), String(clamped)]
    }

    /// Arguments that hand one fan back to macOS. Independent of the RPM range.
    public static func automaticRestoreArguments(fanIndex: Int) -> [String]? {
        guard fanIndex >= 0, fanIndex < 8 else { return nil }
        return ["set-auto", String(fanIndex)]
    }

    /// Proximity temperature at or above this value forces the helper onto automatic restore,
    /// even if the caller asked for an RPM. Matches the helper's own backstop.
    public static let helperHeatBackstopC: Double = 95

    /// SMC writes an automatic restore must attempt, in order.
    /// Clearing only the mode byte leaves a force bit set from an earlier manual engage.
    public static let automaticRestoreWrites: [String] = ["mode-auto", "clear-force-bit"]

    /// SMC writes a manual RPM must attempt before the target. The target is written only
    /// when at least one engage write lands.
    public static let manualEngageWrites: [String] = ["mode-manual", "set-force-bit", "target-rpm"]

    public enum HelperCommand: Equatable, Sendable {
        case setAuto
        case setRPM
    }

    /// A finite proximity reading at or above `helperHeatBackstopC` turns a requested RPM into automatic restore.
    /// A missing or non-finite reading does not invent a trip.
    public static func helperCommand(requestedRPM: Bool, proximityC: Double?) -> HelperCommand {
        if requestedRPM, let proximityC, proximityC.isFinite, proximityC >= helperHeatBackstopC {
            return .setAuto
        }
        return requestedRPM ? .setRPM : .setAuto
    }

    /// Automatic restore succeeds when either the mode byte or this fan's force bit is cleared.
    /// Both are attempted. A missing key is not success by itself.
    public static func releaseSucceeded(modeWriteOK: Bool, forceMaskWriteOK: Bool) -> Bool {
        modeWriteOK || forceMaskWriteOK
    }

    /// The target RPM may be written only after a mode byte or a force bit actually engages.
    public static func manualTargetMayBeWritten(modeWriteOK: Bool, forceMaskWriteOK: Bool) -> Bool {
        modeWriteOK || forceMaskWriteOK
    }

    /// A failed force-mask read must not be followed by a zero write. That write would clear every fan.
    public static func forceMaskWriteAllowed(readOK: Bool) -> Bool {
        readOK
    }
}
