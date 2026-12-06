import AppKit
import ApplicationServices
import ZeusCore

/// Carries an accessibility notification name from the C callback to the main actor.
final class WalkthroughAXBox: @unchecked Sendable {
    let sink: @MainActor @Sendable (String) -> Void
    init(sink: @escaping @MainActor @Sendable (String) -> Void) { self.sink = sink }
}

/// The C callback cannot capture. It reads the box and hops to the main actor.
/// It does not read or change any accessibility element.
private func walkthroughObserverCallback(_ observer: AXObserver, _ element: AXUIElement, _ notification: CFString,
                                         _ refcon: UnsafeMutableRawPointer?) {
    guard let refcon else { return }
    let box = Unmanaged<WalkthroughAXBox>.fromOpaque(refcon).takeUnretainedValue()
    let name = notification as String
    let sink = box.sink
    DispatchQueue.main.async { MainActor.assumeIsolated { sink(name) } }
}

enum WalkthroughAXObserver {
    nonisolated static func make(pid: pid_t) -> AXObserver? {
        var created: AXObserver?
        guard AXObserverCreate(pid, walkthroughObserverCallback, &created) == .success else { return nil }
        return created
    }
}

/// Removes the observer and its run-loop source. Deinit always tears the watch down.
private final class WalkthroughAXCleanup: @unchecked Sendable {
    private let lock = NSLock()
    private var observer: AXObserver?
    private var source: CFRunLoopSource?
    private var registered: [AXUIElement] = []
    private var box: WalkthroughAXBox?

    func store(observer: AXObserver, source: CFRunLoopSource, registered: [AXUIElement], box: WalkthroughAXBox) {
        lock.lock()
        self.observer = observer
        self.source = source
        self.registered = registered
        self.box = box
        lock.unlock()
    }

    func tearDown() {
        lock.lock()
        let observer = self.observer
        let source = self.source
        let registered = self.registered
        let box = self.box
        self.observer = nil
        self.source = nil
        self.registered = []
        self.box = nil
        lock.unlock()
        withExtendedLifetime(box) {
            if let observer {
                for item in registered {
                    for name in LiveWalkthroughAccessibility.activationNotifications {
                        _ = AXObserverRemoveNotification(observer, item, name as CFString)
                    }
                }
            }
            if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        }
    }

    deinit { tearDown() }
}

/// Watches one control so a walkthrough can hear an accessibility activation.
/// It uses trust the owner already granted. It never prompts and never presses the control.
@MainActor
final class WalkthroughAccessibilityWatch {
    private let cleanup = WalkthroughAXCleanup()
    private(set) var isWatching = false

    /// Starts watching `elementRef` when that live element is still in the newest snapshot,
    /// otherwise the element at `point`. Returns false when Accessibility is not trusted,
    /// the control is Zeus itself, or nothing there accepts an activation notification.
    @discardableResult
    func start(elementRef: String?, point: CGPoint, handler: @escaping @MainActor @Sendable (String) -> Void) -> Bool {
        stop()
        guard AXIsProcessTrusted() else { return false }
        guard let element = element(elementRef: elementRef, point: point) else { return false }
        AXUIElementSetMessagingTimeout(element, 0.1)
        var pid: pid_t = 0
        guard AXUIElementGetPid(element, &pid) == .success, pid != getpid(),
              let created = WalkthroughAXObserver.make(pid: pid) else { return false }
        let carrier = WalkthroughAXBox(sink: handler)
        let refcon = Unmanaged.passUnretained(carrier).toOpaque()
        var accepted = false
        for name in LiveWalkthroughAccessibility.activationNotifications {
            if AXObserverAddNotification(created, element, name as CFString, refcon) == .success {
                accepted = true
            }
        }
        guard accepted else { return false }
        let registered = [element]
        let runLoopSource = AXObserverGetRunLoopSource(created)
        CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        cleanup.store(observer: created, source: runLoopSource, registered: registered, box: carrier)
        isWatching = true
        return true
    }

    func stop() {
        cleanup.tearDown()
        isWatching = false
    }

    private func element(elementRef: String?, point: CGPoint) -> AXUIElement? {
        if let elementRef, let resolved = try? AXSnapshotter.shared.resolve(elementRef, relocate: true) {
            return resolved.1
        }
        guard point.x.isFinite, point.y.isFinite else { return nil }
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.1)
        var found: AXUIElement?
        guard AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &found) == .success else {
            return nil
        }
        return found
    }
}
