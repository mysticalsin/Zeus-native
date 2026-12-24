import AppKit
import SwiftUI
import ZeusCore

@MainActor @Observable
private final class ExplanationOverlayModel {
    var layout: ExplanationCanvasLayout
    var size: CGSize
    var canvasSize: ExplanationSize2
    var clockDecision: OverlayClock3DDecision
    var spoken: String
    init(layout: ExplanationCanvasLayout, size: CGSize, canvasSize: ExplanationSize2, clockDecision: OverlayClock3DDecision, spoken: String) {
        self.layout = layout
        self.size = size
        self.canvasSize = canvasSize
        self.clockDecision = clockDecision
        self.spoken = spoken
    }
}

private struct ExplanationOverlaySurface: View {
    let model: ExplanationOverlayModel
    var body: some View {
        ZStack {
            ExplanationCanvasArtwork(layout: model.layout)
                .accessibilityHidden(true)
            OverlayClockPicture(decision: model.clockDecision, canvasBounds: model.layout.canvasBounds, canvasSize: model.canvasSize)
        }
        .frame(width: model.size.width, height: model.size.height)
        .clipped()
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(model.spoken)
        .accessibilityHidden(model.spoken.isEmpty)
    }
}

/// The clock sample's 3D picture, or the flat marks when the host cannot draw it.
/// A rejection draws nothing here: a script, shader, or mesh never becomes geometry.
@MainActor
private struct OverlayClockPicture: View {
    var decision: OverlayClock3DDecision
    var canvasBounds: CGRect
    var canvasSize: ExplanationSize2

    var body: some View {
        switch decision {
        case .admit(let snapshot):
            OverlayClock3DRepresentable(snapshot: snapshot)
                .allowsHitTesting(false)
        case .fallback(_, _, let marks):
            OverlayClockFlatMarks(marks: marks, canvasBounds: canvasBounds, canvasSize: canvasSize)
        case .absent, .reject:
            Color.clear.accessibilityHidden(true)
        }
    }
}

/// Passive desktop drawing only. It never owns input, requests Accessibility access, starts
/// capture, or sends actions to another app. Chat owns the separate interactive controls.
@MainActor
final class ExplanationOverlay {
    private var panels: [UInt32: ExplanationDrawingPanel] = [:]
    private var surfaceModels: [UInt32: ExplanationOverlayModel] = [:]
    private var invalidationObservation: ExplanationScreenObservation?
    private var captureID: UUID?
    private var visibleInShare = false
    /// Words posted for the marks on screen. Empty when nothing is drawn, so a blank panel is not announced.
    private var announced = ""
    private(set) var spokenAnnouncement = ""
    /// While an accessibility probe is in progress, a full-screen panel must not be the element
    /// under the pointer, and a present queued by the run loop inside `orderOut` is dropped.
    private var hitTestDepth = 0
    private var hitTesting: Bool { hitTestDepth > 0 }
    /// Chat annotations sit at `.floating`. The pointing overlay must stay above open menus.
    var windowLevel: NSWindow.Level = .floating

    var isVisible: Bool { panels.values.contains(where: \.isVisible) }
    var displayIDs: Set<UInt32> { Set(panels.keys) }
    /// Own-process lifecycle fixtures inspect window policy without any capture or input.
    var ownedWindows: [NSWindow] { Array(panels.values) }

    isolated deinit {
        invalidationObservation?.cancel()
        for panel in panels.values { panel.orderOut(nil); panel.contentView = nil; panel.close() }
    }

    @discardableResult
    func present(scene: ExplanationScene, context: ExplanationScreenContext,
                 registry: ExplanationRegistry = .empty, reduceMotion: Bool = true, clockTime: Double = 0) -> Bool {
        context.recheckLease()
        guard let capture = context.annotationContext else { hide(); return false }
        return show(scene: scene, capture: capture, registry: registry, reduceMotion: reduceMotion, clockTime: clockTime) { [weak self] in
            context.observeInvalidation { _ in self?.hide() }
        }
    }

    /// Draws a scene on the display of a capture the app itself holds (the talk turn's screenshot), with no lease:
    /// the caller hides it when the screen or the frontmost app changes.
    @discardableResult
    func present(scene: ExplanationScene, capture: ExplanationCaptureContext, reduceMotion: Bool = true,
                 clockTime: Double = 0) -> Bool {
        show(scene: scene, capture: capture, registry: .empty, reduceMotion: reduceMotion, clockTime: clockTime) { nil }
    }

    /// Hides the drawing and ignores a present until the matching `endHitTestPassThrough`.
    /// Nestable: re-entrant hit tests keep pass-through active until the outermost test finishes.
    func beginHitTestPassThrough() {
        hitTestDepth += 1
        hide()
    }

    func endHitTestPassThrough() {
        hitTestDepth = max(0, hitTestDepth - 1)
    }

    private func show(scene: ExplanationScene, capture: ExplanationCaptureContext, registry: ExplanationRegistry,
                      reduceMotion: Bool, clockTime: Double, observe: () -> ExplanationScreenObservation?) -> Bool {
        guard !hitTesting else { return false }
        guard capture.isCurrent(captureID: scene.captureID),
              let mapping = Self.panelTransform(capture) else { hide(); return false }
        let display = capture.currentDisplay
        let size = CGSize(width: display.frame.width, height: display.frame.height)
        var layoutScene = scene
        layoutScene.objects = scene.objects.filter { $0.value.space == .capture && $0.value.captureID == capture.geometry.captureID }
        layoutScene.model = nil
        let decision = Self.clockDecision(scene: scene, clockTime: clockTime, reduceMotion: reduceMotion)
        guard !layoutScene.objects.isEmpty || decision.draws else { hide(); return false }
        let layout = ExplanationCanvasLayout(scene: layoutScene, size: size, registry: registry,
            captureContext: capture, viewportID: UUID(), reduceMotion: reduceMotion, captureTransform: mapping)
        guard layout.isValid else { hide(); return false }
        var spokenScene = layoutScene
        if decision.draws { spokenScene.model = scene.model }
        let spoken = LiveMarkAccessibility.announcement(scene: spokenScene, reduceMotion: reduceMotion)

        let frame = NSRect(x: display.frame.x, y: display.frame.y, width: size.width, height: size.height)
        if captureID == capture.geometry.captureID,
           let panel = panels[display.displayID], panel.frame == frame,
           let surfaceModel = surfaceModels[display.displayID] {
            surfaceModel.size = size
            surfaceModel.layout = layout
            surfaceModel.canvasSize = scene.canvasSize
            surfaceModel.clockDecision = decision
            surfaceModel.spoken = spoken
            if let host = panel.contentView { publish(spoken, on: host) }
            return true
        }
        hide()
        let panel = ExplanationDrawingPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false)
        ZeusWindowSharing.applyCurrent(to: panel)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.animationBehavior = .none
        panel.isReleasedWhenClosed = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.level = windowLevel
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.setAccessibilityElement(false)
        panel.setAccessibilityHidden(true)
        ZeusWindowSharing.apply(to: panel, visibleInShare: visibleInShare, surface: .zeusStandard)
        let surfaceModel = ExplanationOverlayModel(layout: layout, size: size, canvasSize: scene.canvasSize, clockDecision: decision, spoken: spoken)
        let host = NSHostingView(rootView: ExplanationOverlaySurface(model: surfaceModel))
        host.sizingOptions = []
        panel.contentView = host
        panel.setFrame(frame, display: false)
        panels[display.displayID] = panel
        surfaceModels[display.displayID] = surfaceModel
        captureID = capture.geometry.captureID
        invalidationObservation = observe()
        panel.orderFrontRegardless() // Nonactivating panel; never makeKey or activate another app.
        publish(spoken, on: host)
        return true
    }

    /// Names the drawn marks for VoiceOver. The panel stays click-through and is not the element
    /// under the pointer. The same words are not posted again until they change.
    private func publish(_ spoken: String, on host: NSView) {
        spokenAnnouncement = spoken
        host.setAccessibilityElement(!spoken.isEmpty)
        host.setAccessibilityLabel(spoken.isEmpty ? nil : spoken)
        guard spoken != announced else { return }
        announced = spoken
        guard !spoken.isEmpty else { return }
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [
            .announcement: spoken,
            .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])
    }

    func hide() {
        invalidationObservation?.cancel(); invalidationObservation = nil
        announced = ""
        spokenAnnouncement = ""
        // Drop the dictionary before AppKit can spin the run loop. A present during `orderOut`
        // then owns the new panel; clearing afterwards used to forget that panel on screen.
        let retiring = Array(panels.values)
        panels.removeAll()
        surfaceModels.removeAll()
        captureID = nil
        for panel in retiring { panel.orderOut(nil); panel.contentView = nil; panel.close() }
    }

    func applyScreenSharePolicy(visibleInShare: Bool) {
        self.visibleInShare = visibleInShare
        for panel in panels.values {
            ZeusWindowSharing.apply(to: panel, visibleInShare: visibleInShare, surface: .zeusStandard)
        }
    }

    /// The overlay clock is the playback sample the caller already applied to `scene`.
    /// This does not advance that clock. A renderer that cannot draw the admitted
    /// snapshot is asked again so the result is the flat projection of that same sample.
    private static func clockDecision(scene: ExplanationScene, clockTime: Double, reduceMotion: Bool) -> OverlayClock3DDecision {
        let clock = FixturePlaybackClock(presentationTime: clockTime.isFinite && clockTime >= 0 ? clockTime : -1)
        let host = OverlayClock3DNative.probe()
        let decision = OverlayClock3DPolicy.decide(scene: scene, clock: clock, host: host, reduceMotion: reduceMotion)
        if case .admit(let snapshot) = decision, !OverlayClock3DNative.canRender(snapshot) {
            return OverlayClock3DPolicy.decide(scene: scene, clock: clock, host: host.failing("renderer"), reduceMotion: reduceMotion)
        }
        return decision
    }

    /// Delivered-image pixels -> this panel's top-left logical points. Each axis keeps the
    /// actual crop/resize ratio; the Core geometry supplies the corresponding AppKit inverse.
    static func panelTransform(_ context: ExplanationCaptureContext) -> ExplanationCaptureDrawingTransform? {
        guard context.isCurrent(captureID: context.geometry.captureID) else { return nil }
        let g = context.geometry, frame = context.currentDisplay.frame
        let x = g.crop.x * frame.width / g.fullImageSize.width
        let y = g.crop.y * frame.height / g.fullImageSize.height
        let width = g.crop.width * frame.width / g.fullImageSize.width
        let height = g.crop.height * frame.height / g.fullImageSize.height
        return ExplanationCaptureDrawingTransform(context: context,
            affine: CGAffineTransform(a: width / g.imageSize.width, b: 0, c: 0,
                                      d: height / g.imageSize.height, tx: x, ty: y),
            clip: CGRect(x: x, y: y, width: width, height: height))
    }
}

private final class ExplanationDrawingPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    /// A full-screen drawing panel is not the control under the pointer.
    override func accessibilityHitTest(_ point: NSPoint) -> Any? { nil }
}
