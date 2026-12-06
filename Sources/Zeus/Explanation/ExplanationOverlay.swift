import AppKit
import SwiftUI
import ZeusCore

@MainActor @Observable
private final class ExplanationOverlayModel {
    var layout: ExplanationCanvasLayout
    var size: CGSize
    init(layout: ExplanationCanvasLayout, size: CGSize) {
        self.layout = layout
        self.size = size
    }
}

private struct ExplanationOverlaySurface: View {
    let model: ExplanationOverlayModel
    var body: some View {
        ExplanationCanvasArtwork(layout: model.layout)
            .frame(width: model.size.width, height: model.size.height)
            .clipped()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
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
    /// While an accessibility probe is in progress, a full-screen panel must not be the element
    /// under the pointer, and a present queued by the run loop inside `orderOut` is dropped.
    private var hitTestDepth = 0
    private var hitTesting: Bool { hitTestDepth > 0 }
    /// Chat annotations sit at `.floating`. The pointing overlay must stay above open menus.
    var windowLevel: NSWindow.Level = .floating
    /// What this process can host. Callers set it; the default is the flat drawing.
    var worldAvailability = OverlayWorldAvailability(sceneKit: false, realityKit: false)
    /// The last overlay-clock sample. Panels are separate: hiding them clears this too.
    private(set) var worldFrame: OverlayWorldFrame?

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
                 registry: ExplanationRegistry = .empty, reduceMotion: Bool = true,
                 presentationTime: Double = 0, worldReduceMotion: Bool? = nil) -> Bool {
        context.recheckLease()
        let shown: Bool
        if let capture = context.annotationContext {
            shown = show(scene: scene, capture: capture, registry: registry, reduceMotion: reduceMotion) { [weak self] in
                context.observeInvalidation { _ in self?.hide() }
            }
        } else {
            hide(); shown = false
        }
        remember(scene, presentationTime: presentationTime, reduceMotion: worldReduceMotion ?? reduceMotion)
        return shown
    }

    /// Draws a scene on the display of a capture the app itself holds (the talk turn's screenshot), with no lease:
    /// the caller hides it when the screen or the frontmost app changes.
    @discardableResult
    func present(scene: ExplanationScene, capture: ExplanationCaptureContext, reduceMotion: Bool = true,
                 presentationTime: Double = 0, worldReduceMotion: Bool? = nil) -> Bool {
        let shown = show(scene: scene, capture: capture, registry: .empty, reduceMotion: reduceMotion) { nil }
        remember(scene, presentationTime: presentationTime, reduceMotion: worldReduceMotion ?? reduceMotion)
        return shown
    }

    /// Records the clock sample without opening or closing a panel. Used when the turn has 3D and no capture.
    func recordClock(scene: ExplanationScene, presentationTime: Double, reduceMotion: Bool) {
        remember(scene, presentationTime: presentationTime, reduceMotion: reduceMotion)
    }

    private func remember(_ scene: ExplanationScene, presentationTime: Double, reduceMotion: Bool) {
        worldFrame = OverlayWorldClock.sample(scene, presentationTime: presentationTime, reduceMotion: reduceMotion,
                                              availability: worldAvailability)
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
                      reduceMotion: Bool, observe: () -> ExplanationScreenObservation?) -> Bool {
        guard !hitTesting else { return false }
        guard capture.isCurrent(captureID: scene.captureID),
              let mapping = Self.panelTransform(capture) else { hide(); return false }
        let display = capture.currentDisplay
        let size = CGSize(width: display.frame.width, height: display.frame.height)
        var passiveScene = scene
        passiveScene.objects = scene.objects.filter { $0.value.space == .capture && $0.value.captureID == capture.geometry.captureID }
        guard !passiveScene.objects.isEmpty else { hide(); return false }
        let layout = ExplanationCanvasLayout(scene: passiveScene, size: size, registry: registry,
            captureContext: capture, viewportID: UUID(), reduceMotion: reduceMotion, captureTransform: mapping)
        guard layout.isValid else { hide(); return false }

        let frame = NSRect(x: display.frame.x, y: display.frame.y, width: size.width, height: size.height)
        if captureID == capture.geometry.captureID,
           let panel = panels[display.displayID], panel.frame == frame,
           let surfaceModel = surfaceModels[display.displayID] {
            surfaceModel.size = size
            surfaceModel.layout = layout
            return true
        }
        hide()
        let panel = ExplanationDrawingPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false)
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
        let surfaceModel = ExplanationOverlayModel(layout: layout, size: size)
        let host = NSHostingView(rootView: ExplanationOverlaySurface(model: surfaceModel))
        host.sizingOptions = []
        panel.contentView = host
        panel.setFrame(frame, display: false)
        panels[display.displayID] = panel
        surfaceModels[display.displayID] = surfaceModel
        captureID = capture.geometry.captureID
        invalidationObservation = observe()
        panel.orderFrontRegardless() // Nonactivating panel; never makeKey or activate another app.
        return true
    }

    func hide() {
        invalidationObservation?.cancel(); invalidationObservation = nil
        // Drop the dictionary before AppKit can spin the run loop. A present during `orderOut`
        // then owns the new panel; clearing afterwards used to forget that panel on screen.
        let retiring = Array(panels.values)
        panels.removeAll()
        surfaceModels.removeAll()
        captureID = nil
        worldFrame = nil
        for panel in retiring { panel.orderOut(nil); panel.contentView = nil; panel.close() }
    }

    func applyScreenSharePolicy(visibleInShare: Bool) {
        self.visibleInShare = visibleInShare
        for panel in panels.values {
            ZeusWindowSharing.apply(to: panel, visibleInShare: visibleInShare, surface: .zeusStandard)
        }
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
