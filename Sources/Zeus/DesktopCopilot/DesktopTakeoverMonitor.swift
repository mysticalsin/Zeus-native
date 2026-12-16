import AppKit
import ApplicationServices
import Carbon.HIToolbox
import CoreGraphics
import Foundation
import ZeusCore

/// The operating system's view of the person's input, as values. The real one is a listen-only event tap; the
/// synthetic desktop swaps in a scripted one, so no test installs a tap or asks for a permission.
@MainActor
protocol DesktopInputObserver: AnyObject {
    /// Starts reporting. Returns false when the system would not give a tap (no Input Monitoring or Accessibility).
    func start(_ handler: @escaping @MainActor (DesktopObservedInput) -> Void) -> Bool
    func stop()
}

/// The active Escape tap: it can consume the key, so it exists only while a run is active. The handler gets the
/// event time in milliseconds and returns whether to consume it.
@MainActor
protocol DesktopEscapeInterceptor: AnyObject {
    func start(_ handler: @escaping @MainActor (Double) -> Bool) -> Bool
    func stop()
}

/// The event-based takeover monitor (G6). Replaces the 45 ms pointer poll: the person's first real mouse move,
/// click or key is reported the moment it happens, and Zeus's own events (they carry the Zeus tag) never are.
@MainActor
final class DesktopTakeoverMonitor {
    private var classifier: DesktopTakeoverClassifier
    private let observer: any DesktopInputObserver
    private let onTakeover: @MainActor (DesktopTakeoverReason) -> Void
    private(set) var isRunning = false

    init(
        mode: DesktopPointerTolerance,
        initialPointer: DesktopPoint,
        observer: any DesktopInputObserver,
        onTakeover: @escaping @MainActor (DesktopTakeoverReason) -> Void
    ) {
        classifier = DesktopTakeoverClassifier(mode: mode, initialPointer: initialPointer)
        self.observer = observer
        self.onTakeover = onTakeover
    }

    /// Starts listening. When the system gives no tap the run is not unprotected: every action still checks the
    /// pointer and the keyboard before it posts.
    func start() {
        isRunning = observer.start { [weak self] input in self?.ingest(input) }
    }

    func stop() {
        observer.stop()
        isRunning = false
    }

    private func ingest(_ input: DesktopObservedInput) {
        guard isRunning, let reason = classifier.observe(input) else { return }
        // One report per arming: the executor re-arms for the next run.
        stop()
        onTakeover(reason)
    }
}

// MARK: - Real taps

/// Listen-only tap for mouse moves, button presses and key-downs. Runs on the main run loop, so the callback is
/// already on the main thread.
@MainActor
final class SystemInputObserver: DesktopInputObserver {
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var handler: (@MainActor (DesktopObservedInput) -> Void)?

    func start(_ handler: @escaping @MainActor (DesktopObservedInput) -> Void) -> Bool {
        stop()
        let types: [CGEventType] = [
            .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
            .leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown,
        ]
        let mask = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
        let callback: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            let observer = Unmanaged<SystemInputObserver>.fromOpaque(refcon).takeUnretainedValue()
            MainActor.assumeIsolated { observer.receive(type: type, event: event) }
            return Unmanaged.passUnretained(event)
        }
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly,
            eventsOfInterest: mask, callback: callback, userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.tap = tap
        self.source = source
        self.handler = handler
        return true
    }

    func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
        handler = nil
    }

    private func receive(type: CGEventType, event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return
        }
        let userData = event.getIntegerValueField(.eventSourceUserData)
        let location = DesktopPoint(x: Double(event.location.x), y: Double(event.location.y))
        switch type {
        case .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
            handler?(.mouseMoved(to: location, userData: userData))
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            handler?(.mouseButton(at: location, userData: userData))
        case .keyDown:
            handler?(.key(
                code: Int(event.getIntegerValueField(.keyboardEventKeycode)),
                aimedAtZeusPanel: Self.keyIsAimedAtAZeusPanel(),
                userData: userData
            ))
        default:
            break
        }
    }

    /// A key goes to a Zeus panel when Zeus is the active app and one of its windows is key (the Copilot bar,
    /// a review card, Settings). Typing there is the person using Zeus, not taking the Mac back from it.
    static func keyIsAimedAtAZeusPanel() -> Bool {
        NSApp?.isActive == true && NSApp.keyWindow != nil
    }
}

/// Active tap on Escape. Consumes the key (the handler says when) so an app behind Zeus never sees the press
/// that stops a run. Without Accessibility the tap cannot be created and the bar's local monitor stays the
/// fallback. Ignores Escape that Zeus posted itself.
@MainActor
final class SystemEscapeInterceptor: DesktopEscapeInterceptor {
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var handler: (@MainActor (Double) -> Bool)?
    /// Whether the last Escape press was consumed, so its key repeats are too instead of leaking to the app.
    private var lastPressWasConsumed = false

    func start(_ handler: @escaping @MainActor (Double) -> Bool) -> Bool {
        stop()
        let mask = CGEventMask(1) << CGEventType.keyDown.rawValue
        let callback: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            let interceptor = Unmanaged<SystemEscapeInterceptor>.fromOpaque(refcon).takeUnretainedValue()
            let consumed = MainActor.assumeIsolated { interceptor.shouldConsume(type: type, event: event) }
            return consumed ? nil : Unmanaged.passUnretained(event)
        }
        guard AXIsProcessTrusted(),
              let tap = CGEvent.tapCreate(
                tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                eventsOfInterest: mask, callback: callback, userInfo: Unmanaged.passUnretained(self).toOpaque()
              ) else { return false }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.tap = tap
        self.source = source
        self.handler = handler
        return true
    }

    func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
        handler = nil
    }

    private func shouldConsume(type: CGEventType, event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        }
        guard type == .keyDown,
              event.getIntegerValueField(.keyboardEventKeycode) == Int64(kVK_Escape),
              event.flags.intersection([.maskCommand, .maskShift, .maskControl, .maskAlternate]).isEmpty,
              !DriveInputAttribution.isOwnEvent(userData: event.getIntegerValueField(.eventSourceUserData)) else { return false }
        if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 { return lastPressWasConsumed }
        lastPressWasConsumed = handler?(ProcessInfo.processInfo.systemUptime * 1000.0) ?? false
        return lastPressWasConsumed
    }
}
