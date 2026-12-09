import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import Observation
import os
import SwiftUI
import ZeusCore

/// Dedicated background-thread keyboard controller powered by the Rust `zeus-utils` state machines:
/// - Key Debounce (hardware chatter filter, OS autorepeats untouched)
/// - Super Key (Caps Lock via momentary HID F18 remap, or Right Option / Right Command via device flags -> Hyper chord or tap action)
/// - Live Typed Text Snippet Auto-Expansion (zero-allocation ring-buffer trigger match, skips secure password fields)
/// - Quit and Close Protection (exact Cmd+Q / Cmd+W match: Hold with floating progress pill, Double Press, or Hold Option stripping Alt)
/// - Optional macOS Shortcut Takeover for configured utility shortcuts
///
/// Every feature launches off. Never installs a tap on the main run loop and never prompts at launch.
@MainActor
@Observable
final class KeyboardUtilityController {
    static let shared = KeyboardUtilityController()

    private static let accessibilityKey = "utilities.keyboard"
    /// Virtual keyCode for F18 when Caps Lock (0x700000039) is remapped via `hidutil` to F18 (0x70000006D).
    nonisolated static let capsLockRemappedF18KeyCode: UInt16 = 79

    private(set) var quitPromptVisible = false
    private(set) var quitPromptTitle = ""
    private(set) var quitPromptSubtitle = ""
    private(set) var quitPromptProgress: Double = 0

    var onUtilityAction: (@MainActor @Sendable (UtilityShortcutRegistry.ActionID) -> Void)?
    var onSuppressClipboardReceipt: (@MainActor @Sendable () -> Void)?

    @ObservationIgnored private let state = KeyboardTapState()
    @ObservationIgnored private var runner: KeyboardTapRunner?
    @ObservationIgnored private var activationObserver: NSObjectProtocol?
    @ObservationIgnored private var holdTimer: Timer?
    @ObservationIgnored private var promptHideTask: Task<Void, Never>?
    @ObservationIgnored private var promptPanel: NSPanel?
    @ObservationIgnored private var promptHost: FirstMouseHostingView<QuitProtectionPillView>?
    @ObservationIgnored private var activeHoldKeyCode: UInt16 = 0
    @ObservationIgnored private var activeHoldPID: pid_t = 0
    @ObservationIgnored private var capsLockHidRemapApplied = false

    func sync() {
        guard !TopBarStyle.isSnapshot, !StartupPolicy.current.isQA else {
            stop()
            return
        }
        let store = SettingsStore.shared
        let debounceOn = store.bool(KeyDebouncePolicy.enabledSettingID)
        let debounceMs = debounceOn ? KeyDebouncePolicy.parseMs(store.string(KeyDebouncePolicy.windowSettingID)) : 0
        let superOn = store.bool(SuperKeyPolicy.enabledSettingID)
        let superTrigger = SuperKeyPolicy.Trigger(rawValue: store.string(SuperKeyPolicy.triggerSettingID)) ?? .capsLock
        let superTap = SuperKeyPolicy.TapAction(rawValue: store.string(SuperKeyPolicy.tapActionSettingID)) ?? .escape
        let superTapShortcut = MouseUtilityTransform.CustomShortcut.parse(store.string(SuperKeyPolicy.tapCustomShortcutSettingID))
        let superExcluded = MouseUtilityTransform.parseExcludedApps(store.string(SuperKeyPolicy.excludedAppsSettingID))
        let snippetOn = store.bool(SnippetAutoExpandPolicy.enabledSettingID)
        let quitOn = store.bool(WindowUtilitiesPolicy.quitProtectionSettingID)
        let quitClose = WindowUtilitiesPolicy.protectsCloseKey(scopeChoice: store.string(WindowUtilitiesPolicy.quitProtectionScopeSettingID))
        let quitMode = WindowUtilitiesPolicy.QuitProtectionMode.parse(store.string(WindowUtilitiesPolicy.quitProtectionModeSettingID))
        let quitAppsRaw = store.string(WindowUtilitiesPolicy.quitProtectionAppsSettingID)
        let takeoverOn = store.bool(UtilityShortcutRegistry.takeoverMacOSSettingID)

        var takeoverBindings: [(UtilityShortcutRegistry.ActionID, UtilityShortcutRegistry.Binding)] = []
        if takeoverOn {
            for action in UtilityShortcutRegistry.ActionID.allCases {
                if let binding = UtilityShortcutRegistry.parseBinding(store.string(action.settingID)), binding.requiresTakeover {
                    takeoverBindings.append((action, binding))
                }
            }
        }

        let triggers = snippetOn ? SnippetStore.shared.snippets.map(\.trigger) : []
        let config = KeyboardTapConfig(
            debounceMs: debounceMs,
            superKeyEnabled: superOn,
            superTrigger: superTrigger,
            superTap: superTap,
            superTapShortcut: superTapShortcut,
            superExcluded: superExcluded,
            snippetAutoExpand: snippetOn,
            snippetTriggers: triggers,
            snippetEncodedUTF8: triggers.isEmpty ? [] : Array(triggers.joined(separator: "\0").utf8),
            quitProtectionEnabled: quitOn,
            protectCloseKey: quitClose,
            quitMode: quitMode,
            quitAppsRaw: quitAppsRaw,
            ownBundleID: Bundle.main.bundleIdentifier ?? "",
            takeoverBindings: takeoverBindings
        )
        state.update(config)
        let front = NSWorkspace.shared.frontmostApplication
        state.setFrontApp(bundleID: front?.bundleIdentifier, name: front?.localizedName, pid: front?.processIdentifier ?? 0)

        guard config.needsTap else {
            stopTap()
            syncCapsLockHidRemap(enabled: false)
            removeActivationObserver()
            stopHoldTimerAndHide()
            AccessibilityGate.cancelWaiting(key: Self.accessibilityKey)
            return
        }
        installActivationObserver()
        guard AccessibilityGate.trusted else {
            stopTap()
            syncCapsLockHidRemap(enabled: false)
            AccessibilityGate.whenTrusted(key: Self.accessibilityKey) { [weak self] in
                self?.sync()
            }
            return
        }
        // Only apply momentary HID Caps Lock -> F18 remap once Accessibility tap is actually active.
        syncCapsLockHidRemap(enabled: superOn && superTrigger == .capsLock)
        if runner == nil {
            let created = KeyboardTapRunner(
                state: state,
                onSuperTap: { [weak self] tap, customShortcut in
                    Task { @MainActor in self?.handleSuperTap(tap, customShortcut: customShortcut) }
                },
                onSnippetMatch: { [weak self] trigger, charCount in
                    Task { @MainActor in self?.expandTypedSnippet(trigger: trigger, charCount: charCount) }
                },
                onQuitPrompt: { [weak self] keyCode, action, progress, mode in
                    Task { @MainActor in self?.handleQuitFeedback(keyCode: keyCode, action: action, progress: progress, mode: mode) }
                },
                onQuitCancelled: { [weak self] in
                    Task { @MainActor in self?.stopHoldTimerAndHide() }
                },
                onTakeoverAction: { [weak self] actionID, reverse in
                    Task { @MainActor in self?.handleTakeoverAction(actionID, reverse: reverse) }
                },
                onAppSwitcherCommit: {
                    Task { @MainActor in
                        if AppWindowSwitcherController.shared.isVisible {
                            AppWindowSwitcherController.shared.activateSelected()
                        }
                    }
                }
            )
            runner = created
            created.start()
        }
    }

    func refreshSnippetTriggers() {
        sync()
    }

    nonisolated static func postSyntheticKey(keyCode: CGKeyCode, flags: CGEventFlags) {
        KeyboardTapRunner.postSyntheticKey(keyCode: keyCode, flags: flags)
    }

    nonisolated private static let capsLockRemapActiveDefaultsKey = "zeus.superKey.capsLockHidRemapApplied"
    nonisolated private static let capsLockPrevMappingDefaultsKey = "zeus.superKey.capsLockPrevMappingJSON"
    nonisolated private static let hidCapsLockUsage: Int64 = 30_064_771_129 // 0x700000039
    nonisolated private static let hidF18Usage: Int64 = 30_064_771_181      // 0x70000006D

    func stop() {
        stopTap()
        syncCapsLockHidRemap(enabled: false, immediate: true)
        removeActivationObserver()
        stopHoldTimerAndHide()
        AccessibilityGate.cancelWaiting(key: Self.accessibilityKey)
    }

    private func stopTap() {
        runner?.stop()
        runner = nil
    }

    private final class HidUtilGenerationGate: @unchecked Sendable {
        private let lock = NSLock()
        private var generation: UInt64 = 0
        func current() -> UInt64 { lock.withLock { generation } }
        @discardableResult
        func bump() -> UInt64 {
            lock.withLock {
                generation &+= 1
                return generation
            }
        }
    }

    private actor HidUtilCoordinator {
        private let gate: HidUtilGenerationGate
        init(gate: HidUtilGenerationGate) { self.gate = gate }

        func applyCapsLockRemap(expectedGen: UInt64, activeKey: String, prevKey: String, capsUsage: Int64, f18Usage: Int64) async {
            guard gate.current() == expectedGen else { return }
            let existing = await KeyboardUtilityController.readCurrentUserKeyMappings()
            guard gate.current() == expectedGen, UserDefaults.standard.bool(forKey: activeKey) else { return }
            let filtered = existing.filter { !($0.src == capsUsage && $0.dst == f18Usage) }
            let prevDicts = filtered.map { [
                "HIDKeyboardModifierMappingSrc": $0.src,
                "HIDKeyboardModifierMappingDst": $0.dst,
            ] }
            if let prevData = try? JSONSerialization.data(withJSONObject: ["UserKeyMapping": prevDicts]),
               let prevJSON = String(data: prevData, encoding: .utf8) {
                UserDefaults.standard.set(prevJSON, forKey: prevKey)
            }
            var merged = prevDicts
            merged.append([
                "HIDKeyboardModifierMappingSrc": capsUsage,
                "HIDKeyboardModifierMappingDst": f18Usage,
            ])
            guard gate.current() == expectedGen,
                  UserDefaults.standard.bool(forKey: activeKey),
                  let setData = try? JSONSerialization.data(withJSONObject: ["UserKeyMapping": merged]),
                  let setJSON = String(data: setData, encoding: .utf8) else { return }
            await KeyboardUtilityController.runHidUtilAsync(setJSON)
        }

        func restore(expectedGen: UInt64, prevKey: String, activeKey: String) async {
            guard gate.current() == expectedGen else { return }
            let restoreJSON = UserDefaults.standard.string(forKey: prevKey)
            UserDefaults.standard.removeObject(forKey: activeKey)
            UserDefaults.standard.removeObject(forKey: prevKey)
            guard let restoreJSON else { return }
            await KeyboardUtilityController.runHidUtilAsync(restoreJSON)
        }
    }

    private nonisolated static let hidUtilGate = HidUtilGenerationGate()
    private nonisolated static let hidUtilCoordinator = HidUtilCoordinator(gate: hidUtilGate)

    /// Remaps HID Caps Lock (0x700000039) -> F18 (0x70000006D) while Super Key Caps Lock mode is active
    /// so macOS delivers true momentary keyDown/keyUp events without latching Caps Lock, preserves any
    /// pre-existing user `UserKeyMapping` entries, and restores cleanly when turned off or on app exit.
    private func syncCapsLockHidRemap(enabled: Bool, immediate: Bool = false) {
        let defaults = UserDefaults.standard
        let wasApplied = capsLockHidRemapApplied || defaults.bool(forKey: Self.capsLockRemapActiveDefaultsKey)
        if enabled {
            guard !capsLockHidRemapApplied else { return }
            capsLockHidRemapApplied = true
            defaults.set(true, forKey: Self.capsLockRemapActiveDefaultsKey)
            let gen = Self.hidUtilGate.bump()
            Task.detached(priority: .userInitiated) {
                await Self.hidUtilCoordinator.applyCapsLockRemap(
                    expectedGen: gen,
                    activeKey: Self.capsLockRemapActiveDefaultsKey,
                    prevKey: Self.capsLockPrevMappingDefaultsKey,
                    capsUsage: Self.hidCapsLockUsage,
                    f18Usage: Self.hidF18Usage
                )
            }
        } else if wasApplied {
            capsLockHidRemapApplied = false
            let gen = Self.hidUtilGate.bump()
            if immediate {
                let restoreJSON = defaults.string(forKey: Self.capsLockPrevMappingDefaultsKey)
                defaults.removeObject(forKey: Self.capsLockRemapActiveDefaultsKey)
                defaults.removeObject(forKey: Self.capsLockPrevMappingDefaultsKey)
                if let restoreJSON {
                    Self.spawnHidUtilImmediate(restoreJSON)
                }
            } else {
                Task.detached(priority: .userInitiated) {
                    await Self.hidUtilCoordinator.restore(
                        expectedGen: gen,
                        prevKey: Self.capsLockPrevMappingDefaultsKey,
                        activeKey: Self.capsLockRemapActiveDefaultsKey
                    )
                }
            }
        }
    }

    private struct HidMappingPair: Sendable {
        let src: Int64
        let dst: Int64
    }

    private nonisolated static func readCurrentUserKeyMappings() async -> [HidMappingPair] {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/hidutil")
        process.arguments = ["property", "--get", "UserKeyMapping"]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        let started: Bool = await withCheckedContinuation { continuation in
            process.terminationHandler = { _ in continuation.resume(returning: true) }
            do {
                try process.run()
            } catch {
                process.terminationHandler = nil
                continuation.resume(returning: false)
            }
        }
        guard started else { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let parsed = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)
        let rawEntries = parsed as? [[String: Any]] ?? []
        return rawEntries.compactMap { entry in
            guard let src = (entry["HIDKeyboardModifierMappingSrc"] as? NSNumber)?.int64Value,
                  let dst = (entry["HIDKeyboardModifierMappingDst"] as? NSNumber)?.int64Value else {
                return nil
            }
            return HidMappingPair(src: src, dst: dst)
        }
    }

    private nonisolated static func spawnHidUtilImmediate(_ json: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/hidutil")
        process.arguments = ["property", "--set", json]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try? process.run()
    }

    private nonisolated static func runHidUtilAsync(_ json: String) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/hidutil")
            process.arguments = ["property", "--set", json]
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            process.terminationHandler = { _ in continuation.resume() }
            do {
                try process.run()
            } catch {
                process.terminationHandler = nil
                continuation.resume()
            }
        }
    }

    private func installActivationObserver() {
        guard activationObserver == nil else { return }
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let bundleID = app?.bundleIdentifier
            let name = app?.localizedName
            let pid = app?.processIdentifier ?? 0
            MainActor.assumeIsolated {
                self?.state.setFrontApp(bundleID: bundleID, name: name, pid: pid)
            }
        }
    }

    private func removeActivationObserver() {
        if let activationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(activationObserver)
            self.activationObserver = nil
        }
    }

    private func handleTakeoverAction(_ actionID: UtilityShortcutRegistry.ActionID, reverse: Bool) {
        if actionID == .appSwitcher {
            if AppWindowSwitcherController.shared.isVisible {
                AppWindowSwitcherController.shared.moveSelection(delta: reverse ? -1 : 1)
                return
            }
            onUtilityAction?(actionID)
            if AppWindowSwitcherController.shared.isVisible {
                AppWindowSwitcherController.shared.moveSelection(delta: reverse ? -1 : 1)
            }
            return
        }
        onUtilityAction?(actionID)
    }

    private func handleSuperTap(
        _ tap: SuperKeyPolicy.TapAction,
        customShortcut: MouseUtilityTransform.CustomShortcut?
    ) {
        switch tap {
        case .escape:
            KeyboardTapRunner.postSyntheticKey(keyCode: 53, flags: [])
        case .commandBar:
            onUtilityAction?(.commandBar)
        case .quickPanel:
            onUtilityAction?(.quickPanel)
        case .customShortcut:
            if let customShortcut {
                KeyboardTapRunner.postSyntheticKey(
                    keyCode: CGKeyCode(customShortcut.keyCode),
                    flags: KeyboardTapRunner.cgFlags(fromMask: customShortcut.modMask)
                )
            }
        case .none:
            break
        }
    }

    private func expandTypedSnippet(trigger: String, charCount: Int) {
        guard !Self.focusedElementIsSecure(),
              let expanded = SnippetStore.shared.expand(trigger: trigger) else { return }
        let board = NSPasteboard.general
        let priorItems = Self.snapshotPasteboard(board)
        for _ in 0..<charCount {
            KeyboardTapRunner.postSyntheticKey(keyCode: 51, flags: []) // Backspace
        }
        onSuppressClipboardReceipt?()
        board.clearContents()
        board.setString(expanded, forType: .string)
        let insertedChange = board.changeCount
        KeyboardTapRunner.postSyntheticKey(keyCode: 9, flags: .maskCommand) // Cmd+V
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(160))
            guard board.changeCount == insertedChange else { return }
            self?.onSuppressClipboardReceipt?()
            Self.restorePasteboard(priorItems, to: board)
        }
    }

    private static func focusedElementIsSecure() -> Bool {
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.08)
        var rawFocused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(system, kAXFocusedUIElementAttribute as CFString, &rawFocused) == .success,
              let rawFocused, CFGetTypeID(rawFocused) == AXUIElementGetTypeID() else { return false }
        let element = rawFocused as! AXUIElement // swiftlint:disable:this force_cast
        AXUIElementSetMessagingTimeout(element, 0.05)
        var rawRole: CFTypeRef?
        var rawSubrole: CFTypeRef?
        _ = AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &rawRole)
        _ = AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &rawSubrole)
        return SnippetAutoExpandPolicy.isSecureField(role: rawRole as? String, subrole: rawSubrole as? String)
    }

    static func snapshotPasteboard(_ board: NSPasteboard) -> [[NSPasteboard.PasteboardType: Data]] {
        (board.pasteboardItems ?? []).map { item in
            var dict: [NSPasteboard.PasteboardType: Data] = [:]
            for type in item.types {
                if let data = item.data(forType: type) {
                    dict[type] = data
                }
            }
            return dict
        }
    }

    static func restorePasteboard(_ snapshot: [[NSPasteboard.PasteboardType: Data]], to board: NSPasteboard) {
        board.clearContents()
        guard !snapshot.isEmpty else { return }
        let items: [NSPasteboardItem] = snapshot.map { dict in
            let item = NSPasteboardItem()
            for (type, data) in dict {
                item.setData(data, forType: type)
            }
            return item
        }
        board.writeObjects(items)
    }

    // MARK: Quit & Close Protection HUD

    private func handleQuitFeedback(
        keyCode: UInt16,
        action: Int32,
        progress: Double,
        mode: WindowUtilitiesPolicy.QuitProtectionMode
    ) {
        if action == 3 {
            // Trailing autorepeat after completion; remain hidden and ignore.
            return
        }
        let isQuit = keyCode == 12 // Q
        let appName = NSWorkspace.shared.frontmostApplication?.localizedName ?? "App"
        let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0
        if action == 2 {
            stopHoldTimerAndHide()
            executeProtectedAction(isQuit: isQuit, pid: pid)
            return
        }
        guard action == 1 else { return }
        switch mode {
        case .hold:
            quitPromptTitle = isQuit ? "Hold Cmd+Q to quit \(appName)" : "Hold Cmd+W to close window"
            quitPromptSubtitle = "Keep holding to confirm"
            activeHoldKeyCode = keyCode
            activeHoldPID = pid
            startHoldTimer()
        case .doublePress:
            quitPromptTitle = isQuit ? "Press Cmd+Q again to quit \(appName)" : "Press Cmd+W again to close"
            quitPromptSubtitle = "Double press protection"
            schedulePromptAutoHide(milliseconds: 750)
        case .extraModifier:
            quitPromptTitle = isQuit ? "Press Option+Cmd+Q to quit \(appName)" : "Press Option+Cmd+W to close"
            quitPromptSubtitle = "Extra modifier protection"
            schedulePromptAutoHide(milliseconds: 1_000)
        }
        quitPromptProgress = progress
        showQuitPrompt()
    }

    private func executeProtectedAction(isQuit: Bool, pid: pid_t) {
        if isQuit {
            if pid > 0, let app = NSRunningApplication(processIdentifier: pid) {
                _ = app.terminate()
            } else {
                KeyboardTapRunner.postSyntheticKey(keyCode: 12, flags: .maskCommand)
            }
        } else {
            KeyboardTapRunner.postSyntheticKey(keyCode: 13, flags: .maskCommand)
        }
    }

    private func startHoldTimer() {
        holdTimer?.invalidate()
        let timer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tickHoldProgress() }
        }
        RunLoop.main.add(timer, forMode: .common)
        holdTimer = timer
    }

    private func tickHoldProgress() {
        let verdict = state.tickQuitHold(now: ProcessInfo.processInfo.systemUptime)
        if verdict.action == 2 {
            let isQuit = activeHoldKeyCode == 12
            let pid = activeHoldPID
            stopHoldTimerAndHide()
            executeProtectedAction(isQuit: isQuit, pid: pid)
        } else if verdict.action == 1 {
            quitPromptProgress = verdict.progress
        } else {
            stopHoldTimerAndHide()
        }
    }

    private func stopHoldTimerAndHide() {
        holdTimer?.invalidate()
        holdTimer = nil
        hideQuitPrompt()
    }

    private func schedulePromptAutoHide(milliseconds: Int) {
        promptHideTask?.cancel()
        promptHideTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(milliseconds))
            guard !Task.isCancelled else { return }
            self?.hideQuitPrompt()
        }
    }

    private func showQuitPrompt() {
        let size = NSSize(width: 280, height: 64)
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        let origin = screen.map {
            NSPoint(x: $0.visibleFrame.midX - size.width / 2, y: $0.visibleFrame.maxY - size.height - 96)
        } ?? NSPoint(x: 420, y: 520)
        let rect = NSRect(origin: origin, size: size)
        let target = promptPanel ?? makePromptPanel(frame: rect)
        promptPanel = target
        target.setFrame(rect, display: false)
        if promptHost == nil {
            let hosting = FirstMouseHostingView(rootView: QuitProtectionPillView(controller: self))
            promptHost = hosting
            target.contentView = hosting
        }
        ZeusWindowSharing.apply(to: target, visibleInShare: false, surface: .zeusStandard)
        target.orderFrontRegardless()
        quitPromptVisible = true
    }

    private func hideQuitPrompt() {
        promptHideTask?.cancel()
        promptHideTask = nil
        quitPromptVisible = false
        quitPromptProgress = 0
        promptPanel?.orderOut(nil)
    }

    private func makePromptPanel(frame: NSRect) -> NSPanel {
        let panel = NSPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.animationBehavior = .none
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.ignoresMouseEvents = true
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.floatingWindow)) + 4)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        return panel
    }
}

private struct QuitProtectionPillView: View {
    let controller: KeyboardUtilityController

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(controller.quitPromptTitle)
                .font(TopBarStyle.label(12, .semibold))
                .foregroundStyle(Theme.cloudPrimary)
                .lineLimit(1)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.14))
                    Capsule()
                        .fill(Theme.accent)
                        .frame(width: max(4, geo.size.width * CGFloat(controller.quitPromptProgress)))
                }
            }
            .frame(height: 5)
            Text(controller.quitPromptSubtitle)
                .font(TopBarStyle.label(10))
                .foregroundStyle(Theme.cloudQuiet)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.black.opacity(0.92))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.16), lineWidth: 1))
        )
    }
}

private struct KeyboardTapConfig: Sendable {
    var debounceMs: Double = 0
    var superKeyEnabled: Bool = false
    var superTrigger: SuperKeyPolicy.Trigger = .capsLock
    var superTap: SuperKeyPolicy.TapAction = .escape
    var superTapShortcut: MouseUtilityTransform.CustomShortcut?
    var superExcluded: Set<String> = []
    var snippetAutoExpand: Bool = false
    var snippetTriggers: [String] = []
    var snippetEncodedUTF8: [UInt8] = []
    var quitProtectionEnabled: Bool = false
    var protectCloseKey: Bool = false
    var quitMode: WindowUtilitiesPolicy.QuitProtectionMode = .hold
    var quitAppsRaw: String = ""
    var ownBundleID: String = ""
    var takeoverBindings: [(UtilityShortcutRegistry.ActionID, UtilityShortcutRegistry.Binding)] = []

    var needsTap: Bool {
        debounceMs > 0 || superKeyEnabled || (snippetAutoExpand && !snippetTriggers.isEmpty)
            || quitProtectionEnabled || !takeoverBindings.isEmpty
    }
}

private final class KeyboardTapState: @unchecked Sendable {
    private let lock = OSAllocatedUnfairLock(initialState: Storage())

    struct Storage {
        var config = KeyboardTapConfig()
        var frontBundleID: String?
        var frontAppName: String?
        var frontPID: pid_t = 0
        var superTriggerDown = false
        var quitHoldActive = false
        var activeAppSwitcherModMask: UInt32 = 0
        let keyDebounce = RustKeyDebounce()
        let superKey = RustSuperKey()
        let quitProtect = RustQuitProtection()
        let snippetRing = RustSnippetRing()
    }

    func update(_ config: KeyboardTapConfig) {
        lock.withLock {
            let triggerChanged = $0.config.superTrigger != config.superTrigger
            $0.config = config
            if config.debounceMs <= 0 { $0.keyDebounce.reset() }
            if !config.superKeyEnabled || triggerChanged { $0.superKey.reset(); $0.superTriggerDown = false }
            if !config.quitProtectionEnabled { $0.quitProtect.reset(); $0.quitHoldActive = false }
            if !config.snippetAutoExpand { $0.snippetRing.clear() }
            if config.takeoverBindings.isEmpty { $0.activeAppSwitcherModMask = 0 }
        }
    }

    func setFrontApp(bundleID: String?, name: String?, pid: pid_t) {
        lock.withLock {
            $0.frontBundleID = bundleID
            $0.frontAppName = name
            $0.frontPID = pid
            $0.snippetRing.clear()
            $0.quitProtect.reset()
            $0.quitHoldActive = false
            if $0.superTriggerDown,
               MouseUtilityTransform.isAppExcluded(bundleID: bundleID, appName: name, excluded: $0.config.superExcluded) {
                $0.superKey.reset()
                $0.superTriggerDown = false
            }
        }
    }

    func snapshot() -> (config: KeyboardTapConfig, bundleID: String?, appName: String?) {
        lock.withLock { ($0.config, $0.frontBundleID, $0.frontAppName) }
    }

    func markAppSwitcherTakeoverActive(modMask: UInt32) {
        lock.withLock { $0.activeAppSwitcherModMask = modMask }
    }

    func consumeAppSwitcherRelease(currentModMask: UInt32) -> Bool {
        lock.withLock {
            let required = $0.activeAppSwitcherModMask
            guard required != 0 else { return false }
            if (currentModMask & required) != required {
                $0.activeAppSwitcherModMask = 0
                return true
            }
            return false
        }
    }

    func shouldDebounceKey(keyCode: UInt16, isAutorepeat: Bool, now: TimeInterval, windowMs: Double) -> Bool {
        lock.withLock { $0.keyDebounce.shouldDrop(keyCode: keyCode, isAutorepeat: isAutorepeat, now: now, windowMs: windowMs) }
    }

    func superTriggerChanged(isDown: Bool, now: TimeInterval, excluded: Bool) -> RustSuperKey.Decision {
        lock.withLock { storage in
            if isDown && !storage.superTriggerDown {
                storage.superTriggerDown = true
                return storage.superKey.onTriggerDown(now: now, excludedApp: excluded)
            } else if !isDown && storage.superTriggerDown {
                storage.superTriggerDown = false
                return storage.superKey.onTriggerUp(now: now, excludedApp: excluded)
            }
            return .passThrough
        }
    }

    func superOtherKeyDown(excluded: Bool) -> RustSuperKey.Decision {
        lock.withLock { $0.superKey.onOtherKeyDown(excludedApp: excluded) }
    }

    func quitKeyDown(
        keyCode: UInt16,
        isAutorepeat: Bool,
        modifiers: UInt32,
        now: TimeInterval,
        mode: WindowUtilitiesPolicy.QuitProtectionMode
    ) -> (action: Int32, progress: Double) {
        lock.withLock { storage in
            let res = storage.quitProtect.onKeyDown(keyCode: keyCode, isAutorepeat: isAutorepeat, modifiers: modifiers, now: now, mode: mode)
            if mode == .hold {
                if res.action == 1 {
                    storage.quitHoldActive = true
                } else if res.action == 2 {
                    storage.quitHoldActive = false
                }
            } else {
                storage.quitHoldActive = false
            }
            return res
        }
    }

    @discardableResult
    func quitKeyUp(keyCode: UInt16) -> Bool {
        lock.withLock { storage in
            storage.quitProtect.onKeyUp(keyCode: keyCode)
            let wasActive = storage.quitHoldActive
            storage.quitHoldActive = false
            return wasActive
        }
    }

    @discardableResult
    func cancelQuitHold() -> Bool {
        lock.withLock { storage in
            guard storage.quitHoldActive else { return false }
            storage.quitHoldActive = false
            storage.quitProtect.cancelHold()
            return true
        }
    }

    func tickQuitHold(now: TimeInterval) -> (action: Int32, progress: Double) {
        lock.withLock { storage in
            let res = storage.quitProtect.tickHold(now: now)
            if res.action != 1 { storage.quitHoldActive = false }
            return res
        }
    }

    func pushSnippetScalar(_ scalar: UInt32, triggers: [String], encodedUTF8: [UInt8]) -> (trigger: String, charCount: Int)? {
        lock.withLock { storage in
            storage.snippetRing.push(scalar: scalar)
            guard let matched = storage.snippetRing.matchLongest(encodedUTF8: encodedUTF8),
                  triggers.indices.contains(matched.index) else { return nil }
            storage.snippetRing.clear()
            return (triggers[matched.index], matched.charCount)
        }
    }

    func clearSnippetRing() {
        lock.withLock { $0.snippetRing.clear() }
    }
}

/// Dynamic IOKit bridge to toggle hardware Caps Lock state when Caps Lock is HID-remapped to F18
/// and the user presses Caps Lock inside an app excluded from Super Key.
private enum CapsLockHardwareBridge {
    private typealias OpenFn = @convention(c) () -> UInt32
    private typealias CloseFn = @convention(c) (UInt32) -> Void
    private typealias GetLockFn = @convention(c) (UInt32, Int32, UnsafeMutablePointer<Bool>) -> Int32
    private typealias SetLockFn = @convention(c) (UInt32, Int32, Bool) -> Int32

    private static let capsLockSelector: Int32 = 1 // kIOHIDCapsLockState

    private struct Symbols: Sendable {
        let open: OpenFn
        let close: CloseFn
        let getLock: GetLockFn
        let setLock: SetLockFn
    }

    private static let symbols: Symbols? = {
        guard let handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY),
              let openSym = dlsym(handle, "NXOpenEventStatus"),
              let closeSym = dlsym(handle, "NXCloseEventStatus"),
              let getSym = dlsym(handle, "IOHIDGetModifierLockState"),
              let setSym = dlsym(handle, "IOHIDSetModifierLockState") else { return nil }
        return Symbols(
            open: unsafeBitCast(openSym, to: OpenFn.self),
            close: unsafeBitCast(closeSym, to: CloseFn.self),
            getLock: unsafeBitCast(getSym, to: GetLockFn.self),
            setLock: unsafeBitCast(setSym, to: SetLockFn.self)
        )
    }()

    nonisolated static func toggleCapsLock() {
        guard let symbols else { return }
        let service = symbols.open()
        guard service != 0 else { return }
        defer { symbols.close(service) }
        var state = false
        guard symbols.getLock(service, capsLockSelector, &state) == 0 else { return }
        _ = symbols.setLock(service, capsLockSelector, !state)
    }
}

private final class KeyboardTapRunner: @unchecked Sendable {
    static let syntheticEventMarker: Int64 = 0x5A45_4B42 // "ZEKB"
    /// Device-dependent macOS IOHID flags for right-side modifiers.
    private static let rightShiftDeviceBit: UInt64 = 0x0000_0004
    private static let rightCommandDeviceBit: UInt64 = 0x0000_0010
    private static let rightOptionDeviceBit: UInt64 = 0x0000_0040
    private static let rightControlDeviceBit: UInt64 = 0x0000_2000

    let state: KeyboardTapState
    let onSuperTap: @Sendable (SuperKeyPolicy.TapAction, MouseUtilityTransform.CustomShortcut?) -> Void
    let onSnippetMatch: @Sendable (String, Int) -> Void
    let onQuitPrompt: @Sendable (UInt16, Int32, Double, WindowUtilitiesPolicy.QuitProtectionMode) -> Void
    let onQuitCancelled: @Sendable () -> Void
    let onTakeoverAction: @Sendable (UtilityShortcutRegistry.ActionID, Bool) -> Void
    let onAppSwitcherCommit: @Sendable () -> Void

    private let lock = NSLock()
    private var thread: Thread?
    private var runLoop: CFRunLoop?
    private var tap: CFMachPort?
    private var stopped = false

    init(
        state: KeyboardTapState,
        onSuperTap: @escaping @Sendable (SuperKeyPolicy.TapAction, MouseUtilityTransform.CustomShortcut?) -> Void,
        onSnippetMatch: @escaping @Sendable (String, Int) -> Void,
        onQuitPrompt: @escaping @Sendable (UInt16, Int32, Double, WindowUtilitiesPolicy.QuitProtectionMode) -> Void,
        onQuitCancelled: @escaping @Sendable () -> Void,
        onTakeoverAction: @escaping @Sendable (UtilityShortcutRegistry.ActionID, Bool) -> Void,
        onAppSwitcherCommit: @escaping @Sendable () -> Void
    ) {
        self.state = state
        self.onSuperTap = onSuperTap
        self.onSnippetMatch = onSnippetMatch
        self.onQuitPrompt = onQuitPrompt
        self.onQuitCancelled = onQuitCancelled
        self.onTakeoverAction = onTakeoverAction
        self.onAppSwitcherCommit = onAppSwitcherCommit
    }

    func start() {
        let worker = Thread { self.run() }
        worker.name = "app.zeus.keyboardTap"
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
        if let existingTap { CGEvent.tapEnable(tap: existingTap, enable: false) }
        if let existingLoop {
            CFRunLoopPerformBlock(existingLoop, CFRunLoopMode.commonModes.rawValue) {
                CFRunLoopStop(CFRunLoopGetCurrent())
            }
            CFRunLoopWakeUp(existingLoop)
        }
        existingThread?.cancel()
    }

    fileprivate func reenableIfActive() {
        let currentTap: CFMachPort? = lock.withLock { stopped ? nil : tap }
        if let currentTap { CGEvent.tapEnable(tap: currentTap, enable: true) }
    }

    private func run() {
        let mask: CGEventMask =
            (1 << CGEventType.keyDown.rawValue) |
            (1 << CGEventType.keyUp.rawValue) |
            (1 << CGEventType.flagsChanged.rawValue) |
            (1 << CGEventType.leftMouseDown.rawValue)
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
        lock.withLock { tap = nil; runLoop = nil }
    }

    private static func cgFlagsMask(_ flags: CGEventFlags) -> UInt32 {
        var mask: UInt32 = 0
        if flags.contains(.maskShift) { mask |= UtilityShortcutRegistry.modShift }
        if flags.contains(.maskControl) { mask |= UtilityShortcutRegistry.modControl }
        if flags.contains(.maskAlternate) { mask |= UtilityShortcutRegistry.modOption }
        if flags.contains(.maskCommand) { mask |= UtilityShortcutRegistry.modCommand }
        return mask
    }

    static func cgFlags(fromMask mask: UInt32) -> CGEventFlags {
        var flags: CGEventFlags = []
        if (mask & UtilityShortcutRegistry.modShift) != 0 { flags.insert(.maskShift) }
        if (mask & UtilityShortcutRegistry.modControl) != 0 { flags.insert(.maskControl) }
        if (mask & UtilityShortcutRegistry.modOption) != 0 { flags.insert(.maskAlternate) }
        if (mask & UtilityShortcutRegistry.modCommand) != 0 { flags.insert(.maskCommand) }
        return flags
    }

    private static let callback: CGEventTapCallBack = { _, type, event, refcon in
        guard let refcon else { return Unmanaged.passUnretained(event) }
        if event.getIntegerValueField(.eventSourceUserData) == KeyboardTapRunner.syntheticEventMarker {
            return Unmanaged.passUnretained(event)
        }
        let runner = Unmanaged<KeyboardTapRunner>.fromOpaque(refcon).takeUnretainedValue()
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            runner.reenableIfActive()
            return Unmanaged.passUnretained(event)
        }
        let state = runner.state
        let (config, frontBundle, frontName) = state.snapshot()
        guard config.needsTap else { return Unmanaged.passUnretained(event) }

        if type == .leftMouseDown {
            state.clearSnippetRing()
            return Unmanaged.passUnretained(event)
        }

        let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
        let now = ProcessInfo.processInfo.systemUptime

        // 1a. Releasing Command cancels an active Quit Hold cycle and commits an active Cmd+Tab switcher session.
        if type == .flagsChanged {
            if config.quitProtectionEnabled && !event.flags.contains(.maskCommand) {
                if state.cancelQuitHold() {
                    runner.onQuitCancelled()
                }
            }
            if state.consumeAppSwitcherRelease(currentModMask: cgFlagsMask(event.flags)) {
                runner.onAppSwitcherCommit()
            }
        }

        // 1b. Super key trigger:
        // - Caps Lock is HID-remapped to momentary F18 (keyCode 79), arriving on keyDown/keyUp.
        // - Right-side modifiers arrive on flagsChanged with device-dependent right-side bits.
        if config.superKeyEnabled {
            let excluded = MouseUtilityTransform.isAppExcluded(bundleID: frontBundle, appName: frontName, excluded: config.superExcluded)
            if config.superTrigger == .capsLock && keyCode == KeyboardUtilityController.capsLockRemappedF18KeyCode {
                if excluded {
                    // Excluded apps should receive real Caps Lock behavior instead of a leaked F18 keystroke.
                    if type == .keyDown {
                        let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
                        if !isRepeat {
                            CapsLockHardwareBridge.toggleCapsLock()
                        }
                    } else if type == .keyUp {
                        _ = state.superTriggerChanged(isDown: false, now: now, excluded: true)
                    }
                    return nil
                }
                if type == .keyDown {
                    let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
                    if isRepeat { return nil }
                    let decision = state.superTriggerChanged(isDown: true, now: now, excluded: false)
                    return decision == .passThrough ? Unmanaged.passUnretained(event) : nil
                } else if type == .keyUp {
                    let decision = state.superTriggerChanged(isDown: false, now: now, excluded: false)
                    if decision == .emitTapAction { runner.onSuperTap(config.superTap, config.superTapShortcut) }
                    return decision == .passThrough ? Unmanaged.passUnretained(event) : nil
                }
            } else if type == .flagsChanged && keyCode == config.superTrigger.keyCode {
                let rawFlags = event.flags.rawValue
                let isDown: Bool
                switch config.superTrigger {
                case .rightOption: isDown = (rawFlags & rightOptionDeviceBit) != 0
                case .rightCommand: isDown = (rawFlags & rightCommandDeviceBit) != 0
                case .rightControl: isDown = (rawFlags & rightControlDeviceBit) != 0
                case .rightShift: isDown = (rawFlags & rightShiftDeviceBit) != 0
                case .capsLock: isDown = false
                }
                let decision = state.superTriggerChanged(isDown: isDown, now: now, excluded: excluded)
                switch decision {
                case .passThrough: return Unmanaged.passUnretained(event)
                case .consumeTrigger, .rewriteChord: return nil
                case .emitTapAction:
                    runner.onSuperTap(config.superTap, config.superTapShortcut)
                    return nil
                }
            }
        }

        if type == .keyUp {
            if config.quitProtectionEnabled && (keyCode == 12 || (config.protectCloseKey && keyCode == 13)) {
                if state.quitKeyUp(keyCode: keyCode) {
                    runner.onQuitCancelled()
                }
            }
            return Unmanaged.passUnretained(event)
        }

        guard type == .keyDown else { return Unmanaged.passUnretained(event) }
        let isAutorepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0

        // 2. Key Debounce (chatter filter; OS autorepeat passes untouched)
        if config.debounceMs > 0 {
            if state.shouldDebounceKey(keyCode: keyCode, isAutorepeat: isAutorepeat, now: now, windowMs: config.debounceMs) {
                return nil
            }
        }

        // 3. Super Key chord rewrite
        if config.superKeyEnabled {
            let excluded = MouseUtilityTransform.isAppExcluded(bundleID: frontBundle, appName: frontName, excluded: config.superExcluded)
            if state.superOtherKeyDown(excluded: excluded) == .rewriteChord {
                event.flags.subtract(.maskAlphaShift)
                event.flags.insert([.maskControl, .maskAlternate, .maskShift, .maskCommand])
                return Unmanaged.passUnretained(event)
            }
        }

        let modMask = cgFlagsMask(event.flags)

        // 4. Optional macOS shortcut takeover bindings (supports Cmd+Shift+Tab reverse cycling for App Switcher)
        if !isAutorepeat && !config.takeoverBindings.isEmpty {
            for (actionID, binding) in config.takeoverBindings {
                if UInt32(keyCode) == binding.keyCode {
                    if modMask == binding.modMask {
                        if actionID == .appSwitcher {
                            state.markAppSwitcherTakeoverActive(modMask: binding.modMask)
                        }
                        runner.onTakeoverAction(actionID, false)
                        return nil
                    } else if actionID == .appSwitcher,
                              modMask == (binding.modMask | UtilityShortcutRegistry.modShift) {
                        state.markAppSwitcherTakeoverActive(modMask: binding.modMask)
                        runner.onTakeoverAction(actionID, true)
                        return nil
                    }
                }
            }
        }

        // 5. Quit / Close protection (exact Cmd+Q = 12 or Cmd+W = 13 only; never hijack Cmd+Ctrl+Q Lock Screen!)
        if config.quitProtectionEnabled {
            let isProtectedKey = keyCode == 12 || (config.protectCloseKey && keyCode == 13)
            let exactCmdOnly = modMask == UtilityShortcutRegistry.modCommand
            let exactCmdOpt = config.quitMode == .extraModifier
                && modMask == (UtilityShortcutRegistry.modCommand | UtilityShortcutRegistry.modOption)
            if isProtectedKey && (exactCmdOnly || exactCmdOpt) && WindowUtilitiesPolicy.shouldProtectApp(
                bundleID: frontBundle,
                appName: frontName,
                filterRaw: config.quitAppsRaw,
                ownBundleID: config.ownBundleID
            ) {
                let verdict = state.quitKeyDown(
                    keyCode: keyCode,
                    isAutorepeat: isAutorepeat,
                    modifiers: modMask,
                    now: now,
                    mode: config.quitMode
                )
                if verdict.action == 0 {
                    // Strip Option in extraModifier mode so Option+Cmd+W closes one window (not Close All Windows).
                    if exactCmdOpt {
                        event.flags.subtract(.maskAlternate)
                    }
                    return Unmanaged.passUnretained(event)
                }
                if verdict.action != 3 {
                    runner.onQuitPrompt(keyCode, verdict.action, verdict.progress, config.quitMode)
                }
                return nil
            }
        }

        // 6. Live typed text snippet auto-expansion (zero-allocation match; plain typing only, no Cmd/Ctrl)
        if config.snippetAutoExpand && !config.snippetTriggers.isEmpty {
            let blockingMods = UtilityShortcutRegistry.modCommand | UtilityShortcutRegistry.modControl
            if (modMask & blockingMods) != 0 {
                state.clearSnippetRing()
            } else if keyCode == 51 {
                _ = state.pushSnippetScalar(0x08, triggers: config.snippetTriggers, encodedUTF8: config.snippetEncodedUTF8)
            } else if keyCode == 36 || keyCode == 48 || keyCode == 53 || (keyCode >= 123 && keyCode <= 126) {
                state.clearSnippetRing()
            } else {
                var chars = [UniChar](repeating: 0, count: 4)
                var actualLen = 0
                event.keyboardGetUnicodeString(maxStringLength: chars.count, actualStringLength: &actualLen, unicodeString: &chars)
                if actualLen == 1, let scalar = UnicodeScalar(chars[0]) {
                    if let matched = state.pushSnippetScalar(scalar.value, triggers: config.snippetTriggers, encodedUTF8: config.snippetEncodedUTF8) {
                        runner.onSnippetMatch(matched.trigger, matched.charCount)
                    }
                }
            }
        }

        return Unmanaged.passUnretained(event)
    }

    static func postSyntheticKey(keyCode: CGKeyCode, flags: CGEventFlags) {
        let source = CGEventSource(stateID: .hidSystemState)
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false) else { return }
        down.flags = flags
        up.flags = flags
        down.setIntegerValueField(.eventSourceUserData, value: syntheticEventMarker)
        up.setIntegerValueField(.eventSourceUserData, value: syntheticEventMarker)
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }
}
