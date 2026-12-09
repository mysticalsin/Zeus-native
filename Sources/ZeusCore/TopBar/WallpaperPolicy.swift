import Foundation

/// Pure wallpaper library, scaling, rotation, and light/dark appearance pairing policy.
///
/// Launches off (`wallpaper.enabled` defaults false, protected from settings import).
/// Machine-local folder and file paths are never imported from another Mac's settings file.
public enum WallpaperPolicy {
    public static let enabledSettingID = "wallpaper.enabled"
    public static let folderPathSettingID = "wallpaper.folderPath"
    public static let scalingSettingID = "wallpaper.scaling"
    public static let rotationSettingID = "wallpaper.rotationInterval"
    public static let lightImagePathSettingID = "wallpaper.lightImagePath"
    public static let darkImagePathSettingID = "wallpaper.darkImagePath"

    public static let supportedExtensions: Set<String> = [
        "png", "jpg", "jpeg", "heic", "heif", "webp", "tiff", "tif",
    ]

    public enum Scaling: String, CaseIterable, Equatable, Sendable {
        case fill = "Fill"
        case fit = "Fit"
        case center = "Center"
        case stretch = "Stretch"

        public static let choices: [String] = allCases.map(\.rawValue)

        public static func parse(_ choice: String) -> Self {
            Self(rawValue: choice) ?? .fill
        }
    }

    public enum RotationInterval: String, CaseIterable, Equatable, Sendable {
        case off = "Off"
        case fifteenMinutes = "15 min"
        case thirtyMinutes = "30 min"
        case oneHour = "1 hour"
        case sixHours = "6 hours"
        case daily = "Daily"

        public static let choices: [String] = allCases.map(\.rawValue)

        public static func parse(_ choice: String) -> Self {
            Self(rawValue: choice) ?? .off
        }

        public var seconds: TimeInterval? {
            switch self {
            case .off: nil
            case .fifteenMinutes: 900
            case .thirtyMinutes: 1_800
            case .oneHour: 3_600
            case .sixHours: 21_600
            case .daily: 86_400
            }
        }
    }

    /// True if a filename or path has a supported static image extension and is not hidden.
    public static func isImageFile(_ pathOrName: String) -> Bool {
        let name = (pathOrName as NSString).lastPathComponent
        guard !name.isEmpty, !name.hasPrefix(".") else { return false }
        let ext = (name as NSString).pathExtension.lowercased()
        return supportedExtensions.contains(ext)
    }

    /// Selects the next wallpaper path from a sorted list, cycling past `currentPath`.
    public static func nextWallpaper(
        from paths: [String],
        currentPath: String?,
        step: Int = 1
    ) -> String? {
        let valid = paths.filter { isImageFile($0) }.sorted {
            $0.localizedStandardCompare($1) == .orderedAscending
        }
        guard !valid.isEmpty else { return nil }
        guard let currentPath, let idx = valid.firstIndex(of: currentPath) else {
            return valid[0]
        }
        let delta = step == 0 ? 1 : step
        let nextIndex = ((idx + delta) % valid.count + valid.count) % valid.count
        return valid[nextIndex]
    }

    /// Returns the paired light or dark wallpaper path when configured, or `nil` if blank.
    public static func appearanceWallpaper(
        isDark: Bool,
        lightPath: String,
        darkPath: String
    ) -> String? {
        let candidate = (isDark ? darkPath : lightPath).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !candidate.isEmpty, isImageFile(candidate) else { return nil }
        return candidate
    }
}
