import AppKit
import ZeusCore

/// The clear glass that hosts explain-draw marks.
/// Opacity is assigned. This panel does not override `NSWindow.isOpaque`.
/// The glass ignores the pointer. The close control is a separate 28 point panel.
@MainActor
final class ClearGlassPanel: NSObject, ClearGlassPresenting {
    static let shared = ClearGlassPanel()
    var onOwnerClose: (@MainActor () -> Void)?

    private var glass: ClearGlassWindow?
    private var closer: CloseGlassWindow?
    private var canvas: ClearGlassCanvas?

    func show(_ board: ClearGlassBoard) {
        guard let frame = Self.appKitFrame(board) else { hide(); return }
        let shown = board.presentedMarks()
        guard !shown.isEmpty else { hide(); return }
        if glass == nil || closer == nil {
            install(frame: frame)
        }
        glass?.setFrame(frame, display: true)
        glass?.isOpaque = false
        glass?.backgroundColor = .clear
        closer?.isOpaque = false
        canvas?.frame = NSRect(origin: .zero, size: frame.size)
        canvas?.ink = shown.map { mark in
            ClearGlassCanvas.Ink(kind: mark.kind,
                                 points: mark.points.map { CGPoint(x: $0.x - board.slab.x, y: $0.y - board.slab.y) },
                                 radius: CGFloat(mark.radius),
                                 box: CGSize(width: mark.boxWidth, height: mark.boxHeight),
                                 text: mark.text)
        }
        canvas?.needsDisplay = true
        let closeFrame = NSRect(x: frame.maxX - 36, y: frame.maxY - 36, width: 28, height: 28)
        closer?.setFrame(closeFrame, display: true)
        if let glass {
            ZeusWindowSharing.apply(to: glass, visibleInShare: false, surface: .zeusStandard)
            glass.orderFrontRegardless()
        }
        if let closer {
            ZeusWindowSharing.apply(to: closer, visibleInShare: false, surface: .zeusStandard)
            closer.orderFrontRegardless()
        }
    }

    func hide() {
        retire(glass)
        retire(closer)
        glass = nil
        closer = nil
        canvas = nil
    }

    private func retire(_ panel: NSPanel?) {
        panel?.orderOut(nil)
        panel?.contentView = nil
        panel?.close()
    }

    @objc private func closeFromButton() {
        hide()
        onOwnerClose?()
    }

    private func install(frame: NSRect) {
        let panel = ClearGlassWindow(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                                     backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        let view = ClearGlassCanvas(frame: NSRect(origin: .zero, size: frame.size))
        panel.contentView = view
        glass = panel
        canvas = view

        let closeFrame = NSRect(x: frame.maxX - 36, y: frame.maxY - 36, width: 28, height: 28)
        let closePanel = CloseGlassWindow(contentRect: closeFrame, styleMask: [.borderless, .nonactivatingPanel],
                                          backing: .buffered, defer: false)
        closePanel.isOpaque = false
        closePanel.backgroundColor = .clear
        closePanel.hasShadow = false
        closePanel.ignoresMouseEvents = false
        closePanel.hidesOnDeactivate = false
        closePanel.level = .floating
        closePanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        closePanel.isReleasedWhenClosed = false
        let button = NSButton(frame: NSRect(x: 0, y: 0, width: 28, height: 28))
        button.bezelStyle = .circular
        button.title = ""
        button.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: "Close whiteboard")
        button.imagePosition = .imageOnly
        button.setAccessibilityLabel("Close whiteboard")
        button.target = self
        button.action = #selector(closeFromButton)
        closePanel.contentView = button
        closer = closePanel
    }

    private static func appKitFrame(_ board: ClearGlassBoard) -> NSRect? {
        guard board.slab.width > 0, board.display.height > 0 else { return nil }
        let x = board.display.minX + board.slab.x
        let y = board.display.minY + board.display.height - board.slab.y - board.slab.height
        return NSRect(x: x, y: y, width: board.slab.width, height: board.slab.height)
    }
}

private final class ClearGlassWindow: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func accessibilityHitTest(_ point: NSPoint) -> Any? { nil }
}

private final class CloseGlassWindow: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class ClearGlassCanvas: NSView {
    struct Ink {
        var kind: ClearGlassMark.Kind
        var points: [CGPoint]
        var radius: CGFloat
        var box: CGSize
        var text: String
    }

    var ink: [Ink] = []
    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        let color = NSColor(calibratedRed: 0.18, green: 0.45, blue: 0.85, alpha: 0.92)
        for mark in ink {
            switch mark.kind {
            case .ring:
                guard let center = mark.points.first, mark.radius > 0 else { continue }
                let oval = NSBezierPath(ovalIn: NSRect(x: center.x - mark.radius, y: center.y - mark.radius,
                                                       width: mark.radius * 2, height: mark.radius * 2))
                color.setStroke()
                oval.lineWidth = 2
                oval.stroke()
            case .arrow:
                guard mark.points.count == 2 else { continue }
                let path = NSBezierPath()
                path.move(to: mark.points[0])
                path.line(to: mark.points[1])
                color.setStroke()
                path.lineWidth = 2
                path.lineCapStyle = .round
                path.stroke()
            case .ink:
                guard mark.points.count >= 2 else { continue }
                let path = NSBezierPath()
                path.move(to: mark.points[0])
                for point in mark.points.dropFirst() { path.line(to: point) }
                color.setStroke()
                path.lineWidth = 2.5
                path.lineCapStyle = .round
                path.lineJoinStyle = .round
                path.stroke()
            case .card:
                guard let origin = mark.points.first else { continue }
                let rect = NSRect(origin: origin, size: mark.box)
                let card = NSBezierPath(roundedRect: rect, xRadius: 8, yRadius: 8)
                NSColor(calibratedWhite: 1, alpha: 0.18).setFill()
                card.fill()
                color.setStroke()
                card.lineWidth = 1
                card.stroke()
                let label = NSString(string: mark.text)
                label.draw(in: rect.insetBy(dx: 8, dy: 8), withAttributes: [
                    .font: NSFont.systemFont(ofSize: 13),
                    .foregroundColor: NSColor.labelColor,
                ])
            }
        }
    }
}
