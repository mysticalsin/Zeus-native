import AppKit
import ApplicationServices
import Foundation
import ZeusCore

/// The real notification source for the world model: one `AXObserver` per watched pid for focus, value, window,
/// title and menu changes, plus `NSWorkspace` activation and termination. It only reports that something of a
/// kind happened in a process; it never reads an element's text or value, and it never prompts for Accessibility
/// (`AXIsProcessTrusted()` is only read).
///
/// Notifications reach the handler on the main thread. The `WorldFeed` that owns the handler coalesces them per
/// run-loop turn, so a burst of callbacks becomes one batch.
final class AXObserverHub: WorldNotificationSource, @unchecked Sendable {
    /// The Accessibility notifications registered on each watched application element.
    static let observedAXNotificationNames: [String] = [
        kAXFocusedUIElementChangedNotification,
        kAXFocusedWindowChangedNotification,
        kAXValueChangedNotification,
        kAXWindowCreatedNotification,
        kAXUIElementDestroyedNotification,
        kAXWindowMovedNotification,
        kAXWindowResizedNotification,
        kAXWindowMiniaturizedNotification,
        kAXWindowDeminiaturizedNotification,
        kAXTitleChangedNotification,
        kAXMenuOpenedNotification,
        kAXMenuClosedNotification,
    ]

    static func notificationKind(forAXName name: String) -> WorldNotification.Kind? {
        switch name {
        case kAXFocusedUIElementChangedNotification: return .focusedElementChanged
        case kAXFocusedWindowChangedNotification: return .focusedWindowChanged
        case kAXValueChangedNotification: return .valueChanged
        case kAXWindowCreatedNotification: return .windowCreated
        case kAXUIElementDestroyedNotification: return .windowDestroyed
        case kAXWindowMovedNotification, kAXWindowResizedNotification,
             kAXWindowMiniaturizedNotification, kAXWindowDeminiaturizedNotification:
            return .windowGeometryChanged
        case kAXTitleChangedNotification: return .titleChanged
        case kAXMenuOpenedNotification: return .menuOpened
        case kAXMenuClosedNotification: return .menuClosed
        default: return nil
        }
    }

    /// What the C callback needs, kept alive by the entry for as long as the observer exists.
    private final class ObserverContext {
        weak var hub: AXObserverHub?
        let pid: pid_t
        init(hub: AXObserverHub, pid: pid_t) {
            self.hub = hub
            self.pid = pid
        }
    }

    private struct Entry {
        let observer: AXObserver
        let runLoopSource: CFRunLoopSource
        let applicationElement: AXUIElement
        let context: ObserverContext
    }

    private let lock = NSLock()
    private var handler: (@Sendable (WorldNotification) -> Void)?
    /// Guarded by `lock`.
    private var entries: [pid_t: Entry] = [:]
    private var workspaceTokens: [NSObjectProtocol] = []

    init() {}

    func setHandler(_ handler: (@Sendable (WorldNotification) -> Void)?) {
        lock.withLock { self.handler = handler }
        runOnMain { [self] in
            if handler != nil { installWorkspaceObservers() } else { removeWorkspaceObservers() }
        }
    }

    /// Callable from any thread: creating an observer and adding its source to the main run loop are both thread
    /// safe, and the callback then fires on the main thread. Nothing here waits on the main thread.
    @discardableResult
    func startObserving(pid: Int32) -> Bool {
        guard AXIsProcessTrusted(), pid > 0 else { return false }
        if lock.withLock({ entries[pid] != nil }) { return true }
        var created: AXObserver?
        let callback: AXObserverCallback = { _, _, notification, refcon in
            guard let refcon else { return }
            let context = Unmanaged<ObserverContext>.fromOpaque(refcon).takeUnretainedValue()
            context.hub?.receive(axName: notification as String, pid: context.pid)
        }
        guard AXObserverCreate(pid, callback, &created) == .success, let observer = created else { return false }
        let context = ObserverContext(hub: self, pid: pid)
        let refcon = Unmanaged.passUnretained(context).toOpaque()
        let application = AXUIElementCreateApplication(pid)
        var registered = 0
        for name in Self.observedAXNotificationNames {
            if AXObserverAddNotification(observer, application, name as CFString, refcon) == .success { registered += 1 }
        }
        // An app that accepted none of them cannot tell us when it changes, so it must not be cached.
        guard registered > 0 else { return false }
        let source = AXObserverGetRunLoopSource(observer)
        let entry = Entry(observer: observer, runLoopSource: source, applicationElement: application, context: context)
        let raced = lock.withLock { () -> Bool in
            if entries[pid] != nil { return true }
            entries[pid] = entry
            return false
        }
        if raced {
            for name in Self.observedAXNotificationNames { AXObserverRemoveNotification(observer, application, name as CFString) }
            return true
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CFRunLoopWakeUp(CFRunLoopGetMain())
        return true
    }

    func stopObserving(pid: Int32) {
        guard let entry = lock.withLock({ entries.removeValue(forKey: pid) }) else { return }
        CFRunLoopRemoveSource(CFRunLoopGetMain(), entry.runLoopSource, .commonModes)
        for name in Self.observedAXNotificationNames {
            AXObserverRemoveNotification(entry.observer, entry.applicationElement, name as CFString)
        }
    }

    // MARK: Delivery

    private func receive(axName: String, pid: pid_t) {
        guard let kind = Self.notificationKind(forAXName: axName) else { return }
        let current = lock.withLock { handler }
        current?(WorldNotification(kind: kind, pid: pid))
    }

    private func receive(kind: WorldNotification.Kind, pid: pid_t) {
        let current = lock.withLock { handler }
        current?(WorldNotification(kind: kind, pid: pid))
    }

    // MARK: NSWorkspace (main thread)

    private func installWorkspaceObservers() {
        guard workspaceTokens.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter
        workspaceTokens.append(center.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self?.receive(kind: .appActivated, pid: app.processIdentifier)
        })
        workspaceTokens.append(center.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self?.stopObserving(pid: app.processIdentifier)
            self?.receive(kind: .appTerminated, pid: app.processIdentifier)
        })
    }

    private func removeWorkspaceObservers() {
        let center = NSWorkspace.shared.notificationCenter
        for token in workspaceTokens { center.removeObserver(token) }
        workspaceTokens.removeAll()
    }

    // MARK: Main-thread helpers

    private func runOnMain(_ work: @escaping @Sendable () -> Void) {
        if Thread.isMainThread { work() } else { DispatchQueue.main.async(execute: work) }
    }
}
