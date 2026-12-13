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

    func setPresetName(_ rawName: String) {
        let next = MenuBarSnap.preset(named: rawName)
        guard next != preset else { return }
        preset = next
        if !TopBarStyle.isSnapshot {
            UserDefaults.standard.set(rawName, forKey: MenuBarSnap.presetNameKey)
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
    private static var frameHistory = WindowFrameHistory()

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
        recordFrameHistory(element: element, pid: app.processIdentifier, frame: current)
        let asked = TileRect(x: target.x, y: target.y, width: target.width, height: target.height)
        write(asked, on: element)
        return TileReadBack.landed(intended: asked, actual: readFrame(of: element))
    }

    /// Snaps the focused (or specified) window to any of the 15 Rust-computed snap zones while recording restore history.
    @discardableResult
    static func snap(
        zone: WindowSnapZone,
        element explicitElement: AXUIElement? = nil,
        pid explicitPID: pid_t? = nil,
        gap: Double = 0
    ) -> Bool {
        guard AccessibilityGate.trusted else { return false }
        guard let resolved = resolveTarget(element: explicitElement, pid: explicitPID) else { return false }
        let (element, pid, current) = resolved
        let displays = AXTilingWindowDriver().displays()
        guard let display = displayHolding(current, among: displays) else { return false }
        recordFrameHistory(element: element, pid: pid, frame: current)
        let asked = ZeusRustWindows.snapFrame(zone: zone, visible: display.visibleFrame, gap: gap)
        guard asked.width > 0, asked.height > 0 else { return false }
        write(asked, on: element)
        return TileReadBack.landed(intended: asked, actual: readFrame(of: element))
    }

    /// Moves the focused (or specified) window to the next (`delta >= 0`) or previous (`delta < 0`) display,
    /// preserving proportional geometry via Rust `zeus_utils_move_frame_display`.
    @discardableResult
    static func moveToDisplay(
        delta: Int = 1,
        element explicitElement: AXUIElement? = nil,
        pid explicitPID: pid_t? = nil
    ) -> Bool {
        guard AccessibilityGate.trusted else { return false }
        let displays = AXTilingWindowDriver().displays()
        guard displays.count > 1 else { return false }
        guard let resolved = resolveTarget(element: explicitElement, pid: explicitPID) else { return false }
        let (element, pid, current) = resolved
        guard let currentIdx = displays.firstIndex(where: { $0.id == displayHolding(current, among: displays)?.id }) else {
            return false
        }
        let step = delta >= 0 ? 1 : -1
        let nextIdx = (currentIdx + step + displays.count) % displays.count
        let fromFrame = displays[currentIdx].visibleFrame
        let toFrame = displays[nextIdx].visibleFrame
        recordFrameHistory(element: element, pid: pid, frame: current)
        let asked = ZeusRustWindows.moveFrameBetweenDisplays(window: current, fromDisplay: fromFrame, toDisplay: toFrame)
        write(asked, on: element)
        return TileReadBack.landed(intended: asked, actual: readFrame(of: element))
    }

    /// Pops and restores the focused window's previous saved frame from `WindowFrameHistory`.
    @discardableResult
    static func restorePreviousFrame() -> Bool {
        guard AccessibilityGate.trusted else { return false }
        guard let resolved = resolveTarget(element: nil, pid: nil) else { return false }
        let (element, pid, _) = resolved
        let key = stableWindowKey(for: element, pid: pid)
        guard let previous = frameHistory.pop(windowKey: key) else { return false }
        write(previous, on: element)
        return TileReadBack.landed(intended: previous, actual: readFrame(of: element))
    }

    /// Fills the display's visible frame without entering macOS fullscreen or creating a new Space,
    /// toggling back to the window's prior frame on a second invocation.
    @discardableResult
    static func fillWithoutSpace() -> Bool {
        guard AccessibilityGate.trusted else { return false }
        guard let resolved = resolveTarget(element: nil, pid: nil) else { return false }
        return fillWithoutSpace(element: resolved.element, pid: resolved.pid)
    }

    @discardableResult
    static func fillWithoutSpace(element: AXUIElement, pid: pid_t) -> Bool {
        guard AccessibilityGate.trusted else { return false }
        guard isStandardWindow(element), sizeIsSettable(element), let current = readFrame(of: element) else { return false }
        let displays = AXTilingWindowDriver().displays()
        guard let display = displayHolding(current, among: displays) else { return false }
        let visible = display.visibleFrame
        let key = stableWindowKey(for: element, pid: pid)
        pruneExitedFillEntries()
        guard let decision = WindowFillToggle.nextFrame(
            current: current,
            visibleFrame: visible,
            remembered: savedFramesBeforeFill[key]
        ) else { return false }
        switch decision {
        case .fill(let target, let saving):
            recordFrameHistory(element: element, pid: pid, frame: saving)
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

    static func recordFrameHistory(element: AXUIElement, pid: pid_t, frame: TileRect) {
        let alive = Set(NSWorkspace.shared.runningApplications.map { String($0.processIdentifier) })
        frameHistory.prune(alivePIDPrefixes: alive)
        frameHistory.record(windowKey: stableWindowKey(for: element, pid: pid), frame: frame)
    }

    static func focusedStandardWindow(of pid: pid_t) -> AXUIElement? {
        guard let win = focusedWindow(of: pid), isStandardWindow(win) else { return nil }
        return win
    }

    static func readWindowFrame(of element: AXUIElement) -> TileRect? {
        readFrame(of: element)
    }

    static func writeWindowFrame(_ frame: TileRect, on element: AXUIElement) {
        write(frame, on: element)
    }

    nonisolated static func cgWindowID(of element: AXUIElement) -> CGWindowID? {
        guard let fn = axGetWindowID else { return nil }
        var wid: CGWindowID = 0
        guard fn(element, &wid) == .success, wid != 0 else { return nil }
        return wid
    }

    private static func resolveTarget(element: AXUIElement?, pid: pid_t?) -> (element: AXUIElement, pid: pid_t, frame: TileRect)? {
        if let element, let pid, pid > 0 {
            guard isStandardWindow(element), sizeIsSettable(element), let current = readFrame(of: element) else { return nil }
            return (element, pid, current)
        }
        guard let app = NSWorkspace.shared.frontmostApplication, !app.isTerminated, !app.isHidden else { return nil }
        guard app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return nil }
        guard let focused = focusedWindow(of: app.processIdentifier) else { return nil }
        guard isStandardWindow(focused), sizeIsSettable(focused), let current = readFrame(of: focused) else { return nil }
        return (focused, app.processIdentifier, current)
    }

    private static func displayHolding(_ current: TileRect, among displays: [TileDisplay]) -> TileDisplay? {
        let mapped = displays.map { display in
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
        let rect = MenuBarSnapRect(x: current.x, y: current.y, width: current.width, height: current.height)
        guard let matched = MenuBarSnapFrames.display(holding: rect, among: mapped) else { return displays.first }
        return displays.first { String($0.id) == matched.id } ?? displays.first
    }

    private typealias AXWindowIDFn = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError
    private nonisolated static let axGetWindowID: AXWindowIDFn? = {
        guard let handle = dlopen("/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices", RTLD_LAZY),
              let sym = dlsym(handle, "_AXUIElementGetWindow") else { return nil }
        return unsafeBitCast(sym, to: AXWindowIDFn.self)
    }()

    private static func stableWindowKey(for element: AXUIElement, pid: pid_t) -> String {
        if let wid = cgWindowID(of: element) {
            return "\(pid):wid:\(wid)"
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
        frameHistory.prune(alivePIDPrefixes: alive)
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
