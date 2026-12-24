import AppKit
import ApplicationServices
import CoreGraphics
import Darwin
import Foundation
import Observation
import os
import SwiftUI
import ZeusCore

/// Opt-in Finder utilities:
/// - Finder Cut & Paste (`Cmd+X` -> `Cmd+Option+V`), F2 inline rename, Paste Image as PNG
/// - Finder New File templates (built-in + custom user templates folder, non-blocking picker)
/// - Explicit and watched `.dmg` app installer with rollback preservation and non-blocking offer panel
///
/// Launches off (`finder.cutPaste`, `finder.f2Rename`, `finder.pasteImageAsPNG`, `finder.newFile`,
/// `finder.dmgInstall`, `finder.dmgAutoWatch` default false). Text fields and rename editors
/// in Finder are detected via Accessibility and always left untouched.
@MainActor
@Observable
final class FinderUtilityController {
    static let shared = FinderUtilityController()

    private static let accessibilityKey = "utilities.finder"

    struct MountedDMGOffer: Equatable, Sendable {
        var volumePath: String
        var appName: String
        var backingDMGPath: String?
        var requiresExplicitTrashConfirmation: Bool
    }

    private(set) var lastInstallStatus: String?
    private(set) var pendingDMGOffer: MountedDMGOffer?
    private(set) var newFileDirectoryPath: String = ""
    private(set) var newFileUsingFallback = false
    private(set) var newFileTemplates: [FinderNewFilePolicy.Template] = FinderNewFilePolicy.builtInTemplates
    var newFileNameInput: String = ""

    @ObservationIgnored private let state = FinderCutTapState()
    @ObservationIgnored private var runner: FinderCutTapRunner?
    @ObservationIgnored private var activationObserver: NSObjectProtocol?
    @ObservationIgnored private var mountObserver: NSObjectProtocol?
    @ObservationIgnored private var dmgOfferPanel: NSPanel?
    @ObservationIgnored private var newFilePanel: BorderlessKeyPanel?
    @ObservationIgnored private var newFileEscapeMonitor: Any?
    @ObservationIgnored private weak var activeTopBar: TopBarModel?

    static var customTemplatesDirectory: URL {
        ZeusPaths.supportDirectory.appendingPathComponent("FinderTemplates", isDirectory: true)
    }

    func sync() {
        guard !TopBarStyle.isSnapshot, !StartupPolicy.current.isQA else {
            stop()
            return
        }
        let store = SettingsStore.shared
        let cutPaste = store.bool(FinderCutPastePolicy.settingID)
        let f2Rename = store.bool(FinderCutPastePolicy.f2RenameSettingID)
        let pasteImage = store.bool(FinderCutPastePolicy.pasteImageAsPNGSettingID)
        let newFileEnabled = store.bool(FinderNewFilePolicy.settingID)
        let dmgAutoWatch = store.bool(DMGInstallPolicy.autoWatchSettingID)

        if !newFileEnabled {
            closeNewFilePicker()
        }
        syncMountWatcher(enabled: dmgAutoWatch)

        let tapNeeded = cutPaste || f2Rename || pasteImage
        state.setConfig(cutPaste: cutPaste, f2Rename: f2Rename, pasteImageAsPNG: pasteImage)
        guard tapNeeded else {
            stopTapAndActivationOnly()
            return
        }
        let front = NSWorkspace.shared.frontmostApplication
        state.setFrontApp(bundleID: front?.bundleIdentifier, pid: front?.processIdentifier ?? 0)
        if activationObserver == nil {
            activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                let bundleID = app?.bundleIdentifier
                let pid = app?.processIdentifier ?? 0
                MainActor.assumeIsolated {
                    self?.state.setFrontApp(bundleID: bundleID, pid: pid)
                }
            }
        }
        guard AccessibilityGate.trusted else {
            stopTapOnly()
            AccessibilityGate.whenTrusted(key: Self.accessibilityKey) { [weak self] in
                self?.sync()
            }
            return
        }
        if runner == nil {
            let created = FinderCutTapRunner(state: state) {
                Task { @MainActor in
                    FinderUtilityController.shared.pasteClipboardImageIntoFinder()
                }
            }
            runner = created
            created.start()
        }
    }

    func updateClipboardImageState(_ hasImageWithoutFiles: Bool) {
        state.setClipboardHasImageWithoutFiles(hasImageWithoutFiles)
    }

    func stop() {
        stopTapAndActivationOnly()
        syncMountWatcher(enabled: false)
        dismissDMGOfferPanel()
        closeNewFilePicker()
    }

    private func stopTapAndActivationOnly() {
        stopTapOnly()
        if let activationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(activationObserver)
            self.activationObserver = nil
        }
        AccessibilityGate.cancelWaiting(key: Self.accessibilityKey)
        state.clear()
    }

    private func stopTapOnly() {
        runner?.stop()
        runner = nil
    }

    // MARK: Finder New File Templates

    func availableTemplates() -> [FinderNewFilePolicy.Template] {
        var combined = FinderNewFilePolicy.builtInTemplates
        let fm = FileManager.default
        let dir = Self.customTemplatesDirectory
        if let urls = try? fm.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) {
            for url in urls.sorted(by: { $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending }) {
                let isRegular = (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) ?? false
                guard isRegular else { continue }
                let stem = url.deletingPathExtension().lastPathComponent
                let ext = url.pathExtension
                combined.append(FinderNewFilePolicy.Template(
                    id: "custom:\(url.lastPathComponent)",
                    title: stem,
                    fileExtension: ext,
                    defaultBaseName: stem,
                    symbol: "doc.badge.plus",
                    initialContent: "",
                    customSourcePath: url.path
                ))
            }
        }
        return combined
    }

    func openCustomTemplatesFolder() {
        let dir = Self.customTemplatesDirectory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        NSWorkspace.shared.open(dir)
    }

    func openNewFilePicker(topBar: TopBarModel?) {
        guard !TopBarStyle.isSnapshot else { return }
        activeTopBar = topBar
        newFileTemplates = availableTemplates()
        newFileNameInput = ""
        Task { @MainActor [weak self] in
            let dirInfo = await Task.detached(priority: .userInitiated) {
                await Self.activeFinderDirectoryInfo()
            }.value
            guard let self else { return }
            self.newFileDirectoryPath = dirInfo.url.path
            self.newFileUsingFallback = dirInfo.usedFallback
            self.presentNewFilePanel()
        }
    }

    func closeNewFilePicker() {
        if let newFileEscapeMonitor { NSEvent.removeMonitor(newFileEscapeMonitor) }
        newFileEscapeMonitor = nil
        newFilePanel?.orderOut(nil)
    }

    func createDefaultNewFile(topBar: TopBarModel? = nil) {
        let templates = availableTemplates()
        let preferredTitle = SettingsStore.shared.string(FinderNewFilePolicy.defaultTemplateSettingID)
        let chosen = templates.first(where: { $0.title == preferredTitle }) ?? templates[0]
        createNewFile(template: chosen, customName: newFileNameInput, topBar: topBar ?? activeTopBar)
    }

    func createNewFile(
        template: FinderNewFilePolicy.Template,
        customName: String? = nil,
        topBar: TopBarModel? = nil
    ) {
        let notifyTopBar = topBar ?? activeTopBar
        closeNewFilePicker()
        let presetDir = newFileDirectoryPath
        let fallbackFlag = newFileUsingFallback
        let rawName = (customName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        Task { @MainActor [weak self] in
            let result: (url: URL?, usedFallback: Bool, errorMessage: String?) = await Task.detached(priority: .userInitiated) {
                let targetDir: URL
                let usedFallback: Bool
                if !presetDir.isEmpty && FileManager.default.fileExists(atPath: presetDir) {
                    targetDir = URL(fileURLWithPath: presetDir, isDirectory: true)
                    usedFallback = fallbackFlag
                } else {
                    let resolved = await Self.activeFinderDirectoryInfo()
                    targetDir = resolved.url
                    usedFallback = resolved.usedFallback
                }
                let fm = FileManager.default
                let existing = Set((try? fm.contentsOfDirectory(atPath: targetDir.path)) ?? [])
                let baseName = rawName.isEmpty ? template.defaultBaseName : rawName
                let fileName = FinderNewFilePolicy.uniqueFileName(
                    baseName: baseName,
                    fileExtension: template.fileExtension,
                    existingNames: existing
                )
                let destination = targetDir.appendingPathComponent(fileName)
                do {
                    if let customSource = template.customSourcePath, fm.fileExists(atPath: customSource) {
                        try fm.copyItem(at: URL(fileURLWithPath: customSource), to: destination)
                    } else {
                        let data = Data(template.initialContent.utf8)
                        try data.write(to: destination, options: .atomic)
                        if template.fileExtension == "sh" {
                            try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: destination.path)
                        }
                    }
                    return (destination, usedFallback, nil)
                } catch {
                    return (nil, usedFallback, error.localizedDescription)
                }
            }.value
            guard let self else { return }
            if let createdURL = result.url {
                let msg = result.usedFallback
                    ? "Created \(createdURL.lastPathComponent) on Desktop (grant Finder Automation to target open Finder folders)."
                    : "Created \(createdURL.lastPathComponent)."
                self.lastInstallStatus = msg
                notifyTopBar?.show(.hint(msg))
                NSWorkspace.shared.activateFileViewerSelecting([createdURL])
            } else {
                let msg = "Could not create file: \(result.errorMessage ?? "permission denied")."
                self.lastInstallStatus = msg
                notifyTopBar?.show(.hint(msg))
            }
        }
    }

    private func presentNewFilePanel() {
        let size = NSSize(width: 420, height: 320)
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        let origin: NSPoint
        if let visible = screen?.visibleFrame {
            origin = NSPoint(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2 + 40)
        } else {
            origin = NSPoint(x: 320, y: 360)
        }
        let rect = NSRect(origin: origin, size: size)
        let target = newFilePanel ?? BorderlessKeyPanel(
            contentRect: rect,
            nonActivating: false,
            level: NSWindow.Level(rawValue: GlanceTopBar.windowLayer + 2)
        )
        newFilePanel = target
        target.onCancel = { [weak self] in self?.closeNewFilePicker() }
        target.setFrame(rect, display: false)
        target.contentView = FirstMouseHostingView(rootView: FinderNewFilePickerView(controller: self))
        ZeusWindowSharing.apply(to: target, visibleInShare: false, surface: .zeusStandard)
        NSApp.activate(ignoringOtherApps: true)
        target.makeKeyAndOrderFront(nil)
        if let newFileEscapeMonitor { NSEvent.removeMonitor(newFileEscapeMonitor) }
        let winNum = target.windowNumber
        newFileEscapeMonitor = Self.installNewFileEscapeMonitor(targetWindowNumber: winNum) { [weak self] in
            self?.closeNewFilePicker()
        }
    }

    private nonisolated static func installNewFileEscapeMonitor(
        targetWindowNumber: Int,
        _ onEscape: @escaping @MainActor @Sendable () -> Void
    ) -> Any? {
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard targetWindowNumber > 0, event.windowNumber == targetWindowNumber, event.keyCode == 53 else {
                return event
            }
            Task { @MainActor in onEscape() }
            return nil
        }
    }

    // MARK: Mounted DMG Auto-Watch (non-blocking panel + direct install from mounted volume)

    private func syncMountWatcher(enabled: Bool) {
        if enabled {
            guard mountObserver == nil else { return }
            mountObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didMountNotification,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                let url = notification.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL
                guard let url else { return }
                MainActor.assumeIsolated {
                    self?.inspectMountedVolume(at: url)
                }
            }
        } else if let mountObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(mountObserver)
            self.mountObserver = nil
            pendingDMGOffer = nil
            dismissDMGOfferPanel()
        }
    }

    private func inspectMountedVolume(at volumeURL: URL) {
        guard SettingsStore.shared.bool(DMGInstallPolicy.autoWatchSettingID) else { return }
        Task { @MainActor [weak self] in
            let offer = await Task.detached(priority: .utility) {
                await Self.evaluateMountedVolumeOffMain(volumeURL: volumeURL)
            }.value
            guard let self, let offer else { return }
            self.pendingDMGOffer = offer
            self.presentMountedDMGOffer(offer)
        }
    }

    private nonisolated static func evaluateMountedVolumeOffMain(volumeURL: URL) async -> MountedDMGOffer? {
        let fm = FileManager.default
        let volumePath = volumeURL.path
        let browsable = (try? volumeURL.resourceValues(forKeys: [.volumeIsBrowsableKey]).volumeIsBrowsable) ?? true
        guard browsable else { return nil }
        guard let entries = try? fm.contentsOfDirectory(atPath: volumePath) else { return nil }
        let backingImage = await backingImagePath(forMountPoint: volumePath)
        guard let backingImage else { return nil }
        let ancestorSentinels = DMGInstallPolicy.ancestorSentinelPaths(forBackingImagePath: backingImage)
        let ancestorOptOut = ancestorSentinels.contains { fm.fileExists(atPath: $0) }
        let hasQuarantine = getxattr(backingImage, "com.apple.quarantine", nil, 0, 0, 0) > 0
        let downloadsDir = fm.homeDirectoryForCurrentUser.appendingPathComponent("Downloads").path
        let decision = DMGInstallPolicy.evaluateMountedVolume(
            autoWatchEnabled: true,
            volumePath: volumePath,
            topLevelEntries: entries,
            backingImagePath: backingImage,
            downloadsDirectory: downloadsDir,
            hasQuarantineAttribute: hasQuarantine,
            volumeIsBrowsable: browsable,
            ancestorHasOptOutSentinel: ancestorOptOut
        )
        guard case .offerInstall(let appName, let needsConfirm) = decision else { return nil }
        return MountedDMGOffer(
            volumePath: volumePath,
            appName: appName,
            backingDMGPath: backingImage,
            requiresExplicitTrashConfirmation: needsConfirm
        )
    }

    private nonisolated static func backingImagePath(forMountPoint mountPoint: String) async -> String? {
        let info = await runProcess("/usr/bin/hdiutil", ["info", "-plist"], captureStdout: true)
        guard info.status == 0,
              let plist = try? PropertyListSerialization.propertyList(from: info.stdout, options: [], format: nil) as? [String: Any],
              let images = plist["images"] as? [[String: Any]] else { return nil }
        for image in images {
            guard let entities = image["system-entities"] as? [[String: Any]] else { continue }
            if entities.contains(where: { ($0["mount-point"] as? String) == mountPoint }) {
                return image["image-path"] as? String
            }
        }
        return nil
    }

    private func presentMountedDMGOffer(_ offer: MountedDMGOffer) {
        let size = NSSize(width: 396, height: 158)
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        let origin: NSPoint
        if let visible = screen?.visibleFrame {
            origin = NSPoint(x: visible.maxX - size.width - 20, y: visible.maxY - size.height - 20)
        } else {
            origin = NSPoint(x: 420, y: 520)
        }
        let rect = NSRect(origin: origin, size: size)
        let panel = dmgOfferPanel ?? makeOfferPanel(frame: rect)
        dmgOfferPanel = panel
        panel.setFrame(rect, display: false)
        panel.contentView = FirstMouseHostingView(rootView: DMGInstallOfferView(
            offer: offer,
            onInstallKeep: { [weak self] in
                self?.dismissDMGOfferPanel()
                self?.installAlreadyMountedDMG(offer: offer, trashDMG: false)
            },
            onInstallTrash: { [weak self] in
                self?.dismissDMGOfferPanel()
                self?.installAlreadyMountedDMG(offer: offer, trashDMG: true)
            },
            onCancel: { [weak self] in
                self?.dismissDMGOfferPanel()
            }
        ))
        ZeusWindowSharing.apply(to: panel, visibleInShare: false, surface: .zeusStandard)
        panel.orderFrontRegardless()
    }

    func dismissDMGOfferPanel() {
        pendingDMGOffer = nil
        dmgOfferPanel?.orderOut(nil)
    }

    private func makeOfferPanel(frame: NSRect) -> NSPanel {
        let panel = NSPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        ZeusWindowSharing.applyCurrent(to: panel)
        panel.animationBehavior = .none
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.floatingWindow)) + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        return panel
    }

    /// Installs directly from an already-mounted DMG volume without calling `hdiutil attach` a second time,
    /// preserving a rollback backup in `Support/Rollbacks`, detaching cleanly, and optionally trashing the `.dmg`.
    private func installAlreadyMountedDMG(offer: MountedDMGOffer, trashDMG: Bool) {
        lastInstallStatus = "Installing \(offer.appName)..."
        let dmgURL = offer.backingDMGPath.map { URL(fileURLWithPath: $0) }
        Task { @MainActor [weak self] in
            let message = await Task.detached(priority: .userInitiated) {
                await Self.performInstallFromMountPoint(
                    mountPoint: offer.volumePath,
                    dmgURL: dmgURL,
                    trashDMG: trashDMG
                )
            }.value
            self?.lastInstallStatus = message
            self?.activeTopBar?.show(.hint(message))
        }
    }

    /// Writes the clipboard image as a timestamped PNG into the active Finder window folder (or Desktop).
    func pasteClipboardImageIntoFinder() {
        let board = NSPasteboard.general
        guard let pngData = ClipboardMedia.readImagePNGData(board) else { return }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let baseName = "Image-\(formatter.string(from: Date()))"
        Task { @MainActor [weak self] in
            let result: (path: String?, usedFallback: Bool) = await Task.detached(priority: .userInitiated) {
                let dirInfo = await Self.activeFinderDirectoryInfo()
                let fm = FileManager.default
                var url = dirInfo.url.appendingPathComponent("\(baseName).png")
                var suffix = 2
                while fm.fileExists(atPath: url.path) {
                    url = dirInfo.url.appendingPathComponent("\(baseName)-\(suffix).png")
                    suffix += 1
                }
                do {
                    try pngData.write(to: url, options: .atomic)
                    return (url.path, dirInfo.usedFallback)
                } catch {
                    return (nil, dirInfo.usedFallback)
                }
            }.value
            if let savedPath = result.path {
                let name = URL(fileURLWithPath: savedPath).lastPathComponent
                let status = result.usedFallback
                    ? "Saved \(name) to Desktop (allow Finder Automation to save into open Finder windows)."
                    : "Saved \(name)"
                self?.lastInstallStatus = status
                self?.activeTopBar?.show(.hint(status))
            }
        }
    }

    private nonisolated static func activeFinderDirectoryInfo() async -> (url: URL, usedFallback: Bool) {
        let res = await runProcess(
            "/usr/bin/osascript",
            ["-e", "tell application \"Finder\" to if (count of Finder windows) > 0 then POSIX path of (target of front Finder window as alias)"],
            captureStdout: true
        )
        if res.status == 0,
           let raw = String(data: res.stdout, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !raw.isEmpty,
           FileManager.default.fileExists(atPath: raw) {
            return (URL(fileURLWithPath: raw, isDirectory: true), false)
        }
        return (FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop", isDirectory: true), true)
    }

    /// Explicit user-triggered `.dmg` install: mounts read-only with `-nobrowse`, preserves a rollback copy
    /// before replacing an existing `/Applications` bundle, copies `.app`, detaches volume, and optionally
    /// moves the `.dmg` to Trash. Never runs automatically or during tests.
    func installDMG(at dmgURL: URL, trashDMG: Bool = false, completion: @escaping @MainActor @Sendable (String) -> Void) {
        guard dmgURL.pathExtension.lowercased() == "dmg" else {
            let message = "Not a disk image."
            lastInstallStatus = message
            completion(message)
            return
        }
        lastInstallStatus = "Installing \(dmgURL.lastPathComponent)..."
        Task { @MainActor [weak self] in
            let message = await Task.detached(priority: .userInitiated) {
                await Self.performDMGInstall(dmgURL: dmgURL, trashDMG: trashDMG)
            }.value
            self?.lastInstallStatus = message
            completion(message)
        }
    }

    private nonisolated static func runProcess(_ executable: String, _ arguments: [String], captureStdout: Bool) async -> (status: Int32, stdout: Data) {
        guard let out = await TopBarProcessRunner.run(
            executable: executable,
            arguments: arguments,
            captureStdout: captureStdout
        ) else {
            return (-1, Data())
        }
        return (out.status, out.data)
    }

    private nonisolated static func performDMGInstall(dmgURL: URL, trashDMG: Bool) async -> String {
        let attachResult = await runProcess("/usr/bin/hdiutil", ["attach", dmgURL.path, "-nobrowse", "-readonly", "-plist"], captureStdout: true)
        guard attachResult.status == 0 else { return "Disk image failed to mount." }

        guard let plist = try? PropertyListSerialization.propertyList(from: attachResult.stdout, options: [], format: nil) as? [String: Any],
              let entities = plist["system-entities"] as? [[String: Any]],
              let mountPoint = entities.compactMap({ $0["mount-point"] as? String }).first else {
            return "Mounted volume not found."
        }
        return await performInstallFromMountPoint(mountPoint: mountPoint, dmgURL: dmgURL, trashDMG: trashDMG)
    }

    private nonisolated static func performInstallFromMountPoint(
        mountPoint: String,
        dmgURL: URL?,
        trashDMG: Bool
    ) async -> String {
        let detach: @Sendable () async -> Void = {
            let clean = await runProcess("/usr/bin/hdiutil", ["detach", mountPoint, "-quiet"], captureStdout: false)
            if clean.status != 0 {
                _ = await runProcess("/usr/bin/hdiutil", ["detach", mountPoint, "-force", "-quiet"], captureStdout: false)
            }
        }

        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(atPath: mountPoint),
              let appBundle = entries.first(where: { $0.hasSuffix(".app") && !$0.hasPrefix(".") }) else {
            await detach()
            return "No application found in disk image."
        }
        let sourcePath = (mountPoint as NSString).appendingPathComponent(appBundle)
        var srcStat = stat()
        guard lstat(sourcePath, &srcStat) == 0,
              (srcStat.st_mode & S_IFMT) == S_IFDIR else {
            await detach()
            return "Disk image app bundle is not a regular application directory."
        }
        let infoPlistPath = (sourcePath as NSString).appendingPathComponent("Contents/Info.plist")
        guard fm.fileExists(atPath: infoPlistPath),
              let sourceBundle = Bundle(path: sourcePath),
              let bundleID = sourceBundle.bundleIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines),
              !bundleID.isEmpty else {
            await detach()
            return "Disk image app is missing a valid Info.plist bundle identifier."
        }
        if bundleID.lowercased().hasPrefix("com.apple.") || bundleID == Bundle.main.bundleIdentifier {
            await detach()
            return "Refusing to overwrite system or Zeus application bundle."
        }
        let destDir = "/Applications"
        let destCandidatePath = (destDir as NSString).appendingPathComponent(appBundle)
        var dstStat = stat()
        if lstat(destCandidatePath, &dstStat) == 0, (dstStat.st_mode & S_IFMT) == S_IFLNK {
            await detach()
            return "Destination in Applications is a symbolic link; refusing to overwrite."
        }
        let destExists = fm.fileExists(atPath: destCandidatePath)
        if destExists {
            let running = await MainActor.run {
                NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == bundleID }
            }
            if running {
                await detach()
                return "Quit \((appBundle as NSString).deletingPathExtension) before replacing it."
            }
        }
        let tag = String(Int(Date().timeIntervalSince1970))
        guard let plan = DMGInstallPolicy.makePlan(
            mountedAppPath: sourcePath,
            applicationsDirectory: destDir,
            destinationExists: destExists,
            timestampTag: tag
        ) else {
            await detach()
            return "Could not plan installation."
        }

        let outcome: String
        let destURL = URL(fileURLWithPath: plan.destinationAppPath)
        let rollbackURL: URL? = plan.rollbackPath.map { rollback in
            let rollbacksDir = ZeusPaths.supportDirectory.appendingPathComponent("Rollbacks", isDirectory: true)
            try? fm.createDirectory(at: rollbacksDir, withIntermediateDirectories: true)
            return rollbacksDir.appendingPathComponent(URL(fileURLWithPath: rollback).lastPathComponent)
        }
        var movedToRollback = false
        var installedOK = false
        do {
            if let rollbackURL {
                // Keep a rollback copy in Zeus Support/Rollbacks before replacing an existing installed app.
                if fm.fileExists(atPath: rollbackURL.path) {
                    try? fm.removeItem(at: rollbackURL)
                }
                try fm.moveItem(at: destURL, to: rollbackURL)
                movedToRollback = true
            }
            try fm.copyItem(at: URL(fileURLWithPath: plan.sourceAppPath), to: destURL)
            installedOK = true
            outcome = "Installed \(plan.appName) to Applications."
        } catch {
            if movedToRollback, let rollbackURL {
                if fm.fileExists(atPath: destURL.path) {
                    try? fm.removeItem(at: destURL)
                }
                try? fm.moveItem(at: rollbackURL, to: destURL)
            }
            outcome = "Install failed: \(error.localizedDescription)"
        }
        await detach()
        if installedOK, trashDMG, let dmgURL {
            try? fm.trashItem(at: dmgURL, resultingItemURL: nil)
        }
        return outcome
    }
}

private struct DMGInstallOfferView: View {
    let offer: FinderUtilityController.MountedDMGOffer
    let onInstallKeep: () -> Void
    let onInstallTrash: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "externaldrive.badge.plus")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                Text("Install \(offer.appName)?")
                    .font(TopBarStyle.label(13, .bold))
                    .foregroundStyle(Theme.cloudPrimary)
                    .lineLimit(1)
                Spacer()
                Button(action: onCancel) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.cloudQuiet)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss disk image install offer")
            }

            Text(
                offer.requiresExplicitTrashConfirmation
                    ? "Copies \(offer.appName) to /Applications with a rollback backup and ejects the volume. DMG is outside Downloads so Trash requires your click."
                    : "Copies \(offer.appName) to /Applications with a rollback backup and ejects the mounted volume."
            )
            .font(TopBarStyle.label(11))
            .foregroundStyle(Theme.cloudSecondary)
            .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                if offer.requiresExplicitTrashConfirmation {
                    Button("Install (Keep DMG)", action: onInstallKeep)
                        .buttonStyle(PressableStyle())
                        .font(TopBarStyle.label(11, .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Theme.accent))
                    Button("Install & Trash DMG", action: onInstallTrash)
                        .buttonStyle(PressableStyle())
                        .font(TopBarStyle.label(11, .semibold))
                        .foregroundStyle(Theme.cloudPrimary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Color.white.opacity(0.12)))
                } else {
                    Button("Install & Trash DMG", action: onInstallTrash)
                        .buttonStyle(PressableStyle())
                        .font(TopBarStyle.label(11, .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Theme.accent))
                    Button("Install (Keep DMG)", action: onInstallKeep)
                        .buttonStyle(PressableStyle())
                        .font(TopBarStyle.label(11, .semibold))
                        .foregroundStyle(Theme.cloudPrimary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Color.white.opacity(0.12)))
                }
                Spacer()
                Button("Cancel", action: onCancel)
                    .buttonStyle(.plain)
                    .font(TopBarStyle.label(11))
                    .foregroundStyle(Theme.cloudQuiet)
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.black.opacity(0.94))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.15), lineWidth: 1))
        )
    }
}

private struct FinderNewFilePickerView: View {
    @Bindable var controller: FinderUtilityController
    @FocusState private var nameFocused: Bool

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "doc.badge.plus")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                VStack(alignment: .leading, spacing: 1) {
                    Text("New File in Finder")
                        .font(TopBarStyle.label(13, .bold))
                        .foregroundStyle(Theme.cloudPrimary)
                    Text(controller.newFileDirectoryPath.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                        .font(TopBarStyle.label(10))
                        .foregroundStyle(Theme.cloudQuiet)
                        .lineLimit(1)
                }
                Spacer()
                Button("Templates") {
                    controller.openCustomTemplatesFolder()
                }
                .buttonStyle(PressableStyle())
                .font(TopBarStyle.label(10, .semibold))
                .foregroundStyle(Theme.cloudSecondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Capsule().fill(Color.white.opacity(0.08)))
                Button {
                    controller.closeNewFilePicker()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.cloudQuiet)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close new file picker")
            }

            HStack(spacing: 8) {
                TextField("File name (optional)", text: $controller.newFileNameInput)
                    .textFieldStyle(.plain)
                    .focused($nameFocused)
                    .font(TopBarStyle.label(12.5, .medium))
                    .foregroundStyle(Theme.cloudPrimary)
                    .onSubmit {
                        controller.createDefaultNewFile()
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.08)))
            }
            .onAppear { nameFocused = true }

            ScrollView {
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(controller.newFileTemplates) { template in
                        Button {
                            controller.createNewFile(template: template, customName: controller.newFileNameInput)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 5) {
                                    Image(systemName: template.symbol)
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(Theme.accent)
                                    Spacer()
                                    if !template.fileExtension.isEmpty {
                                        Text(".\(template.fileExtension)")
                                            .font(TopBarStyle.label(9.5, .semibold).monospaced())
                                            .foregroundStyle(Theme.cloudQuiet)
                                    }
                                }
                                Text(template.title)
                                    .font(TopBarStyle.label(11, .semibold))
                                    .foregroundStyle(Theme.cloudPrimary)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.07)))
                        }
                        .buttonStyle(PressableStyle())
                    }
                }
            }

            if controller.newFileUsingFallback {
                Text("Targeting Desktop. Allow Finder Automation in Privacy settings to target open Finder windows.")
                    .font(TopBarStyle.label(9.5))
                    .foregroundStyle(Theme.cloudQuiet)
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.black.opacity(0.94))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
        )
    }
}

final class FinderCutTapState: @unchecked Sendable {
    private let lock = OSAllocatedUnfairLock(initialState: Storage())

    struct Storage {
        var enabled = false
        var f2Rename = false
        var pasteImageAsPNG = false
        var clipboardHasImageWithoutFiles = false
        var frontBundleID: String?
        var frontPID: pid_t = 0
        var policy = FinderCutPastePolicy.State()
    }

    func setConfig(cutPaste: Bool, f2Rename: Bool, pasteImageAsPNG: Bool) {
        lock.withLock {
            $0.enabled = cutPaste
            $0.f2Rename = f2Rename
            $0.pasteImageAsPNG = pasteImageAsPNG
            if !cutPaste { $0.policy.clear() }
        }
    }

    func setClipboardHasImageWithoutFiles(_ hasImage: Bool) {
        lock.withLock { $0.clipboardHasImageWithoutFiles = hasImage }
    }

    func setFrontApp(bundleID: String?, pid: pid_t) {
        lock.withLock {
            $0.frontBundleID = bundleID
            $0.frontPID = pid
        }
    }

    func frontApp() -> (bundleID: String?, pid: pid_t) {
        lock.withLock { ($0.frontBundleID, $0.frontPID) }
    }

    func clear() {
        lock.withLock { $0.policy.clear() }
    }

    /// Waits, off the tap thread, for Finder to put the cut files on the pasteboard.
    func watchCutLanding(after baseline: Int) {
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            awaitCutLanding(after: baseline, changeCount: { NSPasteboard.general.changeCount }, pause: { usleep($0) })
        }
    }

    /// Gives Finder one second. A later change is someone else's copy, so the cut is dropped.
    func awaitCutLanding(after baseline: Int, changeCount: () -> Int, pause: (useconds_t) -> Void) {
        for _ in 0..<20 {
            pause(50_000)
            guard changeCount() != baseline else { continue }
            pause(150_000)
            let landed = changeCount()
            lock.withLock { $0.policy.noteCutLanded(landed) }
            return
        }
        lock.withLock { $0.policy.cutNeverLanded(after: baseline) }
    }

    func decide(
        frontBundleID: String?,
        focusedRole: String?,
        keyCode: UInt16,
        character: String,
        command: Bool,
        option: Bool,
        shift: Bool,
        control: Bool,
        liveClipboardHasImage: Bool? = nil,
        pasteboardChange: Int? = nil
    ) -> FinderCutPastePolicy.ShortcutAction {
        lock.withLock { storage in
            let primary = storage.policy.handleKeyDown(
                enabled: storage.enabled,
                frontmostBundleID: frontBundleID,
                focusedAXRole: focusedRole,
                keyCharacter: character,
                command: command,
                option: option,
                shift: shift,
                control: control,
                pasteboardChange: pasteboardChange
            )
            if primary != .passThrough {
                return primary
            }
            let hasImage = liveClipboardHasImage ?? storage.clipboardHasImageWithoutFiles
            return FinderCutPastePolicy.State.evaluateExtraShortcut(
                f2RenameEnabled: storage.f2Rename,
                pasteImageEnabled: storage.pasteImageAsPNG,
                frontmostBundleID: frontBundleID,
                focusedAXRole: focusedRole,
                keyCode: keyCode,
                keyCharacter: character,
                command: command,
                option: option,
                shift: shift,
                control: control,
                clipboardHasImageWithoutFiles: hasImage
            )
        }
    }
}

private final class FinderCutTapRunner: @unchecked Sendable {
    let state: FinderCutTapState
    let onPasteImageAsPNG: @Sendable () -> Void
    private let lock = NSLock()
    private var thread: Thread?
    private var runLoop: CFRunLoop?
    private var tap: CFMachPort?
    private var stopped = false

    init(state: FinderCutTapState, onPasteImageAsPNG: @escaping @Sendable () -> Void) {
        self.state = state
        self.onPasteImageAsPNG = onPasteImageAsPNG
    }

    func start() {
        let worker = Thread {
            self.run()
        }
        worker.name = "app.zeus.finderCutTap"
        worker.qualityOfService = .userInteractive
        lock.withLock { thread = worker }
        worker.start()
    }

    func stop() {
        let (existingTap, existingLoop, existingThread): (CFMachPort?, CFRunLoop?, Thread?) = lock.withLock {
            stopped = true
            let t = tap; tap = nil
            let l = runLoop; runLoop = nil
            let th = thread; thread = nil
            return (t, l, th)
        }
        if let existingTap {
            CGEvent.tapEnable(tap: existingTap, enable: false)
        }
        if let existingLoop {
            CFRunLoopPerformBlock(existingLoop, CFRunLoopMode.commonModes.rawValue) {
                CFRunLoopStop(CFRunLoopGetCurrent())
            }
            CFRunLoopWakeUp(existingLoop)
        }
        existingThread?.cancel()
    }

    fileprivate func reenableTapIfActive() {
        let currentTap: CFMachPort? = lock.withLock { stopped ? nil : tap }
        if let currentTap {
            CGEvent.tapEnable(tap: currentTap, enable: true)
        }
    }

    private func run() {
        let mask: CGEventMask = (1 << CGEventType.keyDown.rawValue)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let createdTap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: Self.callback,
            userInfo: refcon
        ) else { return }
        defer { CFMachPortInvalidate(createdTap) }

        let loop = CFRunLoopGetCurrent()
        let alreadyStopped: Bool = lock.withLock {
            if stopped { return true }
            tap = createdTap
            runLoop = loop
            return false
        }
        guard !alreadyStopped else { return }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, createdTap, 0)
        CFRunLoopAddSource(loop, source, .commonModes)
        CGEvent.tapEnable(tap: createdTap, enable: true)
        CFRunLoopRun()
        CGEvent.tapEnable(tap: createdTap, enable: false)
        if let source { CFRunLoopRemoveSource(loop, source, .commonModes) }
        lock.withLock {
            tap = nil
            runLoop = nil
        }
    }

    private static let callback: CGEventTapCallBack = { _, type, event, refcon in
        guard let refcon else { return Unmanaged.passUnretained(event) }
        let runner = Unmanaged<FinderCutTapRunner>.fromOpaque(refcon).takeUnretainedValue()
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            runner.reenableTapIfActive()
            return Unmanaged.passUnretained(event)
        }
        guard type == .keyDown else { return Unmanaged.passUnretained(event) }
        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
        let state = runner.state
        let front = state.frontApp()
        let bundleID = front.bundleID
        if keyCode == 53, bundleID == FinderCutPastePolicy.finderBundleID {
            state.clear()
            return Unmanaged.passUnretained(event)
        }
        let flags = event.flags
        let command = flags.contains(.maskCommand)
        let isF2 = keyCode == 120
        guard command || isF2 else { return Unmanaged.passUnretained(event) }
        // Virtual key codes on ANSI/ISO layouts: X = 7, C = 8, V = 9, F2 = 120.
        let char: String
        switch keyCode {
        case 7: char = "x"
        case 8: char = "c"
        case 9: char = "v"
        case 120: char = ""
        default: return Unmanaged.passUnretained(event)
        }

        if bundleID != FinderCutPastePolicy.finderBundleID {
            if command && (char == "c" || char == "x") { state.clear() }
            return Unmanaged.passUnretained(event)
        }

        let role = FinderCutTapRunner.focusedAXRole(pid: front.pid)
        // Inspect NSPasteboard synchronously on Cmd+V so browser images and fast copies never race the 0.5 s clipboard poll.
        let liveHasImage: Bool? = (command && char == "v")
            ? ClipboardMedia.hasImageWithoutFiles(NSPasteboard.general)
            : nil
        let change: Int? = command && (char == "x" || char == "v") ? NSPasteboard.general.changeCount : nil
        let action = state.decide(
            frontBundleID: bundleID,
            focusedRole: role,
            keyCode: UInt16(clamping: keyCode),
            character: char,
            command: command,
            option: flags.contains(.maskAlternate),
            shift: flags.contains(.maskShift),
            control: flags.contains(.maskControl),
            liveClipboardHasImage: liveHasImage,
            pasteboardChange: change
        )
        switch action {
        case .passThrough:
            return Unmanaged.passUnretained(event)
        case .rewriteCutToCopy:
            if let change { state.watchCutLanding(after: change) }
            event.setIntegerValueField(.keyboardEventKeycode, value: 8) // Cmd+C
            return Unmanaged.passUnretained(event)
        case .rewritePasteToMove:
            event.flags = flags.union(.maskAlternate) // Cmd+Option+V (Finder Move)
            return Unmanaged.passUnretained(event)
        case .rewriteF2ToReturn:
            event.setIntegerValueField(.keyboardEventKeycode, value: 36) // Return (Finder rename)
            return Unmanaged.passUnretained(event)
        case .pasteImageAsPNG:
            runner.onPasteImageAsPNG()
            return nil
        }
    }

    private static func focusedAXRole(pid: pid_t) -> String? {
        guard pid > 0 else { return nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.08)
        var rawFocus: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &rawFocus) == .success,
              let focus = rawFocus, CFGetTypeID(focus) == AXUIElementGetTypeID() else { return nil }
        let element = focus as! AXUIElement // swiftlint:disable:this force_cast
        var rawRole: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &rawRole) == .success else { return nil }
        return rawRole as? String
    }
}
