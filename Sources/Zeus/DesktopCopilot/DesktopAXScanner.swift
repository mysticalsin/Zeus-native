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
///
/// World model (R2): every walk is stored in `world`, and `snapshot()` reads through it. While the frontmost app is
/// observed by `AXObserverHub` and nothing structural has changed (and the walk is under the age limit), the
/// per-turn walk is served from the model without touching Accessibility. Dispatch is gated by the model (a stale id
/// is refused, after one re-walk and retry) AND still ends in the live `CFEqual` recheck below, which is never
/// skipped.
///
/// Observer registration is a series of IPCs to the watched app, so it never runs inline in `snapshot()`: it runs on
/// its own serial queue, and until it finishes the app is simply walked every time.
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
    /// Nameless actionable controls kept for numbered navigation. Capped so a toolbar of icons cannot slow the walk.
    private static let maxCollectedUnnamedControls = 16
    static let maxObservedPIDs = 6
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

    /// What the scanner asks the machine. The live values are the real system; a test passes scripted ones.
    struct Environment: Sendable {
        var isTrusted: @Sendable () -> Bool
        var frontmostPID: @Sendable () -> pid_t?
        var ownPID: pid_t
        var nowMs: @Sendable () -> Double

        static let live = Environment(
            isTrusted: { AXIsProcessTrusted() },
            frontmostPID: { NSWorkspace.shared.frontmostApplication?.processIdentifier },
            ownPID: ProcessInfo.processInfo.processIdentifier,
            nowMs: { ProcessInfo.processInfo.systemUptime * 1000.0 }
        )
    }

    private let queue = DispatchQueue(label: "app.zeus.desktop-ax-scanner", qos: .userInitiated)
    /// Observer registration only. Never the walk queue (a hung app must not hold a walk behind it) and never
    /// the caller of `snapshot()`.
    private let registrationQueue = DispatchQueue(label: "app.zeus.desktop-ax-observer-registration", qos: .utility)
    private let lock = NSLock()
    private var saved: SavedSnapshot?
    private var cancelledToken: UInt64 = 0
    private let environment: Environment

    /// The revisioned picture of the desktop this scanner reads through and feeds.
    let world: WorldModel
    private let feed: WorldFeed
    /// Pids the hub watches, oldest first. Guarded by `lock`.
    private var observedPIDs: [pid_t] = []
    /// Apps that refused the structural set, and when they may be asked again. Guarded by `lock`.
    private var refusedUntilMs: [pid_t: Double] = [:]
    static let refusalBackoffMs: Double = 2_000

    init(
        source: WorldNotificationSource = AXObserverHub(),
        environment: Environment = .live,
        schedule: @escaping @Sendable (@escaping @Sendable () -> Void) -> Void = { work in
            RunLoop.main.perform(inModes: [.common], block: work)
        }
    ) {
        self.environment = environment
        let model = WorldModel(limits: WorldModel.Limits(), nowMs: environment.nowMs)
        world = model
        // One flush per main run-loop turn: the observer callbacks of a turn become one batch.
        feed = WorldFeed(source: source, model: model, schedule: schedule)
        feed.setAppTerminatedHandler { [weak self] pid in self?.forget(pid: pid) }
    }

    /// True once a walk has started an observer. Nothing is observed (and nothing prompts) before that.
    var hubIsObserving: Bool { lock.withLock { !observedPIDs.isEmpty } }

    /// The pids with an observer, oldest first.
    var observedPIDList: [pid_t] { lock.withLock { observedPIDs } }

    /// A full reset: cancels in-flight work, drops the saved element handles, and invalidates the world through the
    /// ordered feed. Used when something unsafe happened (the user took over during a press).
    func clear() {
        lock.withLock {
            cancelledToken &+= 1
            saved = nil
        }
        feed.invalidate(pid: nil)
    }

    /// A run starts or ends: in-flight walks and verifies of the earlier run can no longer finish, but the world
    /// and the saved handles stay. The next run's first read is served warm only if the observer says nothing
    /// changed, the walk is under the age limit and the saved handles still hold; the live recheck at dispatch is
    /// untouched. A structural change or an input Zeus posted makes that read cold.
    func cancelInFlight() {
        lock.withLock { cancelledToken &+= 1 }
    }

    /// Forgets what the model holds for every app, through the ordered feed. The saved handles stay.
    func invalidateWorld() {
        feed.invalidate(pid: nil)
    }

    /// Zeus posted an input of its own: the app changed and said nothing. Ordered like every notification.
    func noteSyntheticInput() {
        feed.noteSyntheticInput()
    }

    /// Waits until every observer registration started so far has finished and its result is in the model.
    func settleObservation() async {
        await withCheckedContinuation { continuation in registrationQueue.async { continuation.resume() } }
        await feed.drain()
    }

    /// The per-turn control map. Served from the world model while it is fresh, otherwise one Accessibility walk.
    func snapshot() async -> DesktopControlSnapshot? {
        let token = lock.withLock { cancelledToken }
        let ownPID = environment.ownPID
        let frontmostPID = environment.frontmostPID()
        if environment.isTrusted(), let frontmostPID, frontmostPID != ownPID {
            observe(pid: frontmostPID)
            feed.setFrontmost(pid: frontmostPID)
        }
        await feed.drain()
        var read = await world.read(frontmostPID: frontmostPID) { [self] in await self.walkOnQueue(token: token) }
        if read.source == .cache, !savedHolds(windowID: read.snapshot?.windowID) {
            // `clear()` or a press dropped the element handles the cache was describing: walk for real.
            await world.invalidate(pid: frontmostPID)
            read = await world.read(frontmostPID: frontmostPID) { [self] in await self.walkOnQueue(token: token) }
        }
        if read.snapshot == nil { await world.invalidate(pid: nil) }
        return read.snapshot
    }

    /// Re-verifies that `target` is still live, focused, unoccluded, and unchanged in its window.
    /// The world model must still hold the id, and the live element is rechecked with `CFEqual`: both, always.
    func matches(_ target: DesktopControlTarget) async -> Bool {
        let token = lock.withLock { cancelledToken }
        let decision = await world.resolveForDispatch(
            elementID: target.control.id, windowID: target.windowID,
            checker: LiveElementChecker(scanner: self, target: target, token: token),
            // A notification that landed during the walk must not refuse a target the live check accepts.
            rewalk: { [self] in await self.walkOnQueue(token: token) }
        )
        if case .allowed = decision { return true }
        return false
    }

    /// Re-verifies `target` and performs `AXPress` ONCE without moving the mouse.
    /// Marks the saved snapshot used before invoking so a timeout or uncertain app response is never retried.
    /// `mayPress` is asked on the scanner queue right before the `AXPress`: a stop can arrive during the checks.
    func press(_ target: DesktopControlTarget, mayPress: @escaping @Sendable () -> Bool = { true }) async -> Bool {
        let token = lock.withLock { cancelledToken }
        // A value change during the review must not refuse a target the live check below would accept: the model
        // re-walks once and asks again. The live recheck still gates the press.
        let gate = await world.resolveForDispatch(
            elementID: target.control.id, windowID: target.windowID, checker: AlwaysSameElement(),
            rewalk: { [self] in await self.walkOnQueue(token: token) }
        )
        guard case .allowed = gate else { return false }
        let pressed: Bool = await withCheckedContinuation { continuation in
            queue.async { [weak self] in
                guard let self else { continuation.resume(returning: false); return }
                continuation.resume(returning: self.runVerifyOrPress(target: target, press: true, token: token, mayPress: mayPress))
            }
        }
        // Whatever the app did next, the walk before the press no longer describes it.
        await world.invalidate(pid: nil)
        return pressed
    }

    /// The live half of the dispatch gate: the previous `matches` body, run on the scanner queue.
    fileprivate func verifyLive(_ target: DesktopControlTarget, token: UInt64) async -> Bool {
        await withCheckedContinuation { continuation in
            queue.async { [weak self] in
                guard let self else { continuation.resume(returning: false); return }
                continuation.resume(returning: self.runVerifyOrPress(target: target, press: false, token: token))
            }
        }
    }

    private func walkOnQueue(token: UInt64) async -> WorldWalk? {
        await withCheckedContinuation { continuation in
            queue.async { [weak self] in
                guard let self else { continuation.resume(returning: nil); return }
                continuation.resume(returning: self.runWalk(token: token))
            }
        }
    }

    private func runWalk(token: UInt64) -> WorldWalk? {
        #if DEBUG
        if let scripted = lock.withLock({ scriptedWalk }) { return runScriptedWalk(scripted, token: token) }
        #endif
        return runSnapshot(token: token)
    }

    func savedHolds(windowID: String?) -> Bool {
        guard let windowID else { return false }
        return lock.withLock { saved.map { $0.windowID == windowID && !$0.used } ?? false }
    }

    /// Starts watching `pid` (most recent last) and stops the oldest beyond the limit. Both run on the registration
    /// queue, in order, so a stop can never overtake the start it follows and `snapshot()` never waits on them.
    private func observe(pid: pid_t) {
        let now = environment.nowMs()
        let (needsStart, evicted): (Bool, pid_t?) = lock.withLock {
            // An app that just refused is not asked again on every read: each ask is a run of slow IPCs.
            if let until = refusedUntilMs[pid], now < until { return (false, nil) }
            refusedUntilMs[pid] = nil
            if let index = observedPIDs.firstIndex(of: pid) {
                observedPIDs.remove(at: index)
                observedPIDs.append(pid)
                return (false, nil)
            }
            observedPIDs.append(pid)
            return (true, observedPIDs.count > Self.maxObservedPIDs ? observedPIDs.removeFirst() : nil)
        }
        guard needsStart else { return }
        let feed = feed
        registrationQueue.async { [weak self] in
            if !feed.observe(pid: pid) {
                // The hub refuses without permission or for an app that rejects the structural set: forget it so it
                // retries, and the model keeps walking that app instead of trusting a cache nobody can invalidate.
                self?.refuse(pid: pid)
            }
            if let evicted { feed.stopObserving(pid: evicted) }
        }
    }

    /// A refused or dead app leaves the list, and is not asked again for `refusalBackoffMs`.
    private func refuse(pid: pid_t) {
        let until = environment.nowMs() + Self.refusalBackoffMs
        lock.withLock {
            observedPIDs.removeAll { $0 == pid }
            refusedUntilMs[pid] = until
        }
    }

    /// A pid that quit leaves the list so it neither counts toward the limit nor blocks a recycled pid.
    private func forget(pid: pid_t) {
        lock.withLock {
            observedPIDs.removeAll { $0 == pid }
            refusedUntilMs[pid] = nil
        }
    }

    // MARK: - Synchronous AX implementation (runs strictly on private `queue`)

    private func isCancelled(_ token: UInt64, deadline: TimeInterval) -> Bool {
        if ProcessInfo.processInfo.systemUptime >= deadline { return true }
        return lock.withLock { cancelledToken != token }
    }

    private struct ActiveFocus {
        let app: AXUIElement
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
        return ActiveFocus(app: app, window: win, ownerPID: pid, rect: rect)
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
        allowUnnamed: Bool,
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
        // A control with no usable name is kept (nameless) only when numbered navigation has room for it.
        guard !clean.isEmpty || allowUnnamed else { return nil }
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

    private func runSnapshot(token: UInt64) -> WorldWalk? {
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
        var namedCount = 0
        var unnamedCount = 0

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
            if namedCount >= Self.maxCollectedControls || isCancelled(token, deadline: deadline - 0.030) {
                break
            }
            let el = bfsQueue[idx]
            idx += 1
            guard let info = inspect(
                element: el, active: active, desktop: desktop,
                allowUnnamed: unnamedCount < Self.maxCollectedUnnamedControls, enqueue: enqueueChildren
            ) else {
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
            if info.name.isEmpty { unnamedCount += 1 } else { namedCount += 1 }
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
        let snapshot = DesktopControlSnapshot(
            windowID: windowID,
            controls: collected.map(\.control).filter { !$0.name.isEmpty },
            unnamedControls: collected.map(\.control).filter { $0.name.isEmpty }
        )
        return WorldWalk(
            pid: active.ownerPID,
            windowID: windowID,
            windowBounds: DesktopRect(
                x: Double(active.rect.origin.x), y: Double(active.rect.origin.y),
                width: Double(active.rect.size.width), height: Double(active.rect.size.height)
            ),
            snapshot: snapshot,
            extraElements: [],
            focus: focusSummary(of: active, among: collected)
        )
    }

    /// The focused element reduced to role and a filtered name. Never reads `AXValue`; a secure field keeps no name.
    private func focusSummary(of active: ActiveFocus, among entries: [SavedEntry]) -> WorldFocus? {
        guard let focused = copyElement(active.app, attribute: kAXFocusedUIElementAttribute as CFString) else { return nil }
        var pid: pid_t = 0
        guard AXUIElementGetPid(focused, &pid) == .success, pid == active.ownerPID,
              AXUIElementSetMessagingTimeout(focused, Self.elementTimeoutSeconds) == .success else {
            return nil
        }
        let values = copyMultiple(focused, attributes: [
            kAXRoleAttribute as CFString,
            kAXSubroleAttribute as CFString,
            kAXTitleAttribute as CFString,
            kAXDescriptionAttribute as CFString,
        ])
        guard values.count == 4 else { return nil }
        let role = stringValue(values[0]) ?? ""
        let subrole = stringValue(values[1]) ?? ""
        if subrole == "AXSecureTextField" {
            return WorldFocus(role: "textfield", name: "", isSecure: true)
        }
        let label = stringValue(values[2]).flatMap { $0.isEmpty ? nil : $0 } ?? stringValue(values[3]) ?? ""
        let simpleRole = role.hasPrefix("AX") ? String(role.dropFirst(2)).lowercased() : role.lowercased()
        let elementID = entries.first { CFEqual($0.element, focused) }?.control.id
        return WorldFocus(role: simpleRole == "textfield" || simpleRole == "textarea" ? "textfield" : simpleRole, name: label, isSecure: false, elementID: elementID)
    }

    private func runVerifyOrPress(
        target: DesktopControlTarget, press: Bool, token: UInt64, mayPress: () -> Bool = { true }
    ) -> Bool {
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
              let live = inspect(element: entry.element, active: active, desktop: desktop, allowUnnamed: true, enqueue: nil) else {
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
            guard claimed, !isCancelled(token, deadline: deadline), mayPress() else { return false }
            return AXUIElementPerformAction(entry.element, kAXPressAction as CFString) == .success
        }
        return true
    }

    #if DEBUG
    /// Test seams, compiled out of release builds: a scripted walk in place of the Accessibility one, and the
    /// saved-handle state a press leaves behind.
    private var scriptedWalk: (@Sendable (UInt64) -> WorldWalk?)?
    var testingWalk: (@Sendable (UInt64) -> WorldWalk?)? {
        get { lock.withLock { scriptedWalk } }
        set { lock.withLock { scriptedWalk = newValue } }
    }

    func testingMarkSavedUsed() {
        lock.withLock { saved?.used = true }
    }

    /// What `runSnapshot` does after a walk: keep handles for the window. The handles are inert placeholders.
    private func runScriptedWalk(_ scripted: (UInt64) -> WorldWalk?, token: UInt64) -> WorldWalk? {
        guard environment.isTrusted(), !isCancelled(token, deadline: .greatestFiniteMagnitude),
              let walk = scripted(token) else { return nil }
        let placeholder = AXUIElementCreateApplication(walk.pid)
        let entries = (walk.snapshot.controls + walk.snapshot.unnamedControls).map { SavedEntry(element: placeholder, control: $0) }
        lock.withLock {
            if cancelledToken == token {
                saved = SavedSnapshot(ownerPID: walk.pid, windowID: walk.windowID, windowElement: placeholder, entries: entries, used: false)
            }
        }
        return walk
    }
    #endif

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

/// The model half of the press gate only: the live recheck runs on the scanner queue, right before the press.
private struct AlwaysSameElement: WorldIdentityChecker {
    func isSameElement(_ element: WorldElement, windowID: String) async -> Bool { true }
}

/// Runs the live element recheck (`CFEqual` on the window and the element, geometry, hit test) for the world model's
/// dispatch gate. The model refuses first on a stale id; this is the half that talks to the real element.
private struct LiveElementChecker: WorldIdentityChecker {
    let scanner: DesktopAXScanner
    let target: DesktopControlTarget
    let token: UInt64

    func isSameElement(_ element: WorldElement, windowID: String) async -> Bool {
        await scanner.verifyLive(target, token: token)
    }
}
