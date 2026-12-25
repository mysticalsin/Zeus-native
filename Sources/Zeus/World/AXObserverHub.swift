import AppKit
import ApplicationServices
import Foundation
import ZeusCore

/// The Accessibility calls the hub makes for one watched app, so a test can stand in for them. Registration may be
/// slow (every call is an IPC to the watched app): callers run it off the main thread. Everything after `attach`
/// that touches the run loop or the callback context runs on the main thread, in the order the hub gives.
protocol AXObserverSession: AnyObject, Sendable {
    /// Registers one notification on the application element. `true` when the app accepted it.
    func register(_ name: String) -> Bool
    /// Puts the observer's run-loop source on the main run loop. From here on callbacks can arrive, on main.
    func attach()
    /// Takes the source off the main run loop. No callback starts after this returns.
    func detach()
    /// Removes every notification this session registered.
    func unregisterAll()
    /// Releases the callback context, once. Nothing may call back after this.
    func releaseContext()
}

protocol AXObserverBackend: Sendable {
    /// Whether Accessibility is granted. Never prompts.
    func isTrusted() -> Bool
    /// An observer for `pid`, or `nil` when the system refuses. `deliver` gets each notification's AX name, on the
    /// main thread.
    func makeSession(pid: pid_t, deliver: @escaping @Sendable (String) -> Void) -> AXObserverSession?
    /// Whether the process is still running. Asked once registration is done, since registration is slow.
    func isAlive(pid: pid_t) -> Bool
}

/// The real notification source for the world model: one `AXObserver` per watched pid for focus, value, window,
/// layout, sheet, row, selection, title and menu changes, plus `NSWorkspace` activation and termination. It only
/// reports that something of a kind happened in a process; it never reads an element's text or value, and it never
/// prompts for Accessibility (`AXIsProcessTrusted()` is only read).
///
/// Notifications reach the handler on the main thread. The `WorldFeed` that owns the handler coalesces them per
/// run-loop turn, so a burst of callbacks becomes one batch.
///
/// Lifetime: the callback context is retained once per session and released once, on the main thread, after the
/// run-loop source is detached and the notifications are removed, in that order. The callback runs on the main
/// thread too, so it can never read a context that teardown is freeing.
final class AXObserverHub: WorldNotificationSource, @unchecked Sendable {
    /// A watched app that does not answer within this is treated as unresponsive, on every registration call.
    static let messagingTimeoutSeconds: Float = 0.04

    /// The Accessibility notifications registered on each watched application element.
    static let observedAXNotificationNames: [String] = [
        kAXFocusedUIElementChangedNotification,
        kAXFocusedWindowChangedNotification,
        kAXMainWindowChangedNotification,
        kAXValueChangedNotification,
        kAXWindowCreatedNotification,
        kAXSheetCreatedNotification,
        kAXLayoutChangedNotification,
        kAXRowCountChangedNotification,
        kAXSelectedChildrenChangedNotification,
        kAXApplicationHiddenNotification,
        kAXUIElementDestroyedNotification,
        kAXWindowMovedNotification,
        kAXWindowResizedNotification,
        kAXWindowMiniaturizedNotification,
        kAXWindowDeminiaturizedNotification,
        kAXTitleChangedNotification,
        kAXMenuOpenedNotification,
        kAXMenuClosedNotification,
    ]

    /// The structural set an app must accept before its cache is trusted: the notifications every app that
    /// reports its windows accepts on the application element. An app that took only a value or title
    /// notification cannot tell us when a window appears or the front window changes, so it is walk-only.
    /// `kAXUIElementDestroyedNotification` is deliberately not here: on the application element it reports the
    /// application itself, not its child windows, so closing a window is learned from the focused and main
    /// window changes, the layout change and the age limit instead.
    static let requiredNotificationNames: [String] = [
        kAXWindowCreatedNotification,
        kAXFocusedWindowChangedNotification,
        kAXMainWindowChangedNotification,
        kAXApplicationHiddenNotification,
    ]

    static func isObservable(accepted: Set<String>) -> Bool {
        requiredNotificationNames.allSatisfy(accepted.contains)
    }

    static func notificationKind(forAXName name: String) -> WorldNotification.Kind? {
        switch name {
        case kAXFocusedUIElementChangedNotification: return .focusedElementChanged
        case kAXFocusedWindowChangedNotification: return .focusedWindowChanged
        case kAXMainWindowChangedNotification: return .mainWindowChanged
        case kAXValueChangedNotification: return .valueChanged
        case kAXWindowCreatedNotification: return .windowCreated
        case kAXSheetCreatedNotification: return .sheetCreated
        case kAXLayoutChangedNotification: return .layoutChanged
        case kAXRowCountChangedNotification: return .rowCountChanged
        case kAXSelectedChildrenChangedNotification: return .selectedChildrenChanged
        case kAXApplicationHiddenNotification: return .appHidden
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

    private let backend: AXObserverBackend
    private let lock = NSLock()
    private var handler: (@Sendable (WorldNotification) -> Void)?
    /// Guarded by `lock`.
    private var entries: [pid_t: AXObserverSession] = [:]
    private var workspaceTokens: [NSObjectProtocol] = []
    private var defaultCenterTokens: [NSObjectProtocol] = []

    init(backend: AXObserverBackend = LiveAXObserverBackend()) {
        self.backend = backend
    }

    private struct TokenTransfer: @unchecked Sendable {
        let workspace: [NSObjectProtocol]
        let defaultCenter: [NSObjectProtocol]
    }

    deinit {
        let remaining = lock.withLock { () -> [AXObserverSession] in
            let all = Array(entries.values)
            entries.removeAll()
            handler = nil
            return all
        }
        let tokens = TokenTransfer(workspace: workspaceTokens, defaultCenter: defaultCenterTokens)
        let teardown: @Sendable () -> Void = {
            let wsCenter = NSWorkspace.shared.notificationCenter
            for token in tokens.workspace { wsCenter.removeObserver(token) }
            let defCenter = NotificationCenter.default
            for token in tokens.defaultCenter { defCenter.removeObserver(token) }
            for session in remaining {
                session.detach()
                session.unregisterAll()
                session.releaseContext()
            }
        }
        if Thread.isMainThread { teardown() } else { DispatchQueue.main.async(execute: teardown) }
    }

    /// The pids with a live observer, for tests and diagnostics.
    var watchedPIDs: [pid_t] { lock.withLock { entries.keys.sorted() } }

    func setHandler(_ handler: (@Sendable (WorldNotification) -> Void)?) {
        lock.withLock { self.handler = handler }
        runOnMain { [self] in
            if handler != nil { installWorkspaceObservers() } else { removeWorkspaceObservers() }
        }
    }

    /// Registers the notifications for `pid` and starts delivering them. Registration is a series of IPCs to the
    /// watched app, each bounded by `messagingTimeoutSeconds`: call this off the main thread and off the walk path
    /// (the scanner does, on its own queue). Returns `false` when the app is not observable (no permission, a
    /// refused observer, or an app that did not accept the structural set), and the model then walks that app
    /// every time instead of trusting a cache nobody can invalidate.
    @discardableResult
    func startObserving(pid: Int32) -> Bool {
        guard backend.isTrusted(), pid > 0 else { return false }
        if lock.withLock({ entries[pid] != nil }) { return true }
        guard let session = backend.makeSession(pid: pid, deliver: { [weak self] name in
            self?.receive(axName: name, pid: pid)
        }) else { return false }
        // The structural set first, and stop at the first one refused: an app that refuses it is walk-only, and every
        // further call to it is another slow IPC.
        var accepted = Set<String>()
        for name in Self.requiredNotificationNames {
            guard session.register(name) else { break }
            accepted.insert(name)
        }
        guard Self.isObservable(accepted: accepted) else {
            // Never attached, so no callback can be running: unwind and release right here.
            session.unregisterAll()
            session.releaseContext()
            return false
        }
        for name in Self.observedAXNotificationNames where !accepted.contains(name) && session.register(name) { accepted.insert(name) }
        let raced = lock.withLock { () -> Bool in
            if entries[pid] != nil { return true }
            entries[pid] = session
            return false
        }
        if raced {
            session.unregisterAll()
            session.releaseContext()
            return true
        }
        // The app may have quit while its notifications were being registered, and its termination notice may have
        // come before the entry existed: nothing would ever remove this one.
        if !backend.isAlive(pid: pid) {
            // Never attached, so no callback can be running. A termination that removed the entry first owns the
            // teardown.
            let ours = lock.withLock { () -> Bool in
                guard entries[pid] === session else { return false }
                entries[pid] = nil
                return true
            }
            if ours {
                session.unregisterAll()
                session.releaseContext()
            }
            return false
        }
        // Attached under the table lock, only if the entry is still this session. A termination on main removes the
        // entry under the same lock and then tears the session down, so the source is never added after teardown.
        return lock.withLock {
            guard entries[pid] === session else { return false }
            session.attach()
            return true
        }
    }

    /// Callable from any thread. The entry leaves the table now, so a late callback is dropped; the teardown runs
    /// on the main thread, in order: detach the source, remove the notifications, release the context.
    func stopObserving(pid: Int32) {
        guard let session = lock.withLock({ entries.removeValue(forKey: pid) }) else { return }
        runOnMain {
            session.detach()
            session.unregisterAll()
            session.releaseContext()
        }
    }

    /// An app quit: stop watching it and tell the model.
    func handleTermination(pid: Int32) {
        stopObserving(pid: pid)
        receive(kind: .appTerminated, pid: pid)
    }

    /// Display configuration or active Space changed: tell the model to invalidate every cached app.
    func handleEnvironmentChange(_ kind: WorldNotification.Kind) {
        receive(kind: kind, pid: 0)
    }

    // MARK: Delivery

    private func receive(axName: String, pid: pid_t) {
        // A callback already queued when the observer stopped reaches nobody.
        guard lock.withLock({ entries[pid] != nil }), let kind = Self.notificationKind(forAXName: axName) else { return }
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
            self?.handleTermination(pid: app.processIdentifier)
        })
        workspaceTokens.append(center.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.handleEnvironmentChange(.activeSpaceChanged)
        })
        if defaultCenterTokens.isEmpty {
            defaultCenterTokens.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
                self?.handleEnvironmentChange(.displayConfigurationChanged)
            })
        }
    }

    private func removeWorkspaceObservers() {
        let center = NSWorkspace.shared.notificationCenter
        for token in workspaceTokens { center.removeObserver(token) }
        workspaceTokens.removeAll()
        let defCenter = NotificationCenter.default
        for token in defaultCenterTokens { defCenter.removeObserver(token) }
        defaultCenterTokens.removeAll()
    }

    // MARK: Main-thread helpers

    private func runOnMain(_ work: @escaping @Sendable () -> Void) {
        if Thread.isMainThread { work() } else { DispatchQueue.main.async(execute: work) }
    }
}

// MARK: - The real Accessibility backend

/// What the C callback reads. Retained once by its session and released once by `releaseContext()` on main.
private final class ObserverContext {
    var deliver: (@Sendable (String) -> Void)?
    init(deliver: @escaping @Sendable (String) -> Void) { self.deliver = deliver }
}

struct LiveAXObserverBackend: AXObserverBackend {
    func isTrusted() -> Bool { AXIsProcessTrusted() }

    func isAlive(pid: pid_t) -> Bool { kill(pid, 0) == 0 || errno == EPERM }

    func makeSession(pid: pid_t, deliver: @escaping @Sendable (String) -> Void) -> AXObserverSession? {
        var created: AXObserver?
        let callback: AXObserverCallback = { _, _, notification, refcon in
            guard let refcon else { return }
            let context = Unmanaged<ObserverContext>.fromOpaque(refcon).takeUnretainedValue()
            context.deliver?(notification as String)
        }
        guard AXObserverCreate(pid, callback, &created) == .success, let observer = created else { return nil }
        let application = AXUIElementCreateApplication(pid)
        // A hung front app must not stall registration: each call below waits at most this long.
        guard AXUIElementSetMessagingTimeout(application, AXObserverHub.messagingTimeoutSeconds) == .success else { return nil }
        let context = ObserverContext(deliver: deliver)
        let refcon = Unmanaged.passRetained(context).toOpaque()
        return LiveAXObserverSession(observer: observer, application: application, refcon: refcon)
    }
}

private final class LiveAXObserverSession: AXObserverSession, @unchecked Sendable {
    private let observer: AXObserver
    private let application: AXUIElement
    private let refcon: UnsafeMutableRawPointer
    private let source: CFRunLoopSource
    private var registered: [CFString] = []
    private var released = false

    init(observer: AXObserver, application: AXUIElement, refcon: UnsafeMutableRawPointer) {
        self.observer = observer
        self.application = application
        self.refcon = refcon
        source = AXObserverGetRunLoopSource(observer)
    }

    func register(_ name: String) -> Bool {
        let result = AXObserverAddNotification(observer, application, name as CFString, refcon)
        guard result == .success || result == .notificationAlreadyRegistered else { return false }
        registered.append(name as CFString)
        return true
    }

    func attach() {
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CFRunLoopWakeUp(CFRunLoopGetMain())
    }

    func detach() {
        CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
    }

    func unregisterAll() {
        for name in registered { _ = AXObserverRemoveNotification(observer, application, name) }
        registered = []
    }

    func releaseContext() {
        guard !released else { return }
        released = true
        let context = Unmanaged<ObserverContext>.fromOpaque(refcon)
        context.takeUnretainedValue().deliver = nil
        context.release()
    }
}
