import AppKit
import ApplicationServices
import Foundation
import ZeusCore

/// Foreground-only macOS Accessibility control scanner and one-shot `AXPress` invoker
/// (adapted from saadkamal/opensky controls/mac.js, MIT License).
///
/// Safety guarantees:
/// - Never prompts for Accessibility (reads `AXIsProcessTrusted()` only).
/// - Never sets messaging timeout on the system-wide AX object (sets 40 ms per app/window/element).
/// - Never reads `AXValue`, window titles, or password/secure fields (`AXSecureTextField`).
/// - Verifies z-order occlusion via `AXUIElementCopyElementAtPosition`.
/// - Marks a snapshot used BEFORE performing `AXPress` so an uncertain activation is never replayed.
final class DesktopAXScanner: @unchecked Sendable {
    static let shared = DesktopAXScanner()

    private static let supportedRoles: [String: DesktopControlRole] = [
        "AXButton": .button,
        "AXLink": .link,
        "AXCheckBox": .checkbox,
        "AXTab": .tab,
        "AXTabButton": .tab,
        "AXRadioButton": .radio,
        "AXMenuItem": .menuitem,
        "AXSwitch": .switch,
    ]

    private static let containerRoles: Set<String> = [
        "AXGroup", "AXToolbar", "AXWebArea", "AXScrollArea", "AXSplitGroup",
        "AXTabGroup", "AXRadioGroup", "AXSheet", "AXDrawer", "AXPopover",
        "AXList", "AXTable", "AXOutline", "AXRow", "AXCell", "AXGrid", "AXMenu",
    ]

    private static let maxQueueElements = 256
    private static let maxCollectedControls = 64
    private static let elementTimeoutSeconds: Float = 0.04

    private struct SavedEntry {
        let element: AXUIElement
        let control: DesktopRawControl
    }

    private struct SavedSnapshot {
        let ownerPID: pid_t
        let windowID: String
        let windowElement: AXUIElement
        let entries: [SavedEntry]
        var used: Bool
    }

    private let queue = DispatchQueue(label: "app.zeus.desktop-ax-scanner", qos: .userInitiated)
    private let lock = NSLock()
    private var saved: SavedSnapshot?
    private var cancelledToken: UInt64 = 0

    func clear() {
        lock.withLock {
            cancelledToken &+= 1
            saved = nil
        }
    }

    /// Captures a bounded snapshot of visible interactive controls in the frontmost non-Zeus window.
    func snapshot() async -> DesktopControlSnapshot? {
        let token = lock.withLock { cancelledToken }
        return await withCheckedContinuation { continuation in
            queue.async { [weak self] in
                guard let self else { continuation.resume(returning: nil); return }
                let result = self.runSnapshot(token: token)
                continuation.resume(returning: result)
            }
        }
    }

    /// Re-verifies that `target` is still live, focused, unoccluded, and unchanged in its window.
    func matches(_ target: DesktopControlTarget) async -> Bool {
        let token = lock.withLock { cancelledToken }
        return await withCheckedContinuation { continuation in
            queue.async { [weak self] in
                guard let self else { continuation.resume(returning: false); return }
                continuation.resume(returning: self.runVerifyOrPress(target: target, press: false, token: token))
            }
        }
    }

    /// Re-verifies `target` and performs `AXPress` ONCE without moving the mouse.
    /// Marks the saved snapshot used before invoking so a timeout or uncertain app response is never retried.
    func press(_ target: DesktopControlTarget) async -> Bool {
        let token = lock.withLock { cancelledToken }
        return await withCheckedContinuation { continuation in
            queue.async { [weak self] in
                guard let self else { continuation.resume(returning: false); return }
                continuation.resume(returning: self.runVerifyOrPress(target: target, press: true, token: token))
            }
        }
    }

    // MARK: - Synchronous AX implementation (runs strictly on private `queue`)

    private func isCancelled(_ token: UInt64, deadline: TimeInterval) -> Bool {
        if ProcessInfo.processInfo.systemUptime >= deadline { return true }
        return lock.withLock { cancelledToken != token }
    }

    private struct ActiveFocus {
        let window: AXUIElement
        let ownerPID: pid_t
        let rect: CGRect
    }

    private func focusedWindow(desktop: AXUIElement, ownPID: pid_t) -> ActiveFocus? {
        guard let app = copyElement(desktop, attribute: kAXFocusedApplicationAttribute as CFString) else { return nil }
        var pid: pid_t = 0
        guard AXUIElementGetPid(app, &pid) == .success, pid > 0, pid != ownPID else { return nil }
        guard AXUIElementSetMessagingTimeout(app, Self.elementTimeoutSeconds) == .success else { return nil }

        let appVals = copyMultiple(app, attributes: [
            kAXFrontmostAttribute as CFString,
            kAXHiddenAttribute as CFString,
            kAXFocusedWindowAttribute as CFString,
        ])
        guard appVals.count == 3,
              boolValue(appVals[0]) == true,
              boolValue(appVals[1]) != true,
              let win = elementValue(appVals[2]) else {
            return nil
        }
        var winPID: pid_t = 0
        guard AXUIElementGetPid(win, &winPID) == .success, winPID == pid else { return nil }
        guard AXUIElementSetMessagingTimeout(win, Self.elementTimeoutSeconds) == .success else { return nil }

        let winVals = copyMultiple(win, attributes: [
            kAXRoleAttribute as CFString,
            kAXMinimizedAttribute as CFString,
            kAXPositionAttribute as CFString,
            kAXSizeAttribute as CFString,
        ])
        guard winVals.count == 4,
              stringValue(winVals[0]) == "AXWindow",
              boolValue(winVals[1]) != true,
              let rect = rectValue(position: winVals[2], size: winVals[3]) else {
            return nil
        }
        return ActiveFocus(window: win, ownerPID: pid, rect: rect)
    }

    private func stillFocused(_ active: ActiveFocus, desktop: AXUIElement, ownPID: pid_t) -> Bool {
        guard let latest = focusedWindow(desktop: desktop, ownPID: ownPID) else { return false }
        return latest.ownerPID == active.ownerPID
            && CFEqual(latest.window, active.window)
            && latest.rect == active.rect
    }

    private func hitMatches(element: AXUIElement, at point: CGPoint, desktop: AXUIElement, ownerPID: pid_t) -> Bool {
        var topRef: AXUIElement?
        guard AXUIElementCopyElementAtPosition(desktop, Float(point.x), Float(point.y), &topRef) == .success,
              let top = topRef else {
            return false
        }
        if CFEqual(element, top) { return true }
        var topPID: pid_t = 0
        guard AXUIElementGetPid(top, &topPID) == .success, topPID == ownerPID else { return false }
        guard AXUIElementSetMessagingTimeout(top, Self.elementTimeoutSeconds) == .success else { return false }
        let vals = copyMultiple(top, attributes: [kAXRoleAttribute as CFString, kAXParentAttribute as CFString])
        guard vals.count == 2,
              let role = stringValue(vals[0]),
              role == "AXStaticText" || role == "AXImage",
              let parent = elementValue(vals[1]) else {
            return false
        }
        var parentPID: pid_t = 0
        return AXUIElementGetPid(parent, &parentPID) == .success && parentPID == ownerPID && CFEqual(element, parent)
    }

    private func inspect(
        element: AXUIElement,
        active: ActiveFocus,
        desktop: AXUIElement,
        enqueue: ((AXUIElement) -> Void)?
    ) -> (role: DesktopControlRole, name: String, rect: CGRect)? {
        var pid: pid_t = 0
        guard AXUIElementGetPid(element, &pid) == .success, pid == active.ownerPID else { return nil }
        guard AXUIElementSetMessagingTimeout(element, Self.elementTimeoutSeconds) == .success else { return nil }

        let meta = copyMultiple(element, attributes: [
            kAXRoleAttribute as CFString,
            kAXSubroleAttribute as CFString,
            kAXHiddenAttribute as CFString,
            kAXEnabledAttribute as CFString,
        ])
        guard meta.count == 4 else { return nil }
        let role = stringValue(meta[0]) ?? ""
        let subrole = stringValue(meta[1]) ?? ""
        if boolValue(meta[2]) == true || boolValue(meta[3]) == false || subrole == "AXSecureTextField" {
            return nil
        }
        if Self.containerRoles.contains(role) {
            enqueue?(element)
            return nil
        }
        guard let mappedRole = Self.supportedRoles[role], boolValue(meta[3]) == true else { return nil }

        // Only inspect label/geometry on allowlisted controls; never read AXValue.
        let props = copyMultiple(element, attributes: [
            kAXWindowAttribute as CFString,
            kAXPositionAttribute as CFString,
            kAXSizeAttribute as CFString,
            kAXTitleAttribute as CFString,
            kAXDescriptionAttribute as CFString,
        ])
        guard props.count == 5,
              let parentWin = elementValue(props[0]) else {
            return nil
        }
        var parentWinPID: pid_t = 0
        guard AXUIElementGetPid(parentWin, &parentWinPID) == .success,
              parentWinPID == active.ownerPID,
              CFEqual(active.window, parentWin),
              let box = rectValue(position: props[1], size: props[2]) else {
            return nil
        }
        guard box.minX >= active.rect.minX,
              box.maxX <= active.rect.maxX,
              box.minY >= active.rect.minY,
              box.maxY <= active.rect.maxY else {
            return nil
        }
        let rawLabel = {
            if let t = stringValue(props[3]), !t.isEmpty { return t }
            return stringValue(props[4]) ?? ""
        }()
        let clean = DesktopControlNameFilter.clean(rawLabel)
        guard !clean.isEmpty else { return nil }
        let center = CGPoint(x: box.midX, y: box.midY)
        guard hitMatches(element: element, at: center, desktop: desktop, ownerPID: active.ownerPID) else { return nil }

        let canonicalRole: DesktopControlRole
        if subrole == "AXSwitch" {
            canonicalRole = .switch
        } else if subrole == "AXTabButton" {
            canonicalRole = .tab
        } else {
            canonicalRole = mappedRole
        }
        return (canonicalRole, clean, box)
    }

    private func runSnapshot(token: UInt64) -> DesktopControlSnapshot? {
        let deadline = ProcessInfo.processInfo.systemUptime + 0.160
        guard AXIsProcessTrusted(), !isCancelled(token, deadline: deadline) else { return nil }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let desktop = AXUIElementCreateSystemWide()
        guard let active = focusedWindow(desktop: desktop, ownPID: ownPID) else {
            lock.withLock { saved = nil }
            return nil
        }

        let previous = lock.withLock { saved }
        let sameWindow = previous.map { $0.ownerPID == active.ownerPID && CFEqual($0.windowElement, active.window) } ?? false

        var bfsQueue: [AXUIElement] = []
        bfsQueue.reserveCapacity(Self.maxQueueElements)
        var collected: [SavedEntry] = []
        collected.reserveCapacity(Self.maxCollectedControls)

        func enqueueChildren(of container: AXUIElement) {
            let room = Self.maxQueueElements - bfsQueue.count
            guard room > 0 else { return }
            var values: CFArray?
            var err = AXUIElementCopyAttributeValues(container, kAXVisibleChildrenAttribute as CFString, 0, room, &values)
            var list = (err == .success ? (values as? [AXUIElement]) : nil) ?? []
            if list.isEmpty {
                values = nil
                err = AXUIElementCopyAttributeValues(container, kAXChildrenAttribute as CFString, 0, room, &values)
                list = (err == .success ? (values as? [AXUIElement]) : nil) ?? []
            }
            for child in list.prefix(room) {
                bfsQueue.append(child)
            }
        }

        enqueueChildren(of: active.window)
        var idx = 0
        while idx < bfsQueue.count {
            if collected.count >= Self.maxCollectedControls || isCancelled(token, deadline: deadline - 0.030) {
                break
            }
            let el = bfsQueue[idx]
            idx += 1
            guard let info = inspect(element: el, active: active, desktop: desktop, enqueue: enqueueChildren) else {
                continue
            }
            if collected.contains(where: { CFEqual($0.element, el) }) { continue }
            let reusedID: String? = sameWindow
                ? previous?.entries.first(where: { CFEqual($0.element, el) })?.control.id
                : nil
            let control = DesktopRawControl(
                id: reusedID ?? UUID().uuidString,
                role: info.role,
                name: info.name,
                x: Double(info.rect.origin.x),
                y: Double(info.rect.origin.y),
                width: Double(info.rect.size.width),
                height: Double(info.rect.size.height)
            )
            collected.append(SavedEntry(element: el, control: control))
        }

        guard !isCancelled(token, deadline: deadline), stillFocused(active, desktop: desktop, ownPID: ownPID) else {
            lock.withLock { saved = nil }
            return nil
        }

        let windowID = (sameWindow ? previous?.windowID : nil) ?? UUID().uuidString
        let nextSaved = SavedSnapshot(
            ownerPID: active.ownerPID,
            windowID: windowID,
            windowElement: active.window,
            entries: collected,
            used: false
        )
        lock.withLock {
            if cancelledToken == token {
                saved = nextSaved
            }
        }
        return DesktopControlSnapshot(windowID: windowID, controls: collected.map(\.control))
    }

    private func runVerifyOrPress(target: DesktopControlTarget, press: Bool, token: UInt64) -> Bool {
        let deadline = ProcessInfo.processInfo.systemUptime + 0.240
        guard AXIsProcessTrusted(), !isCancelled(token, deadline: deadline) else { return false }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let desktop = AXUIElementCreateSystemWide()
        guard let active = focusedWindow(desktop: desktop, ownPID: ownPID) else { return false }

        let matchedEntry: SavedEntry? = lock.withLock {
            guard let snap = saved,
                  !snap.used,
                  snap.ownerPID == active.ownerPID,
                  snap.windowID == target.windowID,
                  CFEqual(snap.windowElement, active.window) else {
                return nil
            }
            return snap.entries.first { $0.control == target.control }
        }
        guard let entry = matchedEntry else { return false }
        if press && entry.control.role != .button { return false }

        if entry.control.role == .button {
            var actionsRef: CFArray?
            guard AXUIElementCopyActionNames(entry.element, &actionsRef) == .success,
                  let names = actionsRef as? [String],
                  names.count <= 64,
                  names.contains(kAXPressAction as String) else {
                return false
            }
        }

        guard !isCancelled(token, deadline: deadline),
              let live = inspect(element: entry.element, active: active, desktop: desktop, enqueue: nil) else {
            return false
        }
        let liveControl = DesktopRawControl(
            id: entry.control.id,
            role: live.role,
            name: live.name,
            x: Double(live.rect.origin.x),
            y: Double(live.rect.origin.y),
            width: Double(live.rect.size.width),
            height: Double(live.rect.size.height)
        )
        guard liveControl == entry.control, stillFocused(active, desktop: desktop, ownPID: ownPID) else {
            return false
        }

        if press {
            let claimed: Bool = lock.withLock {
                guard var snap = saved, !snap.used, snap.windowID == target.windowID else { return false }
                snap.used = true
                saved = snap
                return true
            }
            guard claimed, !isCancelled(token, deadline: deadline) else { return false }
            return AXUIElementPerformAction(entry.element, kAXPressAction as CFString) == .success
        }
        return true
    }

    // MARK: - CF Helpers

    private func copyElement(_ el: AXUIElement, attribute: CFString) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, attribute, &value) == .success,
              let value,
              CFGetTypeID(value) == AXUIElementGetTypeID() else {
            return nil
        }
        return (value as! AXUIElement)
    }

    private func copyMultiple(_ el: AXUIElement, attributes: [CFString]) -> [AnyObject] {
        var raw: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(el, attributes as CFArray, [], &raw) == .success,
              let list = raw as? [AnyObject],
              list.count == attributes.count else {
            return []
        }
        return list
    }

    private func stringValue(_ obj: AnyObject) -> String? {
        guard let str = obj as? String, str.count <= 96 else { return nil }
        return str
    }

    private func boolValue(_ obj: AnyObject) -> Bool? {
        guard CFGetTypeID(obj) == CFBooleanGetTypeID(), let num = obj as? NSNumber else { return nil }
        return num.boolValue
    }

    private func elementValue(_ obj: AnyObject) -> AXUIElement? {
        guard CFGetTypeID(obj) == AXUIElementGetTypeID() else { return nil }
        return (obj as! AXUIElement)
    }

    private func rectValue(position: AnyObject, size: AnyObject) -> CGRect? {
        guard CFGetTypeID(position) == AXValueGetTypeID(),
              CFGetTypeID(size) == AXValueGetTypeID() else {
            return nil
        }
        let posVal = (position as! AXValue)
        let sizeVal = (size as! AXValue)
        var pt = CGPoint.zero
        var sz = CGSize.zero
        guard AXValueGetValue(posVal, .cgPoint, &pt),
              AXValueGetValue(sizeVal, .cgSize, &sz),
              pt.x.isFinite, pt.y.isFinite,
              sz.width.isFinite, sz.height.isFinite,
              sz.width > 0, sz.height > 0 else {
            return nil
        }
        return CGRect(origin: pt, size: sz)
    }
}
