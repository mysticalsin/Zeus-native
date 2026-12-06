import AppKit
import SwiftUI
import ZeusCore

/// One clear panel over the main display. Empty glass passes clicks through.
/// A drawing tool starts a stroke only after the pointer travels.
@MainActor
@Observable
final class WhiteboardOverlay {
    static let shared = WhiteboardOverlay()

    var session = WhiteboardSession()
    private(set) var shown = false
    private var panel: NSPanel?
    private var monitors: [Any] = []
    private var down: BoardPoint?
    private var traveling = false
    private var draggingMark = false
    private var screenObserver: NSObjectProtocol?
    private var lastVisibleInShare = false

    var summary: String {
        let shapes = session.marks.filter { if case .shape = $0.body { return true }; return false }.count
        let arrows = session.marks.filter { if case .arrow = $0.body { return true }; return false }.count
        let ink = session.marks.filter { if case .ink = $0.body { return true }; return false }.count
        let notes = session.marks.filter { if case .sticky = $0.body { return true }; return false }.count
        return "\(shapes) shapes, \(arrows) arrows, \(ink) drawings, \(notes) stickies"
    }

    var patternTitle: String {
        switch session.ink.pattern {
        case .solid: "Solid"
        case .dashed: "Dash"
        case .dotted: "Dot"
        }
    }

    var selectedNote: (id: UUID, rect: BoardRect, text: String)? {
        guard let id = session.selectedID, let mark = session.marks.first(where: { $0.id == id }),
              case .sticky(let rect, let text) = mark.body else { return nil }
        return (id, rect, text)
    }

    func toggle() {
        if shown { hide() } else { show() }
    }

    func show() {
        session.reduceMotion = Motion.reduced
        let screen = NSScreen.main ?? NSScreen.screens.first
        guard let screen else { return }
        let next = panel ?? makePanel(frame: screen.frame)
        panel = next
        next.setFrame(screen.frame, display: true)
        installCanvas(on: next)
        next.ignoresMouseEvents = false
        next.orderFrontRegardless()
        shown = true
        installMonitors()
        observeScreens()
        ZeusWindowSharing.apply(to: next, visibleInShare: lastVisibleInShare, surface: .zeusStandard)
    }

    func hide() {
        shown = false
        traveling = false
        draggingMark = false
        down = nil
        panel?.orderOut(nil)
        removeMonitors()
    }

    func choose(_ tool: WhiteboardTool) {
        session.tool = tool
    }

    func cyclePattern() {
        switch session.ink.pattern {
        case .solid: session.ink.pattern = .dashed
        case .dashed: session.ink.pattern = .dotted
        case .dotted: session.ink.pattern = .solid
        }
    }

    func cycleInk() {
        let weight = session.ink.weight
        let pattern = session.ink.pattern
        let next: WhiteboardInk
        if session.ink == WhiteboardInk(hex: ZeusThemeTokens.zeusPurple, weight: weight, pattern: pattern) {
            next = WhiteboardInk.sky
        } else if session.ink.red == WhiteboardInk.sky.red {
            next = WhiteboardInk.leaf
        } else if session.ink.red == WhiteboardInk.leaf.red {
            next = WhiteboardInk.ember
        } else {
            next = WhiteboardInk.zeus
        }
        session.ink = WhiteboardInk(red: next.red, green: next.green, blue: next.blue, weight: weight, pattern: pattern)
    }

    func applyScreenSharePolicy(visibleInShare: Bool) {
        lastVisibleInShare = visibleInShare
        guard let panel else { return }
        ZeusWindowSharing.apply(to: panel, visibleInShare: visibleInShare, surface: .zeusStandard)
    }

    /// The tool chip, and the body of a selected note, take clicks. The note's top edge stays a drag handle.
    func acceptsPointer(at point: BoardPoint) -> Bool {
        if WhiteboardChrome.chip.contains(point) { return true }
        if let note = selectedNote, noteBody(note.rect).contains(point) { return true }
        return false
    }

    func noteBody(_ rect: BoardRect) -> BoardRect {
        BoardRect(x: rect.x + 6, y: rect.y + 22, width: max(rect.width - 12, 8), height: max(rect.height - 30, 8))
    }

    fileprivate func boardPoint(_ global: NSPoint) -> BoardPoint {
        guard let panel else { return BoardPoint(x: 0, y: 0) }
        return BoardPoint(x: global.x - panel.frame.minX, y: panel.frame.maxY - global.y)
    }

    fileprivate func take(_ event: NSEvent) {
        guard shown, let panel else { return }
        let point = boardPoint(NSEvent.mouseLocation)
        let target = WhiteboardGeometry.target(at: point, chip: WhiteboardChrome.chip, marks: session.marks, draft: session.draft)
        switch event.type {
        case .leftMouseDown:
            if acceptsPointer(at: point) { return }
            if case .mark = target, session.tool == .select {
                session.pointerDown(point)
                draggingMark = true
                return
            }
            guard session.tool.drawsOnGlass, case .glass = target else { return }
            down = point
            traveling = false
        case .leftMouseDragged:
            if draggingMark {
                session.pointerMove(point)
                return
            }
            guard let down else { return }
            if !traveling {
                let distance = WhiteboardGeometry.distance(down, point)
                guard WhiteboardGlassPolicy.strokeHasStarted(distance: distance) else { return }
                traveling = true
                session.reduceMotion = Motion.reduced
                session.pointerDown(down)
            }
            session.pointerMove(point)
        case .leftMouseUp:
            if draggingMark {
                session.pointerUp(point)
                draggingMark = false
                focusIfNeeded(panel)
                return
            }
            if traveling {
                session.pointerUp(point)
                focusIfNeeded(panel)
            } else if let down, session.tool == .sticky,
                      WhiteboardGeometry.distance(down, point) < WhiteboardGlassPolicy.travel {
                session.placeSticky(at: down)
                focusIfNeeded(panel)
            }
            traveling = false
            down = nil
        default:
            break
        }
    }

    private func focusIfNeeded(_ panel: NSPanel) {
        guard selectedNote != nil else { return }
        panel.makeKeyAndOrderFront(nil)
    }

    private func makePanel(frame: CGRect) -> NSPanel {
        let panel = WhiteboardPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.animationBehavior = .none
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isMovable = false
        panel.title = "Whiteboard"
        panel.setAccessibilityTitle("Whiteboard")
        let view = WhiteboardCaptureView(frame: CGRect(origin: .zero, size: frame.size))
        view.owner = self
        panel.contentView = view
        return panel
    }

    private func installCanvas(on panel: NSPanel) {
        guard let view = panel.contentView else { return }
        view.frame = CGRect(origin: .zero, size: panel.frame.size)
        let canvas = WhiteboardCanvas(model: self)
        if let host = view.subviews.compactMap({ $0 as? NSHostingView<WhiteboardCanvas> }).first {
            host.frame = view.bounds
            host.rootView = canvas
        } else {
            let host = NSHostingView(rootView: canvas)
            host.frame = view.bounds
            host.autoresizingMask = [.width, .height]
            view.addSubview(host)
        }
    }

    private func installMonitors() {
        removeMonitors()
        let kinds: NSEvent.EventTypeMask = [.leftMouseDown, .leftMouseDragged, .leftMouseUp]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: kinds, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.take(event) }
        }) {
            monitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: kinds, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.take(event) }
            return event
        }) {
            monitors.append(local)
        }
    }

    private func removeMonitors() {
        for monitor in monitors {
            NSEvent.removeMonitor(monitor)
        }
        monitors.removeAll()
    }

    private func observeScreens() {
        guard screenObserver == nil else { return }
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.shown else { return }
                self.show()
            }
        }
    }
}

private final class WhiteboardPanel: NSPanel {
    override var canBecomeKey: Bool {
        MainActor.assumeIsolated { WhiteboardOverlay.shared.selectedNote != nil }
    }
    override var canBecomeMain: Bool { false }
}

private final class WhiteboardCaptureView: NSView {
    weak var owner: WhiteboardOverlay?

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        guard bounds.contains(local), let owner else { return nil }
        // AppKit's origin is the bottom left. The board's origin is the top left.
        let board = BoardPoint(x: local.x, y: bounds.height - local.y)
        guard owner.acceptsPointer(at: board) else { return nil }
        guard let host = subviews.first else { return self }
        let hostPoint = convert(local, to: host)
        return host.hitTest(hostPoint) ?? host
    }
}
