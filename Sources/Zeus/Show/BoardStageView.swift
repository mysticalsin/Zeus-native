import AppKit
import QuartzCore
import SwiftUI
import ZeusCore

/// What has to be painted again for the next frame.
enum BoardDirtyRegion {
    /// The sheet rectangles (in sheet points) a beat moves; nil means the whole sheet.
    static func rects(_ drawing: BoardDrawing, at time: BoardTime) -> [BoardRect]? {
        // While earlier beats dim, and on the first beat, everything changes.
        if time.beat == 0 || time.seconds < 0.3 { return nil }
        let pad = 40.0
        func grown(_ rect: BoardRect) -> BoardRect {
            BoardRect(x: rect.minX - pad, y: rect.minY - pad, width: rect.width + 2 * pad, height: rect.height + 2 * pad)
        }
        var found = drawing.inks.filter { $0.cue.beat == time.beat }.map { grown($0.frame) }
        found += drawing.texts.filter { $0.cue.beat == time.beat }.map { grown($0.frame) }
        found += drawing.arrows.filter { $0.cue.beat == time.beat }.map { arrow in
            grown(BoardRect(x: min(arrow.from.x, arrow.to.x), y: min(arrow.from.y, arrow.to.y),
                            width: abs(arrow.to.x - arrow.from.x), height: abs(arrow.to.y - arrow.from.y)))
        }
        return found
    }
}

/// The live sheet. It redraws from a display link only while something moves: every frame while strokes
/// are drawn, slowly while a finished beat still has motion, not at all when the sheet is still. Painting
/// is clipped to what the current beat touches, so finished ink is not drawn again.
final class BoardStageNSView: NSView {
    struct Frame: Equatable {
        var drawing: BoardDrawing?
        var time: BoardTime
        var language: String
        var reduceMotion: Bool
        var paused: Bool
        var drafting: Bool
        var waiting: Bool
    }

    static let ambientFrames: Float = 15

    var source: (() -> (Frame, ShowMotion))?
    private var link: CADisplayLink?
    private var shown: Frame?

    /// Screen points per sheet point.
    static func viewScale(width: CGFloat, sheetWidth: Double) -> Double {
        sheetWidth > 0 && width > 0 ? Double(width) / sheetWidth : 1
    }

    /// How a frame is painted at that scale. The renderer's `viewScale` option, which holds the text floor,
    /// is set here and nowhere else.
    static func renderOptions(for frame: Frame, viewScale: Double) -> BoardRenderOptions {
        let nib: BoardRenderOptions.Nib = frame.reduceMotion ? .hidden
            : frame.drafting ? .tapping(seconds: frame.time.seconds) : frame.waiting ? .resting : .whileDrawing
        var options = BoardRenderOptions(language: frame.language, reduceMotion: frame.reduceMotion, nib: nib,
                                         paused: frame.paused)
        options.viewScale = viewScale
        return options
    }

    override var isFlipped: Bool { true }
    var isAnimating: Bool { link != nil }

    /// Takes the director's latest word. Starts or stops the display link to match.
    func update(_ frame: Frame, motion: ShowMotion) {
        if frame != shown {
            let before = shown
            shown = frame
            invalidate(frame, after: before)
        }
        setMotion(window == nil ? .still : motion)
    }

    func stop() { setMotion(.still) }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { stop() }
        needsDisplay = true
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    private func setMotion(_ motion: ShowMotion) {
        guard motion != .still else {
            link?.invalidate()
            link = nil
            return
        }
        if link == nil {
            let made = displayLink(target: self, selector: #selector(step))
            made.add(to: .main, forMode: .common)
            link = made
        }
        let rate = motion == .ambient ? CAFrameRateRange(minimum: Self.ambientFrames, maximum: Self.ambientFrames,
                                                         preferred: Self.ambientFrames) : CAFrameRateRange.default
        link?.preferredFrameRateRange = rate
    }

    @objc private func step() {
        guard let source else { return stop() }
        let (frame, motion) = source()
        update(frame, motion: motion)
    }

    private func invalidate(_ frame: Frame, after before: Frame?) {
        guard let before, before.drawing == frame.drawing, before.time.beat == frame.time.beat,
              before.paused == frame.paused, before.reduceMotion == frame.reduceMotion,
              let drawing = frame.drawing, let rects = BoardDirtyRegion.rects(drawing, at: frame.time) else {
            needsDisplay = true
            return
        }
        let scale = bounds.width / CGFloat(max(1, drawing.size.width))
        for rect in rects {
            setNeedsDisplay(NSRect(x: rect.minX * scale, y: rect.minY * scale,
                                   width: rect.width * scale, height: rect.height * scale))
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let frame = shown, let drawing = frame.drawing,
              let context = NSGraphicsContext.current?.cgContext, drawing.size.width > 0 else { return }
        let viewScale = Self.viewScale(width: bounds.width, sheetWidth: drawing.size.width)
        let scale = CGFloat(viewScale)
        let night = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        context.scaleBy(x: scale, y: scale)
        BoardRenderer.draw(drawing, at: frame.time, theme: night ? .night : .day, in: context,
                           options: Self.renderOptions(for: frame, viewScale: viewScale))
    }
}

struct BoardStageView: NSViewRepresentable {
    let director: ShowDirector

    @MainActor
    static func frame(of director: ShowDirector) -> BoardStageNSView.Frame {
        let drafting = director.phase == .drafting
        return BoardStageNSView.Frame(drawing: director.drawing, time: director.boardTime,
                                      language: director.language, reduceMotion: director.reduceMotion,
                                      paused: director.phase == .paused, drafting: drafting,
                                      waiting: director.phase == .waiting)
    }

    func makeNSView(context: Context) -> BoardStageNSView {
        let view = BoardStageNSView()
        view.source = { [weak director] in
            guard let director else {
                return (BoardStageNSView.Frame(drawing: nil, time: BoardTime(beat: 0, seconds: 0), language: "en",
                                               reduceMotion: false, paused: false, drafting: false, waiting: false), .still)
            }
            director.tick()
            return (Self.frame(of: director), director.motion)
        }
        view.setAccessibilityElement(true)
        view.setAccessibilityRole(.group)
        return view
    }

    func updateNSView(_ view: BoardStageNSView, context: Context) {
        // Reading these makes SwiftUI call again when the show changes.
        let frame = Self.frame(of: director)
        view.setAccessibilityLabel(director.spokenSheet)
        view.update(frame, motion: director.motion)
    }

    static func dismantleNSView(_ view: BoardStageNSView, coordinator: ()) {
        view.stop()
        view.source = nil
    }
}
