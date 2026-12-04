import AppKit
import ApplicationServices
import ZeusCore

/// Snap actions on the existing Zeus status item.
///
/// Left click still opens the Zeus panel: this controller never installs a menu and never changes the
/// button action. The right-click menu lists left, right, top, the named preset, and the switch.
/// A QA startup never starts this, and it never adds a second status item.
@MainActor
final class MenuBarSnapController: NSObject {
    private let item: NSStatusItem
    private var choice: MenuBarSnapChoice
    private var preset: MenuBarSnapPreset
    private var running = false

    init(item: NSStatusItem) {
        self.item = item
        self.choice = Self.storedChoice()
        self.preset = Self.storedPreset()
        super.init()
    }

    func start() {
        guard !running else { return }
        running = true
        choice = Self.storedChoice()
        preset = Self.storedPreset()
    }

    func stop() {
        running = false
    }

    /// The right-click section. Off hides the four actions and keeps the switch.
    func menuItems() -> [NSMenuItem] {
        guard item.button != nil else { return [] }
        let menu = MenuBarSnapMenu.make(enabled: running && choice.enabled, preset: preset)
        var items = menu.actions.map(actionItem)
        if !items.isEmpty { items.append(.separator()) }
        items.append(toggleItem(menu.toggle))
        return items
    }

    func setEnabled(_ on: Bool) {
        let next = MenuBarSnapChoice(enabled: on)
        guard next != choice else { return }
        choice = next
        if !TopBarStyle.isSnapshot {
            UserDefaults.standard.set(on, forKey: MenuBarSnap.storageKey)
        }
    }

    private func actionItem(_ row: MenuBarSnapMenu.Item) -> NSMenuItem {
        let item = NSMenuItem(title: row.title, action: #selector(snap(_:)), keyEquivalent: "")
        item.target = self
        item.isEnabled = row.enabled && running && choice.enabled
        item.state = row.checked ? .on : .off
        item.representedObject = row.place?.rawValue
        item.setAccessibilityLabel(row.accessibilityLabel)
        item.identifier = NSUserInterfaceItemIdentifier("zeus.snap.\(row.id)")
        return item
    }

    private func toggleItem(_ row: MenuBarSnapMenu.Item) -> NSMenuItem {
        let item = NSMenuItem(title: row.title, action: #selector(toggleSnap(_:)), keyEquivalent: "")
        item.target = self
        item.isEnabled = row.enabled
        item.state = (running && choice.enabled) ? .on : .off
        item.setAccessibilityLabel(row.accessibilityLabel)
        item.identifier = NSUserInterfaceItemIdentifier("zeus.snap.\(row.id)")
        return item
    }

    @objc private func snap(_ sender: NSMenuItem) {
        guard running, choice.enabled, let raw = sender.representedObject as? String,
              let place = MenuBarSnapPlace(rawValue: raw) else { return }
        _ = MenuBarSnapWindow.apply(place, preset: preset)
    }

    @objc private func toggleSnap(_ sender: Any?) {
        setEnabled(!choice.enabled)
    }

    private static func storedChoice() -> MenuBarSnapChoice {
        let defaults = UserDefaults.standard
        let stored: Bool? = defaults.object(forKey: MenuBarSnap.storageKey) == nil
            ? nil
            : defaults.bool(forKey: MenuBarSnap.storageKey)
        return MenuBarSnapChoice.resolved(stored: stored)
    }

    private static func storedPreset() -> MenuBarSnapPreset {
        let stored = UserDefaults.standard.object(forKey: MenuBarSnap.presetNameKey) as? String
        return MenuBarSnap.preset(named: stored)
    }
}

/// Moves the front standard window. Displays come from the window manager.
///
/// Accessibility off, Zeus itself, or a frame that does not land returns false. This never prompts,
/// and it never captures the screen, the microphone, or audio.
@MainActor
enum MenuBarSnapWindow {
    private static let messagingTimeout: Float = 0.25

    private static var savedFramesBeforeFill: [String: TileRect] = [:]

    static func apply(_ place: MenuBarSnapPlace, preset: MenuBarSnapPreset) -> Bool {
        guard AccessibilityGate.trusted else { return false }
        guard let app = NSWorkspace.shared.frontmostApplication, !app.isTerminated, !app.isHidden else { return false }
        guard app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return false }
        guard let element = focusedWindow(of: app.processIdentifier) else { return false }
        guard isStandardWindow(element), sizeIsSettable(element), let current = readFrame(of: element) else { return false }
        let displays = AXTilingWindowDriver().displays().map { display in
            MenuBarSnapDisplay(
                id: String(display.id),
                visible: MenuBarSnapRect(
                    x: display.visibleFrame.x,
                    y: display.visibleFrame.y,
                    width: display.visibleFrame.width,
                    height: display.visibleFrame.height
                )
            )
        }
        let window = MenuBarSnapRect(x: current.x, y: current.y, width: current.width, height: current.height)
        guard let display = MenuBarSnapFrames.display(holding: window, among: displays),
              let target = MenuBarSnapFrames.frame(place, on: display.visible, preset: preset) else { return false }
        let asked = TileRect(x: target.x, y: target.y, width: target.width, height: target.height)
        write(asked, on: element)
        return TileReadBack.landed(intended: asked, actual: readFrame(of: element))
    }

    /// Fills the display's visible frame without entering macOS fullscreen or creating a new Space,
    /// toggling back to the window's prior frame on a second invocation.
    @discardableResult
    static func fillWithoutSpace() -> Bool {
        guard AccessibilityGate.trusted else { return false }
        guard let app = NSWorkspace.shared.frontmostApplication, !app.isTerminated, !app.isHidden else { return false }
        guard app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return false }
        guard let element = focusedWindow(of: app.processIdentifier) else { return false }
        guard isStandardWindow(element), sizeIsSettable(element), let current = readFrame(of: element) else { return false }
        let displays = AXTilingWindowDriver().displays().map { display in
            MenuBarSnapDisplay(
                id: String(display.id),
                visible: MenuBarSnapRect(
                    x: display.visibleFrame.x,
                    y: display.visibleFrame.y,
                    width: display.visibleFrame.width,
                    height: display.visibleFrame.height
                )
            )
        }
        let window = MenuBarSnapRect(x: current.x, y: current.y, width: current.width, height: current.height)
        guard let display = MenuBarSnapFrames.display(holding: window, among: displays) else { return false }
        let visible = TileRect(x: display.visible.x, y: display.visible.y, width: display.visible.width, height: display.visible.height)
        let key = stableWindowKey(for: element, pid: app.processIdentifier)
        pruneExitedFillEntries()
        guard let decision = WindowFillToggle.nextFrame(
            current: current,
            visibleFrame: visible,
            remembered: savedFramesBeforeFill[key]
        ) else { return false }
        switch decision {
        case .fill(let target, let saving):
            write(target, on: element)
            let landed = TileReadBack.landed(intended: target, actual: readFrame(of: element))
            if landed { savedFramesBeforeFill[key] = saving }
            return landed
        case .restore(let target):
            write(target, on: element)
            let landed = TileReadBack.landed(intended: target, actual: readFrame(of: element))
            if landed { savedFramesBeforeFill.removeValue(forKey: key) }
            return landed
        }
    }

    private typealias AXWindowIDFn = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError
    private nonisolated(unsafe) static let axGetWindowID: AXWindowIDFn? = {
        guard let handle = dlopen("/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices", RTLD_LAZY),
              let sym = dlsym(handle, "_AXUIElementGetWindow") else { return nil }
        return unsafeBitCast(sym, to: AXWindowIDFn.self)
    }()

    private static func stableWindowKey(for element: AXUIElement, pid: pid_t) -> String {
        if let fn = axGetWindowID {
            var wid: CGWindowID = 0
            if fn(element, &wid) == .success, wid != 0 {
                return "\(pid):wid:\(wid)"
            }
        }
        let subrole = stringAttribute(kAXSubroleAttribute, of: element) ?? "window"
        return "\(pid):\(subrole)"
    }

    private static func pruneExitedFillEntries() {
        let alive = Set(NSWorkspace.shared.runningApplications.map { String($0.processIdentifier) })
        savedFramesBeforeFill = savedFramesBeforeFill.filter { key, _ in
            guard let pidPrefix = key.split(separator: ":").first else { return false }
            return alive.contains(String(pidPrefix))
        }
    }

    private static func focusedWindow(of pid: pid_t) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, messagingTimeout)
        var raw: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &raw) == .success, let raw else { return nil }
        return axElement(raw)
    }

    private static func axElement(_ raw: CFTypeRef) -> AXUIElement? {
        guard CFGetTypeID(raw) == AXUIElementGetTypeID() else { return nil }
        return (raw as! AXUIElement) // swiftlint:disable:this force_cast
    }

    private static func isStandardWindow(_ window: AXUIElement) -> Bool {
        stringAttribute(kAXRoleAttribute, of: window) == "AXWindow"
            && stringAttribute(kAXSubroleAttribute, of: window) == "AXStandardWindow"
    }

    private static func stringAttribute(_ name: String, of element: AXUIElement) -> String? {
        var raw: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &raw) == .success, let raw else { return nil }
        return raw as? String
    }

    private static func sizeIsSettable(_ window: AXUIElement) -> Bool {
        var settable = DarwinBoolean(false)
        let error = AXUIElementIsAttributeSettable(window, kAXSizeAttribute as CFString, &settable)
        return error == .success && settable.boolValue
    }

    private static func readFrame(of element: AXUIElement) -> TileRect? {
        AXUIElementSetMessagingTimeout(element, messagingTimeout)
        var raw: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(element, [kAXPositionAttribute, kAXSizeAttribute] as CFArray, [], &raw) == .success,
              let values = raw as? [AnyObject], values.count == 2 else { return nil }
        return frame(position: values[0], size: values[1])
    }

    private static func frame(position: AnyObject, size: AnyObject) -> TileRect? {
        guard CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero
        var extent = CGSize.zero
        let origin = position as! AXValue // swiftlint:disable:this force_cast
        let span = size as! AXValue // swiftlint:disable:this force_cast
        guard AXValueGetValue(origin, .cgPoint, &point), AXValueGetValue(span, .cgSize, &extent) else { return nil }
        return TileRect(x: point.x, y: point.y, width: extent.width, height: extent.height)
    }

    /// Size, then position, then size again, the same order the window manager uses so a clamp can settle.
    private static func write(_ frame: TileRect, on element: AXUIElement) {
        AXUIElementSetMessagingTimeout(element, messagingTimeout)
        var size = CGSize(width: frame.width, height: frame.height)
        var origin = CGPoint(x: frame.x, y: frame.y)
        writeValue(&size, .cgSize, kAXSizeAttribute, on: element)
        writeValue(&origin, .cgPoint, kAXPositionAttribute, on: element)
        writeValue(&size, .cgSize, kAXSizeAttribute, on: element)
    }

    private static func writeValue<T>(_ value: inout T, _ type: AXValueType, _ attribute: String, on element: AXUIElement) {
        guard let axValue = AXValueCreate(type, &value) else { return }
        AXUIElementSetAttributeValue(element, attribute as CFString, axValue)
    }
}
