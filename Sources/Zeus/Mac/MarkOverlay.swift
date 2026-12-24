import AppKit
import SwiftUI
import ZeusCore

/// What the screen-wide overlays draw: the stroke you are drawing (show-me) and the trail of
/// the cursor while ZEUS drives. Global AppKit points.
@MainActor @Observable
final class MarkModel {
    static let shared = MarkModel()
    /// Ink the overlay draws. Stored properties trap when a SwiftUI update reads them while a
    /// setter's exclusive access is still open. The view still observes these computed properties.
    @ObservationIgnored private let memory = UnprotectedMemory(Storage())
    private struct Storage {
        var strokes: [[CGPoint]] = []
        var trail: [CGPoint] = []
        var caption = ""
        var inkColor: Color?
        var pointerMarker: CGPoint?
        var pins: [MarkPin] = []
    }

    var strokes: [[CGPoint]] {
        get {
            _$observationRegistrar.access(self, keyPath: \.strokes)
            return memory.pointer.pointee.strokes
        }
        set {
            _$observationRegistrar.withMutation(of: self, keyPath: \.strokes) {
                memory.pointer.pointee.strokes = newValue
            }
        }
    }
    var trail: [CGPoint] {
        get {
            _$observationRegistrar.access(self, keyPath: \.trail)
            return memory.pointer.pointee.trail
        }
        set {
            _$observationRegistrar.withMutation(of: self, keyPath: \.trail) {
                memory.pointer.pointee.trail = newValue
            }
        }
    }
    var caption: String {
        get {
            _$observationRegistrar.access(self, keyPath: \.caption)
            return memory.pointer.pointee.caption
        }
        set {
            _$observationRegistrar.withMutation(of: self, keyPath: \.caption) {
                memory.pointer.pointee.caption = newValue
            }
        }
    }
    /// Ink colour for the pointing trail. nil uses the Zeus accent.
    var inkColor: Color? {
        get {
            _$observationRegistrar.access(self, keyPath: \.inkColor)
            return memory.pointer.pointee.inkColor
        }
        set {
            _$observationRegistrar.withMutation(of: self, keyPath: \.inkColor) {
                memory.pointer.pointee.inkColor = newValue
            }
        }
    }
    /// Active pointer ring in global AppKit points while pointing keys are held.
    var pointerMarker: CGPoint? {
        get {
            _$observationRegistrar.access(self, keyPath: \.pointerMarker)
            return memory.pointer.pointee.pointerMarker
        }
        set {
            _$observationRegistrar.withMutation(of: self, keyPath: \.pointerMarker) {
                memory.pointer.pointee.pointerMarker = newValue
            }
        }
    }
    /// Numbered marks in global points. A mark whose display is gone is removed on the next rebuild.
    var pins: [MarkPin] {
        get {
            _$observationRegistrar.access(self, keyPath: \.pins)
            return memory.pointer.pointee.pins
        }
        set {
            _$observationRegistrar.withMutation(of: self, keyPath: \.pins) {
                memory.pointer.pointee.pins = newValue
            }
        }
    }
}

/// One transparent, click-through panel per screen, above everything, excluded from capture.
@MainActor
final class MarkOverlay {
    static let shared = MarkOverlay()
    private var panels: [NSPanel] = []
    private var panelsByID: [String: NSPanel] = [:]
    private var screenObserver: NSObjectProtocol?
    private var announcedSpeech = ""
    private(set) var capturesMouse = false
    /// The panels, for own-process window-policy checks.
    var ownedWindows: [NSWindow] { panels }
    private var lastVisibleInShare = false
    /// AppKit can spin the run loop inside orderFront/orderOut. A nested show, hide, or screen
    /// change is remembered and applied after the current update returns, so it cannot pop the
    /// cursor early or put a window back after hide cleared it.
    private var applyingPanels = false
    private var queuedVisible: Bool?
    private var queuedCapturing = false
    private var queuedScreens = false
    private var cursorDepth = 0

    func applyScreenSharePolicy(visibleInShare: Bool) {
        lastVisibleInShare = visibleInShare
        for panel in panels {
            ZeusWindowSharing.apply(to: panel, visibleInShare: visibleInShare, surface: .zeusStandard)
        }
    }
    /// Called with global points while the overlay captures the mouse (show-me drawing).
    var onMouse: ((NSEvent.EventType, CGPoint) -> Void)?

    private init() {
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.screensChanged() }
        }
    }

    func show(capturingMouse: Bool) {
        queuedVisible = true
        queuedCapturing = capturingMouse
        applyQueued()
    }

    func hide() {
        queuedVisible = false
        queuedCapturing = false
        queuedScreens = false
        applyQueued()
    }

    private func screensChanged() {
        guard queuedVisible == true || !panels.isEmpty else { return }
        queuedScreens = true
        if queuedVisible == nil { queuedVisible = true; queuedCapturing = capturesMouse }
        applyQueued()
    }

    private func applyQueued() {
        guard !applyingPanels else { return }
        applyingPanels = true
        defer { applyingPanels = false }
        // A nested show, hide, or screen change only sets the queue. A handful of passes applies
        // it after the AppKit call returns. The cap stops a screen notification that our own
        // ordering posted from running forever.
        var passes = 0
        while (queuedVisible != nil || queuedScreens) && passes < 4 {
            passes += 1
            let visible = queuedVisible
            let capturing = queuedCapturing
            let screens = queuedScreens
            queuedVisible = nil
            queuedScreens = false
            if screens, visible != false { rebuild() }
            if visible == true { applyShow(capturingMouse: capturing) }
            else if visible == false { applyHide() }
        }
    }

    private func applyShow(capturingMouse: Bool) {
        if panels.isEmpty { rebuild() }
        let wasCapturing = capturesMouse
        capturesMouse = capturingMouse
        bringFront()
        if capturingMouse, !wasCapturing { pushCursor() }
        else if !capturingMouse, wasCapturing { popCursor() }
    }

    private func applyHide() {
        popCursor()
        capturesMouse = false
        let retiring = Array(panels)
        panels = []
        panelsByID = [:]
        announcedSpeech = ""
        for panel in retiring { panel.orderOut(nil) }
    }

    /// The stored array is copied first, so it is not borrowed across `orderFront`.
    private func bringFront() {
        let shown = Array(panels)
        for panel in shown {
            panel.ignoresMouseEvents = !capturesMouse
            panel.orderFrontRegardless()
        }
    }

    private func pushCursor() {
        NSCursor.crosshair.push()
        cursorDepth += 1
    }

    private func popCursor() {
        guard cursorDepth > 0 else { return }
        NSCursor.pop()
        cursorDepth -= 1
    }

    /// One panel per display. An existing panel for a display that is still attached is moved, not replaced.
    private func rebuild() {
        let attached = NSScreen.screens
        let markScreens = attached.map { MarkScreen(id: Self.screenID($0), frame: $0.frame) }
        let placed = MarkLayout { markScreens }.place(MarkModel.shared.pins)
        let kept = Set(placed.map { "\($0.number)\u{1f}\($0.title)" })
        MarkModel.shared.pins.removeAll { !kept.contains("\($0.number)\u{1f}\($0.title)") }

        var next: [String: NSPanel] = [:]
        for screen in attached {
            let id = Self.screenID(screen)
            let panel = panelsByID[id] ?? makePanel(frame: screen.frame)
            panel.setFrame(screen.frame, display: false)
            installCanvas(on: panel, screen: MarkScreen(id: id, frame: screen.frame))
            next[id] = panel
        }
        let removed = panelsByID.filter { next[$0.key] == nil }
        for panel in removed.values { panel.orderOut(nil) }
        panelsByID = next
        panels = attached.compactMap { next[Self.screenID($0)] }
        let speech = LiveMarkAccessibility.screenMarks(
            pins: placed.map(\.accessibilityLabel),
            pointerRing: MarkModel.shared.pointerMarker != nil,
            inkStroke: MarkModel.shared.strokes.contains { $0.count > 1 },
            reduceMotion: Motion.reduced)
        announce(speech.announcement)
    }

    private static func screenID(_ screen: NSScreen) -> String {
        if let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
            return number.stringValue
        }
        let frame = screen.frame
        return "\(frame.origin.x),\(frame.origin.y),\(frame.width),\(frame.height)"
    }

    private func makePanel(frame: CGRect) -> NSPanel {
        let panel = MarkPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                              backing: .buffered, defer: false)
        ZeusWindowSharing.applyCurrent(to: panel)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.animationBehavior = .none
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.setAccessibilityElement(false)
        panel.setAccessibilityHidden(true)
        ZeusWindowSharing.apply(to: panel, visibleInShare: lastVisibleInShare, surface: .zeusStandard)
        let view = MarkCaptureView(frame: CGRect(origin: .zero, size: frame.size))
        view.owner = self
        panel.contentView = view
        return panel
    }

    private func installCanvas(on panel: NSPanel, screen: MarkScreen) {
        guard let view = panel.contentView else { return }
        view.frame = CGRect(origin: .zero, size: screen.frame.size)
        let canvas = MarkCanvas(screen: screen)
        if let host = view.subviews.compactMap({ $0 as? NSHostingView<MarkCanvas> }).first {
            host.frame = view.bounds
            host.rootView = canvas
        } else {
            let host = NSHostingView(rootView: canvas)
            host.frame = view.bounds
            host.autoresizingMask = [.width, .height]
            view.addSubview(host)
        }
        let speech = Self.words(pins: MarkModel.shared.pins, pointer: MarkModel.shared.pointerMarker,
                                strokes: MarkModel.shared.strokes, screen: screen)
        view.setAccessibilityElement(!speech.label.isEmpty)
        view.setAccessibilityLabel(speech.label.isEmpty ? nil : speech.label)
    }

    /// `pins`, `pointer`, and `strokes` are read by the caller so a SwiftUI body observes them.
    fileprivate static func words(pins: [MarkPin], pointer: CGPoint?, strokes: [[CGPoint]],
                                  screen: MarkScreen) -> LiveOverlayWords {
        let labels = MarkLayout { [screen] }.place(pins).map(\.accessibilityLabel)
        let pointerHere = pointer.map { screen.frame.contains($0) } ?? false
        let ink = strokes.contains { stroke in
            stroke.count > 1 && stroke.contains { screen.frame.contains($0) }
        }
        return LiveMarkAccessibility.screenMarks(pins: labels, pointerRing: pointerHere, inkStroke: ink,
                                                 reduceMotion: Motion.reduced)
    }

    private func announce(_ announcement: String) {
        guard announcement != announcedSpeech else { return }
        announcedSpeech = announcement
        guard !announcement.isEmpty else { return }
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [
            .announcement: announcement,
            .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])
    }

    fileprivate func mouse(_ type: NSEvent.EventType) {
        onMouse?(type, NSEvent.mouseLocation)
    }
}

private final class MarkPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func accessibilityHitTest(_ point: NSPoint) -> Any? { nil }
}

private final class MarkCaptureView: NSView {
    weak var owner: MarkOverlay?
    override func hitTest(_ point: NSPoint) -> NSView? {
        bounds.contains(convert(point, from: superview)) ? self : nil
    }
    override func mouseDown(with event: NSEvent) { owner?.mouse(.leftMouseDown) }
    override func mouseDragged(with event: NSEvent) { owner?.mouse(.leftMouseDragged) }
    override func mouseUp(with event: NSEvent) { owner?.mouse(.leftMouseUp) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private struct MarkCanvas: View {
    let screen: MarkScreen
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    private var model: MarkModel { .shared }

    var body: some View {
        // Read the live ink here. A read that happens only inside Canvas is not observed, so the
        // stroke would stay at whatever was on screen when the panel was built.
        let strokes = model.strokes
        let trail = model.trail
        let ink = model.inkColor ?? Theme.accent
        let pointer = model.pointerMarker
        let reduced = Motion.reduced
        let speech = MarkOverlay.words(pins: model.pins, pointer: pointer, strokes: strokes, screen: screen)
        let variant = PointingInkVariant.resolve(reduceMotion: reduced, reduceTransparency: reduceTransparency)
        let stroke = variant.stroke
        let markerStyle = variant.marker
        let markerSpring: Animation? = {
            guard !reduced else { return nil }
            switch markerStyle.motion {
            case .still: return nil
            case .spring(let response, let damping): return .spring(response: response, dampingFraction: damping)
            }
        }()
        ZStack(alignment: .topLeading) {
            Canvas { context, _ in
                func local(_ p: CGPoint) -> CGPoint { MarkLayout.local(p, on: screen) }
                for drawn in strokes where drawn.count > 1 {
                    let localPoints = drawn.map(local)
                    var path = Path()
                    path.move(to: localPoints[0])
                    if localPoints.count == 2 {
                        path.addLine(to: localPoints[1])
                    } else {
                        for index in 1..<(localPoints.count - 1) {
                            let current = localPoints[index]
                            let next = localPoints[index + 1]
                            path.addQuadCurve(to: CGPoint(x: (current.x + next.x) * 0.5, y: (current.y + next.y) * 0.5), control: current)
                        }
                        if let last = localPoints.last { path.addLine(to: last) }
                    }
                    if stroke.haloWidth > 0, stroke.haloOpacity > 0 {
                        context.stroke(path, with: .color(ink.opacity(stroke.haloOpacity)),
                                       style: StrokeStyle(lineWidth: CGFloat(stroke.haloWidth), lineCap: .round, lineJoin: .round))
                    }
                    context.stroke(path, with: .color(ink.opacity(stroke.coreOpacity)),
                                   style: StrokeStyle(lineWidth: CGFloat(stroke.coreWidth), lineCap: .round, lineJoin: .round))
                }
                if trail.count > 1 {
                    for i in 1..<trail.count {
                        var segment = Path()
                        segment.move(to: local(trail[i - 1]))
                        segment.addLine(to: local(trail[i]))
                        let fade = Double(i) / Double(trail.count)
                        let sample = PointingInkVariant.trail(place: fade, reduceMotion: reduced, reduceTransparency: reduceTransparency)
                        context.stroke(segment, with: .color(Theme.bolt.opacity(sample.opacity)),
                                       style: StrokeStyle(lineWidth: CGFloat(sample.width), lineCap: .round))
                    }
                    if let head = trail.last {
                        let p = local(head)
                        context.fill(Path(ellipseIn: CGRect(x: p.x - 7, y: p.y - 7, width: 14, height: 14)), with: .color(Theme.bolt))
                    }
                }
            }
            if let pointer, screen.frame.contains(pointer) {
                let p = MarkLayout.local(pointer, on: screen)
                ZStack {
                    if !reduced, markerStyle.glowRadius > 0 {
                        Circle()
                            .stroke(ink.opacity(0.28), lineWidth: CGFloat(markerStyle.ringWidth) + 2)
                            .frame(width: 24, height: 24)
                    }
                    Circle()
                        .stroke(ink.opacity(markerStyle.ringOpacity), lineWidth: CGFloat(markerStyle.ringWidth))
                        .frame(width: 20, height: 20)
                    Circle()
                        .fill(ink.opacity(markerStyle.ringOpacity))
                        .frame(width: 5, height: 5)
                }
                .position(x: p.x, y: p.y)
                .animation(Motion.reduced ? nil : markerSpring, value: p)
            }
        }
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(speech.label)
        .accessibilityHidden(speech.label.isEmpty)
    }
}
