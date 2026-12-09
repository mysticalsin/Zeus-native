import AppKit
import Foundation
import Observation
import ZeusCore

/// Clean-room native Wallpaper Manager backed by `NSWorkspace.setDesktopImageURL`.
///
/// Supports a local image folder library, per-display or all-display application,
/// Fill/Fit/Center/Stretch scaling, timed rotation, and automatic Light/Dark wallpaper pairing.
/// Launches off (`wallpaper.enabled` defaults false); installs zero timers or observers while off.
@MainActor
@Observable
final class WallpaperController {
    static let shared = WallpaperController()

    private(set) var libraryPaths: [String] = []
    private(set) var currentPath: String?
    private(set) var lastStatus: String?

    @ObservationIgnored private var rotationTimer: Timer?
    @ObservationIgnored private var themeObserver: NSObjectProtocol?
    @ObservationIgnored private var scanGeneration: Int = 0

    var enabled: Bool {
        SettingsStore.shared.bool(WallpaperPolicy.enabledSettingID)
    }

    func sync() {
        guard !TopBarStyle.isSnapshot, !StartupPolicy.current.isQA, enabled else {
            stop()
            return
        }
        refreshLibrary()
        syncRotationTimer()
        syncAppearanceObserver()
    }

    func stop() {
        rotationTimer?.invalidate()
        rotationTimer = nil
        if let themeObserver {
            DistributedNotificationCenter.default().removeObserver(themeObserver)
            self.themeObserver = nil
        }
        scanGeneration &+= 1
    }

    private static func expandPath(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        return (trimmed as NSString).expandingTildeInPath
    }

    func refreshLibrary() {
        guard !TopBarStyle.isSnapshot, !StartupPolicy.current.isQA else { return }
        let folder = Self.expandPath(SettingsStore.shared.string(WallpaperPolicy.folderPathSettingID))
        guard !folder.isEmpty else {
            libraryPaths = []
            return
        }
        scanGeneration &+= 1
        let gen = scanGeneration
        Task { @MainActor [weak self] in
            let paths = await Task.detached(priority: .utility) { () -> [String] in
                let url = URL(fileURLWithPath: folder, isDirectory: true)
                let fm = FileManager.default
                guard let items = try? fm.contentsOfDirectory(
                    at: url,
                    includingPropertiesForKeys: [.isRegularFileKey],
                    options: [.skipsHiddenFiles]
                ) else { return [] }
                return items
                    .map(\.path)
                    .filter { WallpaperPolicy.isImageFile($0) }
                    .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            }.value
            guard let self, self.scanGeneration == gen else { return }
            self.libraryPaths = paths
        }
    }

    @discardableResult
    func nextWallpaper(step: Int = 1, topBar: TopBarModel? = nil) -> Bool {
        guard enabled else {
            lastStatus = "Enable Wallpaper Manager in Settings > Features."
            topBar?.show(.hint(lastStatus ?? ""))
            return false
        }
        let folder = Self.expandPath(SettingsStore.shared.string(WallpaperPolicy.folderPathSettingID))
        var candidates = libraryPaths
        if candidates.isEmpty, !folder.isEmpty {
            let url = URL(fileURLWithPath: folder, isDirectory: true)
            if let items = try? FileManager.default.contentsOfDirectory(
                at: url,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            ) {
                candidates = items.map(\.path).filter { WallpaperPolicy.isImageFile($0) }
                libraryPaths = candidates.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            }
        }
        guard let next = WallpaperPolicy.nextWallpaper(from: candidates, currentPath: currentPath, step: step) else {
            lastStatus = "Choose a wallpaper folder with PNG, JPG, or HEIC images first."
            topBar?.show(.hint(lastStatus ?? ""))
            return false
        }
        return apply(path: next, screenIndex: nil, topBar: topBar)
    }

    @discardableResult
    func apply(path: String, screenIndex: Int? = nil, topBar: TopBarModel? = nil) -> Bool {
        guard !TopBarStyle.isSnapshot, !StartupPolicy.current.isQA else { return false }
        let expanded = Self.expandPath(path)
        guard !expanded.isEmpty, WallpaperPolicy.isImageFile(expanded),
              FileManager.default.fileExists(atPath: expanded) else {
            lastStatus = "Wallpaper file not found."
            return false
        }
        let scaling = WallpaperPolicy.Scaling.parse(
            SettingsStore.shared.string(WallpaperPolicy.scalingSettingID)
        )
        let options = Self.workspaceOptions(for: scaling)
        let url = URL(fileURLWithPath: expanded)
        let screens: [NSScreen]
        if let idx = screenIndex, NSScreen.screens.indices.contains(idx) {
            screens = [NSScreen.screens[idx]]
        } else {
            screens = NSScreen.screens
        }
        guard !screens.isEmpty else { return false }
        var applied = 0
        for screen in screens {
            if (try? NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: options)) != nil {
                applied += 1
            }
        }
        guard applied > 0 else {
            lastStatus = "macOS declined wallpaper update."
            return false
        }
        currentPath = expanded
        let name = url.lastPathComponent
        lastStatus = "Applied \(name) (\(scaling.rawValue)) to \(applied) display\(applied == 1 ? "" : "s")."
        topBar?.show(.hint("Wallpaper: \(name)"))
        return true
    }

    func applyAppearancePairIfConfigured(topBar: TopBarModel? = nil) {
        guard enabled, !TopBarStyle.isSnapshot, !StartupPolicy.current.isQA else { return }
        let store = SettingsStore.shared
        let isDark = Self.systemIsDarkMode()
        guard let path = WallpaperPolicy.appearanceWallpaper(
            isDark: isDark,
            lightPath: store.string(WallpaperPolicy.lightImagePathSettingID),
            darkPath: store.string(WallpaperPolicy.darkImagePathSettingID)
        ) else { return }
        _ = apply(path: path, screenIndex: nil, topBar: topBar)
    }

    private func syncRotationTimer() {
        rotationTimer?.invalidate()
        rotationTimer = nil
        let interval = WallpaperPolicy.RotationInterval.parse(
            SettingsStore.shared.string(WallpaperPolicy.rotationSettingID)
        )
        guard let seconds = interval.seconds else { return }
        let timer = Timer(timeInterval: seconds, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                _ = self?.nextWallpaper(step: 1, topBar: nil)
            }
        }
        timer.tolerance = min(60, seconds * 0.1)
        RunLoop.main.add(timer, forMode: .common)
        rotationTimer = timer
    }

    private func syncAppearanceObserver() {
        let store = SettingsStore.shared
        let hasPair = !store.string(WallpaperPolicy.lightImagePathSettingID).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !store.string(WallpaperPolicy.darkImagePathSettingID).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if hasPair {
            let freshlyInstalled = themeObserver == nil
            if freshlyInstalled {
                themeObserver = DistributedNotificationCenter.default().addObserver(
                    forName: NSNotification.Name("AppleInterfaceThemeChangedNotification"),
                    object: nil,
                    queue: .main
                ) { [weak self] _ in
                    MainActor.assumeIsolated {
                        self?.applyAppearancePairIfConfigured()
                    }
                }
            }
            if freshlyInstalled && currentPath == nil {
                applyAppearancePairIfConfigured()
            }
        } else if let themeObserver {
            DistributedNotificationCenter.default().removeObserver(themeObserver)
            self.themeObserver = nil
        }
    }

    private static func systemIsDarkMode() -> Bool {
        let style = UserDefaults.standard.string(forKey: "AppleInterfaceStyle") ?? ""
        return style.caseInsensitiveCompare("Dark") == .orderedSame
    }

    private static func workspaceOptions(
        for scaling: WallpaperPolicy.Scaling
    ) -> [NSWorkspace.DesktopImageOptionKey: Any] {
        switch scaling {
        case .fill:
            return [
                .imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue,
                .allowClipping: true,
            ]
        case .fit:
            return [
                .imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue,
                .allowClipping: false,
                .fillColor: NSColor.black,
            ]
        case .center:
            return [
                .imageScaling: NSImageScaling.scaleNone.rawValue,
                .allowClipping: false,
                .fillColor: NSColor.black,
            ]
        case .stretch:
            return [
                .imageScaling: NSImageScaling.scaleAxesIndependently.rawValue,
                .allowClipping: true,
            ]
        }
    }
}
