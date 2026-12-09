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
    public static let customCurvePointsSettingID = "fan.customCurvePoints"
    public static let perFanManualRPMSettingID = "fan.perFanManualRPM"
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
        case custom = "Custom"

        public var points: [(tempC: Double, fraction: Double)] {
            switch self {
            case .silent:
                [(55, 0.0), (72, 0.25), (84, 0.65), (92, 1.0)]
            case .balanced:
                [(45, 0.0), (65, 0.35), (80, 0.75), (90, 1.0)]
            case .performance:
                [(40, 0.15), (58, 0.50), (74, 0.85), (85, 1.0)]
            case .custom:
                [(45, 0.0), (65, 0.35), (80, 0.75), (90, 1.0)]
            }
        }
    }

    public struct CurvePoint: Equatable, Sendable {
        public var tempC: Double
        public var fraction: Double

        public init(tempC: Double, fraction: Double) {
            self.tempC = min(95, max(30, tempC.isFinite ? tempC : 60))
            self.fraction = min(1.0, max(0.0, fraction.isFinite ? fraction : 0.35))
        }
    }

    /// Parses `"45:0,65:35,80:75,90:100"` into sorted curve points (temperatures in C, percentages 0...100).
    public static func parseCustomCurve(_ raw: String) -> [CurvePoint] {
        var pts: [CurvePoint] = []
        for token in raw.split(separator: ",") {
            let pair = token.split(separator: ":")
            guard pair.count == 2,
                  let temp = Double(pair[0].trimmingCharacters(in: .whitespaces)),
                  let pct = Double(pair[1].trimmingCharacters(in: .whitespaces)) else { continue }
            let frac = pct > 1.0 ? (pct / 100.0) : pct
            pts.append(CurvePoint(tempC: temp, fraction: frac))
        }
        guard pts.count >= 2 else {
            return Preset.balanced.points.map { CurvePoint(tempC: $0.tempC, fraction: $0.fraction) }
        }
        return pts.sorted { $0.tempC < $1.tempC }
    }

    public static func serializeCustomCurve(_ points: [CurvePoint]) -> String {
        points
            .sorted { $0.tempC < $1.tempC }
            .map { "\(Int($0.tempC.rounded())):\(Int(($0.fraction * 100).rounded()))" }
            .joined(separator: ",")
    }

    /// Parses per-fan manual override strings formatted as `"0:3200,1:2800"`.
    public static func parsePerFanManual(_ raw: String) -> [Int: Int] {
        var map: [Int: Int] = [:]
        for token in raw.split(separator: ",") {
            let pair = token.split(separator: ":")
            guard pair.count == 2,
                  let idx = Int(pair[0].trimmingCharacters(in: .whitespaces)),
                  idx >= 0, idx < 8,
                  let rpm = Int(pair[1].trimmingCharacters(in: .whitespaces)),
                  rpm >= 500, rpm <= 10_000 else { continue }
            map[idx] = rpm
        }
        return map
    }

    public static func serializePerFanManual(_ overrides: [Int: Int]) -> String {
        overrides.keys.sorted().compactMap { idx in
            guard idx >= 0, idx < 8, let rpm = overrides[idx] else { return nil }
            return "\(idx):\(rpm)"
        }.joined(separator: ",")
    }

    /// Linearly interpolates a fan fraction (`0...1`) for a given temperature across sorted curve points.
    public static func interpolatedFraction(tempC: Double, points: [CurvePoint]) -> Double {
        guard tempC.isFinite, !points.isEmpty else { return 0 }
        let sorted = points.sorted { $0.tempC < $1.tempC }
        if tempC <= sorted[0].tempC { return sorted[0].fraction }
        if tempC >= sorted[sorted.count - 1].tempC { return sorted[sorted.count - 1].fraction }
        for i in 0..<(sorted.count - 1) {
            let a = sorted[i]
            let b = sorted[i + 1]
            if tempC >= a.tempC && tempC <= b.tempC {
                let span = b.tempC - a.tempC
                guard span > 0.001 else { return b.fraction }
                let t = (tempC - a.tempC) / span
                return min(1.0, max(0.0, a.fraction + (b.fraction - a.fraction) * t))
            }
        }
        return sorted[sorted.count - 1].fraction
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
