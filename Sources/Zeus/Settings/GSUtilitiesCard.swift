import AppKit
import SwiftUI
import UniformTypeIdentifiers
import ZeusCore

/// Settings > Features cards for clean-room Mac utilities (Clipboard, Display, Dock, Mouse, Finder,
/// System alerts, Music launch blocker, Sleep Bluetooth, and On-Demand Maintenance).
///
/// Every toggle defaults to off and is protected against settings import. Maintenance checks run only
/// when the owner presses a button.
@MainActor
struct GSUtilitiesCards: View {
    private var store: SettingsStore { .shared }
    private var maintenance: MaintenanceController { .shared }
    @State private var hubStatusMessage: String?

    var body: some View {
        GSCard("Utilities Hub & Presets") {
            GSRow(
                symbol: "square.grid.2x2",
                title: "Curated utility presets",
                text: "Applies safe opt-in toggles across groups without erasing your custom shortcuts, exclusions, or saved preferences."
            ) {
                HStack(spacing: 6) {
                    ForEach(UtilityHubPolicy.Preset.allCases) { preset in
                        Button(preset.rawValue) {
                            applyHubPreset(preset)
                        }
                        .buttonStyle(GSButtonStyle())
                        .help(preset.subtitle)
                    }
                }
            }
            GSDivider()
            VStack(alignment: .leading, spacing: 6) {
                ForEach(UtilityHubPolicy.Group.allCases) { group in
                    let active = UtilityHubPolicy.activeCount(in: group) { store.bool($0) }
                    let total = group.toggleSettingIDs.count
                    HStack(spacing: 8) {
                        Image(systemName: group.symbol)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(active > 0 ? Theme.accent : GS.secondary)
                            .frame(width: 18)
                        Text(group.rawValue)
                            .font(GS.rowText.weight(.medium))
                            .foregroundStyle(GS.text)
                        Spacer()
                        Text("\(active) / \(total) active")
                            .font(GS.rowText.monospacedDigit())
                            .foregroundStyle(GS.secondary)
                        Button(active > 0 ? "Turn off" : "Turn on") {
                            let next = active == 0
                            for id in group.toggleSettingIDs {
                                store.set(id, next ? "true" : "false")
                            }
                            hubStatusMessage = "\(group.rawValue): \(next ? "enabled" : "disabled") \(total) toggles."
                        }
                        .buttonStyle(GSButtonStyle())
                    }
                }
            }
            .padding(.vertical, 6)
            GSDivider()
            GSRow(
                symbol: "arrow.up.arrow.down.circle",
                title: "Portable settings backup",
                text: "Exports non-sensitive preferences, snippets, Quick Panel, and custom radial profiles. Excludes API keys, machine paths, and privileged toggles."
            ) {
                HStack(spacing: 8) {
                    Button("Export JSON…") { exportSettingsBackup() }
                        .buttonStyle(GSButtonStyle())
                    Button("Import JSON…") { importSettingsBackup() }
                        .buttonStyle(GSButtonStyle())
                }
            }
            if let hubStatusMessage {
                GSInfo(text: hubStatusMessage)
            }
        }

        GSCard("Clipboard & Sound") {
            GSToggleRow(
                symbol: "clock.arrow.circlepath",
                title: "Auto-clear clipboard",
                text: "Clears the system pasteboard after the chosen time if nothing newer was copied.",
                isOn: store.boolBinding("clipboard.autoClear")
            )
            if store.bool("clipboard.autoClear") {
                GSDivider()
                GSRow(symbol: "timer", title: "Clear clipboard after", text: "Applies only while auto-clear is on.") {
                    GSPopup(
                        selection: store.stringBinding("clipboard.autoClearMinutes"),
                        options: ClipboardAutoClearPolicy.durationChoices,
                        label: "Clear clipboard after"
                    )
                }
            }
            GSDivider()
            GSToggleRow(
                symbol: "link",
                title: "Clean tracking parameters on paste",
                text: "Strips utm and click-tracking query fields from http and https links when copying plain text.",
                isOn: store.boolBinding("clipboard.cleanLinks")
            )
            GSDivider()
            GSToggleRow(
                symbol: "wand.and.stars",
                title: "Clean tracking URLs automatically on copy",
                text: "Strips ad and analytics parameters and unwraps click-tracker redirects as soon as you copy a link.",
                isOn: store.boolBinding(ClipboardAutoClearPolicy.autoCleanURLsSettingID)
            )
            GSDivider()
            GSToggleRow(
                symbol: "moon.zzz",
                title: "Clear clipboard on sleep",
                text: "Clears the system pasteboard when the Mac sleeps.",
                isOn: store.boolBinding(ClipboardAutoClearPolicy.clearOnSleepSettingID)
            )
            GSDivider()
            GSToggleRow(
                symbol: "lock.fill",
                title: "Clear clipboard on screen lock",
                text: "Clears the system pasteboard when you lock the screen.",
                isOn: store.boolBinding(ClipboardAutoClearPolicy.clearOnLockSettingID)
            )
            GSDivider()
            GSToggleRow(
                symbol: "externaldrive",
                title: "Persist text clipboard history locally",
                text: "Saves non-concealed text, file, and link clips on this Mac with owner-only file permissions.",
                isOn: store.boolBinding(ClipboardAutoClearPolicy.persistHistorySettingID)
            )
            GSDivider()
            GSRow(symbol: "eye.slash", title: "Clipboard ignored apps", text: "Comma-separated apps excluded from clipboard history.") {
                TextField("1Password, Keychain Access", text: store.stringBinding(ClipboardAutoClearPolicy.ignoredAppsSettingID))
                    .textFieldStyle(.roundedBorder)
                    .snapshotSafeText(store.string(ClipboardAutoClearPolicy.ignoredAppsSettingID), placeholder: "1Password, Keychain Access")
                    .frame(width: 190)
            }
            GSDivider()
            GSToggleRow(
                symbol: "headphones",
                title: "Lower speaker volume when headphones unplug",
                text: "Drops Mac speakers to your chosen ceiling when headphones disconnect.",
                isOn: store.boolBinding("audio.headphoneQuiet")
            )
            if store.bool("audio.headphoneQuiet") {
                GSDivider()
                GSRow(symbol: "speaker.wave.2", title: "Speaker ceiling after unplug") {
                    GSPopup(
                        selection: store.stringBinding(HeadphoneQuiet.ceilingSettingID),
                        options: HeadphoneQuiet.ceilingChoices,
                        label: "Speaker ceiling after unplug"
                    )
                }
            }
            GSDivider()
            GSToggleRow(
                symbol: "list.number",
                title: "Automatic audio device priority",
                text: "Automatically switches default output and input to your highest-priority connected device.",
                isOn: store.boolBinding(AudioPriorityPolicy.enabledSettingID)
            )
            if store.bool(AudioPriorityPolicy.enabledSettingID) {
                GSDivider()
                AudioPriorityOrderSection()
            }
            GSDivider()
            GSToggleRow(
                symbol: "music.note.slash",
                title: "Block accidental Apple Music launches",
                text: "Stops media keys and Bluetooth accessories from launching Apple Music when no player is running.",
                isOn: store.boolBinding("music.blockAutoLaunch")
            )
            if store.bool("music.blockAutoLaunch") {
                GSDivider()
                GSToggleRow(
                    symbol: "playpause",
                    title: "Only block launches after a media key",
                    text: "Lets manual Finder or Dock clicks open Apple Music while still blocking media-key triggers.",
                    isOn: store.boolBinding(MusicLaunchBlockerPolicy.mediaKeyOnlySettingID)
                )
                HStack {
                    Spacer()
                    Button("Open Apple Music anyway (60 s)") {
                        MusicLaunchBlockerController.shared.allowTemporarily(seconds: 60)
                        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: MusicLaunchBlockerPolicy.appleMusicBundleID) {
                            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
                        }
                    }
                    .buttonStyle(GSButtonStyle())
                }
                .padding(.bottom, 8)
            }
            GSDivider()
            GSToggleRow(
                symbol: "bolt.horizontal.circle",
                title: "Turn Bluetooth off during sleep",
                text: "Powers Bluetooth off when sleeping and restores it on wake. Stays on in clamshell mode with a Bluetooth keyboard or mouse.",
                isOn: store.boolBinding("bluetooth.offDuringSleep")
            )
            GSDivider()
            GSToggleRow(
                symbol: "camera",
                title: "Camera preview window",
                text: "Opens the live camera mirror preview. Off at launch; asks macOS for Camera only after you turn it on.",
                isOn: store.boolBinding(CameraPreviewController.settingID)
            )
        }

        GSCard("Display & Hardware Brightness") {
            GSToggleRow(
                symbol: "sun.max",
                title: "Brightness keys follow the display under the pointer",
                text: "Steps built-in DisplayServices or external DDC/CI brightness on whichever display holds your cursor.",
                isOn: store.boolBinding("display.cursorKeys")
            )
            GSDivider()
            GSRow(symbol: "dial.low", title: "Brightness key step size", text: "Step size per brightness key press (Full 1/16, Half 1/32, or Quarter 1/64).") {
                GSPopup(
                    selection: store.stringBinding(DisplayDeskHardwarePolicy.brightnessStepSettingID),
                    options: DisplayDeskHardwarePolicy.brightnessStepChoices,
                    label: "Brightness key step size"
                )
            }
            GSDivider()
            GSToggleRow(
                symbol: "sun.max.trianglebadge.exclamationmark",
                title: "XDR extra brightness headroom",
                text: DisplayDeskController.shared.hasXDRCapableDisplay
                    ? "Unlocks extra brightness on Liquid Retina XDR panels and steps down automatically if the Mac warms up."
                    : "Requires a Liquid Retina XDR or HDR display. Steps down automatically if the Mac warms up.",
                isOn: store.boolBinding(DisplayDeskHardwarePolicy.xdrHeadroomSettingID)
            )
            if store.bool(DisplayDeskHardwarePolicy.xdrHeadroomSettingID) {
                GSDivider()
                GSRow(symbol: "sparkles", title: "XDR boost level") {
                    GSPopup(
                        selection: store.stringBinding(DisplayDeskHardwarePolicy.xdrBoostLevelSettingID),
                        options: DisplayDeskHardwarePolicy.xdrBoostLevelChoices,
                        label: "XDR boost level"
                    )
                }
                if DisplayDeskController.shared.activeXDRHeadroom > 1.05 {
                    GSInfo(text: String(format: "Active EDR headroom: %.2fx", DisplayDeskController.shared.activeXDRHeadroom))
                } else if !DisplayDeskController.shared.hasXDRCapableDisplay {
                    GSInfo(text: "No XDR-capable display detected on this Mac.")
                }
            }
            GSDivider()
            DisplayDeskControlsCard()
                .padding(.vertical, 6)
        }

        GSCard("Fans & Keep Awake Triggers") {
            let fanController = FanControlController.shared
            GSToggleRow(
                symbol: "fanblades",
                title: "Fan control and temperature curves",
                text: "Controls fan speed using manual RPM or a temperature curve. Restores macOS automatic control on quit, sleep, or high temperature.",
                isOn: store.boolBinding(FanControlPolicy.enabledSettingID)
            )
            if store.bool(FanControlPolicy.enabledSettingID) {
                GSDivider()
                GSRow(symbol: "slider.horizontal.3", title: "Fan mode") {
                    GSPopup(
                        selection: store.stringBinding(FanControlPolicy.modeSettingID),
                        options: FanControlPolicy.modeChoices,
                        label: "Fan control mode"
                    )
                }
                if store.string(FanControlPolicy.modeSettingID) == FanControlPolicy.Mode.curve.rawValue {
                    GSDivider()
                    GSRow(symbol: "chart.xyaxis.line", title: "Temperature curve preset") {
                        GSPopup(
                            selection: store.stringBinding(FanControlPolicy.presetSettingID),
                            options: FanControlPolicy.presetChoices,
                            label: "Fan curve preset"
                        )
                    }
                    if store.string(FanControlPolicy.presetSettingID) == FanControlPolicy.Preset.custom.rawValue {
                        GSDivider()
                        CustomFanCurveSection()
                    }
                } else if store.string(FanControlPolicy.modeSettingID) == FanControlPolicy.Mode.manual.rawValue {
                    GSDivider()
                    GSRow(symbol: "gauge.medium", title: "Manual target RPM") {
                        GSPopup(
                            selection: store.stringBinding(FanControlPolicy.manualRPMSettingID),
                            options: FanControlPolicy.manualRPMChoices,
                            label: "Manual fan RPM"
                        )
                    }
                    GSDivider()
                    PerFanManualSection()
                }
                GSDivider()
                GSRow(symbol: "thermometer.high", title: "Auto-restore safety limit") {
                    GSPopup(
                        selection: store.stringBinding(FanControlPolicy.safetyCutoffSettingID),
                        options: FanControlPolicy.safetyCutoffChoices,
                        label: "Fan thermal safety limit"
                    )
                }
                GSDivider()
                GSRow(
                    symbol: "lock.shield",
                    title: "Privileged SMC fan helper",
                    text: fanController.helperIssue ?? (fanController.helperInstalled
                        ? "Installed. Automatically restores macOS fan control on quit, sleep, or high temperature."
                        : "Required only to write fan speeds. Never installed until you click Install.")
                ) {
                    HStack(spacing: 8) {
                        if fanController.helperInstalled {
                            Button("Restore Auto") { fanController.switchToAutoAndRestore() }
                                .buttonStyle(GSButtonStyle())
                            Button("Remove helper") { fanController.uninstallHelper() }
                                .buttonStyle(GSButtonStyle())
                                .disabled(fanController.busy)
                            if fanController.helperIssue != nil {
                                Button("Reinstall fan helper…") { fanController.installHelper() }
                                    .buttonStyle(GSButtonStyle())
                                    .disabled(fanController.busy)
                            }
                        } else {
                            Button("Install fan helper…") { fanController.installHelper() }
                                .buttonStyle(GSButtonStyle())
                                .disabled(fanController.busy)
                        }
                    }
                }
                if let note = fanController.statusNote {
                    GSInfo(text: note)
                }
            }
            GSDivider()
            GSToggleRow(
                symbol: "cup.and.saucer",
                title: "Keep awake while selected apps are running",
                text: "Prevents idle sleep while any listed app is open; respects low-battery and heat limits.",
                isOn: store.boolBinding(KeepAwakeTriggersPolicy.onSelectedAppsSettingID)
            )
            if store.bool(KeepAwakeTriggersPolicy.onSelectedAppsSettingID) {
                GSDivider()
                GSRow(symbol: "app.badge", title: "Keep-awake apps") {
                    TextField("Xcode, HandBrake", text: store.stringBinding(KeepAwakeTriggersPolicy.triggerAppsSettingID))
                        .textFieldStyle(.roundedBorder)
                        .snapshotSafeText(store.string(KeepAwakeTriggersPolicy.triggerAppsSettingID), placeholder: "Xcode, HandBrake")
                        .frame(width: 190)
                }
            }
            GSDivider()
            GSToggleRow(
                symbol: "powerplug",
                title: "Keep awake while on AC power",
                text: "Prevents idle sleep whenever the Mac is plugged in.",
                isOn: store.boolBinding(KeepAwakeTriggersPolicy.onACPowerSettingID)
            )
            GSDivider()
            GSToggleRow(
                symbol: "display.2",
                title: "Keep awake while an external display is connected",
                text: "Prevents idle sleep whenever an external monitor is attached.",
                isOn: store.boolBinding(KeepAwakeTriggersPolicy.onExternalDisplaySettingID)
            )
        }

        GSCard("Windows & Dock") {
            GSToggleRow(
                symbol: "rectangle.stack",
                title: "App and window switcher HUD",
                text: "Search and switch open windows across displays. Live previews appear only when Screen Recording is already granted.",
                isOn: store.boolBinding(WindowUtilitiesPolicy.appSwitcherSettingID)
            )
            if store.bool(WindowUtilitiesPolicy.appSwitcherSettingID) {
                GSDivider()
                GSToggleRow(
                    symbol: "square.grid.4x3.fill",
                    title: "Compact icon strip layout",
                    text: "Shows a compact icon row without live window thumbnails.",
                    isOn: store.boolBinding(WindowUtilitiesPolicy.appSwitcherCompactSettingID)
                )
                HStack {
                    Spacer()
                    Button("Open switcher now") { AppWindowSwitcherController.shared.open() }
                        .buttonStyle(GSButtonStyle())
                }
                .padding(.bottom, 8)
            }
            GSDivider()
            GSToggleRow(
                symbol: "dock.rectangle",
                title: "Dock window previews",
                text: "Hovering a running app on the Dock shows a window strip with switch, snap, move, and close actions.",
                isOn: store.boolBinding(DockUtilityPolicy.previewSettingID)
            )
            GSDivider()
            GSToggleRow(
                symbol: "cursorarrow.click.2",
                title: "Dock icon click and scroll actions",
                text: "Click an active Dock icon to hide, minimize, or cycle windows; middle-click quits; scroll minimizes or raises.",
                isOn: store.boolBinding(DockUtilityPolicy.clickActionsSettingID)
            )
            if store.bool(DockUtilityPolicy.clickActionsSettingID) {
                GSDivider()
                GSRow(symbol: "hand.point.up.left", title: "Active Dock click action") {
                    GSPopup(
                        selection: store.stringBinding(DockUtilityPolicy.clickModeSettingID),
                        options: DockUtilityPolicy.ClickMode.allCases.map(\.rawValue),
                        label: "Active Dock click action"
                    )
                }
            }
            GSDivider()
            GSToggleRow(
                symbol: "arrow.up.left.and.arrow.down.right",
                title: "Green button fills screen without new Space",
                text: "Clicking a window green button fills the current display. Option-click keeps native fullscreen.",
                isOn: store.boolBinding(WindowUtilitiesPolicy.greenButtonMaximizeSettingID)
            )
            GSDivider()
            GSToggleRow(
                symbol: "rectangle.split.2x2",
                title: "Screen-edge drag to snap",
                text: "Drag a window titlebar to a screen edge or corner to preview and snap into halves, quarters, or fill.",
                isOn: store.boolBinding(WindowUtilitiesPolicy.edgeSnapSettingID)
            )
            GSDivider()
            GSToggleRow(
                symbol: "arrow.up.and.down.and.arrow.left.and.right",
                title: "Modifier-drag move and resize",
                text: "Hold the chosen modifier pair to drag-move any window, or add Shift to drag-resize it.",
                isOn: store.boolBinding(WindowUtilitiesPolicy.modifierDragSettingID)
            )
            if store.bool(WindowUtilitiesPolicy.modifierDragSettingID) {
                GSDivider()
                GSRow(symbol: "command", title: "Modifier-drag key pair") {
                    GSPopup(
                        selection: store.stringBinding(WindowUtilitiesPolicy.modifierDragKeySettingID),
                        options: WindowUtilitiesPolicy.modifierDragKeyChoices,
                        label: "Modifier-drag key pair"
                    )
                }
            }
            GSDivider()
            GSToggleRow(
                symbol: "square.grid.3x1.below.line.grid.1x2",
                title: "Fixed Space order",
                text: "Stops macOS from rearranging Spaces by recent use and restores your previous setting when turned off.",
                isOn: store.boolBinding(WindowUtilitiesPolicy.fixedSpaceOrderSettingID)
            )
            GSDivider()
            GSToggleRow(
                symbol: "cursorarrow.motionlines",
                title: "Focus follows mouse",
                text: "Raises the window under the pointer after the chosen hover pause.",
                isOn: store.boolBinding(WindowUtilitiesPolicy.focusFollowsMouseSettingID)
            )
            if store.bool(WindowUtilitiesPolicy.focusFollowsMouseSettingID) {
                GSDivider()
                GSRow(symbol: "timer", title: "Focus hover pause") {
                    GSPopup(
                        selection: store.stringBinding(WindowUtilitiesPolicy.focusDelaySettingID),
                        options: WindowUtilitiesPolicy.focusDelayChoices,
                        label: "Focus hover pause"
                    )
                }
            }
            GSDivider()
            GSToggleRow(
                symbol: "xmark.app",
                title: "Quit selected apps when last window closes",
                text: "Quits listed apps automatically when their last standard window closes.",
                isOn: store.boolBinding(WindowUtilitiesPolicy.quitOnCloseSettingID)
            )
            if store.bool(WindowUtilitiesPolicy.quitOnCloseSettingID) {
                GSDivider()
                GSRow(symbol: "app.badge", title: "Apps to quit on close") {
                    TextField("Preview, TextEdit", text: store.stringBinding(WindowUtilitiesPolicy.quitOnCloseAppsSettingID))
                        .textFieldStyle(.roundedBorder)
                        .snapshotSafeText(store.string(WindowUtilitiesPolicy.quitOnCloseAppsSettingID), placeholder: "Preview, TextEdit")
                        .frame(width: 190)
                }
            }
            GSDivider()
            GSToggleRow(
                symbol: "shield.lefthalf.filled",
                title: "Quit and close protection",
                text: "Prevents accidental Cmd+Q or Cmd+W using hold, double press, or Option.",
                isOn: store.boolBinding(WindowUtilitiesPolicy.quitProtectionSettingID)
            )
            if store.bool(WindowUtilitiesPolicy.quitProtectionSettingID) {
                GSDivider()
                GSRow(symbol: "command", title: "Protected shortcuts") {
                    GSPopup(
                        selection: store.stringBinding(WindowUtilitiesPolicy.quitProtectionScopeSettingID),
                        options: WindowUtilitiesPolicy.quitScopeChoices,
                        label: "Protected shortcuts"
                    )
                }
                GSDivider()
                GSRow(symbol: "hand.raised", title: "Confirmation method") {
                    GSPopup(
                        selection: store.stringBinding(WindowUtilitiesPolicy.quitProtectionModeSettingID),
                        options: WindowUtilitiesPolicy.quitModeChoices,
                        label: "Quit confirmation method"
                    )
                }
                GSDivider()
                GSRow(symbol: "app.dashed", title: "Protected apps (blank for all)") {
                    TextField("Safari, Xcode", text: store.stringBinding(WindowUtilitiesPolicy.quitProtectionAppsSettingID))
                        .textFieldStyle(.roundedBorder)
                        .snapshotSafeText(store.string(WindowUtilitiesPolicy.quitProtectionAppsSettingID), placeholder: "Safari, Xcode")
                        .frame(width: 190)
                }
            }
        }

        GSCard("Mouse, Trackpad & Keyboard") {
            GSToggleRow(
                symbol: "computermouse",
                title: "Reverse external mouse scroll wheel",
                text: "Flips notched external mouse vertical direction while leaving trackpad scrolling native.",
                isOn: store.boolBinding(MouseUtilityTransform.reverseWheelSettingID)
            )
            GSDivider()
            GSToggleRow(
                symbol: "arrow.left.arrow.right",
                title: "Reverse external mouse horizontal scroll",
                text: "Flips horizontal mouse wheel direction independently of the trackpad.",
                isOn: store.boolBinding(MouseUtilityTransform.reverseHorizontalSettingID)
            )
            GSDivider()
            GSRow(symbol: "speedometer", title: "External mouse scroll speed", text: "Scales external mouse scroll speed even when smooth scrolling is off.") {
                GSPopup(
                    selection: store.stringBinding(MouseUtilityTransform.scrollSpeedSettingID),
                    options: MouseUtilityTransform.speedChoices,
                    label: "External mouse scroll speed"
                )
            }
            GSDivider()
            GSToggleRow(
                symbol: "scroll",
                title: "Smooth external mouse wheel",
                text: "Applies smooth 120 Hz stepping to notched external mouse wheels without altering trackpad gestures.",
                isOn: store.boolBinding(MouseUtilityTransform.smoothScrollSettingID)
            )
            if store.bool(MouseUtilityTransform.smoothScrollSettingID) {
                GSDivider()
                GSRow(symbol: "speedometer", title: "Smooth scroll speed") {
                    GSPopup(
                        selection: store.stringBinding(MouseUtilityTransform.smoothSpeedSettingID),
                        options: MouseUtilityTransform.speedChoices,
                        label: "Smooth scroll speed"
                    )
                }
                GSDivider()
                GSRow(symbol: "waveform.path", title: "Smooth scroll response") {
                    GSPopup(
                        selection: store.stringBinding(MouseUtilityTransform.smoothResponseSettingID),
                        options: MouseUtilityTransform.responseChoices,
                        label: "Smooth scroll response"
                    )
                }
            }
            GSDivider()
            GSToggleRow(
                symbol: "line.3.horizontal",
                title: "Linear mouse scrolling",
                text: "Makes every mouse wheel notch scroll a fixed number of lines regardless of spin speed.",
                isOn: store.boolBinding(MouseUtilityTransform.linearScrollSettingID)
            )
            if store.bool(MouseUtilityTransform.linearScrollSettingID) {
                GSDivider()
                GSRow(symbol: "text.alignleft", title: "Lines per wheel notch") {
                    GSPopup(
                        selection: store.stringBinding(MouseUtilityTransform.linearScrollLinesSettingID),
                        options: MouseUtilityTransform.linearLinesChoices,
                        label: "Lines per wheel notch"
                    )
                }
            }
            GSDivider()
            GSRow(symbol: "arrow.left.and.right.square", title: "Scroll sideways while holding key") {
                GSPopup(
                    selection: store.stringBinding(MouseUtilityTransform.sidewaysModifierSettingID),
                    options: MouseUtilityTransform.sidewaysModifierChoices,
                    label: "Scroll sideways modifier key"
                )
            }
            GSDivider()
            GSToggleRow(
                symbol: "plus.magnifyingglass",
                title: "Modifier + Scroll to zoom",
                text: "Hold the chosen modifier key and scroll to send zoom in or zoom out shortcuts.",
                isOn: store.boolBinding(MouseUtilityTransform.scrollZoomSettingID)
            )
            if store.bool(MouseUtilityTransform.scrollZoomSettingID) {
                GSDivider()
                GSRow(symbol: "option", title: "Scroll zoom modifier key") {
                    GSPopup(
                        selection: store.stringBinding(MouseUtilityTransform.scrollZoomModifierSettingID),
                        options: MouseUtilityTransform.scrollZoomModifierChoices,
                        label: "Scroll zoom modifier key"
                    )
                }
            }
            GSDivider()
            GSToggleRow(
                symbol: "arrow.left.and.right.circle",
                title: "Disable pointer acceleration",
                text: "Disables macOS mouse pointer acceleration and restores your previous setting when turned off.",
                isOn: store.boolBinding(MouseUtilityTransform.linearAccelSettingID)
            )
            GSDivider()
            GSToggleRow(
                symbol: "arrow.uturn.backward.circle",
                title: "Mouse side buttons for Back and Forward",
                text: "Maps mouse buttons 3 and 4 to Command+[ and Command+].",
                isOn: store.boolBinding(MouseUtilityTransform.sideButtonsSettingID)
            )
            GSDivider()
            GSToggleRow(
                symbol: "computermouse.fill",
                title: "Custom mouse button shortcuts",
                text: "Assign actions or custom keyboard shortcuts to extra mouse buttons 3, 4, and 5 and tilt wheels.",
                isOn: store.boolBinding(MouseUtilityTransform.buttonShortcutsSettingID)
            )
            if store.bool(MouseUtilityTransform.buttonShortcutsSettingID) {
                GSDivider()
                GSRow(symbol: "3.circle", title: "Button 3 action") {
                    GSPopup(
                        selection: store.stringBinding(MouseUtilityTransform.button3ActionSettingID),
                        options: MouseUtilityTransform.buttonActionChoices,
                        label: "Mouse button 3 action"
                    )
                }
                if store.string(MouseUtilityTransform.button3ActionSettingID) == "Custom Shortcut" {
                    GSDivider()
                    GSRow(symbol: "keyboard", title: "Button 3 custom shortcut") {
                        TextField("Command-Shift-T", text: store.stringBinding(MouseUtilityTransform.button3ShortcutSettingID))
                            .textFieldStyle(.roundedBorder)
                            .snapshotSafeText(store.string(MouseUtilityTransform.button3ShortcutSettingID), placeholder: "Command-Shift-T")
                            .frame(width: 190)
                    }
                }
                GSDivider()
                GSRow(symbol: "4.circle", title: "Button 4 action") {
                    GSPopup(
                        selection: store.stringBinding(MouseUtilityTransform.button4ActionSettingID),
                        options: MouseUtilityTransform.buttonActionChoices,
                        label: "Mouse button 4 action"
                    )
                }
                if store.string(MouseUtilityTransform.button4ActionSettingID) == "Custom Shortcut" {
                    GSDivider()
                    GSRow(symbol: "keyboard", title: "Button 4 custom shortcut") {
                        TextField("Command-W", text: store.stringBinding(MouseUtilityTransform.button4ShortcutSettingID))
                            .textFieldStyle(.roundedBorder)
                            .snapshotSafeText(store.string(MouseUtilityTransform.button4ShortcutSettingID), placeholder: "Command-W")
                            .frame(width: 190)
                    }
                }
                GSDivider()
                GSRow(symbol: "5.circle", title: "Button 5 action") {
                    GSPopup(
                        selection: store.stringBinding(MouseUtilityTransform.button5ActionSettingID),
                        options: MouseUtilityTransform.buttonActionChoices,
                        label: "Mouse button 5 action"
                    )
                }
                if store.string(MouseUtilityTransform.button5ActionSettingID) == "Custom Shortcut" {
                    GSDivider()
                    GSRow(symbol: "keyboard", title: "Button 5 custom shortcut") {
                        TextField("Control-Option-Return", text: store.stringBinding(MouseUtilityTransform.button5ShortcutSettingID))
                            .textFieldStyle(.roundedBorder)
                            .snapshotSafeText(store.string(MouseUtilityTransform.button5ShortcutSettingID), placeholder: "Control-Option-Return")
                            .frame(width: 190)
                    }
                }
                GSDivider()
                GSRow(symbol: "arrow.left.circle", title: "Side-wheel tilt left action") {
                    GSPopup(
                        selection: store.stringBinding(MouseUtilityTransform.sideWheelLeftActionSettingID),
                        options: MouseUtilityTransform.sideWheelActionChoices,
                        label: "Mouse side-wheel tilt left action"
                    )
                }
                GSDivider()
                GSRow(symbol: "arrow.right.circle", title: "Side-wheel tilt right action") {
                    GSPopup(
                        selection: store.stringBinding(MouseUtilityTransform.sideWheelRightActionSettingID),
                        options: MouseUtilityTransform.sideWheelActionChoices,
                        label: "Mouse side-wheel tilt right action"
                    )
                }
            }
            GSDivider()
            GSToggleRow(
                symbol: "hand.draw",
                title: "Mouse button-drag gestures",
                text: "Hold an extra mouse button and drag left or right for Spaces, up for Mission Control, down for App Expose.",
                isOn: store.boolBinding(MouseUtilityTransform.buttonDragGesturesSettingID)
            )
            GSDivider()
            GSToggleRow(
                symbol: "hand.point.up.braille",
                title: "Three-finger trackpad press or tap as middle click",
                text: "Turns a three-finger trackpad press, drag, or quick tap into a middle click.",
                isOn: store.boolBinding(MouseUtilityTransform.threeFingerMiddleClickSettingID)
            )
            GSDivider()
            GSToggleRow(
                symbol: "hand.tap",
                title: "Extra click bounce filter",
                text: "Drops accidental rapid clicks from worn mouse switches without delaying normal clicks.",
                isOn: store.boolBinding(MouseUtilityTransform.debounceSettingID)
            )
            if store.bool(MouseUtilityTransform.debounceSettingID) {
                GSDivider()
                GSRow(symbol: "clock", title: "Mouse bounce window") {
                    GSPopup(
                        selection: store.stringBinding(MouseUtilityTransform.debounceWindowSettingID),
                        options: MouseUtilityTransform.debounceWindowChoices,
                        label: "Mouse bounce window"
                    )
                }
            }
            GSDivider()
            GSRow(symbol: "hand.raised.slash", title: "Apps to leave alone (mouse)") {
                TextField("Blender, Figma", text: store.stringBinding(MouseUtilityTransform.excludedAppsSettingID))
                    .textFieldStyle(.roundedBorder)
                    .snapshotSafeText(store.string(MouseUtilityTransform.excludedAppsSettingID), placeholder: "Blender, Figma")
                    .frame(width: 190)
            }
            GSDivider()
            GSToggleRow(
                symbol: "keyboard",
                title: "Key debounce",
                text: "Filters repeated letters from worn keyboard switches while keeping OS key repeat.",
                isOn: store.boolBinding(KeyDebouncePolicy.enabledSettingID)
            )
            if store.bool(KeyDebouncePolicy.enabledSettingID) {
                GSDivider()
                GSRow(symbol: "clock", title: "Key debounce window") {
                    GSPopup(
                        selection: store.stringBinding(KeyDebouncePolicy.windowSettingID),
                        options: KeyDebouncePolicy.windowChoices,
                        label: "Key debounce window"
                    )
                }
            }
            GSDivider()
            GSToggleRow(
                symbol: "capslock",
                title: "Super key",
                text: "Uses Caps Lock or a right-side modifier as a Hyper shortcut combo, with a separate tap action.",
                isOn: store.boolBinding(SuperKeyPolicy.enabledSettingID)
            )
            if store.bool(SuperKeyPolicy.enabledSettingID) {
                GSDivider()
                GSRow(symbol: "key", title: "Super key trigger") {
                    GSPopup(
                        selection: store.stringBinding(SuperKeyPolicy.triggerSettingID),
                        options: SuperKeyPolicy.triggerChoices,
                        label: "Super key trigger"
                    )
                }
                GSDivider()
                GSRow(symbol: "return", title: "Super key tap action") {
                    GSPopup(
                        selection: store.stringBinding(SuperKeyPolicy.tapActionSettingID),
                        options: SuperKeyPolicy.tapActionChoices,
                        label: "Super key tap action"
                    )
                }
                if store.string(SuperKeyPolicy.tapActionSettingID) == SuperKeyPolicy.TapAction.customShortcut.rawValue {
                    GSDivider()
                    GSRow(symbol: "command", title: "Super key tap custom shortcut") {
                        TextField("Command-Space", text: store.stringBinding(SuperKeyPolicy.tapCustomShortcutSettingID))
                            .textFieldStyle(.roundedBorder)
                            .snapshotSafeText(store.string(SuperKeyPolicy.tapCustomShortcutSettingID), placeholder: "Command-Space")
                            .frame(width: 190)
                    }
                }
                GSDivider()
                GSRow(symbol: "app.dashed", title: "Super key excluded apps") {
                    TextField("Terminal, Emacs", text: store.stringBinding(SuperKeyPolicy.excludedAppsSettingID))
                        .textFieldStyle(.roundedBorder)
                        .snapshotSafeText(store.string(SuperKeyPolicy.excludedAppsSettingID), placeholder: "Terminal, Emacs")
                        .frame(width: 190)
                }
            }
            GSDivider()
            GSToggleRow(
                symbol: "text.badge.plus",
                title: "Auto-expand typed text snippets",
                text: "Expands saved snippet triggers automatically as you type outside password fields.",
                isOn: store.boolBinding(SnippetAutoExpandPolicy.enabledSettingID)
            )
        }

        GSCard("Finder & Alerts") {
            GSToggleRow(
                symbol: "scissors",
                title: "Finder cut and paste (Command+X, Command+V)",
                text: "Moves selected files in Finder when not editing a filename or text field.",
                isOn: store.boolBinding("finder.cutPaste")
            )
            GSDivider()
            GSToggleRow(
                symbol: "pencil",
                title: "Finder F2 rename",
                text: "Starts inline file rename in Finder when pressing F2 outside text fields.",
                isOn: store.boolBinding(FinderCutPastePolicy.f2RenameSettingID)
            )
            GSDivider()
            GSToggleRow(
                symbol: "photo.badge.plus",
                title: "Paste copied image as PNG in Finder",
                text: "Saves a copied image directly into the active Finder folder as a timestamped PNG on Command+V.",
                isOn: store.boolBinding(FinderCutPastePolicy.pasteImageAsPNGSettingID)
            )
            GSDivider()
            GSToggleRow(
                symbol: "doc.badge.plus",
                title: "Finder New File templates",
                text: "Creates new files from built-in or custom templates in the active Finder folder via shortcut or Command Bar.",
                isOn: store.boolBinding(FinderNewFilePolicy.settingID)
            )
            if store.bool(FinderNewFilePolicy.settingID) {
                GSDivider()
                GSRow(symbol: "doc.text", title: "Default New File template") {
                    GSPopup(
                        selection: store.stringBinding(FinderNewFilePolicy.defaultTemplateSettingID),
                        options: FinderNewFilePolicy.builtInTemplates.map(\.title),
                        label: "Default Finder New File template"
                    )
                }
                HStack(spacing: 8) {
                    Spacer()
                    Button("Open Templates Folder") {
                        FinderUtilityController.shared.openCustomTemplatesFolder()
                    }
                    .buttonStyle(GSButtonStyle())
                    Button("New File Now") {
                        FinderUtilityController.shared.openNewFilePicker(topBar: NotchControllerBridge.controller?.topBar)
                    }
                    .buttonStyle(GSButtonStyle())
                }
                .padding(.bottom, 8)
            }
            GSDivider()
            GSToggleRow(
                symbol: "opticaldiscdrive",
                title: "Disk image (.dmg) install action on Shelf",
                text: "Adds an explicit Install app from DMG menu action for disk images on the Shelf, keeping a rollback copy before replacing.",
                isOn: store.boolBinding("finder.dmgInstall")
            )
            GSDivider()
            GSToggleRow(
                symbol: "externaldrive.badge.plus",
                title: "Watch mounted disk images (.dmg) for install",
                text: "Offers install with rollback on mounted app DMGs. Respects .zeus-no-install and .no-install, and asks before trashing untagged images outside Downloads.",
                isOn: store.boolBinding(DMGInstallPolicy.autoWatchSettingID)
            )
            if store.bool("finder.dmgInstall") || store.bool(DMGInstallPolicy.autoWatchSettingID) {
                HStack {
                    Spacer()
                    Button("Install disk image (.dmg)…") { pickDMGToInstall() }
                        .buttonStyle(GSButtonStyle())
                }
                .padding(.bottom, 8)
                if let dmgStatus = FinderUtilityController.shared.lastInstallStatus {
                    GSInfo(text: dmgStatus)
                }
            }
            GSDivider()
            GSToggleRow(
                symbol: "gauge.with.dots.needle.67percent",
                title: "Machine load, GPU, fan, memory, disk, and network alerts",
                text: "Shows notch alerts on sustained high CPU/GPU load, memory pressure, low disk space, high fan speed, heat, or lost network.",
                isOn: store.boolBinding("machine.alerts")
            )
            if store.bool("machine.alerts") {
                GSDivider()
                GSRow(symbol: "cpu", title: "CPU alert threshold") {
                    GSPopup(
                        selection: store.stringBinding(SystemTelemetryAlerts.cpuThresholdSettingID),
                        options: SystemTelemetryAlerts.cpuThresholdChoices,
                        label: "CPU alert threshold"
                    )
                }
                GSDivider()
                GSRow(symbol: "dial.high", title: "GPU alert threshold") {
                    GSPopup(
                        selection: store.stringBinding(SystemTelemetryAlerts.gpuThresholdSettingID),
                        options: SystemTelemetryAlerts.gpuThresholdChoices,
                        label: "GPU alert threshold"
                    )
                }
                GSDivider()
                GSRow(symbol: "memorychip", title: "Memory pressure threshold") {
                    GSPopup(
                        selection: store.stringBinding(SystemTelemetryAlerts.memoryThresholdSettingID),
                        options: SystemTelemetryAlerts.memoryThresholdChoices,
                        label: "Memory pressure alert threshold"
                    )
                }
                GSDivider()
                GSRow(symbol: "thermometer.high", title: "Temperature alert threshold") {
                    GSPopup(
                        selection: store.stringBinding(SystemTelemetryAlerts.tempThresholdSettingID),
                        options: SystemTelemetryAlerts.tempThresholdChoices,
                        label: "Temperature alert threshold"
                    )
                }
                GSDivider()
                GSRow(symbol: "battery.50", title: "Battery temperature threshold") {
                    GSPopup(
                        selection: store.stringBinding(SystemTelemetryAlerts.batteryTempThresholdSettingID),
                        options: SystemTelemetryAlerts.batteryTempThresholdChoices,
                        label: "Battery temperature alert threshold"
                    )
                }
                GSDivider()
                GSRow(symbol: "internaldrive", title: "Low disk space threshold") {
                    GSPopup(
                        selection: store.stringBinding(SystemTelemetryAlerts.diskLowGBSettingID),
                        options: SystemTelemetryAlerts.diskLowGBChoices,
                        label: "Low disk space alert threshold"
                    )
                }
                GSDivider()
                GSRow(symbol: "externaldrive.badge.minus", title: "Excluded disk volumes", text: "Comma-separated mounted volume names or paths hidden from Machine.") {
                    TextField("TimeMachine, Recovery", text: store.stringBinding(SystemTelemetryAlerts.excludedDiskVolumesSettingID))
                        .textFieldStyle(.roundedBorder)
                        .snapshotSafeText(store.string(SystemTelemetryAlerts.excludedDiskVolumesSettingID), placeholder: "TimeMachine")
                        .frame(width: 190)
                }
            }
        }

        GSCard("Wallpaper Manager") {
            GSToggleRow(
                symbol: "photo.on.rectangle.angled",
                title: "Wallpaper Manager",
                text: "Apply wallpapers from a local folder with scaling, timed rotation, and automatic Light/Dark mode pairing.",
                isOn: store.boolBinding(WallpaperPolicy.enabledSettingID)
            )
            if store.bool(WallpaperPolicy.enabledSettingID) {
                GSDivider()
                GSRow(symbol: "folder", title: "Wallpaper library folder") {
                    HStack(spacing: 6) {
                        TextField("~/Pictures/Wallpapers", text: store.stringBinding(WallpaperPolicy.folderPathSettingID))
                            .textFieldStyle(.roundedBorder)
                            .snapshotSafeText(store.string(WallpaperPolicy.folderPathSettingID), placeholder: "~/Pictures/Wallpapers")
                            .frame(width: 170)
                        Button("Choose…") { pickFolder(for: WallpaperPolicy.folderPathSettingID) }
                            .buttonStyle(GSButtonStyle())
                    }
                }
                GSDivider()
                GSRow(symbol: "aspectratio", title: "Wallpaper scaling") {
                    GSPopup(
                        selection: store.stringBinding(WallpaperPolicy.scalingSettingID),
                        options: WallpaperPolicy.Scaling.choices,
                        label: "Wallpaper scaling"
                    )
                }
                GSDivider()
                GSRow(symbol: "clock.arrow.circlepath", title: "Rotation interval") {
                    GSPopup(
                        selection: store.stringBinding(WallpaperPolicy.rotationSettingID),
                        options: WallpaperPolicy.RotationInterval.choices,
                        label: "Wallpaper rotation interval"
                    )
                }
                GSDivider()
                GSRow(symbol: "sun.max", title: "Light Mode wallpaper (optional)") {
                    HStack(spacing: 6) {
                        TextField("Image path", text: store.stringBinding(WallpaperPolicy.lightImagePathSettingID))
                            .textFieldStyle(.roundedBorder)
                            .snapshotSafeText(store.string(WallpaperPolicy.lightImagePathSettingID), placeholder: "Image path")
                            .frame(width: 170)
                        Button("Pick…") { pickImageFile(for: WallpaperPolicy.lightImagePathSettingID) }
                            .buttonStyle(GSButtonStyle())
                    }
                }
                GSDivider()
                GSRow(symbol: "moon.fill", title: "Dark Mode wallpaper (optional)") {
                    HStack(spacing: 6) {
                        TextField("Image path", text: store.stringBinding(WallpaperPolicy.darkImagePathSettingID))
                            .textFieldStyle(.roundedBorder)
                            .snapshotSafeText(store.string(WallpaperPolicy.darkImagePathSettingID), placeholder: "Image path")
                            .frame(width: 170)
                        Button("Pick…") { pickImageFile(for: WallpaperPolicy.darkImagePathSettingID) }
                            .buttonStyle(GSButtonStyle())
                    }
                }
                HStack(spacing: 8) {
                    Spacer()
                    Button("Apply Theme Wallpaper") {
                        WallpaperController.shared.applyAppearancePairIfConfigured(topBar: NotchControllerBridge.controller?.topBar)
                    }
                    .buttonStyle(GSButtonStyle())
                    Button("Next Wallpaper") {
                        _ = WallpaperController.shared.nextWallpaper(topBar: NotchControllerBridge.controller?.topBar)
                    }
                    .buttonStyle(GSButtonStyle())
                }
                .padding(.bottom, 8)
                if let status = WallpaperController.shared.lastStatus {
                    GSInfo(text: status)
                }
            }
        }

        GSCard("Everyday Tools, Shelf & Agents") {
            GSToggleRow(
                symbol: "bolt.square",
                title: "Quick Panel favorites palette",
                text: "Opens a floating 1-8 favorites grid for Search, Clipboard, Scratchpad, Quick Toggles, Quit Apps, Shelf, and Camera.",
                isOn: store.boolBinding(QuickPanelPolicy.enabledSettingID)
            )
            if store.bool(QuickPanelPolicy.enabledSettingID) {
                HStack {
                    Spacer()
                    Button("Open Quick Panel") {
                        if let topBar = NotchControllerBridge.controller?.topBar {
                            QuickPanelController.shared.open(topBar: topBar)
                        }
                    }
                    .buttonStyle(GSButtonStyle())
                }
                .padding(.bottom, 8)
            }
            GSDivider()
            GSToggleRow(
                symbol: "tray.and.arrow.down",
                title: "Near-cursor floating Drop Shelf",
                text: "Floating drop tray near the pointer for files, parked text, and clean links with native Share menu.",
                isOn: store.boolBinding(FloatingShelfPolicy.nearCursorTraySettingID)
            )
            if store.bool(FloatingShelfPolicy.nearCursorTraySettingID) {
                HStack {
                    Spacer()
                    Button("Open Drop Shelf") {
                        if let topBar = NotchControllerBridge.controller?.topBar {
                            FloatingShelfController.shared.open(topBar: topBar)
                        }
                    }
                    .buttonStyle(GSButtonStyle())
                }
                .padding(.bottom, 8)
            }
            GSDivider()
            GSToggleRow(
                symbol: "arrow.down.circle",
                title: "Recent Downloads strip in Notch Shelf",
                text: "Shows recent and active downloads inside the Notch Shelf tab for drag, share, or reveal.",
                isOn: store.boolBinding(NotchDownloadsPolicy.settingID)
            )
            if store.bool(NotchDownloadsPolicy.settingID) {
                GSDivider()
                GSRow(symbol: "folder", title: "Custom Downloads folder (optional)", text: "Defaults to ~/Downloads when blank.") {
                    HStack(spacing: 6) {
                        TextField("~/Downloads", text: store.stringBinding(NotchDownloadsProgressPolicy.customFolderSettingID))
                            .textFieldStyle(.roundedBorder)
                            .snapshotSafeText(store.string(NotchDownloadsProgressPolicy.customFolderSettingID), placeholder: "~/Downloads")
                            .frame(width: 170)
                        Button("Choose…") { pickFolder(for: NotchDownloadsProgressPolicy.customFolderSettingID) }
                            .buttonStyle(GSButtonStyle())
                    }
                }
            }
            GSDivider()
            GSToggleRow(
                symbol: "camera.viewfinder",
                title: "Camera mirror shortcut in Notch Shelf",
                text: "Adds a one-click camera mirror toggle inside the Notch Shelf tab.",
                isOn: store.boolBinding(NotchDownloadsPolicy.embeddedCameraSettingID)
            )
            GSDivider()
            GSToggleRow(
                symbol: "hand.draw",
                title: "Notch scroll and swipe gestures",
                text: "Swipe down/up on the Notch to open or close, or sideways to switch tabs or skip tracks.",
                isOn: store.boolBinding(NotchGesturesPolicy.enabledSettingID)
            )
            GSDivider()
            GSToggleRow(
                symbol: "viewfinder",
                title: "Notch screen region watch",
                text: "Monitor any screen region for visual changes, settle, matching text, or a target number.",
                isOn: store.boolBinding(NotchWatchPolicy.enabledSettingID)
            )
            if store.bool(NotchWatchPolicy.enabledSettingID) {
                GSDivider()
                NotchWatchControlsSection()
            }
            GSDivider()
            GSRow(symbol: "battery.25", title: "Bluetooth accessory low-battery alert") {
                GSPopup(
                    selection: store.stringBinding(ConnectedDevicesPolicy.lowBatteryThresholdSettingID),
                    options: ConnectedDevicesPolicy.lowBatteryChoices,
                    label: "Bluetooth accessory low-battery alert"
                )
            }
            GSDivider()
            GSRow(symbol: "circle.grid.cross", title: "Radial menu profile") {
                GSPopup(
                    selection: store.stringBinding(RadialMenuGeometry.profileSettingID),
                    options: QuickUtilitiesController.shared.allRadialProfileNames,
                    label: "Radial menu profile"
                )
            }
            GSDivider()
            CustomRadialProfilesSection()
            GSDivider()
            SavedScriptsSection()
            GSDivider()
            GSRow(symbol: "lock.rectangle", title: "Cleaning lock overlay style") {
                GSPopup(
                    selection: store.stringBinding(CleaningLockOverlayStyle.settingID),
                    options: CleaningLockOverlayStyle.choices,
                    label: "Cleaning lock overlay style"
                )
            }
            GSDivider()
            GSRow(symbol: "xmark.app", title: "Quit All excluded apps") {
                TextField("Music, Mail", text: store.stringBinding(QuitAllPolicy.excludedAppsSettingID))
                    .textFieldStyle(.roundedBorder)
                    .snapshotSafeText(store.string(QuitAllPolicy.excludedAppsSettingID), placeholder: "Music, Mail")
                    .frame(width: 190)
            }
            GSDivider()
            GSRow(symbol: "folder.badge.gearshape", title: "Extra Codex home directories") {
                TextField("~/.codex-work", text: store.stringBinding(MultiAgentUsageParser.extraCodexHomesSettingID))
                    .textFieldStyle(.roundedBorder)
                    .snapshotSafeText(store.string(MultiAgentUsageParser.extraCodexHomesSettingID), placeholder: "~/.codex-work")
                    .frame(width: 190)
            }
        }

        GSCard("Capture, Screenshot & Media Tools") {
            GSRow(symbol: "viewfinder", title: "Screen capture & tools", text: "On-demand Capture Selector, Screenshot Editor, QR Scanner, Color Picker, and local Media Tools.") {
                HStack(spacing: 6) {
                    Button("Capture") {
                        if let tb = NotchControllerBridge.controller?.topBar {
                            CaptureEditorController.shared.openSelector(topBar: tb)
                        }
                    }
                    .buttonStyle(GSButtonStyle())
                    Button("QR") {
                        if let tb = NotchControllerBridge.controller?.topBar {
                            ScreenUtilitiesController.shared.startQRScan(topBar: tb)
                        }
                    }
                    .buttonStyle(GSButtonStyle())
                    Button("Color") {
                        if let tb = NotchControllerBridge.controller?.topBar {
                            ScreenUtilitiesController.shared.pickColor(topBar: tb)
                        }
                    }
                    .buttonStyle(GSButtonStyle())
                    Button("Media Tools") {
                        if let tb = NotchControllerBridge.controller?.topBar {
                            MediaToolsController.shared.open(topBar: tb)
                        }
                    }
                    .buttonStyle(GSButtonStyle())
                }
            }
            GSDivider()
            GSToggleRow(
                symbol: "link.badge.plus",
                title: "Upload captures to your own expiring-link endpoint",
                text: "Off by default. Zero built-in cloud services; uploads only when you click Expiring Link using your own HTTPS S3, R2, or custom URL.",
                isOn: store.boolBinding(ExpiringLinkPolicy.enabledSettingID)
            )
            if store.bool(ExpiringLinkPolicy.enabledSettingID) {
                GSDivider()
                GSRow(symbol: "globe", title: "Upload endpoint (HTTPS)") {
                    TextField("https://bucket.example.com/presigned", text: store.stringBinding(ExpiringLinkPolicy.endpointURLSettingID))
                        .textFieldStyle(.roundedBorder)
                        .snapshotSafeText(store.string(ExpiringLinkPolicy.endpointURLSettingID), placeholder: "https://…")
                        .frame(width: 210)
                }
                GSDivider()
                GSRow(symbol: "arrow.up.doc", title: "Upload HTTP method") {
                    GSPopup(
                        selection: store.stringBinding(ExpiringLinkPolicy.methodSettingID),
                        options: ExpiringLinkPolicy.methodChoices,
                        label: "Upload HTTP method"
                    )
                }
                GSDivider()
                GSRow(symbol: "link", title: "Public base URL (optional)") {
                    TextField("https://cdn.example.com/shares", text: store.stringBinding(ExpiringLinkPolicy.publicBaseURLSettingID))
                        .textFieldStyle(.roundedBorder)
                        .snapshotSafeText(store.string(ExpiringLinkPolicy.publicBaseURLSettingID), placeholder: "https://…")
                        .frame(width: 210)
                }
            }
        }

        GSCard("App Management (on demand)") {
            GSRow(symbol: "wrench.and.screwdriver", title: "App Management Suite", text: "Unified updates, Cleaner, Messaging Downloads, App Uninstaller, Homebrew, and TCP/UDP Ports.") {
                Button("Open App Management") { maintenance.openWindow(tab: .updates) }
                    .buttonStyle(GSButtonStyle())
            }
            GSDivider()
            GSRow(symbol: "arrow.down.circle", title: "Unified app updates", text: "Check Mac App Store, Homebrew, Sparkle appcasts, and GitHub Releases on demand.") {
                HStack(spacing: 8) {
                    Button("Check all") { maintenance.checkInstalledAppUpdates() }
                        .buttonStyle(GSButtonStyle())
                    if maintenance.appUpdates.contains(where: { $0.source == .homebrew || $0.source == .macAppStore }) {
                        Button("Update all") { maintenance.updateAllManagedApps() }
                            .buttonStyle(GSButtonStyle(prominent: true))
                    }
                    Button("Open") { maintenance.openWindow(tab: .updates) }
                        .buttonStyle(GSButtonStyle())
                }
            }
            if !maintenance.appUpdates.isEmpty {
                ForEach(maintenance.appUpdates.prefix(8)) { notice in
                    HStack {
                        Text("[\(notice.source.rawValue)] \(notice.appName)  \(notice.installedVersion) → \(notice.latestVersion)")
                            .font(GS.rowText.monospacedDigit())
                            .foregroundStyle(GS.text)
                            .lineLimit(1)
                        Spacer()
                        Button(notice.source == .sparkle || notice.source == .githubRelease ? "Download" : "Update") {
                            maintenance.runSingleUpdate(notice)
                        }
                        .buttonStyle(GSButtonStyle())
                    }
                    .padding(.leading, 42)
                    .padding(.vertical, 3)
                }
                if maintenance.appUpdates.count > 8 {
                    HStack {
                        Text("+\(maintenance.appUpdates.count - 8) more in App Management")
                            .font(GS.rowText.monospacedDigit())
                            .foregroundStyle(GS.secondary)
                        Spacer()
                    }
                    .padding(.leading, 42)
                    .padding(.vertical, 2)
                }
            }
            GSDivider()
            GSRow(symbol: "sparkles", title: "Cleaner & Messaging Downloads", text: "Inspect caches, logs, orphaned containers, and messaging attachments before moving to Trash.") {
                HStack(spacing: 8) {
                    Button("Open Cleaner") {
                        maintenance.openWindow(tab: .cleaner)
                        maintenance.scanCleanerCandidates()
                    }
                    .buttonStyle(GSButtonStyle())
                    Button("Messages") {
                        maintenance.openWindow(tab: .messages)
                        maintenance.scanMessagingDownloads()
                    }
                    .buttonStyle(GSButtonStyle())
                    Button("Review old caches") {
                        maintenance.openWindow(tab: .cleaner)
                        maintenance.scanCleanerCandidates(minAgeDays: 30)
                    }
                        .buttonStyle(GSButtonStyle())
                }
            }
            GSDivider()
            GSToggleRow(
                symbol: "bell",
                title: "Cleaner reminder",
                text: "Local reminder to review old caches in App Management; never deletes automatically.",
                isOn: store.boolBinding(MaintenanceModels.cleanerReminderEnabledSettingID)
            )
            if store.bool(MaintenanceModels.cleanerReminderEnabledSettingID) {
                GSDivider()
                GSRow(symbol: "calendar", title: "Reminder schedule", text: "Cadence for local Cleaner reminders.") {
                    GSPopup(
                        selection: store.stringBinding(MaintenanceModels.cleanerReminderIntervalSettingID),
                        options: MaintenanceModels.CleanerReminderInterval.allCases.map(\.rawValue),
                        label: "Reminder schedule"
                    )
                }
            }
            GSDivider()
            GSRow(symbol: "trash", title: "App Uninstaller", text: "Browse installed apps and preview all ~/Library leftovers before moving to Trash.") {
                HStack(spacing: 8) {
                    Button("Open Uninstaller") {
                        maintenance.openWindow(tab: .uninstaller)
                        maintenance.refreshInstalledApps()
                    }
                    .buttonStyle(GSButtonStyle())
                    Button("Choose app…") { pickAppToUninstall() }
                        .buttonStyle(GSButtonStyle())
                }
            }
            GSDivider()
            GSRow(symbol: "shippingbox", title: "Homebrew Manager", text: "Search, install, upgrade, and uninstall Homebrew formulae and casks on demand.") {
                HStack(spacing: 8) {
                    Button("Check Homebrew") { maintenance.checkHomebrew() }
                        .buttonStyle(GSButtonStyle())
                    Button("Open Homebrew") { maintenance.openWindow(tab: .homebrew) }
                        .buttonStyle(GSButtonStyle())
                }
            }
            if !maintenance.brewOutdated.isEmpty {
                ForEach(maintenance.brewOutdated.prefix(8)) { pkg in
                    HStack {
                        Text("\(pkg.name)  \(pkg.installedVersion) → \(pkg.currentVersion)")
                            .font(GS.rowText.monospacedDigit())
                            .foregroundStyle(GS.text)
                            .lineLimit(1)
                        Spacer()
                        Button("Upgrade") { maintenance.upgradeBrewItem(pkg) }
                            .buttonStyle(GSButtonStyle())
                    }
                    .padding(.leading, 42)
                    .padding(.vertical, 3)
                }
                if maintenance.brewOutdated.count > 8 {
                    HStack {
                        Text("+\(maintenance.brewOutdated.count - 8) more in App Management")
                            .font(GS.rowText.monospacedDigit())
                            .foregroundStyle(GS.secondary)
                        Spacer()
                    }
                    .padding(.leading, 42)
                    .padding(.vertical, 2)
                }
            }
            GSDivider()
            GSRow(symbol: "network", title: "Port Manager", text: "Search active TCP and UDP listeners, inspect command paths, stop or force quit.") {
                HStack(spacing: 8) {
                    Button("Scan ports") { maintenance.refreshPorts() }
                        .buttonStyle(GSButtonStyle())
                    Button("Open Ports") {
                        maintenance.openWindow(tab: .ports)
                        maintenance.refreshPorts()
                    }
                    .buttonStyle(GSButtonStyle())
                }
            }
            if !maintenance.ports.isEmpty {
                ForEach(maintenance.ports.prefix(8)) { item in
                    HStack {
                        Text("\(item.protocolKind.rawValue) :\(item.port)  \(item.processName) (PID \(item.pid))")
                            .font(GS.rowText.monospacedDigit())
                            .foregroundStyle(GS.text)
                            .lineLimit(1)
                        Spacer()
                        if item.canSafelyStop {
                            Button("Stop") { maintenance.stopPort(pid: item.pid) }
                                .buttonStyle(GSButtonStyle())
                            Button("Force Kill") { maintenance.forceKillPort(pid: item.pid) }
                                .buttonStyle(GSButtonStyle(destructive: true))
                        }
                    }
                    .padding(.leading, 42)
                    .padding(.vertical, 3)
                }
                if maintenance.ports.count > 8 {
                    HStack {
                        Text("+\(maintenance.ports.count - 8) more in App Management")
                            .font(GS.rowText.monospacedDigit())
                            .foregroundStyle(GS.secondary)
                        Spacer()
                    }
                    .padding(.leading, 42)
                    .padding(.vertical, 2)
                }
            }
            GSDivider()
            GSRow(symbol: "cpu", title: "Process Killer", text: "Search running processes by CPU, memory, or PID, stop gracefully or force kill with confirmation.") {
                Button("Open Processes") {
                    maintenance.openWindow(tab: .processes)
                    maintenance.refreshProcesses()
                }
                .buttonStyle(GSButtonStyle())
            }
            if let busy = maintenance.busyMessage {
                GSInfo(text: busy)
            } else if let status = maintenance.lastStatus {
                GSInfo(text: status)
            }
        }
    }

    private func applyHubPreset(_ preset: UtilityHubPolicy.Preset) {
        let plan = UtilityHubPolicy.plan(applying: preset) { store.bool($0) }
        for id in plan.toEnable { store.set(id, "true") }
        for id in plan.toDisable { store.set(id, "false") }
        hubStatusMessage = "Applied \(preset.rawValue): enabled \(plan.toEnable.count), disabled \(plan.toDisable.count)."
    }

    private func exportSettingsBackup() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "zeus-settings.json"
        panel.allowedContentTypes = [.json]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try store.exportJSON()
            try data.write(to: url, options: .atomic)
            hubStatusMessage = "Exported settings backup to \(url.lastPathComponent)."
        } catch {
            hubStatusMessage = "Export failed: \(error.localizedDescription)"
        }
    }

    private func importSettingsBackup() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.json]
        panel.prompt = "Import"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try Data(contentsOf: url)
            let count = try store.importJSON(data, dryRun: false)
            hubStatusMessage = "Imported \(count) settings from \(url.lastPathComponent)."
        } catch {
            hubStatusMessage = "Import failed: \(error.localizedDescription)"
        }
    }

    private func pickFolder(for settingID: String) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        store.set(settingID, url.path)
    }

    private func pickImageFile(for settingID: String) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        store.set(settingID, url.path)
    }

    private func pickAppToUninstall() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = "Review"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        maintenance.previewUninstall(appURL: url)
    }

    private func pickDMGToInstall() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.diskImage]
        panel.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        panel.prompt = "Install"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        FinderUtilityController.shared.installDMG(at: url) { _ in }
    }
}

/// Interactive 4-point custom temperature-to-fan-percent editor persisted in `fan.customCurvePoints`.
@MainActor
private struct CustomFanCurveSection: View {
    private var store: SettingsStore { .shared }

    private var points: [FanControlPolicy.CurvePoint] {
        FanControlPolicy.parseCustomCurve(store.string(FanControlPolicy.customCurvePointsSettingID))
    }

    private func updatePoint(at index: Int, tempC: Double? = nil, fraction: Double? = nil) {
        var copy = points
        guard copy.indices.contains(index) else { return }
        let cur = copy[index]
        copy[index] = FanControlPolicy.CurvePoint(
            tempC: tempC ?? cur.tempC,
            fraction: fraction ?? cur.fraction
        )
        store.set(FanControlPolicy.customCurvePointsSettingID, FanControlPolicy.serializeCustomCurve(copy))
    }

    var body: some View {
        let pts = points
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Custom temperature curve points")
                    .font(GS.rowText.weight(.semibold))
                    .foregroundStyle(GS.text)
                Spacer()
                Button("Reset Balanced") {
                    let defaults = FanControlPolicy.Preset.balanced.points.map {
                        FanControlPolicy.CurvePoint(tempC: $0.tempC, fraction: $0.fraction)
                    }
                    store.set(FanControlPolicy.customCurvePointsSettingID, FanControlPolicy.serializeCustomCurve(defaults))
                }
                .buttonStyle(GSButtonStyle())
            }
            ForEach(Array(pts.enumerated()), id: \.offset) { idx, pt in
                HStack(spacing: 8) {
                    Text("\(Int(pt.tempC.rounded()))°C")
                        .font(GS.rowText.monospacedDigit())
                        .foregroundStyle(GS.text)
                        .frame(width: 42, alignment: .trailing)
                    Slider(
                        value: Binding(
                            get: { pt.tempC },
                            set: { updatePoint(at: idx, tempC: $0) }
                        ),
                        in: 35...92,
                        step: 1
                    )
                    .frame(width: 110)
                    Slider(
                        value: Binding(
                            get: { pt.fraction * 100.0 },
                            set: { updatePoint(at: idx, fraction: $0 / 100.0) }
                        ),
                        in: 0...100,
                        step: 5
                    )
                    .frame(width: 110)
                    Text("\(Int((pt.fraction * 100).rounded()))%")
                        .font(GS.rowText.monospacedDigit())
                        .foregroundStyle(GS.secondary)
                        .frame(width: 38, alignment: .trailing)
                }
            }
        }
        .padding(.leading, 42)
        .padding(.vertical, 6)
    }
}

/// Per-fan manual RPM sliders persisted in `fan.perFanManualRPM`.
@MainActor
private struct PerFanManualSection: View {
    private var store: SettingsStore { .shared }
    private var fanController: FanControlController { .shared }

    var body: some View {
        let overrides = FanControlPolicy.parsePerFanManual(store.string(FanControlPolicy.perFanManualRPMSettingID))
        let fans = fanController.fans
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Per-fan manual overrides")
                    .font(GS.rowText.weight(.semibold))
                    .foregroundStyle(GS.text)
                Spacer()
                if !overrides.isEmpty {
                    Button("Clear overrides") {
                        store.set(FanControlPolicy.perFanManualRPMSettingID, "")
                    }
                    .buttonStyle(GSButtonStyle())
                }
            }
            if fans.isEmpty {
                TextField("0:3200,1:2800", text: store.stringBinding(FanControlPolicy.perFanManualRPMSettingID))
                    .textFieldStyle(.roundedBorder)
                    .snapshotSafeText(store.string(FanControlPolicy.perFanManualRPMSettingID), placeholder: "0:3200,1:2800")
                    .frame(width: 190)
            } else {
                ForEach(fans) { fan in
                    let minR = Double(max(500, fan.minRPM))
                    let maxR = max(minR + 500, Double(fan.maxRPM))
                    let current = Double(overrides[fan.index] ?? Int(fanController.manualRPM.rounded()))
                    HStack(spacing: 8) {
                        Text(fan.label)
                            .font(GS.rowText)
                            .foregroundStyle(GS.text)
                            .frame(width: 72, alignment: .leading)
                        Slider(
                            value: Binding(
                                get: { min(maxR, max(minR, current)) },
                                set: { val in
                                    var next = overrides
                                    next[fan.index] = Int(val.rounded())
                                    store.set(FanControlPolicy.perFanManualRPMSettingID, FanControlPolicy.serializePerFanManual(next))
                                }
                            ),
                            in: minR...maxR,
                            step: 100
                        )
                        .frame(width: 150)
                        Text("\(Int(current.rounded())) RPM")
                            .font(GS.rowText.monospacedDigit())
                            .foregroundStyle(GS.secondary)
                            .frame(width: 68, alignment: .trailing)
                    }
                }
            }
        }
        .padding(.leading, 42)
        .padding(.vertical, 6)
    }
}

/// Interactive controls for Notch Screen Region Watch rule, match text/threshold, and region selection.
@MainActor
private struct NotchWatchControlsSection: View {
    private var watch: NotchWatchController { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text("Watch rule")
                    .font(GS.rowText)
                    .foregroundStyle(GS.text)
                Picker("Watch rule", selection: Binding(
                    get: { watch.rule },
                    set: { watch.setRule($0) }
                )) {
                    ForEach(NotchWatchPolicy.Rule.allCases, id: \.self) { rule in
                        Text(rule.rawValue).tag(rule)
                    }
                }
                .labelsHidden()
                .frame(width: 150)
                Spacer()
                if watch.isWatching {
                    Button("Stop Watching") { watch.stopWatching() }
                        .buttonStyle(GSButtonStyle(destructive: true))
                } else {
                    Button("Select Region…") {
                        if let tb = NotchControllerBridge.controller?.topBar {
                            watch.startRegionSelection(topBar: tb)
                        }
                    }
                    .buttonStyle(GSButtonStyle())
                }
            }
            if watch.rule == .contains {
                HStack(spacing: 8) {
                    Text("Match text")
                        .font(GS.rowText)
                        .foregroundStyle(GS.secondary)
                    TextField("Build Succeeded", text: Binding(
                        get: { watch.matchText },
                        set: { watch.matchText = $0 }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 190)
                }
            } else if watch.rule == .reaches {
                HStack(spacing: 8) {
                    Text("Target number")
                        .font(GS.rowText)
                        .foregroundStyle(GS.secondary)
                    TextField("100", text: Binding(
                        get: { watch.thresholdText },
                        set: { watch.thresholdText = $0 }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 100)
                }
            }
            if watch.isWatching {
                Text("Watching selected region every 2 s…")
                    .font(GS.rowText)
                    .foregroundStyle(GS.secondary)
            } else if let last = watch.lastTriggerSummary {
                Text("Last trigger: \(last)")
                    .font(GS.rowText)
                    .foregroundStyle(GS.secondary)
            }
        }
        .padding(.leading, 42)
        .padding(.vertical, 6)
    }
}

/// Custom Radial Menu profile creator and manager persisted in `radial-profiles.json`.
@MainActor
private struct CustomRadialProfilesSection: View {
    private var quick: QuickUtilitiesController { .shared }
    @State private var newName = ""
    @State private var sectorTitle = ""
    @State private var sectorKind: RadialMenuProfilePolicy.SectorKind = .shortcut
    @State private var sectorTarget = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Custom radial profiles")
                .font(GS.rowText.weight(.semibold))
                .foregroundStyle(GS.text)
            HStack(spacing: 6) {
                TextField("Profile name", text: $newName)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 110)
                TextField("Action title", text: $sectorTitle)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 100)
                Picker("Kind", selection: $sectorKind) {
                    Text("Shortcut").tag(RadialMenuProfilePolicy.SectorKind.shortcut)
                    Text("App").tag(RadialMenuProfilePolicy.SectorKind.app)
                }
                .labelsHidden()
                .frame(width: 85)
                TextField(sectorKind == .app ? "com.apple.Safari" : "Shortcut name", text: $sectorTarget)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 130)
                Button("Add") {
                    let pName = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                    let sTitle = sectorTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                    let sTarget = sectorTarget.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !pName.isEmpty, !sTitle.isEmpty, !sTarget.isEmpty else { return }
                    quick.ensureCustomRadialProfilesLoaded()
                    var existing = quick.customRadialProfiles.first(where: { $0.name == pName })
                        ?? RadialMenuProfilePolicy.CustomProfile(name: pName, sectors: [])
                    let sym = sectorKind == .app ? "app.badge" : "bolt.fill"
                    existing.sectors.append(RadialMenuProfilePolicy.Sector(
                        id: "custom-\(UUID().uuidString.prefix(8))",
                        title: sTitle,
                        symbol: sym,
                        kind: sectorKind,
                        target: sTarget
                    ))
                    quick.saveCustomRadialProfile(existing)
                    sectorTitle = ""
                    sectorTarget = ""
                }
                .buttonStyle(GSButtonStyle())
            }
            ForEach(quick.customRadialProfiles) { profile in
                HStack(spacing: 8) {
                    Text("\(profile.name) (\(profile.sectors.count) actions)")
                        .font(GS.rowText)
                        .foregroundStyle(GS.text)
                    Spacer()
                    Button("Use") {
                        SettingsStore.shared.set(RadialMenuGeometry.profileSettingID, profile.name)
                    }
                    .buttonStyle(GSButtonStyle())
                    Button("Delete") {
                        quick.deleteCustomRadialProfile(id: profile.id)
                    }
                    .buttonStyle(GSButtonStyle(destructive: true))
                }
            }
        }
        .padding(.leading, 42)
        .padding(.vertical, 6)
        .onAppear {
            if !TopBarStyle.isSnapshot { quick.ensureCustomRadialProfilesLoaded() }
        }
    }
}

/// CRUD manager for Command Bar saved scripts (`saved-scripts.json`, explicit confirmation on run).
@MainActor
private struct SavedScriptsSection: View {
    @State private var scriptName = ""
    @State private var scriptCommand = ""
    @State private var revision = 0

    private var scripts: [CommandBarEngine.SavedScript] {
        _ = revision
        return CommandBarController.shared.savedScripts()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Command Bar saved scripts")
                .font(GS.rowText.weight(.semibold))
                .foregroundStyle(GS.text)
            HStack(spacing: 6) {
                TextField("Name", text: $scriptName)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 120)
                TextField("Shell command (e.g. say hello)", text: $scriptCommand)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 220)
                Button("Save Script") {
                    CommandBarController.shared.saveScript(
                        name: scriptName,
                        command: scriptCommand,
                        requiresConfirmation: true
                    )
                    scriptName = ""
                    scriptCommand = ""
                    revision += 1
                }
                .buttonStyle(GSButtonStyle())
            }
            ForEach(scripts) { script in
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(script.name)
                            .font(GS.rowText.weight(.medium))
                            .foregroundStyle(GS.text)
                        Text(script.command)
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(GS.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Button("Run") {
                        CommandBarController.shared.runSavedScript(
                            id: script.id.uuidString,
                            topBar: NotchControllerBridge.controller?.topBar
                        )
                    }
                    .buttonStyle(GSButtonStyle())
                    Button("Delete") {
                        CommandBarController.shared.deleteScript(id: script.id)
                        revision += 1
                    }
                    .buttonStyle(GSButtonStyle(destructive: true))
                }
            }
        }
        .padding(.leading, 42)
        .padding(.vertical, 6)
    }
}

/// Reorderable connected output & input priority lists for automatic audio device switching.
@MainActor
private struct AudioPriorityOrderSection: View {
    private var priority: AudioPriorityController { .shared }

    var body: some View {
        let outputs = AudioPriorityPolicy.mergedOrder(saved: priority.outputOrder, connected: priority.connectedOutputs)
        let inputs = AudioPriorityPolicy.mergedOrder(saved: priority.inputOrder, connected: priority.connectedInputs)
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Output priority (highest first)")
                    .font(GS.rowText.weight(.semibold))
                    .foregroundStyle(GS.text)
                Spacer()
                Button("Refresh") { priority.refreshConnectedDevices() }
                    .buttonStyle(GSButtonStyle())
                Button("Apply now") { priority.applyPriorityNow() }
                    .buttonStyle(GSButtonStyle())
            }
            if outputs.isEmpty {
                Text("No output devices detected.")
                    .font(GS.rowText)
                    .foregroundStyle(GS.secondary)
            } else {
                ForEach(Array(outputs.enumerated()), id: \.offset) { idx, entry in
                    priorityRow(index: idx, count: outputs.count, label: entry) { delta in
                        priority.moveOutput(index: idx, delta: delta)
                    }
                }
            }
            Text("Input priority (highest first)")
                .font(GS.rowText.weight(.semibold))
                .foregroundStyle(GS.text)
                .padding(.top, 4)
            if inputs.isEmpty {
                Text("No input devices detected.")
                    .font(GS.rowText)
                    .foregroundStyle(GS.secondary)
            } else {
                ForEach(Array(inputs.enumerated()), id: \.offset) { idx, entry in
                    priorityRow(index: idx, count: inputs.count, label: entry) { delta in
                        priority.moveInput(index: idx, delta: delta)
                    }
                }
            }
            if let note = priority.lastSwitchNote {
                Text(note)
                    .font(GS.rowText)
                    .foregroundStyle(GS.secondary)
            }
        }
        .padding(.leading, 42)
        .padding(.vertical, 8)
        .onAppear {
            if !TopBarStyle.isSnapshot {
                priority.reloadSavedOrders()
                priority.refreshConnectedDevices()
            }
        }
    }

    private func priorityRow(index: Int, count: Int, label: String, onMove: @escaping (Int) -> Void) -> some View {
        HStack(spacing: 6) {
            Text("\(index + 1).")
                .font(GS.rowText.monospacedDigit())
                .foregroundStyle(GS.secondary)
                .frame(width: 20, alignment: .trailing)
            Text(label)
                .font(GS.rowText)
                .foregroundStyle(GS.text)
                .lineLimit(1)
            Spacer()
            Button {
                onMove(-1)
            } label: {
                Image(systemName: "chevron.up")
            }
            .buttonStyle(GSButtonStyle())
            .disabled(index == 0)
            .accessibilityLabel("Move \(label) higher in priority")
            Button {
                onMove(1)
            } label: {
                Image(systemName: "chevron.down")
            }
            .buttonStyle(GSButtonStyle())
            .disabled(index >= count - 1)
            .accessibilityLabel("Move \(label) lower in priority")
        }
    }
}
