import AppKit
import QuartzCore
import SwiftUI
import ZeusCore

/// Drives the spark: follows the cursor, flies to targets on a bezier arc, strikes, shows a
/// typed label, then flies home. One click-through window per screen; one display link.
@MainActor
final class BuddyController: NSObject {
    let model = BuddyModel()

    private var windows: [NSWindow] = []
    private var captionHide: Task<Void, Never>?
    private var displayLink: CADisplayLink?
    /// The window (one per screen) whose display the link was bound to; the frame loop rebinds when the buddy leaves it.
    private var linkedWindowIndex: Int?
    private var lastTimestamp: CFTimeInterval = 0
    private var mouseMonitors: [Any] = []

    /// When Zeus shows beside the pointer: "Only when I call him" by default (see `BuddyVisibility`).
    private var visibility = BuddyVisibility(policy: BuddyShow.stored(UserDefaults.standard.string(forKey: BuddyShow.defaultsKey)))
    private var hiddenForPanel = false
    private var recheck: Task<Void, Never>?
    private var callExpiry: Task<Void, Never>?
    private var shownAlpha: CGFloat = -1
    /// A Zeus Live session is showing its cursor: the overlay stays up whatever "Show Zeus" says.
    private var liveActive = false

    /// Turns executor cues into the Live cursor on this controller's overlay windows.
    private(set) lazy var liveCursor: LiveCursorDriver = {
        let driver = LiveCursorDriver(visuals: model.live)
        driver.onActiveChanged = { [weak self] active in
            self?.liveActive = active
            self?.applyVisibility()
        }
        return driver
    }()

    var showPolicy: BuddyShow {
        get { visibility.policy }
        set {
            guard newValue != visibility.policy else { return }
            visibility.policy = newValue
            UserDefaults.standard.set(newValue.rawValue, forKey: BuddyShow.defaultsKey)
            applyVisibility()
        }
    }

    private struct ActiveFlight {
        var curve: CompanionFlight
        var start: CFTimeInterval
        var returning: Bool
        var mouseAtStart: CGPoint
    }

    private struct Pointing {
        var target: CGPoint
        var label: CompanionPointingLabel
        var holdUntil: CFTimeInterval?
        var returnAt: CFTimeInterval?
        var holdIndefinitely: Bool = false
    }

    private var flight: ActiveFlight?
    private var pointing: Pointing?
    private var drawingTarget: CGPoint?
    private var strikeStart: CFTimeInterval?
    private var follow = CompanionSpring()
    private var ring = RingSession()
    private var landingTangent: CGPoint = .zero
    private var lastDisplays: [DisplayMap] = []

    func start() {
        BuddyControllerBridge.shared = self
        model.onModeChange = { [weak self] mode in self?.modeChanged(mode) }
        model.onCaptionChange = { [weak self] shown in
            guard let self else { return }
            if shown { self.visibility.begin(.caption) } else { self.visibility.end(.caption, at: Date()) }
            self.applyVisibility()
        }
        rebuildWindows()
        lastDisplays = presentMapper().displays
        let rest = followTarget()
        follow = CompanionSpring(position: rest, velocity: .zero)
        model.position = rest
        model.glow = CompanionFlight.glowRest
        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil
        )
        startDisplayLink()
        // The frame loop sleeps once the spark has settled and wakes on the next mouse move,
        // so an idle Mac costs nothing (it used to redraw the overlay at display rate forever).
        let wake: (NSEvent) -> Void = { [weak self] _ in MainActor.assumeIsolated { self?.wake() } }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .rightMouseDragged], handler: wake) {
            mouseMonitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .rightMouseDragged], handler: { event in
            wake(event); return event
        }) {
            mouseMonitors.append(local)
        }
        let dismiss: (NSEvent) -> Void = { [weak self] event in
            MainActor.assumeIsolated {
                guard let self else { return }
                // Walkthrough steps own their ring until the step advances or is cancelled.
                if self.pointing?.holdIndefinitely == true { return }
                // A left click while the bolt is showing belongs to the guide. That monitor
                // advances a hit and keeps a miss on the same step.
                if event.type == .leftMouseDown, self.model.mode == .pointing || self.model.mode == .flying { return }
                self.clearRing()
            }
        }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown], handler: dismiss) {
            mouseMonitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown], handler: { event in
            dismiss(event); return event
        }) {
            mouseMonitors.append(local)
        }
        DispatchQueue.main.async { self.model.hasAppeared = true }
        applyVisibility(animated: false)
    }

    func stop() {
        drawingTarget = nil
        NotificationCenter.default.removeObserver(self)
        displayLink?.invalidate()
        displayLink = nil
        linkedWindowIndex = nil
        captionHide?.cancel(); captionHide = nil
        headlessPointingReset?.cancel(); headlessPointingReset = nil
        recheck?.cancel(); recheck = nil
        callExpiry?.cancel(); callExpiry = nil
        for monitor in mouseMonitors { NSEvent.removeMonitor(monitor) }
        mouseMonitors.removeAll()
        for window in windows { window.orderOut(nil); window.close() }
        windows.removeAll()
    }

    /// The window fade, with explicit timing from the motion table: in eases out, out eases in.
    static func fadeTiming(showing: Bool) -> (duration: TimeInterval, curve: CAMediaTimingFunctionName) {
        showing ? (MotionTokens.windowFadeInDuration, .easeOut) : (MotionTokens.windowFadeOutDuration, .easeIn)
    }

    /// The index of the window whose frame holds `point` (where the buddy is shown), if any.
    static func windowIndex(containing point: CGPoint, in frames: [CGRect]) -> Int? {
        frames.firstIndex { $0.contains(point) }
    }

    private func shownWindowIndex() -> Int? {
        Self.windowIndex(containing: model.position, in: windows.map(\.frame))
    }

    /// True when the buddy is shown on a different window's display than the one the link runs on.
    static func needsRebind(shownIndex: Int?, linkedIndex: Int?) -> Bool {
        shownIndex != nil && shownIndex != linkedIndex
    }

    /// Binds the display link to the screen where the buddy is shown, so it runs at that display's rate. Called at
    /// start, whenever the screens change (the old link may belong to a display that is gone), and when the buddy
    /// crosses to another display, so a 60 Hz external screen does not pace a buddy shown on the 120 Hz built-in one.
    private func startDisplayLink() {
        let shown = shownWindowIndex()
        linkedWindowIndex = shown
        // No screen to bind to: keep the current link rather than leave the buddy without a frame loop.
        guard let screen = Self.linkScreen(window: shown.flatMap { windows[$0].screen }, main: NSScreen.main, all: NSScreen.screens) else { return }
        let wasPaused = displayLink?.isPaused ?? false
        displayLink?.invalidate()
        displayLink = nil
        let link = screen.displayLink(target: self, selector: #selector(tick(_:)))
        link.isPaused = wasPaused
        lastTimestamp = 0
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    /// The screen the display link runs on: the one where the buddy is shown, else the main one, else any.
    static func linkScreen<Screen>(window: Screen?, main: Screen?, all: [Screen]) -> Screen? {
        window ?? main ?? all.first
    }

    // MARK: Visibility

    /// Something called Zeus (the talk shortcut, "Hey Zeus"): he appears now, before the turn starts.
    /// If no turn follows, he leaves again after a few seconds.
    func call() {
        wake()
        visibility.begin(.call)
        applyVisibility()
        callExpiry?.cancel()
        callExpiry = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled, let self else { return }
            self.visibility.end(.call, at: Date())
            self.applyVisibility()
        }
    }

    /// Right Option came up, or a letter joined, before a turn started. He leaves now instead of waiting out the call.
    /// A turn that is already listening or thinking keeps him up.
    func releaseUnansweredCall() {
        switch model.mode {
        case .listening, .thinking, .flying, .pointing, .returning:
            return
        case .following:
            break
        }
        callExpiry?.cancel()
        callExpiry = nil
        visibility.end(.call, at: Date())
        applyVisibility()
    }

    private func modeChanged(_ mode: BuddyModel.Mode) {
        let now = Date()
        switch mode {
        case .following:
            callExpiry?.cancel()
            callExpiry = nil
            visibility.end(.call, at: now)
            visibility.end(.turn, at: now)
            visibility.end(.pointing, at: now)
        case .listening, .thinking:
            visibility.begin(.turn)
            callExpiry?.cancel()
            visibility.end(.call, at: now)
        case .flying, .pointing, .returning:
            visibility.begin(.pointing)
        }
        applyVisibility()
    }

    private func applyVisibility(animated: Bool = true) {
        let now = Date()
        let holdingGuide = pointing?.holdIndefinitely == true || model.ringFrame != nil
        let target: CGFloat = (hiddenForPanel || (!visibility.isVisible(at: now) && !holdingGuide && !liveActive)) ? 0 : 1
        if target != shownAlpha {
            shownAlpha = target
            // A hidden buddy leaves the screen: an invisible full-screen window at the screen-saver level made the
            // windows under it, other apps' too, report themselves occluded.
            if target == 1 { windows.forEach { $0.orderFrontRegardless() } }
            for window in windows where window.alphaValue != target {
                if animated, !Motion.reduced {
                    let timing = Self.fadeTiming(showing: target == 1)
                    NSAnimationContext.runAnimationGroup({
                        $0.duration = timing.duration
                        $0.timingFunction = CAMediaTimingFunction(name: timing.curve)
                        window.animator().alphaValue = target
                    },
                                                         completionHandler: { [weak self, weak window] in
                        MainActor.assumeIsolated { if self?.shownAlpha == 0 { window?.orderOut(nil) } }
                    })
                } else {
                    window.alphaValue = target
                    if target == 0 { window.orderOut(nil) }
                }
            }
        }
        recheck?.cancel()
        if let next = visibility.nextChange(after: now) {
            recheck = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(max(next.timeIntervalSinceNow, 0) + 0.05))
                guard !Task.isCancelled else { return }
                self?.applyVisibility()
            }
        }
    }

    // MARK: Commands

    private func wake() {
        guard let link = displayLink, link.isPaused else { return }
        lastTimestamp = 0
        link.isPaused = false
    }

    func listen() { drawingTarget = nil; wake(); resetPointing(); model.mode = .listening; AvatarStatus.shared.set(\.turn, .listening) }
    func think() { wake(); resetPointing(); model.audioLevel = nil; model.mode = .thinking; AvatarStatus.shared.set(\.turn, .thinking) }
    func idle() { drawingTarget = nil; wake(); resetPointing(); model.audioLevel = nil; model.mode = .following; AvatarStatus.shared.set(\.turn, .idle) }

    /// Smoothly steers the companion spark beside the active whiteboard pen tip while Zeus draws.
    /// Decorative only: never moves the system cursor and respects `showPolicy` and Reduce Motion.
    func glideWhileDrawing(to globalPoint: CGPoint) {
        guard model.mode == .following, CompanionSpring.tracksPointer(showPolicy) else { return }
        guard globalPoint.x.isFinite, globalPoint.y.isFinite else { return }
        wake()
        visibility.begin(.turn)
        applyVisibility()
        drawingTarget = clampedToScreen(CGPoint(x: globalPoint.x + 26, y: globalPoint.y + 22))
        if Motion.reduced, let target = drawingTarget {
            follow = CompanionSpring(position: target, velocity: .zero)
            model.position = target
        }
    }

    /// Releases the whiteboard drawing glide so Zeus smoothly returns beside the user's cursor.
    func finishDrawingGlide() {
        guard drawingTarget != nil else { return }
        drawingTarget = nil
        wake()
        if model.mode == .following {
            visibility.end(.turn, at: Date())
            applyVisibility()
        }
    }

    /// The companion's current activity, for the post-task clear.
    func postTaskActivity() -> PostTaskStatusClear.Activity {
        switch model.mode {
        case .following: .following
        case .listening: .listening
        case .thinking: .thinking
        case .flying: .flying
        case .pointing: .pointing
        case .returning: .returning
        }
    }

    /// Shows `text` as a caption by the spark. Arms a safety auto-hide timer so a finished task
    /// can never strand the caption (or keep `.onCall` Buddy visible) indefinitely.
    func showCaption(_ text: String, autoHideAfter: TimeInterval? = 4.5) {
        captionHide?.cancel()
        guard Preferences.shared.showCaptions else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            model.captionVisible = false
            return
        }
        model.caption = trimmed
        model.captionVisible = true
        if let autoHideAfter, autoHideAfter > 0 {
            captionHide = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(autoHideAfter))
                guard !Task.isCancelled else { return }
                self?.model.captionVisible = false
            }
        }
    }

    /// Hides the caption immediately.
    func hideCaptionNow() {
        captionHide?.cancel()
        captionHide = nil
        model.captionVisible = false
    }

    /// Glance never draws a companion over its open panel: fade the spark while the pointer
    /// is inside the notch panel, bring it back when the panel closes.
    func setHiddenForPanel(_ hidden: Bool) {
        hiddenForPanel = hidden
        applyVisibility()
    }

    func hideCaption(after delay: TimeInterval = 3.0) {
        captionHide?.cancel()
        guard delay > 0 else {
            model.captionVisible = false
            return
        }
        captionHide = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            self?.model.captionVisible = false
        }
    }

    private var pointingClickMonitors: [Any] = []
    private var headlessPointingReset: Task<Void, Never>?

    private func scheduleHeadlessPointingFallbackIfNeeded(holdRing: Bool = false) {
        headlessPointingReset?.cancel()
        guard displayLink == nil, !holdRing else { return }
        headlessPointingReset = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2.5))
            guard !Task.isCancelled, let self, self.displayLink == nil else { return }
            self.idle()
        }
    }

    /// Fly to `point` (global AppKit coordinates) and ring it. An accessibility frame that contains
    /// the point wins, so the ring hugs that control. A point between controls keeps the coordinate.
    /// An explicit ring is drawn as given. Decorative: this does not move the system pointer.
    /// Set `holdRing: true` for guided walkthrough steps so the ring stays visible until the step advances.
    func point(to point: CGPoint, label: String, ring explicitRing: CGRect? = nil, holdRing: Bool = false) {
        // Explicit guidance rings (walkthroughs, spoken pointing) still display even when the idle buddy is hidden.
        guard CompanionSpring.tracksPointer(showPolicy) || holdRing || explicitRing != nil else { return }
        wake()
        resetPointing()
        startPointingClickMonitor()
        AvatarStatus.shared.set(\.turn, .pointing)
        scheduleHeadlessPointingFallbackIfNeeded(holdRing: holdRing)
        if let explicitRing, explicitRing.width > 0, explicitRing.height > 0 {
            let center = CGPoint(x: explicitRing.midX, y: explicitRing.midY)
            let curve = VisualFlight.plan(from: model.position, to: center, reducedMotion: Motion.reduced)
            launch(curve, label: label, ring: explicitRing, holdRing: holdRing)
            return
        }
        let mapper = presentMapper()
        if let display = mapper.display(containing: point),
           let snapshot = AXSnapshotter.shared.latest,
           let frame = ElementSnap.best(axFrames: snapshot.elements.map(\.frame), around: point, displayID: display.id, mapper: mapper),
           let plan = ShowMeWhere.plan(from: model.position, axFrame: frame, displayID: display.id, mapper: mapper, label: label, reducedMotion: Motion.reduced),
           let screenRect = mapper.convert(plan.ring.frame, from: .overlay, to: .screen, context: MapContext(displayID: display.id)) {
            let curve = VisualFlight.plan(from: model.position, to: plan.screenTarget, reducedMotion: Motion.reduced)
            launch(curve, label: label, ring: screenRect, holdRing: holdRing)
            return
        }
        let target = clampedToScreen(point)
        let curve = VisualFlight.plan(from: model.position, to: target, reducedMotion: Motion.reduced)
        launch(curve, label: label, ring: CGRect(x: target.x - 22, y: target.y - 22, width: 44, height: 44), holdRing: holdRing)
    }

    /// The companion's flight and label only. The pointing assistant draws its own ring from the
    /// scene, so this adds none. Starts now; the caller decides when (at real first audio).
    /// Returns the CACurrentMediaTime at which the flight began, or nil when the companion is hidden.
    @discardableResult
    func flight(to point: CGPoint, label: String) -> CFTimeInterval? {
        guard CompanionSpring.tracksPointer(showPolicy) else { return nil }
        wake()
        resetPointing()
        startPointingClickMonitor()
        AvatarStatus.shared.set(\.turn, .pointing)
        scheduleHeadlessPointingFallbackIfNeeded()
        let curve = VisualFlight.plan(from: model.position, to: clampedToScreen(point), reducedMotion: Motion.reduced)
        let began = CACurrentMediaTime()
        flight = ActiveFlight(curve: curve, start: began, returning: false, mouseAtStart: NSEvent.mouseLocation)
        pointing = Pointing(target: curve.to, label: CompanionPointingLabel(text: label, beganAt: 0, reduceMotion: Motion.reduced))
        model.mode = .flying
        return began
    }

    private func launch(_ curve: CompanionFlight, label: String, ring rect: CGRect, holdRing: Bool = false) {
        flight = ActiveFlight(curve: curve, start: CACurrentMediaTime(), returning: false, mouseAtStart: NSEvent.mouseLocation)
        pointing = Pointing(target: curve.to,
                            label: CompanionPointingLabel(text: label, beganAt: 0, reduceMotion: Motion.reduced),
                            holdIndefinitely: holdRing)
        model.ringFrame = rect
        self.ring.show(TargetRing(displayID: 0, center: CGPoint(x: rect.midX, y: rect.midY), frame: rect, label: label))
        model.mode = .flying
        applyVisibility()
    }

    /// A click while the companion is pointing. Return true when a guide consumed it.
    var onPointingClick: (@MainActor (CGPoint) -> Bool)?
    var onPointingReturnedHome: (@MainActor () -> Void)?

    /// The next click or key removes the ring/bubble and sends the companion home.
    private func clearRing() {
        let hadRing = ring.clearOnUserInput()
        let wasPointing = model.mode == .flying || model.mode == .pointing
        guard hadRing || wasPointing else { return }
        model.ringFrame = nil
        model.bubbleVisible = false
        pointing = nil
        guard wasPointing else {
            applyVisibility()
            return
        }
        let now = CACurrentMediaTime()
        if model.mode == .flying, let current = flight {
            let curve = current.curve.retarget(to: followTarget(), at: now - current.start)
            flight = ActiveFlight(curve: curve, start: now, returning: true, mouseAtStart: NSEvent.mouseLocation)
            model.mode = .returning
            onPointingReturnedHome?()
            return
        }
        startReturn(now: now)
        onPointingReturnedHome?()
    }

    // MARK: Frame loop

    @objc private func tick(_ link: CADisplayLink) {
        let now = link.timestamp
        let dt = lastTimestamp == 0 ? 1.0 / 60 : min(now - lastTimestamp, 0.05)
        lastTimestamp = now

        switch model.mode {
        case .following, .listening, .thinking:
            guard CompanionSpring.tracksPointer(showPolicy) else {
                link.isPaused = true
                return
            }
            let k = 1 - exp(-dt * 28)
            let target = followTarget()
            follow = follow.stepped(toward: target, dt: dt, reducedMotion: Motion.reduced)
            let moving = hypot(target.x - model.position.x, target.y - model.position.y) > 0.25
            if moving || follow.position != model.position { model.position = follow.position }
            if abs(-15 - model.rotation) > 0.05 { model.rotation += (-15 - model.rotation) * k } else if model.rotation != -15 { model.rotation = -15 }
            if abs(1 - model.scale) > 0.001 { model.scale += (1 - model.scale) * k } else if model.scale != 1 { model.scale = 1 }
            if abs(model.glow - CompanionFlight.glowRest) > 0.05 { model.glow += (CompanionFlight.glowRest - model.glow) * k }
            if model.mode == .following, !moving, model.rotation == -15, model.scale == 1, strikeStart == nil {
                link.isPaused = true
            }

        case .flying, .returning:
            advanceFlight(now: now)

        case .pointing:
            advancePointing(now: now)
        }

        if let start = strikeStart {
            let progress = (now - start) / 0.35
            model.strikeProgress = min(progress, 1)
            if progress >= 1 { strikeStart = nil }
        }

        if Self.needsRebind(shownIndex: shownWindowIndex(), linkedIndex: linkedWindowIndex) { startDisplayLink() }
    }

    private func advanceFlight(now: CFTimeInterval) {
        guard var current = flight else {
            model.mode = .following
            AvatarStatus.shared.set(\.turn, .idle)
            return
        }
        if current.returning {
            // Home moves with the mouse; a real mouse move cancels the trip back.
            current.curve.to = followTarget()
            let mouse = NSEvent.mouseLocation
            if hypot(mouse.x - current.mouseAtStart.x, mouse.y - current.mouseAtStart.y) > 100 {
                flight = nil
                follow.position = model.position
                follow.velocity = .zero
                model.mode = .following
                AvatarStatus.shared.set(\.turn, .idle)
                return
            }
            flight = current
        }

        let elapsed = now - current.start
        let sample = current.curve.sample(at: elapsed)
        model.position = sample.position
        let tangent = current.curve.tangent(at: elapsed)
        if hypot(tangent.x, tangent.y) > 0.01 { model.rotation = sample.rotation }
        model.scale = sample.scale
        model.glow = sample.glow

        guard sample.progress >= 1 else { return }
        landingTangent = current.curve.tangent(at: current.curve.duration)
        flight = nil
        follow.position = model.position
        follow.velocity = .zero
        if current.returning {
            model.mode = .following
            AvatarStatus.shared.set(\.turn, .idle)
        } else {
            arrive(now: now)
        }
    }

    private func arrive(now: CFTimeInterval) {
        model.mode = .pointing
        model.scale = 1
        model.strikeCenter = model.position
        if !Motion.reduced {
            model.strikeProgress = 0
            strikeStart = now
        }
        if var state = pointing {
            state.label = CompanionPointingLabel(text: state.label.text, beganAt: now, reduceMotion: Motion.reduced)
            model.bubbleText = state.label.visibleText
            if !state.holdIndefinitely, state.label.isComplete { state.holdUntil = now + 3 }
            pointing = state
        }
        model.bubbleVisible = true
    }

    private func advancePointing(now: CFTimeInterval) {
        guard var state = pointing else {
            model.mode = .following
            AvatarStatus.shared.set(\.turn, .idle)
            return
        }
        model.position = state.target

        if !state.label.isComplete {
            state.label.advance(at: now, reduceMotion: Motion.reduced, characterDelay: Double.random(in: 0.03...0.06))
            model.bubbleText = state.label.visibleText
        }
        if !state.holdIndefinitely {
            if state.label.isComplete, state.holdUntil == nil {
                state.holdUntil = now + 3
            } else if let hold = state.holdUntil, now >= hold, state.returnAt == nil {
                model.bubbleVisible = false
                state.returnAt = now + 0.5
            } else if let returnAt = state.returnAt, now >= returnAt {
                pointing = nil
                startReturn(now: now)
                onPointingReturnedHome?()
                return
            }
        } else if state.label.isComplete, strikeStart == nil {
            displayLink?.isPaused = true
        }
        pointing = state
    }

    private func startReturn(now: CFTimeInterval) {
        stopPointingClickMonitor()
        model.bubbleVisible = false
        model.ringFrame = nil
        ring.clearOnUserInput()
        let home = followTarget()
        let curve = VisualFlight.plan(from: model.position, to: home, departureTangent: landingTangent, reducedMotion: Motion.reduced)
        flight = ActiveFlight(curve: curve, start: now, returning: true, mouseAtStart: NSEvent.mouseLocation)
        model.mode = .returning
    }

    private func resetPointing() {
        drawingTarget = nil
        headlessPointingReset?.cancel()
        headlessPointingReset = nil
        stopPointingClickMonitor()
        flight = nil
        pointing = nil
        model.bubbleVisible = false
        model.ringFrame = nil
        ring.clearOnUserInput()
        clearWalkthroughStep()
    }

    /// The ring and its accessibility step stay on this display. `spoken` is the VoiceOver label.
    /// `onActivate` is nil when the step does not wait for the person.
    func placeWalkthroughStep(displayFrame: CGRect, spoken: String?, onActivate: (@MainActor () -> Void)?) {
        model.ringDisplayFrame = displayFrame
        model.walkthroughStepLabel = spoken
        model.onWalkthroughActivate = onActivate
    }

    func clearWalkthroughStep() {
        model.ringDisplayFrame = nil
        model.walkthroughStepLabel = nil
        model.onWalkthroughActivate = nil
        model.ringFrame = nil
        model.bubbleVisible = false
        pointing = nil
        stopPointingClickMonitor()
        ring.clearOnUserInput()
        applyVisibility()
    }

    private func startPointingClickMonitor() {
        stopPointingClickMonitor()
        let handle: (NSEvent) -> Void = { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.model.mode == .pointing || self.model.mode == .flying else { return }
                if self.onPointingClick?(NSEvent.mouseLocation) == true { return }
                if self.pointing?.holdIndefinitely == true { return }
                self.clearRing()
                self.stopPointingClickMonitor()
            }
        }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown, handler: handle) {
            pointingClickMonitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown, handler: { event in
            handle(event)
            return event
        }) {
            pointingClickMonitors.append(local)
        }
    }

    private func stopPointingClickMonitor() {
        pointingClickMonitors.forEach(NSEvent.removeMonitor)
        pointingClickMonitors.removeAll()
    }

    // MARK: Geometry

    private func followTarget() -> CGPoint {
        if let drawingTarget { return drawingTarget }
        return CompanionSpring.rest(near: NSEvent.mouseLocation)
    }

    private func clampedToScreen(_ point: CGPoint) -> CGPoint {
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }) ?? NSScreen.main ?? NSScreen.screens.first else {
            return point
        }
        let frame = screen.frame.insetBy(dx: 20, dy: 20)
        return CGPoint(x: min(max(point.x, frame.minX), frame.maxX), y: min(max(point.y, frame.minY), frame.maxY))
    }

    private func presentMapper() -> ScreenCoordinateMapper {
        let displays: [DisplayMap] = NSScreen.screens.compactMap { screen in
            guard let id = screen.displayID else { return nil }
            return DisplayMap(id: Int(id), frame: screen.frame, scale: Double(screen.backingScaleFactor))
        }
        let mainID = NSScreen.screens.first?.displayID.map { Int($0) }
        return ScreenCoordinateMapper(displays: displays, mainDisplayID: mainID)
    }

    // MARK: Windows

    @objc private func screensChanged() {
        drawingTarget = nil
        let next = presentMapper().displays
        if flight != nil || pointing != nil {
            let geometry = CompanionPointingGeometry(flight: flight?.curve, target: pointing?.target,
                position: model.position, ringFrame: model.ringFrame, strikeCenter: model.strikeCenter)
            if let moved = geometry.rebased(from: lastDisplays, to: next) {
                if let curve = moved.flight { flight?.curve = curve }
                if let target = moved.target { pointing?.target = target }
                model.position = moved.position
                model.ringFrame = moved.ringFrame
                model.strikeCenter = moved.strikeCenter
                follow.position = moved.position
            } else {
                resetPointing()
                strikeStart = nil
                model.strikeProgress = 1
                follow = CompanionSpring(position: followTarget(), velocity: .zero)
                model.position = follow.position
                model.mode = .following
                AvatarStatus.shared.set(\.turn, .idle)
            }
            wake()
        }
        lastDisplays = next
        rebuildWindows()
        startDisplayLink()
    }

    private func rebuildWindows() {
        windows.forEach { $0.orderOut(nil); $0.close() }
        let visible = lastVisibleInShare
        windows = NSScreen.screens.map { screen in
            let window = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.level = .screenSaver
            // No system window animation: a stuck zoom leaves a ghost overlay on screen.
            window.animationBehavior = .none
            window.ignoresMouseEvents = true
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hasShadow = false
            window.isReleasedWhenClosed = false
            window.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
            window.contentView = NSHostingView(rootView: BuddyOverlayView(model: model, screenFrame: screen.frame))
            window.setFrame(screen.frame, display: false)
            window.alphaValue = shownAlpha == 0 ? 0 : 1
            ZeusWindowSharing.apply(to: window, visibleInShare: visible, surface: .zeusStandard)
            if shownAlpha != 0 { window.orderFrontRegardless() }
            return window
        }
    }

    private var lastVisibleInShare = false

    func applyScreenSharePolicy(visibleInShare: Bool) {
        lastVisibleInShare = visibleInShare
        for window in windows {
            ZeusWindowSharing.apply(to: window, visibleInShare: visibleInShare, surface: .zeusStandard)
        }
    }
}
