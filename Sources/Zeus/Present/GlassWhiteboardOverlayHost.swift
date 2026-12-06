import AppKit
import SwiftUI
import ZeusCore

/// A see-through glass whiteboard on one display.
///
/// The slab ignores the pointer. A separate close control is the only hit target, so the
/// app underneath keeps its clicks and its focus. The panel never becomes key or main,
/// never captures the screen, and never asks for a permission. Reduce Transparency replaces
/// the blur with the solid window colour. Reduce Motion shows the board at full opacity
/// with no fade. This is an own-process window. It is not a measured Mac display proof.
@MainActor
final class GlassWhiteboardOverlayHost {
    private let display: @MainActor () -> GlassWhiteboardDisplay
    private let appearance: @MainActor () -> WindowGlassPalette.Resolved
    private let reduceTransparency: @MainActor () -> Bool
    private let reduceMotion: @MainActor () -> Bool
    private var session = GlassWhiteboardSession()
    private var board: GlassWhiteboardPanel?
    private var dismissPanel: GlassWhiteboardPanel?
    private var visibleInShare = false
    private(set) var playedFade = false
    private(set) var lastFrame: GlassWhiteboardFrame?

    var isVisible: Bool { board?.isVisible == true }
    var ownedWindows: [NSWindow] { [board, dismissPanel].compactMap { $0 } }
    var showsBlur: Bool { board?.contentView is NSVisualEffectView }

    init(display: @escaping @MainActor () -> GlassWhiteboardDisplay = GlassWhiteboardOverlayHost.currentDisplay,
         appearance: @escaping @MainActor () -> WindowGlassPalette.Resolved = { .dark },
         reduceTransparency: @escaping @MainActor () -> Bool = { false },
         reduceMotion: @escaping @MainActor () -> Bool = { false }) {
        self.display = display
        self.appearance = appearance
        self.reduceTransparency = reduceTransparency
        self.reduceMotion = reduceMotion
    }

    isolated deinit { closeWindows() }

    static func currentDisplay() -> GlassWhiteboardDisplay {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else {
            return GlassWhiteboardDisplay(
                frame: .init(x: 0, y: 0, width: 1440, height: 900),
                menuBarHeight: 24,
                dock: .bottom(height: 80))
        }
        return GlassWhiteboardHost.reading(frame: Self.rect(screen.frame), visible: Self.rect(screen.visibleFrame))
    }

    func begin(_ token: UUID) {
        session.begin(token)
        playedFade = false
        closeWindows()
    }

    func end() {
        session.end()
        playedFade = false
        closeWindows()
    }

    func dismiss() {
        session.dismiss()
        playedFade = false
        closeWindows()
    }

    @discardableResult
    func show(token: UUID, draw: TalkDraw, revealed: Set<Int>) -> Bool {
        let update = session.show(
            token: token, draw: draw, revealed: revealed, display: display(),
            appearance: appearance(), reduceTransparency: reduceTransparency(),
            reduceMotion: reduceMotion(), visibleInShare: visibleInShare)
        switch update {
        case .ignored:
            return false
        case .hidden:
            lastFrame = nil
            playedFade = false
            closeWindows()
            return true
        case .shown(let frame):
            present(frame)
            return true
        }
    }

    func applyScreenSharePolicy(visibleInShare: Bool) {
        self.visibleInShare = visibleInShare
        for window in ownedWindows {
            ZeusWindowSharing.apply(to: window, visibleInShare: visibleInShare, surface: .zeusStandard)
        }
    }

    private func present(_ frame: GlassWhiteboardFrame) {
        let firstShow = board == nil
        let panel = board ?? makeBoard()
        panel.setFrame(nsRect(frame.chrome.frame), display: true)
        panel.ignoresMouseEvents = frame.chrome.ignoresMouseEvents
        panel.isOpaque = frame.chrome.material.isSolid
        panel.backgroundColor = frame.chrome.material.isSolid ? nsColor(solidFill(frame)) : .clear
        panel.level = .floating
        panel.contentView = contentView(for: frame, in: panel.frame.size)
        panel.setAccessibilityLabel("Glass whiteboard")
        panel.setAccessibilityValue(frame.summary)
        let close = dismissPanel ?? makeDismiss()
        close.setFrame(nsRect(frame.chrome.dismiss), display: true)
        close.ignoresMouseEvents = frame.chrome.dismissIgnoresMouseEvents
        close.level = .floating
        ZeusWindowSharing.apply(to: panel, visibleInShare: visibleInShare, surface: .zeusStandard)
        ZeusWindowSharing.apply(to: close, visibleInShare: visibleInShare, surface: .zeusStandard)
        lastFrame = frame
        let fade = firstShow && frame.chrome.fadeMilliseconds > 0
        playedFade = fade
        if fade {
            panel.alphaValue = 0
            close.alphaValue = 0
        }
        panel.orderFrontRegardless()
        close.orderFrontRegardless()
        if fade {
            let seconds = Double(frame.chrome.fadeMilliseconds) / 1000
            NSAnimationContext.runAnimationGroup({
                $0.duration = seconds
                panel.animator().alphaValue = 1
                close.animator().alphaValue = 1
            }, completionHandler: nil)
        } else {
            panel.alphaValue = 1
            close.alphaValue = 1
        }
    }

    private func contentView(for frame: GlassWhiteboardFrame, in size: CGSize) -> NSView {
        let host = NSHostingView(rootView: GlassWhiteboardSurface(frame: frame))
        host.sizingOptions = []
        host.frame = NSRect(origin: .zero, size: size)
        host.autoresizingMask = [.width, .height]
        guard case .glass = frame.chrome.material else { return host }
        let effect = NSVisualEffectView(frame: host.frame)
        effect.material = .hudWindow
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerRadius = CGFloat(frame.chrome.cornerRadius)
        effect.layer?.masksToBounds = true
        effect.addSubview(host)
        return effect
    }

    private func makeBoard() -> GlassWhiteboardPanel {
        let panel = makePanel(NSRect(x: 0, y: 0, width: 720, height: 480))
        panel.hasShadow = false
        board = panel
        return panel
    }

    private func makeDismiss() -> GlassWhiteboardPanel {
        let panel = makePanel(NSRect(x: 0, y: 0, width: 28, height: 28))
        panel.hasShadow = false
        let button = GlassWhiteboardCloseButton(frame: NSRect(x: 0, y: 0, width: 28, height: 28))
        button.isBordered = false
        button.imagePosition = .imageOnly
        let symbol = NSImage.SymbolConfiguration(pointSize: 16, weight: .regular)
        button.image = NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: "Close glass whiteboard")?
            .withSymbolConfiguration(symbol)
        button.contentTintColor = .secondaryLabelColor
        button.toolTip = "Close"
        button.setAccessibilityLabel("Close glass whiteboard")
        button.target = button
        button.action = #selector(GlassWhiteboardCloseButton.pressed)
        button.onPress = { [weak self] in self?.dismiss() }
        panel.contentView = button
        dismissPanel = panel
        return panel
    }

    private func makePanel(_ rect: NSRect) -> GlassWhiteboardPanel {
        let panel = GlassWhiteboardPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel],
                                         backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.animationBehavior = .none
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        return panel
    }

    private func closeWindows() {
        lastFrame = nil
        let retiring = [board, dismissPanel].compactMap { $0 }
        board = nil
        dismissPanel = nil
        for panel in retiring {
            panel.orderOut(nil)
            panel.contentView = nil
            panel.close()
        }
    }

    private func solidFill(_ frame: GlassWhiteboardFrame) -> GlassWhiteboardColor {
        if case .solid(let fill, _, _) = frame.chrome.material { return fill }
        return GlassWhiteboardColor(red: 0, green: 0, blue: 0, alpha: 1)
    }

    private func nsColor(_ color: GlassWhiteboardColor) -> NSColor {
        NSColor(srgbRed: CGFloat(color.red) / 255, green: CGFloat(color.green) / 255,
                blue: CGFloat(color.blue) / 255, alpha: CGFloat(color.alpha))
    }

    private func nsRect(_ rect: GlassWhiteboardRect) -> NSRect {
        NSRect(x: rect.x, y: rect.y, width: rect.width, height: rect.height)
    }

    private static func rect(_ rect: CGRect) -> GlassWhiteboardRect {
        .init(x: Double(rect.origin.x), y: Double(rect.origin.y), width: Double(rect.size.width), height: Double(rect.size.height))
    }
}

private final class GlassWhiteboardPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class GlassWhiteboardCloseButton: NSButton {
    var onPress: (@MainActor () -> Void)?
    override var acceptsFirstResponder: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    @objc fileprivate func pressed() { onPress?() }
}

private struct GlassWhiteboardSurface: View {
    var frame: GlassWhiteboardFrame

    var body: some View {
        Canvas { context, _ in
            let ink = color(frame.chrome.ink)
            let halo = color(frame.chrome.halo)
            for mark in frame.marks {
                switch mark.kind {
                case .ring(let center, let radius):
                    let rect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
                    context.stroke(Path(ellipseIn: rect), with: .color(halo), lineWidth: 5)
                    context.stroke(Path(ellipseIn: rect), with: .color(ink), lineWidth: 2)
                case .arrow(let from, let to):
                    var line = Path()
                    line.move(to: CGPoint(x: from.x, y: from.y))
                    line.addLine(to: CGPoint(x: to.x, y: to.y))
                    context.stroke(line, with: .color(halo), lineWidth: 5)
                    context.stroke(line, with: .color(ink), lineWidth: 2)
                    context.fill(head(from: from, to: to), with: .color(ink))
                case .ink(let points):
                    guard let first = points.first else { continue }
                    var path = Path()
                    path.move(to: CGPoint(x: first.x, y: first.y))
                    for point in points.dropFirst() { path.addLine(to: CGPoint(x: point.x, y: point.y)) }
                    context.stroke(path, with: .color(halo), lineWidth: 6)
                    context.stroke(path, with: .color(ink), lineWidth: 2.5)
                case .card(let origin, let text):
                    let rect = CGRect(x: origin.x, y: origin.y, width: 168, height: 44)
                    context.fill(Path(roundedRect: rect, cornerRadius: 12), with: .color(color(cardFill)))
                    let line = Text(text).font(.system(size: 13, weight: .semibold)).foregroundStyle(ink)
                    context.draw(line, at: CGPoint(x: rect.midX, y: rect.midY))
                }
            }
        }
        .background { slab }
        .clipShape(RoundedRectangle(cornerRadius: frame.chrome.cornerRadius, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Glass whiteboard")
        .accessibilityValue(frame.summary)
    }

    @ViewBuilder private var slab: some View {
        switch frame.chrome.material {
        case .glass(let tint, let stroke):
            RoundedRectangle(cornerRadius: frame.chrome.cornerRadius, style: .continuous)
                .fill(color(tint))
                .overlay {
                    RoundedRectangle(cornerRadius: frame.chrome.cornerRadius, style: .continuous)
                        .stroke(color(stroke), lineWidth: 1)
                }
        case .solid(let fill, _, let stroke):
            RoundedRectangle(cornerRadius: frame.chrome.cornerRadius, style: .continuous)
                .fill(color(fill))
                .overlay {
                    RoundedRectangle(cornerRadius: frame.chrome.cornerRadius, style: .continuous)
                        .stroke(color(stroke), lineWidth: 1)
                }
        }
    }

    private var cardFill: GlassWhiteboardColor {
        if case .solid(let fill, _, _) = frame.chrome.material {
            let dark = Int(fill.red) + Int(fill.green) + Int(fill.blue) < 384
            return dark
                ? GlassWhiteboardColor(red: 255, green: 255, blue: 255, alpha: 0.08)
                : GlassWhiteboardColor(red: 0, green: 0, blue: 0, alpha: 0.06)
        }
        return GlassWhiteboardColor(red: 20, green: 22, blue: 27, alpha: 0.72)
    }

    private func color(_ value: GlassWhiteboardColor) -> Color {
        Color(.sRGB, red: Double(value.red) / 255, green: Double(value.green) / 255,
              blue: Double(value.blue) / 255, opacity: value.alpha)
    }

    private func head(from: TalkDraw.Point, to: TalkDraw.Point) -> Path {
        let dx = to.x - from.x
        let dy = to.y - from.y
        let length = max(1, (dx * dx + dy * dy).squareRoot())
        let ux = dx / length
        let uy = dy / length
        let tip = CGPoint(x: to.x, y: to.y)
        let base = CGPoint(x: to.x - ux * 12, y: to.y - uy * 12)
        var path = Path()
        path.move(to: tip)
        path.addLine(to: CGPoint(x: base.x - uy * 6, y: base.y + ux * 6))
        path.addLine(to: CGPoint(x: base.x + uy * 6, y: base.y - ux * 6))
        path.closeSubpath()
        return path
    }
}
