import AppKit
import SwiftUI
import ZeusCore

/// One transparent panel per display. The veil is click-through, and the glass board
/// draws inside the usable area from `GlassWhiteboardHost`. The panel never becomes key,
/// never captures the screen, and never takes a click. Call `present` to show it.
/// Nothing here starts a capture or reads the microphone.
@MainActor
final class GlassWhiteboardOverlay {
    static let shared = GlassWhiteboardOverlay()

    private var panels: [String: GlassWhiteboardPanel] = [:]
    private var models: [String: GlassWhiteboardOverlayModel] = [:]
    private var visibleInShare = false
    private var reduceMotion = true
    private var reduceTransparency = false
    private var strokes: [GlassWhiteboardHost.Stroke] = []
    private var canvas = GlassWhiteboardHost.Size(width: 1, height: 1)
    private var caption = ""
    private var applying = false
    private var queued: (displays: [GlassWhiteboardHost.Display], motion: Bool, transparency: Bool)?

    private init() {}

    /// The panels, for a later own-process window check. Empty until `present`.
    var ownedWindows: [NSWindow] { Array(panels.values) }

    isolated deinit {
        let retiring = Array(panels.values)
        panels.removeAll()
        models.removeAll()
        for panel in retiring {
            panel.orderOut(nil)
            panel.contentView = nil
            panel.close()
        }
    }

    func applyScreenSharePolicy(visibleInShare: Bool) {
        self.visibleInShare = visibleInShare
        for panel in panels.values {
            ZeusWindowSharing.apply(to: panel, visibleInShare: visibleInShare, surface: .zeusStandard)
        }
    }

    /// Shows the veil and the glass board on the displays attached right now.
    @discardableResult
    func presentOnAttachedDisplays(reduceMotion: Bool, reduceTransparency: Bool) -> Bool {
        present(displays: Self.currentDisplays(), reduceMotion: reduceMotion, reduceTransparency: reduceTransparency)
    }

    /// Shows the veil and the glass board. An empty list hides every panel.
    /// A display the placer refuses is skipped. Returns whether any board is up.
    @discardableResult
    func present(displays: [GlassWhiteboardHost.Display], reduceMotion: Bool, reduceTransparency: Bool) -> Bool {
        queued = (displays, reduceMotion, reduceTransparency)
        guard !applying else { return !panels.isEmpty }
        applying = true
        defer { applying = false }
        var showing = false
        while let next = queued {
            queued = nil
            showing = apply(next.displays, reduceMotion: next.motion, reduceTransparency: next.transparency)
        }
        return showing
    }

    func hide() {
        present(displays: [], reduceMotion: reduceMotion, reduceTransparency: reduceTransparency)
    }

    /// Replaces the drawing on every visible board. Strokes use canvas points, top-left origin.
    func setDrawing(_ strokes: [GlassWhiteboardHost.Stroke], canvas: GlassWhiteboardHost.Size, caption: String = "") {
        self.strokes = GlassWhiteboardHost.admittedStrokes(strokes)
        if canvas.width > 0, canvas.height > 0, canvas.width.isFinite, canvas.height.isFinite {
            self.canvas = canvas
        }
        self.caption = caption
        let label = GlassWhiteboardHost.accessibilityLabel(caption: caption)
        for model in models.values {
            model.strokes = self.strokes
            model.canvas = self.canvas
            model.caption = GlassWhiteboardHost.clippedCaption(caption)
        }
        for panel in panels.values {
            panel.setAccessibilityLabel(label)
        }
    }

    static func currentDisplays() -> [GlassWhiteboardHost.Display] {
        NSScreen.screens.map { screen in
            GlassWhiteboardHost.Display(id: screenID(screen), frame: rect(screen.frame), chrome: chrome(for: screen))
        }
    }

    private func apply(_ displays: [GlassWhiteboardHost.Display], reduceMotion: Bool, reduceTransparency: Bool) -> Bool {
        self.reduceMotion = reduceMotion
        self.reduceTransparency = reduceTransparency
        let placed = GlassWhiteboardHost.place(displays: displays, reduceMotion: reduceMotion, reduceTransparency: reduceTransparency)
        var next: [String: GlassWhiteboardPanel] = [:]
        var nextModels: [String: GlassWhiteboardOverlayModel] = [:]
        for placement in placed {
            let model = models[placement.displayID] ?? GlassWhiteboardOverlayModel(
                placement: placement, strokes: strokes, canvas: canvas,
                caption: GlassWhiteboardHost.clippedCaption(caption))
            model.placement = placement
            model.strokes = strokes
            model.canvas = canvas
            model.caption = GlassWhiteboardHost.clippedCaption(caption)
            let panel = panels[placement.displayID] ?? makePanel(placement: placement, model: model)
            panel.setFrame(nsRect(placement.panelFrame), display: false)
            if let host = panel.contentView {
                host.frame = NSRect(origin: .zero, size: panel.frame.size)
            }
            panel.setAccessibilityLabel(GlassWhiteboardHost.accessibilityLabel(caption: caption))
            ZeusWindowSharing.apply(to: panel, visibleInShare: visibleInShare, surface: .zeusStandard)
            next[placement.displayID] = panel
            nextModels[placement.displayID] = model
        }
        let removed = panels.filter { next[$0.key] == nil }
        panels = next
        models = nextModels
        for panel in removed.values {
            panel.orderOut(nil)
            panel.contentView = nil
            panel.close()
        }
        for panel in next.values {
            panel.ignoresMouseEvents = GlassWhiteboardHost.panelIgnoresMouseEvents
            panel.orderFrontRegardless()
        }
        return !next.isEmpty
    }

    private func makePanel(placement: GlassWhiteboardHost.Placement, model: GlassWhiteboardOverlayModel) -> GlassWhiteboardPanel {
        let frame = nsRect(placement.panelFrame)
        let panel = GlassWhiteboardPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                                         backing: .buffered, defer: false)
        panel.isOpaque = GlassWhiteboardHost.isOpaque
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.animationBehavior = .none
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.ignoresMouseEvents = GlassWhiteboardHost.panelIgnoresMouseEvents
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.setAccessibilityElement(true)
        panel.setAccessibilityRole(.group)
        let host = NSHostingView(rootView: GlassWhiteboardSurface(model: model))
        host.sizingOptions = []
        host.frame = NSRect(origin: .zero, size: frame.size)
        host.autoresizingMask = [.width, .height]
        panel.contentView = host
        return panel
    }

    private static func screenID(_ screen: NSScreen) -> String {
        if let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
            return number.stringValue
        }
        let frame = screen.frame
        return "\(frame.origin.x),\(frame.origin.y),\(frame.width),\(frame.height)"
    }

    private static func chrome(for screen: NSScreen) -> GlassWhiteboardHost.Chrome {
        let full = screen.frame
        let visible = screen.visibleFrame
        func band(_ value: CGFloat) -> Double {
            let number = Double(value)
            return number > 0 && number.isFinite ? number : 0
        }
        return GlassWhiteboardHost.Chrome(
            top: band(full.maxY - visible.maxY),
            bottom: band(visible.minY - full.minY),
            leading: band(visible.minX - full.minX),
            trailing: band(full.maxX - visible.maxX))
    }

    private static func rect(_ rect: CGRect) -> GlassWhiteboardHost.Rect {
        GlassWhiteboardHost.Rect(x: Double(rect.origin.x), y: Double(rect.origin.y),
                                 width: Double(rect.width), height: Double(rect.height))
    }

    private func nsRect(_ rect: GlassWhiteboardHost.Rect) -> NSRect {
        NSRect(x: rect.x, y: rect.y, width: rect.width, height: rect.height)
    }
}

@MainActor @Observable
private final class GlassWhiteboardOverlayModel {
    var placement: GlassWhiteboardHost.Placement
    var strokes: [GlassWhiteboardHost.Stroke]
    var canvas: GlassWhiteboardHost.Size
    var caption: String

    init(placement: GlassWhiteboardHost.Placement, strokes: [GlassWhiteboardHost.Stroke],
         canvas: GlassWhiteboardHost.Size, caption: String) {
        self.placement = placement
        self.strokes = strokes
        self.canvas = canvas
        self.caption = caption
    }
}

private struct GlassWhiteboardSurface: View {
    let model: GlassWhiteboardOverlayModel
    @State private var appeared = false

    var body: some View {
        let placement = model.placement
        ZStack {
            veil(placement)
            RoundedRectangle(cornerRadius: placement.cornerRadius, style: .continuous)
                .fill(Glass.canvas.opacity(placement.glassOpacity))
                .overlay {
                    RoundedRectangle(cornerRadius: placement.cornerRadius, style: .continuous)
                        .strokeBorder(Color.white.opacity(placement.hairlineOpacity), lineWidth: 1)
                }
                .frame(width: placement.board.width, height: placement.board.height)
                .position(x: placement.board.midX, y: placement.board.midY)
            strokeLayer(placement)
        }
        .frame(width: placement.panelSize.width, height: placement.panelSize.height)
        .opacity(appeared || placement.fadeSeconds == 0 ? 1 : 0)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(GlassWhiteboardHost.accessibilityLabel(caption: model.caption))
        .onAppear { appeared = true }
        .animation(placement.fadeSeconds > 0 ? .easeOut(duration: placement.fadeSeconds) : nil, value: appeared)
    }

    @ViewBuilder
    private func veil(_ placement: GlassWhiteboardHost.Placement) -> some View {
        ZStack {
            if placement.frostRadius > 0 {
                GlassWhiteboardFrost()
            }
            Glass.canvas.opacity(placement.veilOpacity)
        }
        .frame(width: placement.panelSize.width, height: placement.panelSize.height)
        .allowsHitTesting(false)
    }

    private func strokeLayer(_ placement: GlassWhiteboardHost.Placement) -> some View {
        Canvas { context, _ in
            for stroke in model.strokes {
                var path = Path()
                var started = false
                for point in stroke.points {
                    guard let mapped = GlassWhiteboardHost.map(point, canvas: model.canvas, content: placement.content) else { continue }
                    let next = CGPoint(x: mapped.x, y: mapped.y)
                    if started {
                        path.addLine(to: next)
                    } else {
                        path.move(to: next)
                        started = true
                    }
                }
                guard started else { continue }
                context.stroke(path, with: .color(Glass.text), lineWidth: GlassWhiteboardHost.strokeWidth)
            }
        }
        .frame(width: placement.panelSize.width, height: placement.panelSize.height)
        .allowsHitTesting(false)
    }
}

/// System frost behind the window. The veil tint on top is `Glass.canvas`. This is not a measured blur.
private struct GlassWhiteboardFrost: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        view.appearance = NSAppearance(named: .vibrantDark)
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

private final class GlassWhiteboardPanel: NSPanel {
    override var canBecomeKey: Bool { GlassWhiteboardHost.canBecomeKey }
    override var canBecomeMain: Bool { GlassWhiteboardHost.canBecomeMain }
    /// The full display frame includes the menu bar. Clicks pass through, so the bar stays usable.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    override func accessibilityHitTest(_ point: NSPoint) -> Any? { nil }
}
