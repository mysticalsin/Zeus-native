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

    private(set) var lastInstallStatus: String?
    @ObservationIgnored private let state = FinderCutTapState()
    @ObservationIgnored private var runner: FinderCutTapRunner?
    @ObservationIgnored private var activationObserver: NSObjectProtocol?

    func sync() {
        guard !TopBarStyle.isSnapshot, !StartupPolicy.current.isQA else {
            stop()
            return
        }
        let enabled = SettingsStore.shared.bool(FinderCutPastePolicy.settingID)
        state.setEnabled(enabled)
        guard enabled else {
            stop()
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
            let created = FinderCutTapRunner(state: state)
            runner = created
            created.start()
        }
    }

    func stop() {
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
            if trashDMG {
                try? fm.trashItem(at: dmgURL, resultingItemURL: nil)
            }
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
        return outcome
    }
}

private final class FinderCutTapState: @unchecked Sendable {
    private let lock = OSAllocatedUnfairLock(initialState: Storage())

    struct Storage {
        var enabled = false
        var frontBundleID: String?
        var frontPID: pid_t = 0
        var policy = FinderCutPastePolicy.State()
    }

    func setEnabled(_ on: Bool) {
        lock.withLock {
            $0.enabled = on
            if !on { $0.policy.clear() }
        }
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
        character: String,
        command: Bool,
        option: Bool,
        shift: Bool,
        control: Bool
    ) -> FinderCutPastePolicy.ShortcutAction {
        lock.withLock { storage in
            storage.policy.handleKeyDown(
                enabled: storage.enabled,
                frontmostBundleID: frontBundleID,
                focusedAXRole: focusedRole,
                keyCharacter: character,
                command: command,
                option: option,
                shift: shift,
                control: control
            )
        }
    }
}

private final class FinderCutTapRunner: @unchecked Sendable {
    let state: FinderCutTapState
    private let lock = NSLock()
    private var thread: Thread?
    private var runLoop: CFRunLoop?
    private var tap: CFMachPort?
    private var stopped = false

    init(state: FinderCutTapState) {
        self.state = state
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
        guard command else { return Unmanaged.passUnretained(event) }
        // Virtual key codes on ANSI/ISO layouts: X = 7, C = 8, V = 9.
        let char: String
        switch keyCode {
        case 7: char = "x"
        case 8: char = "c"
        case 9: char = "v"
        default: return Unmanaged.passUnretained(event)
        }

        if bundleID != FinderCutPastePolicy.finderBundleID {
            if char == "c" || char == "x" { state.clear() }
            return Unmanaged.passUnretained(event)
        }

        let role = FinderCutTapRunner.focusedAXRole(pid: front.pid)
        let action = state.decide(
            frontBundleID: bundleID,
            focusedRole: role,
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
