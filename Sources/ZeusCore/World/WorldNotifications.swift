import Foundation

/// One change the system reported about an app, reduced to what the world model needs. Carries no element,
/// no text and no value: it only says "something of this kind happened in this process".
public struct WorldNotification: Equatable, Sendable {
    public enum Kind: String, CaseIterable, Sendable {
        case focusedElementChanged
        case valueChanged
        case windowCreated
        case windowDestroyed
        case focusedWindowChanged
        case windowGeometryChanged
        case titleChanged
        case menuOpened
        case menuClosed
        /// A container laid its children out again.
        case layoutChanged
        /// A sheet appeared over a window.
        case sheetCreated
        /// A table or list gained or lost rows.
        case rowCountChanged
        /// The selection inside a container changed, which can reveal or hide controls.
        case selectedChildrenChanged
        /// The app's main window changed.
        case mainWindowChanged
        /// The app was hidden: its windows are gone from the screen.
        case appHidden
        /// The app came to the front. Also the pid-change signal.
        case appActivated
        case appTerminated
        /// Display arrangement or resolution changed: cached screen coordinates across all apps are stale.
        case displayConfigurationChanged
        /// The active macOS Space changed: cached windows across all apps are stale.
        case activeSpaceChanged
    }

    public var kind: Kind
    public var pid: Int32

    public init(kind: Kind, pid: Int32) {
        self.kind = kind
        self.pid = pid
    }

    /// Whether a cached walk of this app can no longer be trusted. Only a focus move leaves every control's role,
    /// name and rectangle alone. A value change is structural: a scroll changes values and moves every rectangle
    /// under the pointer, so it must not be served from the cache.
    public var invalidatesWalk: Bool {
        switch kind {
        case .focusedElementChanged: return false
        default: return true
        }
    }
}

/// Where notifications come from: the real `AXObserverHub`, or a scripted source in tests. Implementations call the
/// handler from any thread; the handler is cheap and thread-safe.
public protocol WorldNotificationSource: AnyObject, Sendable {
    func setHandler(_ handler: (@Sendable (WorldNotification) -> Void)?)
    /// Returns whether the source is now watching `pid`. A source that could not (no permission, an app that
    /// refuses observers) returns `false`, and the model then never serves that app from its cache.
    @discardableResult func startObserving(pid: Int32) -> Bool
    func stopObserving(pid: Int32)
}

/// Collects notifications and hands them over once per run-loop turn. However many arrive in the turn, the model
/// sees one batch, so it bumps one revision and invalidates once. Equal notifications inside a batch collapse.
///
/// `schedule` runs a block on the next run-loop turn (the app passes a main run loop `perform`; a test passes a
/// manual queue). `deliver` receives each batch, in order.
public final class WorldNotificationCoalescer: @unchecked Sendable {
    private let lock = NSLock()
    private var pending: [WorldNotification] = []
    private var flushScheduled = false
    private let schedule: @Sendable (@escaping @Sendable () -> Void) -> Void
    private let deliver: @Sendable ([WorldNotification]) -> Void

    public init(
        schedule: @escaping @Sendable (@escaping @Sendable () -> Void) -> Void,
        deliver: @escaping @Sendable ([WorldNotification]) -> Void
    ) {
        self.schedule = schedule
        self.deliver = deliver
    }

    public func submit(_ notification: WorldNotification) {
        let needsSchedule: Bool = lock.withLock {
            pending.append(notification)
            guard !flushScheduled else { return false }
            flushScheduled = true
            return true
        }
        guard needsSchedule else { return }
        schedule { [weak self] in self?.flush() }
    }

    private func flush() {
        let batch: [WorldNotification] = lock.withLock {
            let taken = pending
            pending = []
            flushScheduled = false
            return taken
        }
        guard !batch.isEmpty else { return }
        // Keep the last of each (kind, pid): the order of the survivors is the order they last happened.
        var seen = Set<String>()
        var unique: [WorldNotification] = []
        for notification in batch.reversed() {
            let key = "\(notification.kind.rawValue)|\(notification.pid)"
            if seen.insert(key).inserted { unique.append(notification) }
        }
        deliver(Array(unique.reversed()))
    }
}

/// Connects a notification source to a `WorldModel`: notifications are coalesced per run-loop turn and applied in
/// order. Observation requests go through the same ordered chain, so "start observing" can never overtake a batch.
public final class WorldFeed: @unchecked Sendable {
    private let source: WorldNotificationSource
    private let model: WorldModel
    private let lock = NSLock()
    private var tail: Task<Void, Never>?
    private var coalescer: WorldNotificationCoalescer!
    private var appTerminatedHandler: (@Sendable (Int32) -> Void)?
    /// Per-PID monotonic generation bumped on observe/stop/termination so a stale observe cannot re-enable a stopped or dead PID.
    private var observationGenByPID: [Int32: UInt64] = [:]

    public init(
        source: WorldNotificationSource,
        model: WorldModel,
        schedule: @escaping @Sendable (@escaping @Sendable () -> Void) -> Void
    ) {
        self.source = source
        self.model = model
        coalescer = WorldNotificationCoalescer(schedule: schedule, deliver: { [weak self] batch in
            guard let self else { return }
            let terminated: (@Sendable (Int32) -> Void)? = lock.withLock {
                for notification in batch where notification.kind == .appTerminated {
                    observationGenByPID[notification.pid, default: 0] &+= 1
                }
                return appTerminatedHandler
            }
            if let terminated {
                for notification in batch where notification.kind == .appTerminated { terminated(notification.pid) }
            }
            enqueue { model in await model.ingest(notifications: batch) }
        })
        let coalescer = coalescer!
        source.setHandler { coalescer.submit($0) }
    }

    /// Starts watching `pid` and, only if that worked and no newer stop/termination superseded it, tells the model
    /// its cache can now be told when it goes stale.
    @discardableResult
    public func observe(pid: Int32) -> Bool {
        let gen: UInt64 = lock.withLock {
            let next = observationGenByPID[pid, default: 0] &+ 1
            observationGenByPID[pid] = next
            return next
        }
        guard source.startObserving(pid: pid) else { return false }
        let stillCurrent = lock.withLock { observationGenByPID[pid] == gen }
        guard stillCurrent else {
            source.stopObserving(pid: pid)
            return false
        }
        enqueue { [weak self] model in
            guard let self, self.lock.withLock({ self.observationGenByPID[pid] == gen }) else { return }
            await model.setObserving(pid: pid, true)
        }
        return true
    }

    /// Stops watching `pid`. Its cache is never served again until the next walk is observed.
    public func stopObserving(pid: Int32) {
        lock.withLock { observationGenByPID[pid, default: 0] &+= 1 }
        source.stopObserving(pid: pid)
        enqueue { model in await model.setObserving(pid: pid, false) }
    }

    /// Tells the model which app is in front without a notification (start-up), in order with everything else.
    public func setFrontmost(pid: Int32) {
        enqueue { model in await model.setFrontmost(pid: pid) }
    }

    /// Frontmost app changes seen outside the observer (NSWorkspace), applied in order with the notifications.
    public func frontmostChanged(to pid: Int32) {
        coalescer.submit(WorldNotification(kind: .appActivated, pid: pid))
    }

    /// Calls `handler` with the pid of every app that terminated, in the turn its notification is delivered, so
    /// whoever keeps a per-pid list can drop the dead pid.
    public func setAppTerminatedHandler(_ handler: (@Sendable (Int32) -> Void)?) {
        lock.withLock { appTerminatedHandler = handler }
    }

    /// Marks the walked windows of `pid` (all apps for `nil`) untrustworthy, in order with every notification batch
    /// and observation request. A caller that invalidates and then walks can never have the invalidation land
    /// after its own fresh walk.
    public func invalidate(pid: Int32?) {
        enqueue { model in await model.invalidate(pid: pid) }
    }

    /// Zeus posted an input of its own (a click, a scroll, a key): the app changed and said nothing. Ordered like
    /// every other feed request. See `WorldModel.noteSyntheticInput()`.
    public func noteSyntheticInput() {
        enqueue { model in await model.noteSyntheticInput() }
    }

    /// Waits until everything delivered so far has been applied to the model.
    public func drain() async {
        let current = lock.withLock { tail }
        await current?.value
    }

    private func enqueue(_ work: @escaping @Sendable (WorldModel) async -> Void) {
        let model = model
        lock.withLock {
            let previous = tail
            tail = Task {
                await previous?.value
                await work(model)
            }
        }
    }
}
