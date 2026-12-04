import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import Observation
import os
import ZeusCore

/// Opt-in Finder Cut & Paste (`Cmd+X` -> `Cmd+Option+V`) and explicit-click `.dmg` app installer.
///
/// Launches off (`finder.cutPaste`, `finder.dmgInstall` default false). Text fields and rename editors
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
    @ObservationIgnored private let state = FinderCutTapState()
    @ObservationIgnored private var runner: FinderCutTapRunner?
    @ObservationIgnored private var activationObserver: NSObjectProtocol?
    @ObservationIgnored private var mountObserver: NSObjectProtocol?
    @ObservationIgnored private var dmgOfferAlertOpen = false

    func sync() {
        guard !TopBarStyle.isSnapshot, !StartupPolicy.current.isQA else {
            stop()
            return
        }
        let store = SettingsStore.shared
        let cutPaste = store.bool(FinderCutPastePolicy.settingID)
        let f2Rename = store.bool(FinderCutPastePolicy.f2RenameSettingID)
        let pasteImage = store.bool(FinderCutPastePolicy.pasteImageAsPNGSettingID)
        let dmgAutoWatch = store.bool(DMGInstallPolicy.autoWatchSettingID)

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

    private func syncMountWatcher(enabled: Bool) {
        if enabled {
            guard mountObserver == nil else { return }
            mountObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didMountNotification,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                let path = (notification.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL)?.path
                guard let path else { return }
                MainActor.assumeIsolated {
                    self?.inspectMountedVolume(atPath: path)
                }
            }
        } else if let mountObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(mountObserver)
            self.mountObserver = nil
            pendingDMGOffer = nil
        }
    }

    private func inspectMountedVolume(atPath volumePath: String) {
        guard SettingsStore.shared.bool(DMGInstallPolicy.autoWatchSettingID) else { return }
        Task { @MainActor [weak self] in
            let offer = await Task.detached(priority: .utility) {
                await Self.evaluateMountedVolumeOffMain(volumePath: volumePath)
            }.value
            guard let self, let offer else { return }
            self.pendingDMGOffer = offer
            self.presentMountedDMGOffer(offer)
        }
    }

    private nonisolated static func evaluateMountedVolumeOffMain(volumePath: String) async -> MountedDMGOffer? {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(atPath: volumePath) else { return nil }
        let backingImage = await backingImagePath(forMountPoint: volumePath)
        guard let backingImage else { return nil }
        let hasQuarantine = getxattr(backingImage, "com.apple.quarantine", nil, 0, 0, 0) > 0
        let downloadsDir = fm.homeDirectoryForCurrentUser.appendingPathComponent("Downloads").path
        let decision = DMGInstallPolicy.evaluateMountedVolume(
            autoWatchEnabled: true,
            volumePath: volumePath,
            topLevelEntries: entries,
            backingImagePath: backingImage,
            downloadsDirectory: downloadsDir,
            hasQuarantineAttribute: hasQuarantine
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
        guard !dmgOfferAlertOpen else { return }
        dmgOfferAlertOpen = true
        defer { dmgOfferAlertOpen = false }
        let alert = NSAlert()
        alert.messageText = "Install \(offer.appName)?"
        if offer.requiresExplicitTrashConfirmation {
            alert.informativeText = "Copy \(offer.appName) to /Applications with a rollback backup. The disk image is outside Downloads and will only be moved to Trash if you choose Install & Trash."
            alert.addButton(withTitle: "Install (Keep DMG)")
            alert.addButton(withTitle: "Install & Trash DMG")
            alert.addButton(withTitle: "Cancel")
        } else {
            alert.informativeText = "Copy \(offer.appName) to /Applications with a rollback backup and eject the volume."
            alert.addButton(withTitle: "Install & Trash DMG")
            alert.addButton(withTitle: "Install (Keep DMG)")
            alert.addButton(withTitle: "Cancel")
        }
        NSApp.activate(ignoringOtherApps: true)
        let response = alert.runModal()
        pendingDMGOffer = nil
        guard response != .alertThirdButtonReturn, let dmgPath = offer.backingDMGPath else { return }
        let trashDMG = offer.requiresExplicitTrashConfirmation
            ? (response == .alertSecondButtonReturn)
            : (response == .alertFirstButtonReturn)
        installDMG(at: URL(fileURLWithPath: dmgPath), trashDMG: trashDMG) { _ in }
    }

    /// Writes the clipboard image as a timestamped PNG into the active Finder window folder (or Desktop).
    func pasteClipboardImageIntoFinder() {
        let board = NSPasteboard.general
        guard let image = NSImage(pasteboard: board),
              let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let pngData = rep.representation(using: .png, properties: [:]) else { return }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let baseName = "Image-\(formatter.string(from: Date()))"
        Task { @MainActor [weak self] in
            let savedPath: String? = await Task.detached(priority: .userInitiated) { () -> String? in
                let dir = await Self.activeFinderDirectory()
                let fm = FileManager.default
                var url = dir.appendingPathComponent("\(baseName).png")
                var suffix = 2
                while fm.fileExists(atPath: url.path) {
                    url = dir.appendingPathComponent("\(baseName)-\(suffix).png")
                    suffix += 1
                }
                do {
                    try pngData.write(to: url, options: .atomic)
                    return url.path
                } catch {
                    return nil
                }
            }.value
            if let savedPath {
                self?.lastInstallStatus = "Saved \(URL(fileURLWithPath: savedPath).lastPathComponent)"
            }
        }
    }

    private nonisolated static func activeFinderDirectory() async -> URL {
        let res = await runProcess(
            "/usr/bin/osascript",
            ["-e", "tell application \"Finder\" to if (count of Finder windows) > 0 then POSIX path of (target of front Finder window as alias)"],
            captureStdout: true
        )
        if res.status == 0,
           let raw = String(data: res.stdout, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !raw.isEmpty,
           FileManager.default.fileExists(atPath: raw) {
            return URL(fileURLWithPath: raw, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop", isDirectory: true)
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

    private final class PipeCollector: @unchecked Sendable {
        private let lock = NSLock()
        private let handle: FileHandle
        private var buffer = Data()
        private var finished = false

        init(handle: FileHandle) {
            self.handle = handle
        }

        func start() {
            handle.readabilityHandler = { [weak self] _ in
                self?.readAvailable()
            }
        }

        private func readAvailable() {
            lock.withLock {
                guard !finished else { return }
                let chunk = handle.availableData
                if chunk.isEmpty {
                    handle.readabilityHandler = nil
                } else {
                    buffer.append(chunk)
                }
            }
        }

        func finish() -> Data {
            lock.withLock {
                finished = true
                handle.readabilityHandler = nil
                let tail = handle.readDataToEndOfFile()
                if !tail.isEmpty { buffer.append(tail) }
                return buffer
            }
        }

        func cancel() {
            lock.withLock {
                finished = true
                handle.readabilityHandler = nil
            }
        }
    }

    private nonisolated static func runProcess(_ executable: String, _ arguments: [String], captureStdout: Bool) async -> (status: Int32, stdout: Data) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let collector: PipeCollector?
        if captureStdout {
            let pipe = Pipe()
            process.standardOutput = pipe
            let created = PipeCollector(handle: pipe.fileHandleForReading)
            created.start()
            collector = created
        } else {
            process.standardOutput = FileHandle.nullDevice
            collector = nil
        }
        return await withCheckedContinuation { continuation in
            process.terminationHandler = { finished in
                let data = collector?.finish() ?? Data()
                continuation.resume(returning: (finished.terminationStatus, data))
            }
            do {
                try process.run()
            } catch {
                process.terminationHandler = nil
                collector?.cancel()
                continuation.resume(returning: (-1, Data()))
            }
        }
    }

    private nonisolated static func performDMGInstall(dmgURL: URL, trashDMG: Bool) async -> String {
        let attachResult = await runProcess("/usr/bin/hdiutil", ["attach", dmgURL.path, "-nobrowse", "-readonly", "-plist"], captureStdout: true)
        guard attachResult.status == 0 else { return "Disk image failed to mount." }

        guard let plist = try? PropertyListSerialization.propertyList(from: attachResult.stdout, options: [], format: nil) as? [String: Any],
              let entities = plist["system-entities"] as? [[String: Any]],
              let mountPoint = entities.compactMap({ $0["mount-point"] as? String }).first else {
            return "Mounted volume not found."
        }
        let detach: @Sendable () async -> Void = {
            let clean = await runProcess("/usr/bin/hdiutil", ["detach", mountPoint, "-quiet"], captureStdout: false)
            if clean.status != 0 {
                _ = await runProcess("/usr/bin/hdiutil", ["detach", mountPoint, "-force", "-quiet"], captureStdout: false)
            }
        }

        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(atPath: mountPoint),
              let appBundle = entries.first(where: { $0.hasSuffix(".app") }) else {
            await detach()
            return "No application found in disk image."
        }
        let sourcePath = (mountPoint as NSString).appendingPathComponent(appBundle)
        let destDir = "/Applications"
        let destExists = fm.fileExists(atPath: (destDir as NSString).appendingPathComponent(appBundle))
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
        if installedOK && trashDMG {
            try? fm.trashItem(at: dmgURL, resultingItemURL: nil)
        }
        return outcome
    }
}

private final class FinderCutTapState: @unchecked Sendable {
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

    func decide(
        frontBundleID: String?,
        focusedRole: String?,
        keyCode: UInt16,
        character: String,
        command: Bool,
        option: Bool,
        shift: Bool,
        control: Bool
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
                control: control
            )
            if primary != .passThrough {
                return primary
            }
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
                clipboardHasImageWithoutFiles: storage.clipboardHasImageWithoutFiles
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
        let action = state.decide(
            frontBundleID: bundleID,
            focusedRole: role,
            keyCode: UInt16(clamping: keyCode),
            character: char,
            command: command,
            option: flags.contains(.maskAlternate),
            shift: flags.contains(.maskShift),
            control: flags.contains(.maskControl)
        )
        switch action {
        case .passThrough:
            return Unmanaged.passUnretained(event)
        case .rewriteCutToCopy:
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
