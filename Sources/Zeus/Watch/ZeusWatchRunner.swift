import AppKit
import ApplicationServices
import Darwin
import Observation
import UserNotifications
import ZeusCore

@MainActor
@Observable
final class ZeusWatchRunner {
    static let shared = ZeusWatchRunner()

    private(set) var watches: [ZeusWatch] = []
    private var timer: Timer?

    func startWatch(_ watch: ZeusWatch) {
        watches.append(watch)
        armTimer()
    }

    func stopAll() {
        watches.removeAll()
        timer?.invalidate()
        timer = nil
    }

    func stop(label: String) {
        let needle = label.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if needle == "watching" || needle == "all" {
            watches.removeAll()
        } else {
            watches.removeAll { $0.label.lowercased().contains(needle) }
        }
        if watches.isEmpty { timer?.invalidate(); timer = nil }
    }

    private func armTimer() {
        timer?.invalidate()
        guard !watches.isEmpty else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.tick() }
        }
    }

    /// A shell watch is trusted only after its test has failed once (the thing was running).
    private var armedShell: Set<UUID> = []
    private var ticking = false
    /// A "finishes" watch that never sees the thing running is dropped after this long.
    private static let armTimeout: TimeInterval = 120

    private func tick() async {
        guard !ticking else { return }
        ticking = true
        defer { ticking = false }
        // The shell tests run off the main thread, with a timeout, before the snapshot is read.
        var shellResults: [String: Bool] = [:]
        let snapshotWatches = watches
        for watch in snapshotWatches {
            guard watches.contains(where: { $0.id == watch.id }) else { continue }
            guard case .shellTest(let command) = watch.trigger, ZeusWatchVoice.isRunnableTest(command) else { continue }
            let ok = await Self.runTest(command)
            guard watches.contains(where: { $0.id == watch.id }) else { continue }
            if !ok { armedShell.insert(watch.id) }
            shellResults[command] = ok && armedShell.contains(watch.id)
        }
        let front = NSWorkspace.shared.frontmostApplication
        let frontInfo: (pid: pid_t, name: String)? = front.map { ($0.processIdentifier, $0.localizedName ?? "") }
        let regularApps: [(pid: pid_t, name: String)] = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .map { ($0.processIdentifier, $0.localizedName ?? "") }
        let trusted = AXIsProcessTrusted()
        let capturedShellResults = shellResults
        let mac = await Task.detached(priority: .utility) {
            Self.snapshotOffMain(
                shellTests: capturedShellResults,
                front: frontInfo,
                regularApps: regularApps,
                axTrusted: trusted
            )
        }.value
        var remaining: [ZeusWatch] = []
        for watch in watches {
            let result = ZeusWatchEvaluator.evaluate(watch, mac: mac)
            if result.fired {
                notify(result.message, id: watch.id)
            } else if case .shellTest = watch.trigger, !armedShell.contains(watch.id),
                      Date().timeIntervalSince(watch.created) > Self.armTimeout {
                notify("I never saw \(watch.label) running, so I stopped watching.", id: watch.id)
            } else {
                remaining.append(watch)
            }
        }
        // No await since `watches` was read for evaluation, so this keeps any added or stopped meanwhile.
        watches = remaining
        armedShell = armedShell.intersection(Set(watches.map(\.id)))
        if watches.isEmpty { timer?.invalidate(); timer = nil }
    }

    private func notify(_ message: String, id: UUID) {
        let content = UNMutableNotificationContent()
        content.title = "Watch"
        content.body = message
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id.uuidString, content: content, trigger: nil))
    }

    /// Running apps' names plus the title of every window of every regular app. Window titles need
    /// the Accessibility permission Zeus already asks for. Without it, or when any app does not
    /// answer, the snapshot is marked unobserved, so a watch waits rather than reporting "gone"
    /// from titles it could not read.
    private nonisolated static func snapshotOffMain(
        shellTests: [String: Bool],
        front: (pid: pid_t, name: String)?,
        regularApps: [(pid: pid_t, name: String)],
        axTrusted: Bool
    ) -> FakeMacSnapshot {
        var titles = regularApps.map(\.name).filter { !$0.isEmpty }
        var observed = axTrusted
        if observed {
            for app in regularApps {
                guard let windowTitles = windowTitles(of: app.pid) else { observed = false; break }
                titles.append(contentsOf: windowTitles)
            }
        }
        let frontTitle = front.flatMap { app in observed ? focusedTitle(of: app.pid) : nil } ?? ""
        return FakeMacSnapshot(frontApp: front?.name ?? "", frontWindowTitle: frontTitle,
                               shellTests: shellTests, openTitles: titles, windowsObserved: observed)
    }

    /// Titles of all of one app's windows, or nil when the app could not be read.
    private nonisolated static func windowTitles(of pid: pid_t) -> [String]? {
        let element = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(element, 0.2)
        var windows: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(element, kAXWindowsAttribute as CFString, &windows)
        // An app with no window list (menu-bar style apps) simply has no windows to match.
        if status == .noValue || status == .attributeUnsupported { return [] }
        guard status == .success, let list = windows as? [AXUIElement] else { return nil }
        // One unreadable title makes the whole app unobserved, so a watch never reads it as "gone".
        var titles: [String] = []
        for window in list {
            AXUIElementSetMessagingTimeout(window, 0.2)
            var title: CFTypeRef?
            let read = AXUIElementCopyAttributeValue(window, kAXTitleAttribute as CFString, &title)
            if read == .noValue || read == .attributeUnsupported { continue }
            guard read == .success else { return nil }
            if let text = title as? String { titles.append(text) }
        }
        return titles
    }

    private nonisolated static func focusedTitle(of pid: pid_t) -> String {
        let element = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(element, 0.2)
        var window: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXFocusedWindowAttribute as CFString, &window) == .success,
              let window, CFGetTypeID(window) == AXUIElementGetTypeID() else { return "" }
        let axWindow = window as! AXUIElement
        AXUIElementSetMessagingTimeout(axWindow, 0.2)
        var title: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axWindow, kAXTitleAttribute as CFString, &title) == .success else { return "" }
        return title as? String ?? ""
    }

    /// Holds the child so timeout escalation cannot signal a reaped PID.
    private final class TestProcess: @unchecked Sendable {
        let process = Process()
        private let lock = NSLock()
        private var exited = false

        func markExited() {
            lock.withLock { exited = true }
        }

        func terminateIfActive() {
            lock.withLock {
                guard !exited, process.isRunning else { return }
                process.terminate()
            }
        }

        func killIfActive() {
            lock.withLock {
                guard !exited, process.isRunning else { return }
                let pid = process.processIdentifier
                if pid > 0 { _ = Darwin.kill(pid, SIGKILL) }
            }
        }
    }

    /// Exit 0 within 3 seconds; anything else (including a timeout) is false.
    nonisolated private static func runTest(_ command: String) async -> Bool {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let child = TestProcess()
                child.process.executableURL = URL(fileURLWithPath: "/bin/sh")
                child.process.arguments = ["-c", command]
                child.process.standardOutput = FileHandle.nullDevice
                child.process.standardError = FileHandle.nullDevice
                do { try child.process.run() } catch {
                    continuation.resume(returning: false)
                    return
                }
                let killer = DispatchWorkItem { child.terminateIfActive() }
                let hardKiller = DispatchWorkItem { child.killIfActive() }
                DispatchQueue.global().asyncAfter(deadline: .now() + 3, execute: killer)
                DispatchQueue.global().asyncAfter(deadline: .now() + 4, execute: hardKiller)
                child.process.waitUntilExit()
                child.markExited()
                killer.cancel()
                hardKiller.cancel()
                let ok = child.process.terminationReason == .exit && child.process.terminationStatus == 0
                continuation.resume(returning: ok)
            }
        }
    }
}
