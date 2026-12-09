import SwiftUI
import ZeusCore

/// Opt-in Canopy controls for earbuds, listening mode, paused music wings hold,
/// system Focus status, and lock screen presentation.
@MainActor
struct GSCanopyOptionsCard: View {
    private var store: SettingsStore { SettingsStore.shared }
    private var focus: SystemFocusNotchController { SystemFocusNotchController.shared }
    private var lockScreen: LockScreenCoordinator { LockScreenCoordinator.shared }
    private var facePresence: FacePresenceController { FacePresenceController.shared }

    var body: some View {
        GSCard("Canopy options") {
            GSToggleRow(
                symbol: "headphones",
                title: "Earbuds in the notch",
                text: "Shows connected Bluetooth earbuds and battery levels in the notch.",
                isOn: store.boolBinding("lights.earbuds")
            )
            GSDivider()
            GSToggleRow(
                symbol: "earbuds",
                title: "Listening mode on the Music page",
                text: "Shows noise cancelling and transparency controls for supported earbuds.",
                isOn: store.boolBinding("earbuds.listeningMode")
            )
            GSDivider()
            GSRow(
                symbol: "music.note",
                title: "Keep music wings after pause",
                text: "How long closed music wings stay up after playback pauses."
            ) {
                GSPopup(
                    selection: store.stringBinding("lights.musicWingsHold"),
                    options: SettingsCatalog.option("lights.musicWingsHold")?.choices ?? ["At once", "After 10 s", "After 1 min", "Never"],
                    label: "Keep music wings after pause"
                )
            }
            GSDivider()
            GSToggleRow(
                symbol: "moon.fill",
                title: "System Focus in the notch",
                text: focusHelperText,
                isOn: store.boolBinding("lights.focus")
            )
            .onAppear { focus.rowAppeared() }
            GSDivider()
            GSRow(
                symbol: "faceid",
                title: "Face presence and unlock animation",
                text: facePresenceSummary
            ) {
                Button("Privacy") { DeepLinks.openSettings?("privacy") }
                    .buttonStyle(GSButtonStyle())
            }
            GSDivider()
            GSToggleRow(
                symbol: "lock.display",
                title: "Show Zeus on the lock screen",
                text: "Shows a quiet clock and now-playing card while locked on supported macOS.",
                isOn: store.boolBinding("lockScreen.enabled")
            )
            if store.bool("lockScreen.enabled") {
                GSDivider()
                GSToggleRow(
                    symbol: "music.quarternote.3",
                    title: "Show track details on the lock screen",
                    text: "Includes song title and artist when details are not hidden.",
                    isOn: store.boolBinding("lockScreen.showTrackDetails")
                )
                GSDivider()
                GSToggleRow(
                    symbol: "quote.bubble",
                    title: "Show lyrics on the lock screen",
                    text: "Shows synced lyric lines on the lock screen when Synced lyrics is on.",
                    isOn: store.boolBinding("lockScreen.lyrics")
                )
                if let status = lockScreen.status {
                    GSDivider()
                    GSRow(symbol: status.symbol, title: "Lock screen status", text: status.word) {
                        if status.canTurnOnAgain {
                            Button("Turn on again") { lockScreen.turnOnAgain() }
                                .buttonStyle(GSButtonStyle())
                        }
                    }
                }
            }
        }
    }

    private var facePresenceSummary: String {
        let word = facePresence.status().word
        return "Status: \(word). Shows Canopy scan and confirmation animations when watching or unlocking; managed under Privacy."
    }

    private var focusHelperText: String {
        switch focus.surface.row {
        case .allowed: "Active macOS Focus is shown beside the notch."
        case .needsAccess: "Needs Full Disk Access in Settings \u{203A} Permissions."
        case .unavailable: "Not available on this macOS."
        case .checking: "Checking macOS Focus status."
        case .off: "Shows your active macOS Focus mode in the notch."
        }
    }
}

/// Settings card exposing every Menu Bar Toolkit readout switch and Window Snap preset.
@MainActor
struct GSMenuBarToolkitCard: View {
    @State private var revision = 0

    private func boolValue(key: String, defaultValue: Bool) -> Bool {
        _ = revision
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: key) != nil else { return defaultValue }
        return defaults.bool(forKey: key)
    }

    private func toggleBinding(key: String, defaultValue: Bool, apply: @escaping (Bool) -> Void) -> Binding<Bool> {
        Binding(
            get: { boolValue(key: key, defaultValue: defaultValue) },
            set: { next in
                if !TopBarStyle.isSnapshot { UserDefaults.standard.set(next, forKey: key) }
                apply(next)
                revision += 1
            }
        )
    }

    private var snapPresetBinding: Binding<String> {
        Binding(
            get: {
                _ = revision
                return UserDefaults.standard.string(forKey: MenuBarSnap.presetNameKey) ?? MenuBarSnapPreset.center.name
            },
            set: { value in
                if !TopBarStyle.isSnapshot { UserDefaults.standard.set(value, forKey: MenuBarSnap.presetNameKey) }
                MenuBarToolkitBridge.setSnapPreset(value)
                revision += 1
            }
        )
    }

    var body: some View {
        GSCard("Menu bar toolkit") {
            Text("Choose which readouts appear beside the Zeus icon in the menu bar.")
                .font(GS.rowText)
                .foregroundStyle(GS.secondary)
                .padding(.bottom, 4)

            GSToggleRow(
                symbol: "cpu",
                title: "CPU meter",
                text: "Shows live CPU load in the Zeus meters item.",
                isOn: toggleBinding(key: MenuBarMeter.cpu.storageKey, defaultValue: false) {
                    MenuBarToolkitBridge.setMeter(.cpu, $0)
                }
            )
            GSDivider()
            GSToggleRow(
                symbol: "memorychip",
                title: "Memory meter",
                text: "Shows memory usage in the Zeus meters item.",
                isOn: toggleBinding(key: MenuBarMeter.memory.storageKey, defaultValue: false) {
                    MenuBarToolkitBridge.setMeter(.memory, $0)
                }
            )
            GSDivider()
            GSToggleRow(
                symbol: "battery.100",
                title: "Battery meter",
                text: "Shows battery charge in the Zeus meters item.",
                isOn: toggleBinding(key: MenuBarMeter.battery.storageKey, defaultValue: false) {
                    MenuBarToolkitBridge.setMeter(.battery, $0)
                }
            )
            GSDivider()
            GSToggleRow(
                symbol: "dial.high",
                title: "GPU meter",
                text: "Shows live GPU utilization in the Zeus meters item.",
                isOn: toggleBinding(key: MenuBarMetersController.showGPUKey, defaultValue: false) {
                    MenuBarToolkitBridge.setShowGPU($0)
                }
            )
            GSDivider()
            GSToggleRow(
                symbol: "thermometer.medium",
                title: "Temperature meter",
                text: "Shows live hardware temperature in the Zeus meters item.",
                isOn: toggleBinding(key: MenuBarMetersController.showTempKey, defaultValue: false) {
                    MenuBarToolkitBridge.setShowTemp($0)
                }
            )
            GSDivider()
            GSToggleRow(
                symbol: "fan",
                title: "Fans meter",
                text: "Shows live fan RPM in the Zeus meters item.",
                isOn: toggleBinding(key: MenuBarMetersController.showFansKey, defaultValue: false) {
                    MenuBarToolkitBridge.setShowFans($0)
                }
            )
            GSDivider()
            GSToggleRow(
                symbol: "network",
                title: "Network meter",
                text: "Shows live download and upload rates in the Zeus meters item.",
                isOn: toggleBinding(key: MenuBarMetersController.showNetworkKey, defaultValue: false) {
                    MenuBarToolkitBridge.setShowNetwork($0)
                }
            )
            GSDivider()
            GSToggleRow(
                symbol: "chart.bar.fill",
                title: "Compact usage bar",
                text: "Adds a live compact usage bar beside the menu-bar meter readout.",
                isOn: toggleBinding(key: MenuBarMetersController.showBarsKey, defaultValue: false) {
                    MenuBarToolkitBridge.setShowBars($0)
                }
            )
            GSDivider()
            GSToggleRow(
                symbol: "mic.slash",
                title: "Microphone mute readout",
                text: "Shows microphone mute status beside the Zeus icon.",
                isOn: toggleBinding(key: MenuBarSoundLane.microphone.storageKey, defaultValue: false) {
                    MenuBarToolkitBridge.setSound(.microphone, $0)
                }
            )
            GSDivider()
            GSToggleRow(
                symbol: "speaker.wave.2",
                title: "Playing apps readout",
                text: "Shows apps currently playing sound beside the Zeus icon.",
                isOn: toggleBinding(key: MenuBarSoundLane.apps.storageKey, defaultValue: false) {
                    MenuBarToolkitBridge.setSound(.apps, $0)
                }
            )
            GSDivider()
            GSToggleRow(
                symbol: "moon.fill",
                title: "Focus readout",
                text: "Shows active macOS Focus beside the Zeus icon.",
                isOn: toggleBinding(key: MenuBarFocus.storageKey, defaultValue: false) {
                    MenuBarToolkitBridge.setFocus($0)
                }
            )
            GSDivider()
            GSToggleRow(
                symbol: "sun.max",
                title: "Brightness readout",
                text: "Shows main display brightness percent beside the Zeus icon.",
                isOn: toggleBinding(key: MenuBarBrightness.storageKey, defaultValue: false) {
                    MenuBarToolkitBridge.setBrightness($0)
                }
            )
            GSDivider()
            GSToggleRow(
                symbol: "moon.stars",
                title: "Night Shift readout",
                text: "Shows when Night Shift is active beside the Zeus icon.",
                isOn: toggleBinding(key: MenuBarNightShift.storageKey, defaultValue: false) {
                    MenuBarToolkitBridge.setNightShift($0)
                }
            )
            GSDivider()
            GSToggleRow(
                symbol: "sun.haze",
                title: "True Tone readout",
                text: "Shows when True Tone is active beside the Zeus icon.",
                isOn: toggleBinding(key: MenuBarTrueTone.storageKey, defaultValue: false) {
                    MenuBarToolkitBridge.setTrueTone($0)
                }
            )
            GSDivider()
            GSToggleRow(
                symbol: "doc.on.clipboard",
                title: "Recent copies readout",
                text: "Shows recent text copy count beside the Zeus icon.",
                isOn: toggleBinding(key: MenuBarClipboard.storageKey, defaultValue: false) {
                    MenuBarToolkitBridge.setClipboard($0)
                }
            )
            GSDivider()
            GSToggleRow(
                symbol: "macwindow.on.rectangle",
                title: "Front app switcher readout",
                text: "Shows the front app beside the Zeus icon and lists apps on right-click.",
                isOn: toggleBinding(key: MenuBarAppSwitcher.storageKey, defaultValue: false) {
                    MenuBarToolkitBridge.setAppSwitcher($0)
                }
            )
            GSDivider()
            GSToggleRow(
                symbol: "rectangle.split.2x1",
                title: "Window snap actions",
                text: "Adds Left, Right, Top, and custom preset snap rows to right-click menu.",
                isOn: toggleBinding(key: MenuBarSnap.storageKey, defaultValue: false) {
                    MenuBarToolkitBridge.setSnap($0)
                }
            )
            GSDivider()
            GSRow(
                symbol: "rectangle.center.inset.filled",
                title: "Window snap preset name",
                text: "Label for the center-half snap preset in the right-click menu."
            ) {
                GSTextInput(text: snapPresetBinding, placeholder: "Center", label: "Window snap preset name")
            }
        }
    }
}
