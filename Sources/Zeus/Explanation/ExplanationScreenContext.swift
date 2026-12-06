import AppKit
import Observation
import ScreenCaptureKit
import ZeusCore

/// One explicitly selected display snapshot. Pixels stay in memory; this type never uploads,
/// persists, or treats image content as instructions. Saved geometry alone grants no live lease.
struct ExplanationScreenSnapshot: Sendable {
    let geometry: ExplanationCaptureGeometry
    let jpegData: Data
    let capturedAt: Date

    /// Valid only when drawing over these immutable pixels inside Zeus. Desktop overlays
    /// must use the manager's short-lived annotationContext instead of this image identity.
    var frozenCanvasContext: ExplanationCaptureContext {
        ExplanationCaptureContext(geometry: geometry, currentDisplay: geometry.display)
    }

    var screenShot: ScreenShot {
        let frame = geometry.display.frame
        return ScreenShot(jpegData: jpegData, label: "Explicitly selected display snapshot",
            pixelWidth: Int(geometry.imageSize.width), pixelHeight: Int(geometry.imageSize.height),
            displayFrame: CGRect(x: frame.x, y: frame.y, width: frame.width, height: frame.height))
    }
}

enum ExplanationScreenContextFailure: Error, Equatable {
    case permissionRequired, unavailable, busy, cancelled, stale, imageTooLarge
}

/// Public OS metadata, not a fingerprint of page pixels. Arbitrary content changes (including
/// programmatic or keyboard-driven scrolling) cannot be proved absent by this observation.
struct ExplanationScreenIdentity: Equatable, Sendable {
    struct Window: Equatable, Sendable {
        let id: UInt32
        let owner: Int32
        let bounds: CGRect
    }
    let displayID: UInt32
    let frame: CGRect
    let backingScale: Double
    let nativePixels: CGSize
    let foregroundPID: Int32
    let windows: [Window]
}

@MainActor
final class ExplanationScreenObservation {
    private var cancellation: (() -> Void)?
    init(_ cancellation: @escaping () -> Void) { self.cancellation = cancellation }
    func cancel() { let action = cancellation; cancellation = nil; action?() }
    isolated deinit { cancellation?() }
}

/// Dependencies are inert until an explicit capture request. Tests supply synthetic pixels,
/// permission status, metadata, time and observers; no test needs live capture or OS consent.
@MainActor
struct ExplanationScreenServices {
    struct Image: Sendable {
        let jpeg: Data
        let width: Int
        let height: Int
    }
    var hasPermission: () -> Bool
    var identity: (UInt32) throws -> ExplanationScreenIdentity
    var capture: @MainActor (ExplanationScreenIdentity) async throws -> Image
    var monotonicNow: () -> TimeInterval
    var observeChanges: (@escaping @MainActor @Sendable () -> Void) -> ExplanationScreenObservation?
    var observeTime: (@escaping @MainActor @Sendable () -> Void) -> ExplanationScreenObservation
}

/// Optional, short-lived desktop annotation context. A lease verifies bounded metadata and
/// observed changes, NOT arbitrary content freshness. The frozen snapshot remains available
/// independently when the desktop lease expires or cannot be observed safely.
@MainActor @Observable
final class ExplanationScreenContext {
    nonisolated static let maximumImageEdge = 2048
    nonisolated static let maximumImageBytes = 8 * 1024 * 1024
    static let annotationLifetime: TimeInterval = 5

    /// How long an annotation lease lasts. Chat keeps `.standard` (5 s, never renewed). A desktop
    /// pointing turn can run 10 to 60 s, so it renews while the observed identity is unchanged, up
    /// to a hard cap. Any observed change still invalidates at once.
    enum LeasePolicy: Equatable {
        case standard
        case renewing(max: TimeInterval)
    }

    enum Invalidation: String {
        case changed, expired, permissionLost, verificationUnavailable, cancelled, cleared
    }
    /// Capture state is not a stored property. `captureSelectedDisplay` suspends inside
    /// ScreenCaptureKit, and a later main-queue job reads `isCapturing` and `snapshot`.
    /// A stored property's setter and getter are the 140-byte `swift_beginAccess` pair the
    /// stripped crash names as `LiveLockSpace`. Pointer memory is not in that check.
    @ObservationIgnored private let memory: UnprotectedMemory<Fields>
    private struct Fields {
        var snapshot: ExplanationScreenSnapshot?
        var annotationContext: ExplanationCaptureContext?
        var invalidation: Invalidation?
        var isCapturing = false
        var onInvalidation: ((Invalidation) -> Void)?
        var services: ExplanationScreenServices
        var generation = UUID()
        var identity: ExplanationScreenIdentity?
        var deadline: TimeInterval?
        var leaseCap: TimeInterval?
        var lastMetadataCheck: TimeInterval?
        var changes: ExplanationScreenObservation?
        var clock: ExplanationScreenObservation?
        var invalidationObservers: [UUID: (Invalidation) -> Void] = [:]
    }

    private(set) var snapshot: ExplanationScreenSnapshot? {
        get {
            _$observationRegistrar.access(self, keyPath: \.snapshot)
            return memory.pointer.pointee.snapshot
        }
        set {
            _$observationRegistrar.withMutation(of: self, keyPath: \.snapshot) {
                memory.pointer.pointee.snapshot = newValue
            }
        }
    }
    private(set) var annotationContext: ExplanationCaptureContext? {
        get {
            _$observationRegistrar.access(self, keyPath: \.annotationContext)
            return memory.pointer.pointee.annotationContext
        }
        set {
            _$observationRegistrar.withMutation(of: self, keyPath: \.annotationContext) {
                memory.pointer.pointee.annotationContext = newValue
            }
        }
    }
    private(set) var invalidation: Invalidation? {
        get {
            _$observationRegistrar.access(self, keyPath: \.invalidation)
            return memory.pointer.pointee.invalidation
        }
        set {
            _$observationRegistrar.withMutation(of: self, keyPath: \.invalidation) {
                memory.pointer.pointee.invalidation = newValue
            }
        }
    }
    private(set) var isCapturing: Bool {
        get {
            _$observationRegistrar.access(self, keyPath: \.isCapturing)
            return memory.pointer.pointee.isCapturing
        }
        set {
            _$observationRegistrar.withMutation(of: self, keyPath: \.isCapturing) {
                memory.pointer.pointee.isCapturing = newValue
            }
        }
    }
    var onInvalidation: ((Invalidation) -> Void)? {
        get { memory.pointer.pointee.onInvalidation }
        set { memory.pointer.pointee.onInvalidation = newValue }
    }
    private var services: ExplanationScreenServices { memory.pointer.pointee.services }
    private var generation: UUID {
        get { memory.pointer.pointee.generation }
        set { memory.pointer.pointee.generation = newValue }
    }
    private var identity: ExplanationScreenIdentity? {
        get { memory.pointer.pointee.identity }
        set { memory.pointer.pointee.identity = newValue }
    }
    private var deadline: TimeInterval? {
        get { memory.pointer.pointee.deadline }
        set { memory.pointer.pointee.deadline = newValue }
    }
    private var leaseCap: TimeInterval? {
        get { memory.pointer.pointee.leaseCap }
        set { memory.pointer.pointee.leaseCap = newValue }
    }
    private var lastMetadataCheck: TimeInterval? {
        get { memory.pointer.pointee.lastMetadataCheck }
        set { memory.pointer.pointee.lastMetadataCheck = newValue }
    }
    private var changes: ExplanationScreenObservation? {
        get { memory.pointer.pointee.changes }
        set { memory.pointer.pointee.changes = newValue }
    }
    private var clock: ExplanationScreenObservation? {
        get { memory.pointer.pointee.clock }
        set { memory.pointer.pointee.clock = newValue }
    }
    private var invalidationObservers: [UUID: (Invalidation) -> Void] {
        get { memory.pointer.pointee.invalidationObservers }
        set { memory.pointer.pointee.invalidationObservers = newValue }
    }

    init(services: ExplanationScreenServices = .live) {
        memory = UnprotectedMemory(Fields(services: services))
    }

    isolated deinit {
        changes?.cancel(); clock?.cancel()
        // The overlay holds only a weak observation; dropping this owner must hide its panels
        // immediately rather than leaving a formerly valid annotation visible without a lease.
        onInvalidation?(.cancelled)
        for action in Array(invalidationObservers.values) { action(.cancelled) }
    }

    /// Only the app's explicit selected-display control calls this. No automatic permission
    /// prompt, default-display fallback, all-display capture, or background recapture exists.
    @discardableResult
    func captureSelectedDisplay(_ displayID: UInt32, lease: LeasePolicy = .standard) async throws -> ExplanationScreenSnapshot {
        if capturingNow() { throw ExplanationScreenContextFailure.busy }
        invalidate(.changed)
        guard displayID != 0 else { throw ExplanationScreenContextFailure.unavailable }
        // Share visibility is applied to the drawing and the card, not to this permission gate.
        // Neutral flags keep a test's injected permission from reading the owner's settings.
        let decision = CaptureSharePlan.decide(.init(
            lane: .explain,
            screenRecordingGranted: permissionNow(),
            showInScreenSharing: false,
            meetingActive: false,
            teleprompterSessionHidden: false,
            seeScreen: true,
            aimedCapture: nil,
            heldCapture: nil))
        // The owner already granted Screen Recording, or this capture does not run. No prompt.
        guard decision.mayCapture else { throw ExplanationScreenContextFailure.permissionRequired }
        let token = UUID()
        storeGeneration(token)
        storeCapturing(true)
        do {
            let value = try await takeSnapshot(displayID: displayID, token: token, lease: lease)
            storeCapturing(false)
            return value
        } catch {
            storeCapturing(false)
            throw error
        }
    }

    /// The await lives here and this function does not touch `isCapturing`. A `defer` that cleared
    /// the flag around the await kept that exclusive borrow open while the main queue ran another job.
    private func takeSnapshot(displayID: UInt32, token: UUID, lease: LeasePolicy) async throws -> ExplanationScreenSnapshot {
        let before = try identityNow(displayID)
        guard before.displayID == displayID else { throw ExplanationScreenContextFailure.unavailable }
        let display = try ExplanationDisplayContext(contextID: UUID(), displayID: displayID,
            frame: .init(x: before.frame.minX, y: before.frame.minY,
                         width: before.frame.width, height: before.frame.height), backingScale: before.backingScale)
        let full = ExplanationSize2(width: before.nativePixels.width, height: before.nativePixels.height)
        guard full.width.isFinite, full.height.isFinite,
              (1...131_072).contains(full.width), (1...131_072).contains(full.height) else {
            throw ExplanationScreenContextFailure.unavailable
        }
        let watch = observeNow()
        // Observe before the async capture, so a change-and-return during capture is still stale.
        let observer = watch { [weak self] in
            guard let self, self.generationNow() == token else { return }
            self.invalidate(.changed)
        }
        storeChanges(observer)
        let canObserve = observer != nil
        let started = clockNow()
        let capture = captureNow()
        do {
            guard generationNow() == token, started.isFinite else { throw ExplanationScreenContextFailure.stale }
            let image = try await capture(before)
            guard !Task.isCancelled, generationNow() == token else { throw ExplanationScreenContextFailure.cancelled }
            guard permissionNow() else { throw ExplanationScreenContextFailure.permissionRequired }
            guard try identityNow(displayID) == before else { throw ExplanationScreenContextFailure.stale }
            guard image.width > 0, image.height > 0,
                  image.width <= Self.maximumImageEdge, image.height <= Self.maximumImageEdge,
                  !image.jpeg.isEmpty, image.jpeg.count <= Self.maximumImageBytes else {
                throw ExplanationScreenContextFailure.imageTooLarge
            }
            let geometry = try ExplanationCaptureGeometry(display: display, fullImageSize: full,
                crop: .init(x: 0, y: 0, width: full.width, height: full.height),
                imageSize: .init(width: Double(image.width), height: Double(image.height)))
            let value = ExplanationScreenSnapshot(geometry: geometry, jpegData: image.jpeg, capturedAt: Date())
            storeSnapshot(value)
            guard canObserve else { invalidate(.verificationUnavailable); return value }
            let now = clockNow()
            guard now.isFinite, now >= started else { invalidate(.verificationUnavailable); return value }
            guard now < started + Self.annotationLifetime else { invalidate(.expired); return value }
            storeLease(identity: before, deadline: started + Self.annotationLifetime,
                       cap: leaseCapEnd(started: started, lease: lease), checked: now,
                       context: ExplanationCaptureContext(geometry: geometry, currentDisplay: display))
            let tick = observeTimeNow()
            storeClock(tick { [weak self] in
                guard let self, self.generationNow() == token else { return }
                self.recheckLease()
            })
            return value
        } catch {
            if generationNow() == token { invalidate(Task.isCancelled ? .cancelled : .verificationUnavailable) }
            else { dropObservers() }
            throw error
        }
    }

    @inline(never) private func capturingNow() -> Bool { isCapturing }
    @inline(never) private func storeCapturing(_ value: Bool) { isCapturing = value }
    @inline(never) private func generationNow() -> UUID { generation }
    @inline(never) private func storeGeneration(_ token: UUID) { generation = token }
    @inline(never) private func permissionNow() -> Bool { services.hasPermission() }
    @inline(never) private func identityNow(_ displayID: UInt32) throws -> ExplanationScreenIdentity { try services.identity(displayID) }
    @inline(never) private func clockNow() -> TimeInterval { services.monotonicNow() }
    @inline(never) private func captureNow() -> @MainActor (ExplanationScreenIdentity) async throws -> ExplanationScreenServices.Image { services.capture }
    @inline(never) private func observeNow() -> (@escaping @MainActor @Sendable () -> Void) -> ExplanationScreenObservation? { services.observeChanges }
    @inline(never) private func observeTimeNow() -> (@escaping @MainActor @Sendable () -> Void) -> ExplanationScreenObservation { services.observeTime }
    @inline(never) private func storeChanges(_ observer: ExplanationScreenObservation?) { changes = observer }
    @inline(never) private func storeSnapshot(_ value: ExplanationScreenSnapshot) { snapshot = value }
    @inline(never) private func storeClock(_ observer: ExplanationScreenObservation) { clock = observer }
    @inline(never) private func dropObservers() { changes?.cancel(); changes = nil; clock?.cancel(); clock = nil }

    private func leaseCapEnd(started: TimeInterval, lease: LeasePolicy) -> TimeInterval? {
        if case .renewing(let maximum) = lease, maximum.isFinite, maximum > Self.annotationLifetime {
            return started + maximum
        }
        return nil
    }

    @inline(never)
    private func storeLease(identity: ExplanationScreenIdentity, deadline: TimeInterval, cap: TimeInterval?, checked: TimeInterval, context: ExplanationCaptureContext) {
        self.identity = identity
        self.deadline = deadline
        leaseCap = cap
        lastMetadataCheck = checked
        annotationContext = context
        invalidation = nil
    }

    /// Cancellation suppresses completion but retains the one in-flight capture admission until
    /// ScreenCaptureKit returns; repeated requests cannot accumulate uncancellable OS captures.
    func cancel() { invalidate(.cancelled) }
    func clear() { snapshot = nil; invalidate(.cleared) }

    func observeInvalidation(_ action: @escaping (Invalidation) -> Void) -> ExplanationScreenObservation {
        let id = UUID()
        invalidationObservers[id] = action
        return ExplanationScreenObservation { [weak self] in self?.invalidationObservers[id] = nil }
    }

    func recheckLease() {
        guard let identity, let deadline, annotationContext != nil else { return }
        let now = services.monotonicNow()
        guard now.isFinite, now < deadline, now >= deadline - Self.annotationLifetime else {
            invalidate(.expired); return
        }
        if let lastMetadataCheck {
            guard now >= lastMetadataCheck else { invalidate(.expired); return }
            // Rendering can update at the audio clock's cadence; OS metadata probes cannot.
            guard now - lastMetadataCheck >= 0.25 else { return }
        }
        lastMetadataCheck = now
        guard services.hasPermission() else { invalidate(.permissionLost); return }
        do {
            guard try services.identity(identity.displayID) == identity else { invalidate(.changed); return }
            // Unchanged metadata renews a pointing lease, never past its hard cap.
            if let leaseCap { self.deadline = min(now + Self.annotationLifetime, leaseCap) }
        } catch { invalidate(.verificationUnavailable) }
    }

    private func invalidate(_ reason: Invalidation) {
        generation = UUID()
        annotationContext = nil
        identity = nil
        deadline = nil
        leaseCap = nil
        lastMetadataCheck = nil
        let pendingChanges = changes
        let pendingClock = clock
        changes = nil
        clock = nil
        invalidation = reason
        let notify = onInvalidation
        let observers = Array(invalidationObservers.values)
        pendingChanges?.cancel()
        pendingClock?.cancel()
        notify?(reason)
        for action in observers { action(reason) }
    }
}

extension ExplanationScreenServices {
    static var live: Self {
        Self(hasPermission: { CGPreflightScreenCaptureAccess() },
             identity: liveIdentity, capture: liveCapture,
             monotonicNow: { ProcessInfo.processInfo.systemUptime },
             observeChanges: observeLiveChanges,
             observeTime: { update in
                 let timer = Timer(timeInterval: 0.25, repeats: true) { _ in MainActor.assumeIsolated { update() } }
                 timer.tolerance = 0.1
                 RunLoop.main.add(timer, forMode: .common)
                 return ExplanationScreenObservation { timer.invalidate() }
             })
    }

    private static func liveIdentity(_ displayID: UInt32) throws -> ExplanationScreenIdentity {
        guard let screen = NSScreen.screens.first(where: { $0.displayID == displayID }),
              let mode = CGDisplayCopyDisplayMode(displayID),
              let foreground = NSWorkspace.shared.frontmostApplication,
              let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]], rows.count <= 512 else {
            throw ExplanationScreenContextFailure.unavailable
        }
        let bounds = CGDisplayBounds(displayID)
        let ownPID = ProcessInfo.processInfo.processIdentifier
        var windows: [ExplanationScreenIdentity.Window] = []
        for row in rows {
            guard let pid = row[kCGWindowOwnerPID as String] as? NSNumber,
                  let layer = row[kCGWindowLayer as String] as? NSNumber else {
                throw ExplanationScreenContextFailure.unavailable
            }
            if pid.int32Value == ownPID || layer.intValue != 0 { continue }
            guard let number = row[kCGWindowNumber as String] as? NSNumber,
                  let rawBounds = row[kCGWindowBounds as String] as? [String: Any],
                  let frame = CGRect(dictionaryRepresentation: rawBounds as CFDictionary),
                  [frame.minX, frame.minY, frame.width, frame.height].allSatisfy(\.isFinite),
                  frame.width > 0, frame.height > 0 else { throw ExplanationScreenContextFailure.unavailable }
            if frame.intersects(bounds) {
                windows.append(.init(id: number.uint32Value, owner: pid.int32Value, bounds: frame))
            }
        }
        return ExplanationScreenIdentity(displayID: displayID, frame: screen.frame,
            backingScale: screen.backingScaleFactor,
            nativePixels: CGSize(width: mode.pixelWidth, height: mode.pixelHeight),
            foregroundPID: foreground.processIdentifier, windows: windows)
    }

    private static func liveCapture(_ identity: ExplanationScreenIdentity) async throws -> Image {
        guard CGPreflightScreenCaptureAccess() else { throw ExplanationScreenContextFailure.permissionRequired }
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == identity.displayID }) else {
            throw ExplanationScreenContextFailure.unavailable
        }
        let own = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        let configuration = SCStreamConfiguration()
        let width = Double(identity.nativePixels.width), height = Double(identity.nativePixels.height)
        let factor = min(1, Double(ExplanationScreenContext.maximumImageEdge) / max(width, height))
        configuration.width = max(1, Int(width * factor))
        configuration.height = max(1, Int(height * factor))
        configuration.showsCursor = false
        let filter = SCContentFilter(display: display, excludingApplications: own, exceptingWindows: [])
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
        let jpeg: Data? = await Task.detached(priority: .userInitiated) {
            NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.8])
        }.value
        guard let jpeg else {
            throw ExplanationScreenContextFailure.unavailable
        }
        return Image(jpeg: jpeg, width: image.width, height: image.height)
    }

    /// True while a guided pointing step is waiting for the user to click the ringed control:
    /// clicks elsewhere do nothing, while scrolling, dragging, sleep/wake, or window movement still invalidate.
    @MainActor static var ignoreMouseClicksForGuide = false

    private static func observeLiveChanges(_ changed: @escaping @MainActor @Sendable () -> Void) -> ExplanationScreenObservation? {
        // Mouse-only passive observation requests no AX/Input Monitoring permission and never
        // suppresses or reposts input. Keyboard/programmatic changes remain an explicit limit.
        guard let mouse = NSEvent.addGlobalMonitorForEvents(
            matching: [.scrollWheel, .leftMouseDown, .rightMouseDown, .otherMouseDown,
                       .leftMouseDragged, .rightMouseDragged, .otherMouseDragged],
            handler: { event in
                let isClick = event.type == .leftMouseDown || event.type == .rightMouseDown || event.type == .otherMouseDown
                MainActor.assumeIsolated {
                    if isClick && ignoreMouseClicksForGuide { return }
                    changed()
                }
            }) else { return nil }
        let workspace = NSWorkspace.shared.notificationCenter
        let workspaceTokens = [NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.screensDidSleepNotification,
            NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification,
            NSWorkspace.sessionDidResignActiveNotification].map { name in
                workspace.addObserver(forName: name, object: nil, queue: .main) { _ in
                    MainActor.assumeIsolated { changed() }
                }
            }
        let screens = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main) { _ in MainActor.assumeIsolated { changed() } }
        return ExplanationScreenObservation {
            NSEvent.removeMonitor(mouse)
            workspaceTokens.forEach { workspace.removeObserver($0) }
            NotificationCenter.default.removeObserver(screens)
        }
    }
}
