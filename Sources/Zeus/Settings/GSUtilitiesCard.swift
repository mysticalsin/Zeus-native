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

    var body: some View {
        GSCard("Clipboard & Sound") {
            GSToggleRow(
                symbol: "clock.arrow.circlepath",
                title: "Auto-clear clipboard",
                text: "Clears the system pasteboard after the chosen time if nothing newer was copied.",
                isOn: store.boolBinding("clipboard.autoClear")
            )
            GSDivider()
            GSRow(symbol: "timer", title: "Clear clipboard after", text: "Applies only while auto-clear is on.") {
                GSPopup(
                    selection: store.stringBinding("clipboard.autoClearMinutes"),
                    options: ClipboardAutoClearPolicy.durationChoices
                )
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
                symbol: "headphones",
                title: "Lower speaker volume when headphones unplug",
                text: "Drops Mac speakers to 40% when headphones disconnect so speakers stay quiet.",
                isOn: store.boolBinding("audio.headphoneQuiet")
            )
            GSDivider()
            GSToggleRow(
                symbol: "music.note.slash",
                title: "Block accidental Apple Music launches",
                text: "Stops media keys and Bluetooth accessories from launching Apple Music when no player is running.",
                isOn: store.boolBinding("music.blockAutoLaunch")
            )
            if store.bool("music.blockAutoLaunch") {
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
            DisplayDeskControlsCard()
                .padding(.vertical, 6)
        }

        GSCard("Dock, Mouse & Finder") {
            GSToggleRow(
                symbol: "dock.rectangle",
                title: "Dock window previews",
                text: "Hovering a running app on the Dock shows a clickable window strip. Needs Accessibility.",
                isOn: store.boolBinding("dock.preview")
            )
            GSDivider()
            GSToggleRow(
                symbol: "cursorarrow.click.2",
                title: "Dock icon click and scroll actions",
                text: "Middle-click quits an app, scroll down minimizes windows, scroll up raises or hides it.",
                isOn: store.boolBinding("dock.clickActions")
            )
            GSDivider()
            GSToggleRow(
                symbol: "computermouse",
                title: "Reverse external mouse scroll wheel",
                text: "Flips notched external mouse wheel direction while leaving trackpad scrolling native.",
                isOn: store.boolBinding("mouse.reverseWheel")
            )
            GSDivider()
            GSToggleRow(
                symbol: "scroll",
                title: "Smooth external mouse wheel",
                text: "Applies smoother stepping to notched external mouse wheels without altering trackpad gestures.",
                isOn: store.boolBinding("mouse.smoothScroll")
            )
            GSDivider()
            GSToggleRow(
                symbol: "arrow.left.and.right.circle",
                title: "Linear mouse acceleration",
                text: "Uses a consistent response curve for external mouse movement.",
                isOn: store.boolBinding("mouse.linearAccel")
            )
            GSDivider()
            GSToggleRow(
                symbol: "arrow.uturn.backward.circle",
                title: "Mouse side buttons for Back and Forward",
                text: "Maps mouse buttons 3 and 4 to Command+[ and Command+].",
                isOn: store.boolBinding("mouse.sideButtons")
            )
            GSDivider()
            GSToggleRow(
                symbol: "hand.tap",
                title: "Debounce unintended double-clicks",
                text: "Drops accidental hardware switch bounces within 45 ms.",
                isOn: store.boolBinding("mouse.debounce")
            )
            GSDivider()
            GSToggleRow(
                symbol: "scissors",
                title: "Finder cut and paste (Command+X, Command+V)",
                text: "Moves selected files in Finder when not editing a filename or text field.",
                isOn: store.boolBinding("finder.cutPaste")
            )
            GSDivider()
            GSToggleRow(
                symbol: "opticaldiscdrive",
                title: "Disk image (.dmg) install action on Shelf",
                text: "Adds an explicit Install app from DMG menu action for disk images on the Shelf, keeping a rollback copy before replacing.",
                isOn: store.boolBinding("finder.dmgInstall")
            )
            if store.bool("finder.dmgInstall") {
                HStack {
                    Spacer()
                    Button("Install disk image (.dmg)...") { pickDMGToInstall() }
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
                title: "Machine load, GPU, fan, and network alerts",
                text: "Shows notch alerts on sustained high CPU/GPU load, high fan speed, heat, or lost network while Machine is active.",
                isOn: store.boolBinding("machine.alerts")
            )
        }

        GSCard("Maintenance (on demand)") {
            GSRow(symbol: "network", title: "Listening ports", text: "Inspect TCP ports listening on this Mac and stop non-system listeners.") {
                Button("Scan ports") { maintenance.refreshPorts() }
                    .buttonStyle(GSButtonStyle())
            }
            if !maintenance.ports.isEmpty {
                ForEach(maintenance.ports.prefix(8)) { item in
                    HStack {
                        Text(":\(item.port)  \(item.processName) (PID \(item.pid))")
                            .font(GS.rowText.monospacedDigit())
                            .foregroundStyle(GS.text)
                            .lineLimit(1)
                        Spacer()
                        if item.canSafelyStop {
                            Button("Stop") { maintenance.stopPort(pid: item.pid) }
                                .buttonStyle(GSButtonStyle())
                        }
                    }
                    .padding(.leading, 42)
                    .padding(.vertical, 3)
                }
            }
            GSDivider()
            GSRow(symbol: "shippingbox", title: "Homebrew packages", text: "Check outdated Homebrew formulae and casks on demand.") {
                Button("Check Homebrew") { maintenance.checkHomebrew() }
                    .buttonStyle(GSButtonStyle())
            }
            if !maintenance.brewOutdated.isEmpty {
                ForEach(maintenance.brewOutdated.prefix(8)) { pkg in
                    HStack {
                        Text("\(pkg.name)  \(pkg.installedVersion) -> \(pkg.currentVersion)")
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
            }
            GSDivider()
            GSRow(symbol: "arrow.down.circle", title: "Third-party app updates", text: "Check installed Sparkle apps over HTTPS on demand.") {
                Button("Check apps") { maintenance.checkInstalledAppUpdates() }
                    .buttonStyle(GSButtonStyle())
            }
            if !maintenance.appUpdates.isEmpty {
                ForEach(maintenance.appUpdates.prefix(8)) { notice in
                    HStack {
                        Text("\(notice.appName)  \(notice.installedVersion) -> \(notice.latestVersion)")
                            .font(GS.rowText.monospacedDigit())
                            .foregroundStyle(GS.text)
                            .lineLimit(1)
                        Spacer()
                        if let url = URL(string: notice.downloadURL) {
                            Button("Download") { NSWorkspace.shared.open(url) }
                                .buttonStyle(GSButtonStyle())
                        }
                    }
                    .padding(.leading, 42)
                    .padding(.vertical, 3)
                }
            }
            GSDivider()
            GSRow(symbol: "trash", title: "Cleaner & App Uninstaller", text: "Trash-only cleanup: moves old caches or an app and its ~/Library leftovers to Trash.") {
                HStack(spacing: 8) {
                    Button("Clean old caches") { maintenance.cleanOldUserCaches() }
                        .buttonStyle(GSButtonStyle())
                    Button("Uninstall app...") { pickAppToUninstall() }
                        .buttonStyle(GSButtonStyle())
                }
            }
            if let busy = maintenance.busyMessage {
                GSInfo(text: busy)
            } else if let status = maintenance.lastStatus {
                GSInfo(text: status)
            }
        }
    }

    private func pickAppToUninstall() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = "Move to Trash"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        maintenance.uninstallAppToTrash(appURL: url, includeLeftovers: true)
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
