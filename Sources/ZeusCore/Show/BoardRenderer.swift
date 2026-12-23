import Foundation
#if canImport(CoreGraphics) && canImport(CoreText) && canImport(ImageIO)
import CoreGraphics
import CoreText
import ImageIO

/// The board's two type families. Plus Jakarta Sans ships with the app (the app registers it at
/// launch); Noteworthy is part of macOS. Each falls back to the system font.
public enum BoardFonts {
    public static let jakartaFamily = "Plus Jakarta Sans"
    public static let jakartaFile = "PlusJakartaSans.ttf"

    /// Makes the bundled font file usable in this process. Safe to call more than once.
    @discardableResult
    public static func register(fontFile url: URL) -> Bool {
        var error: Unmanaged<CFError>?
        if CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error) { return true }
        error?.release()
        return jakartaAvailable
    }

    public static var jakartaAvailable: Bool { jakarta(size: 12, weight: 500) != nil }

    private static func jakarta(size: Double, weight: Int) -> CTFont? {
        let attributes: [CFString: Any] = [
            kCTFontFamilyNameAttribute: jakartaFamily,
            // "wght", the variable font's weight axis.
            kCTFontVariationAttribute: [NSNumber(value: 0x7767_6874): NSNumber(value: weight)],
        ]
        let descriptor = CTFontDescriptorCreateWithAttributes(attributes as CFDictionary)
        let font = CTFontCreateWithFontDescriptor(descriptor, size, nil)
        return (CTFontCopyFamilyName(font) as String) == jakartaFamily ? font : nil
    }

    static func sans(size: Double, weight: Int) -> CTFont {
        if let font = jakarta(size: size, weight: weight) { return font }
        let kind: CTFontUIFontType = weight >= 600 ? .emphasizedSystem : .system
        return CTFontCreateUIFontForLanguage(kind, size, nil) ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
    }

    static func drawn(size: Double) -> CTFont {
        let font = CTFontCreateWithName("Noteworthy-Bold" as CFString, size, nil)
        return (CTFontCopyFamilyName(font) as String) == "Noteworthy" ? font : sans(size: size, weight: 700)
    }

    /// Digits that all take the same width, so a counting number does not jitter.
    static func tabular(_ font: CTFont) -> CTFont {
        let feature: [CFString: Any] = [kCTFontOpenTypeFeatureTag: "tnum", kCTFontOpenTypeFeatureValue: 1]
        let attributes: [CFString: Any] = [kCTFontFeatureSettingsAttribute: [feature]]
        let descriptor = CTFontDescriptorCreateWithAttributes(attributes as CFDictionary)
        return CTFontCreateCopyWithAttributes(font, 0, nil, descriptor)
    }

    static func font(_ style: BoardTextStyle, scale: Double = 1) -> CTFont {
        let size = style.pointSize * scale
        switch style {
        case .title: return sans(size: size, weight: 800)
        case .label: return drawn(size: size)
        case .caption, .unit: return sans(size: size, weight: 500)
        case .number: return tabular(sans(size: size, weight: 700))
        case .tag: return sans(size: size, weight: 600)
        }
    }

    static func kern(_ style: BoardTextStyle) -> Double { style == .title ? -0.8 : 0 }

    static func line(_ text: String, font: CTFont, color: CGColor?, kern: Double) -> CTLine {
        var attributes: [NSAttributedString.Key: Any] = [NSAttributedString.Key(kCTFontAttributeName as String): font]
        if let color { attributes[NSAttributedString.Key(kCTForegroundColorAttributeName as String)] = color }
        if kern != 0 { attributes[NSAttributedString.Key(kCTKernAttributeName as String)] = kern }
        return CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
    }

    static func width(_ line: CTLine) -> Double { CTLineGetTypographicBounds(line, nil, nil, nil) }
}

/// Measures text with the fonts the renderer draws it in.
public struct CoreTextBoardTextMeasurer: BoardTextMeasuring {
    public init() {}

    public func size(_ text: String, style: BoardTextStyle) -> BoardSize {
        let lines = String(text.prefix(2000)).split(separator: "\n", omittingEmptySubsequences: false).prefix(40)
        let font = BoardFonts.font(style)
        let kern = BoardFonts.kern(style)
        let widths = lines.map { BoardFonts.width(BoardFonts.line(String($0), font: font, color: nil, kern: kern)) }
        return BoardSize(width: (widths.max() ?? 0).rounded(.up), height: Double(lines.count) * style.lineHeight)
    }
}

/// What the player wants beyond the drawing and the time.
public struct BoardRenderOptions: Equatable, Sendable {
    public enum Nib: Equatable, Sendable {
        /// Shown only while a line is being drawn.
        case whileDrawing
        /// Drafting: taps every 900 ms. `seconds` drives the tap.
        case tapping(seconds: Double)
        /// Waiting: rests at the last mark.
        case resting
        case hidden
    }

    /// "en" or "fr", for the status words.
    public var language: String
    /// Everything of a beat appears complete in a 120 ms crossfade, with no pen.
    public var reduceMotion: Bool
    public var nib: Nib
    public var paused: Bool
    public var dimsEarlierBeats: Bool
    /// Ids of the texts to mark with the highlighter; nil marks the newest label of the beat.
    public var highlightedTextIDs: Set<String>?
    /// Screen points covered by one sheet point (rendered width over 1200). The text floor follows from
    /// it. Nil means 1 for a view; `image` then uses its own scale.
    public var viewScale: Double?

    public init(language: String = "en", reduceMotion: Bool = false, nib: Nib = .whileDrawing, paused: Bool = false,
                dimsEarlierBeats: Bool = true, highlightedTextIDs: Set<String>? = nil) {
        self.language = language
        self.reduceMotion = reduceMotion
        self.nib = nib
        self.paused = paused
        self.dimsEarlierBeats = dimsEarlierBeats
        self.highlightedTextIDs = highlightedTextIDs
    }

    var french: Bool { language.lowercased().hasPrefix("fr") }

    func word(for status: FactStatus) -> String? {
        switch status {
        case .real: nil
        case .prototype: "Prototype"
        case .claimed: french ? "Annoncé" : "Claimed"
        case .estimate: french ? "Estimation" : "Estimate"
        case .hypothetical: french ? "Et si" : "What if"
        }
    }
}

/// Draws a `BoardDrawing` at a moment. The live view and the offscreen images both come through here.
///
/// The context must have its origin at the top left with y running down (a flipped view, or a
/// SwiftUI `Canvas`), scaled so one unit is one sheet point. `image` sets that up itself.
public enum BoardRenderer {
    /// Caps on what one frame draws, whatever the drawing holds.
    private static let maxElements = 256
    private static let maxPixels = 4096.0

    // MARK: Entry points

    public static func draw(_ drawing: BoardDrawing, at time: BoardTime, theme: BoardTheme, in context: CGContext,
                            options: BoardRenderOptions = BoardRenderOptions()) {
        let size = clamped(drawing.size)
        context.saveGState()
        defer { context.restoreGState() }
        context.setShouldAntialias(true)
        paper(size, theme: theme, in: context)

        var pen: (point: BoardPoint, start: Double, live: Bool)?
        func track(_ point: BoardPoint?, _ start: Double, _ progress: Double) {
            guard let point, progress > 0 else { return }
            let live = progress < 1
            if let current = pen, current.live && !live { return }
            if let current = pen, current.live == live, current.start > start { return }
            pen = (point, start, live)
        }

        let recap = drawing.recapBeat == time.beat
        if recap, let id = drawing.subjectID, let ink = drawing.inks.prefix(maxElements).first(where: { $0.id == id }),
           isOnSheet(ink.cue, at: time) {
            spotlight(ink, rise: rise(of: id, in: drawing, at: time, options: options), at: time, theme: theme,
                      options: options, in: context)
        }

        for ink in drawing.inks.prefix(maxElements) {
            guard isOnSheet(ink.cue, at: time) else { continue }
            let frame = clamped(ink.frame)
            let reveal = drawing.motions.last {
                $0.kind == .reveal && $0.cue.beat <= time.beat && $0.itemIDs.contains(ink.id)
            }
            let composition = composition(for: ink, frame: frame, options: options, upTo: reveal.map(\.length))
            let progress = strokeProgress(ink.cue, at: time, natural: composition.sketch.duration, options: options)
            guard progress > 0 else { continue }
            let alpha = elementAlpha(ink.cue, at: time, keeps: ink.id == drawing.subjectID || recap, old: 0.72,
                                     options: options)
            let lift = rise(of: ink.id, in: drawing, at: time, options: options)
            let beat = pulse(of: ink.id, in: drawing, at: time, options: options)
            context.saveGState()
            if beat != 1 {
                context.translateBy(x: frame.midX, y: frame.midY)
                context.scaleBy(x: beat, y: beat)
                context.translateBy(x: -frame.midX, y: -frame.midY)
            }
            // The ground stays where it is; the rest may have lifted off it.
            if !composition.grounded.sketch.marks.isEmpty {
                paint(composition.grounded, progress: progress, alpha: alpha, role: ink.role, theme: theme, in: context)
            }
            context.translateBy(x: 0, y: -lift)
            backing(ink, frame: frame, alpha: alpha * min(1, progress * 3), theme: theme, in: context)
            paint(composition, progress: progress, alpha: alpha, role: ink.role, theme: theme, in: context)
            context.restoreGState()
            if ink.cue.beat == time.beat {
                track(composition.sketch.tip(at: progress).map { BoardPoint(x: $0.x, y: $0.y - lift) }, ink.cue.start, progress)
            }
        }

        for motion in drawing.motions.prefix(maxElements) where motion.kind == .stream || motion.kind == .scatter {
            particles(motion, at: time, recap: recap, theme: theme, options: options, in: context)
        }

        for motion in drawing.motions.prefix(maxElements) where motion.kind == .link && motion.cue.beat <= time.beat {
            guard let ink = drawing.inks.first(where: { motion.itemIDs.contains($0.id) && isOnSheet($0.cue, at: time) })
            else { continue }
            links(ink, progress: strokeProgress(motion.cue, at: time, natural: 0.8, options: options),
                  theme: theme, in: context)
        }

        for arrow in drawing.arrows.prefix(maxElements) {
            guard isOnSheet(arrow.cue, at: time) else { continue }
            let arrow = following(arrow, in: drawing, at: time, options: options)
            let force = arrow.relation?.isForce == true
            let composition = composition(for: arrow)
            let progress = strokeProgress(arrow.cue, at: time, natural: composition.sketch.duration, options: options)
            guard progress > 0 else { continue }
            let alpha = elementAlpha(arrow.cue, at: time, keeps: recap, old: force ? 0.75 : 0.5, options: options)
            let role: BoardRole = force && arrow.role == .neutral ? .force : arrow.role
            if force {
                block(arrow, progress: progress, alpha: alpha, role: role, theme: theme, in: context)
            } else {
                paint(composition, progress: progress, alpha: alpha, role: role, theme: theme, in: context)
                if arrow.relation == .flowsTo, progress >= 1, arrow.cue.beat == time.beat || recap, !options.reduceMotion {
                    travellers(arrow, seconds: time.seconds, theme: theme, in: context)
                }
            }
            if arrow.cue.beat == time.beat { track(composition.sketch.tip(at: progress), arrow.cue.start, progress) }
        }

        texts(drawing, at: time, theme: theme, options: options, in: context)
        if options.paused {
            let word = options.french ? "En pause" : "Paused"
            let font = BoardFonts.sans(size: 16, weight: 600)
            let width = BoardFonts.width(BoardFonts.line(word, font: font, color: nil, kern: 0))
            put(word, font: font, color: color(theme.inkSecondary), x: size.width - BoardMetrics.margin - width,
                baseline: BoardMetrics.margin + 14, in: context)
        }

        nib(pen, options: options, theme: theme, in: context)
    }

    /// An offscreen picture of the sheet, `scale` pixels to a sheet point.
    public static func image(_ drawing: BoardDrawing, at time: BoardTime, theme: BoardTheme, scale: Double = 1,
                             options: BoardRenderOptions = BoardRenderOptions()) -> CGImage? {
        let size = clamped(drawing.size)
        guard size.width >= 1, size.height >= 1, scale.isFinite, scale > 0 else { return nil }
        let factor = min(scale, maxPixels / size.width, maxPixels / size.height)
        let width = Int((size.width * factor).rounded())
        let height = Int((size.height * factor).rounded())
        var options = options
        options.viewScale = options.viewScale ?? factor
        guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.translateBy(x: 0, y: Double(height))
        context.scaleBy(x: factor, y: -factor)
        draw(drawing, at: time, theme: theme, in: context, options: options)
        return context.makeImage()
    }

    public static func png(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }

    /// Where the pen is at `time`, for a player that draws its own nib or plays a sound.
    public static func penTip(in drawing: BoardDrawing, at time: BoardTime,
                              options: BoardRenderOptions = BoardRenderOptions()) -> BoardPoint? {
        var best: (point: BoardPoint, start: Double)?
        func consider(_ composition: Composition, _ cue: BoardCue) {
            guard cue.beat == time.beat, isOnSheet(cue, at: time) else { return }
            let progress = strokeProgress(cue, at: time, natural: composition.sketch.duration, options: options)
            guard progress > 0, progress < 1, let tip = composition.sketch.tip(at: progress) else { return }
            if let best, best.start > cue.start { return }
            best = (tip, cue.start)
        }
        for ink in drawing.inks.prefix(maxElements) {
            consider(composition(for: ink, frame: clamped(ink.frame), options: options), ink.cue)
        }
        for arrow in drawing.arrows.prefix(maxElements) { consider(composition(for: arrow), arrow.cue) }
        return best?.point
    }

    /// Seconds the pen takes over an item whose cue gives no duration.
    public static func naturalDuration(for ink: BoardPlacedInk) -> Double {
        composition(for: ink, frame: clamped(ink.frame), options: BoardRenderOptions()).sketch.duration
    }

    // MARK: Timing

    private static func isOnSheet(_ cue: BoardCue, at time: BoardTime) -> Bool {
        if cue.beat > time.beat { return false }
        if let last = cue.lastBeat, time.beat > last { return false }
        return true
    }

    private static func ramp(_ value: Double, from start: Double, over length: Double) -> Double {
        min(1, max(0, (value - start) / length))
    }

    private static func strokeProgress(_ cue: BoardCue, at time: BoardTime, natural: Double,
                                       options: BoardRenderOptions) -> Double {
        if cue.beat < time.beat || options.reduceMotion { return 1 }
        let duration = cue.duration.isFinite && cue.duration > 0 ? cue.duration : natural
        let t = ramp(time.seconds, from: cue.start.isFinite ? cue.start : 0, over: max(0.001, duration))
        return t * t * (3 - 2 * t)
    }

    /// Finished beats recede but stay readable; the subject and the closing beat stay at full strength.
    private static func elementAlpha(_ cue: BoardCue, at time: BoardTime, keeps: Bool, old: Double,
                                     options: BoardRenderOptions) -> Double {
        if cue.beat == time.beat { return options.reduceMotion ? ramp(time.seconds, from: 0, over: 0.12) : 1 }
        guard !keeps, options.dimsEarlierBeats else { return 1 }
        if cue.beat < time.beat - 1 { return old }
        let fade = options.reduceMotion ? 0.12 : 0.24
        return 1 - (1 - old) * ramp(time.seconds, from: 0, over: fade)
    }

    // MARK: Movement

    /// Whether the picture at `time` still changes as time passes (a loop, a rise), so a player keeps drawing.
    public static func isAnimating(_ drawing: BoardDrawing, at time: BoardTime,
                                   options: BoardRenderOptions = BoardRenderOptions()) -> Bool {
        guard !options.reduceMotion else { return false }
        let recap = drawing.recapBeat == time.beat
        if drawing.motions.contains(where: { $0.cue.beat == time.beat || (recap && $0.kind != .rise) }) { return true }
        return drawing.arrows.contains { $0.relation == .flowsTo && isOnSheet($0.cue, at: time)
            && (recap || $0.cue.beat == time.beat) }
    }

    /// How far an item has lifted at `time`.
    private static func rise(of id: String, in drawing: BoardDrawing, at time: BoardTime,
                             options: BoardRenderOptions) -> Double {
        var lift = 0.0
        for motion in drawing.motions.prefix(maxElements) where motion.kind == .rise && motion.cue.beat <= time.beat
            && motion.itemIDs.contains(id) {
            let progress = strokeProgress(motion.cue, at: time, natural: 1.2, options: options)
            lift = max(lift, clamped(motion.length, 400) * progress)
        }
        return lift
    }

    private static func pulse(of id: String, in drawing: BoardDrawing, at time: BoardTime,
                              options: BoardRenderOptions) -> Double {
        guard !options.reduceMotion, drawing.motions.contains(where: {
            $0.kind == .pulse && $0.cue.beat == time.beat && $0.itemIDs.contains(id) && time.seconds >= $0.cue.start
        }) else { return 1 }
        return 1 + 0.035 * sin(time.seconds * 2 * .pi / 1.2)
    }

    /// A leader or flow drawn before its item rose goes with it.
    private static func following(_ arrow: BoardArrow, in drawing: BoardDrawing, at time: BoardTime,
                                  options: BoardRenderOptions) -> BoardArrow {
        var arrow = arrow
        for motion in drawing.motions.prefix(maxElements) where motion.kind == .rise && motion.cue.beat > arrow.cue.beat {
            if let id = arrow.toItemID, motion.itemIDs.contains(id) {
                arrow.to.y -= rise(of: id, in: drawing, at: time, options: options)
            }
            if arrow.relation != nil, let id = arrow.fromItemID, motion.itemIDs.contains(id) {
                arrow.from.y -= rise(of: id, in: drawing, at: time, options: options)
            }
        }
        return arrow
    }

    private static func particles(_ motion: BoardPlacedMotion, at time: BoardTime, recap: Bool, theme: BoardTheme,
                                  options: BoardRenderOptions, in context: CGContext) {
        guard motion.cue.beat <= time.beat, time.beat <= (motion.cue.lastBeat ?? .max) else { return }
        let live = motion.cue.beat == time.beat || recap
        let shown = live ? strokeProgress(motion.cue, at: time, natural: 0.5, options: options) : 1
        guard shown > 0 else { return }
        let origin = clamped(motion.origin)
        let length = clamped(motion.length, 600)
        guard length > 8 else { return }
        let seconds = live && !options.reduceMotion ? time.seconds : 0
        let role: BoardRole = motion.role == .neutral ? .flow : motion.role
        let base = theme.color(for: role)
        let alpha = (live ? 1.0 : 0.4) * shown
        context.saveGState()
        defer { context.restoreGState() }
        context.setLineCap(.round)
        context.setLineWidth(3.2)
        if motion.kind == .stream {
            let (ux, uy): (Double, Double) = switch motion.toward {
            case .down: (0, 1)
            case .up: (0, -1)
            case .left: (-1, 0)
            case .right: (1, 0)
            }
            let spacing = 24.0
            let phase = (seconds * 80).truncatingRemainder(dividingBy: spacing)
            for lane in [-1.0, 0, 1] {
                var along = phase + (lane == 0 ? 8 : 0)
                while along < length {
                    let end = min(length, along + 12)
                    func at(_ d: Double) -> CGPoint {
                        let spread = lane * (7 + 13 * d / length)
                        return CGPoint(x: origin.x + ux * d - uy * spread, y: origin.y + uy * d + ux * spread)
                    }
                    context.setStrokeColor(color(base, alpha: alpha * (1 - 0.6 * along / length)))
                    context.strokeLineSegments(between: [at(along), at(end)])
                    along += spacing
                }
            }
        } else {
            let inner = length * 0.56
            let span = max(1, length - inner)
            for index in 0..<16 {
                let angle = Double(index) / 16 * 2 * .pi + 0.2
                let offset = (seconds * 45 + Double(index * 37 % 16) / 16 * span).truncatingRemainder(dividingBy: span)
                let start = inner + offset
                context.setStrokeColor(color(base, alpha: alpha * (1 - 0.6 * offset / span)))
                // Wider than tall, like the drawings it leaves.
                context.strokeLineSegments(between: [
                    CGPoint(x: origin.x + cos(angle) * start * 1.25, y: origin.y + sin(angle) * start * 0.8),
                    CGPoint(x: origin.x + cos(angle) * (start + 13) * 1.25, y: origin.y + sin(angle) * (start + 13) * 0.8),
                ])
            }
        }
    }

    /// Arcs from the last tile back to each earlier one: every word looking at the others.
    private static func links(_ ink: BoardPlacedInk, progress: Double, theme: BoardTheme, in context: CGContext) {
        let boxes = tiles(ink.words.count, in: clamped(ink.frame))
        // Arcs stay over the first row, so no letter is struck through.
        let row = boxes.filter { $0.minY == boxes.first?.minY }
        guard row.count > 1, progress > 0 else { return }
        context.saveGState()
        defer { context.restoreGState() }
        context.setStrokeColor(color(theme.color(for: .flow), alpha: progress))
        context.setLineWidth(2.4)
        for (a, first) in row.enumerated() {
            for second in row.dropFirst(a + 1) {
                let rise = 14 + (second.midX - first.midX) * 0.16
                context.move(to: CGPoint(x: first.midX, y: first.minY))
                context.addQuadCurve(to: CGPoint(x: second.midX, y: second.minY),
                                     control: CGPoint(x: (first.midX + second.midX) / 2, y: first.minY - rise * 2))
            }
        }
        context.strokePath()
    }

    /// Dots that run along a flow arrow, showing which way things go.
    private static func travellers(_ arrow: BoardArrow, seconds: Double, theme: BoardTheme, in context: CGContext) {
        let path = arrow.path.prefix(6).map(clamped)
        let legs = zip(path, path.dropFirst()).map { ($0, $1, InkGeometry.distance($0, $1)) }
        let total = legs.reduce(0) { $0 + $1.2 }
        guard total > 1 else { return }
        context.setFillColor(color(theme.color(for: arrow.role)))
        for index in 0..<3 {
            var along = (seconds * 0.6 + Double(index) / 3).truncatingRemainder(dividingBy: 1) * 0.86 * total
            for (a, b, length) in legs where length > 0 {
                if along > length {
                    along -= length
                    continue
                }
                let t = along / length
                context.fillEllipse(in: CGRect(x: a.x + (b.x - a.x) * t - 4.5, y: a.y + (b.y - a.y) * t - 4.5,
                                               width: 9, height: 9))
                break
            }
        }
    }

    /// A force is a thick block arrow: the first thing the eye finds.
    private static func block(_ arrow: BoardArrow, progress: Double, alpha: Double, role: BoardRole, theme: BoardTheme,
                              in context: CGContext) {
        let from = clamped(arrow.from)
        let full = clamped(arrow.to)
        let length = InkGeometry.distance(from, full)
        guard length > 1, alpha > 0 else { return }
        let ux = (full.x - from.x) / length
        let uy = (full.y - from.y) / length
        let drawn = length * max(0.15, progress)
        let head = min(drawn * 0.6, 36)
        let wide = min(25, length * 0.3)
        let shaft = wide * 0.45
        func at(_ along: Double, _ side: Double) -> CGPoint {
            CGPoint(x: from.x + ux * along - uy * side, y: from.y + uy * along + ux * side)
        }
        context.saveGState()
        defer { context.restoreGState() }
        context.setFillColor(color(theme.color(for: role), alpha: alpha))
        context.setStrokeColor(color(theme.paper, alpha: alpha))
        context.setLineWidth(2)
        context.setLineJoin(.round)
        let outline = CGMutablePath()
        outline.addLines(between: [at(0, shaft), at(drawn - head, shaft * 0.9), at(drawn - head, wide), at(drawn, 0),
                                   at(drawn - head, -wide), at(drawn - head, -shaft * 0.9), at(0, -shaft)])
        outline.closeSubpath()
        context.addPath(outline)
        context.drawPath(using: .fillStroke)
    }

    /// Paper behind what is attached, so the host's lines do not run through it; "in" gets a cutaway window.
    private static func backing(_ ink: BoardPlacedInk, frame: BoardRect, alpha: Double, theme: BoardTheme,
                                in context: CGContext) {
        guard ink.attachedTo != nil, alpha > 0, frame.width > 2, frame.height > 2 else { return }
        let inset = ink.place == .inside ? 7.0 : 1.0
        let box = CGRect(x: frame.minX - inset, y: frame.minY - inset, width: frame.width + inset * 2,
                         height: frame.height + inset * 2)
        let radius = min(14, box.width / 2, box.height / 2)
        let path = CGPath(roundedRect: box, cornerWidth: radius, cornerHeight: radius, transform: nil)
        context.saveGState()
        defer { context.restoreGState() }
        context.addPath(path)
        context.setFillColor(color(theme.paper, alpha: alpha * (ink.place == .inside ? 1 : 0.85)))
        context.fillPath()
        guard ink.place == .inside else { return }
        context.addPath(path)
        context.setStrokeColor(color(theme.inkSecondary, alpha: alpha * 0.8))
        context.setLineWidth(1.4)
        context.setLineDash(phase: 0, lengths: [6, 5])
        context.strokePath()
    }

    /// The closing beat runs a highlighter round the whole subject.
    private static func spotlight(_ ink: BoardPlacedInk, rise: Double, at time: BoardTime, theme: BoardTheme,
                                  options: BoardRenderOptions, in context: CGContext) {
        let composition = composition(for: ink, frame: clamped(ink.frame), options: options)
        let reach = options.reduceMotion ? 1 : ramp(time.seconds, from: 0.2, over: 1.2)
        guard reach > 0 else { return }
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: 0, y: -rise)
        context.setStrokeColor(color(theme.highlighter ?? theme.energy, alpha: theme.highlighter == nil ? 0.35 : 0.9))
        context.setLineWidth(13)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        for mark in composition.sketch.partial(reach).marks where mark.tone != .hatch {
            for stroke in mark.passes.prefix(1) where stroke.points.count > 1 {
                context.addLines(between: stroke.points.map { CGPoint(x: $0.x, y: $0.y) })
                context.strokePath()
            }
        }
    }

    // MARK: Sheet

    private static func paper(_ size: BoardSize, theme: BoardTheme, in context: CGContext) {
        let sheet = CGRect(x: 0, y: 0, width: size.width, height: size.height)
        context.addPath(CGPath(roundedRect: sheet, cornerWidth: min(6, size.width / 2),
                               cornerHeight: min(6, size.height / 2), transform: nil))
        context.clip()
        context.setFillColor(color(theme.paper))
        context.fill([sheet])
        context.setStrokeColor(color(theme.grid))
        for heavy in [false, true] {
            context.setLineWidth(heavy ? 1 : 0.5)
            var lines: [CGPoint] = []
            var index = 1
            while Double(index) * 20 < size.width {
                if (index % 5 == 0) == heavy {
                    lines.append(CGPoint(x: Double(index) * 20, y: 0))
                    lines.append(CGPoint(x: Double(index) * 20, y: size.height))
                }
                index += 1
            }
            index = 1
            while Double(index) * 20 < size.height {
                if (index % 5 == 0) == heavy {
                    lines.append(CGPoint(x: 0, y: Double(index) * 20))
                    lines.append(CGPoint(x: size.width, y: Double(index) * 20))
                }
                index += 1
            }
            context.strokeLineSegments(between: lines)
        }
        // The provenance strip's rule.
        context.setStrokeColor(color(theme.inkSecondary, alpha: 0.55))
        context.setLineWidth(1)
        let y = size.height - BoardMetrics.provenanceHeight
        context.strokeLineSegments(between: [CGPoint(x: 0, y: y), CGPoint(x: size.width, y: y)])
    }

    // MARK: Compositions

    struct Composition: Sendable {
        struct Run: Sendable {
            var text: String
            var style: BoardTextStyle
            var scale: Double
            var x: Double
            var baseline: Double
            /// nil is secondary ink.
            var role: BoardRole?
        }

        var sketch = InkSketch()
        /// Per mark; nil takes the element's role.
        var roles: [BoardRole?] = []
        var runs: [Run] = []
        /// The ground the drawing stands on, which does not rise with it.
        var groundMarks: [InkMark] = []

        var grounded: Composition {
            var result = Composition()
            result.add(groundMarks)
            return result
        }

        mutating func add(_ marks: [InkMark], role: BoardRole? = nil) {
            sketch.marks.append(contentsOf: marks)
            roles.append(contentsOf: marks.map { _ in role })
        }
    }

    private final class CompositionCache: @unchecked Sendable {
        private let lock = NSLock()
        private var entries: [String: (source: InkSource, composition: Composition)] = [:]

        func value(_ key: String, source: InkSource, make: () -> Composition) -> Composition {
            lock.lock()
            let found = entries[key]
            lock.unlock()
            if let found, found.source == source { return found.composition }
            let made = make()
            lock.lock()
            if entries.count >= 256 { entries.removeAll() }
            entries[key] = (source, made)
            lock.unlock()
            return made
        }
    }

    private static let cache = CompositionCache()

    static func composition(for ink: BoardPlacedInk, frame: BoardRect, options: BoardRenderOptions,
                            upTo: Double? = nil) -> Composition {
        let key = "\(ink.id.prefix(ShowLimits.identifier))|\(frame.minX),\(frame.minY),\(frame.width),\(frame.height)"
            + "|\(ink.status.rawValue)|\(options.french)|\(upTo ?? .infinity)|\(ink.words.joined(separator: " "))"
        return cache.value(key, source: ink.source) {
            var random = InkRandom(seed: InkRandom.seed(ink.id))
            if !ink.words.isEmpty { return tileComposition(ink.words, frame: frame, random: &random) }
            switch ink.source {
            case .glyph(let name):
                guard let glyph = InkGlyphs.glyph(named: name) else { return Composition() }
                return glyphComposition(glyph, frame: frame, status: ink.status, random: &random)
            case .path(let text):
                return pathComposition(text, frame: frame, status: ink.status, random: &random)
            case .plot(let spec):
                return plotComposition(spec, frame: frame, status: ink.status, upTo: upTo, random: &random)
            case .stat:
                // A stat is all words, and the compiler places them.
                return Composition()
            }
        }
    }

    /// Every drawing is solid ink: how sure a thing is, is written once as a tag.
    private static func pen(width: Double, status: FactStatus) -> InkPenStyle { InkPenStyle(width: width) }

    private static func glyphComposition(_ glyph: InkGlyph, frame: BoardRect, status: FactStatus,
                                         random: inout InkRandom) -> Composition {
        var result = Composition()
        var ground: [InkMark] = []
        let fit = glyph.fitted(in: frame)
        // Small drawings take a finer pen so their details stay open.
        let weight = min(1, max(0.55, max(fit.width, fit.height) / 170))
        for part in glyph.parts {
            let commands = glyph.placed(part.commands, in: frame)
            if InkGlyph.groundParts.contains(part.name) {
                ground.append(contentsOf: InkPen.marks(commands, style: pen(width: 1.8, status: status), random: &random))
                continue
            }
            switch part.kind {
            case .main:
                result.add(InkPen.marks(commands, style: pen(width: 2.4 * weight, status: status), random: &random))
            case .detail:
                var style = pen(width: 1.4 * weight, status: status)
                style.jitter *= 0.6
                result.add(InkPen.marks(commands, style: style, random: &random))
            case .hatch:
                result.add(InkPen.hatch(commands, spacing: max(4, 7 * weight), width: 1.1 * weight, random: &random))
            case .solid:
                result.add(InkPen.solid(commands))
            case .void:
                result.add(InkPen.solid(commands, tone: .void))
            }
        }
        result.groundMarks = ground
        return result
    }

    private static func pathComposition(_ text: String, frame: BoardRect, status: FactStatus,
                                        random: inout InkRandom) -> Composition {
        var result = Composition()
        guard let commands = InkPathParser.parse(text) else { return result }
        let box = InkGlyph(name: "path", box: BoardSize(width: 100, height: 100), parts: [], anchors: [:])
        result.add(InkPen.marks(box.placed(commands, in: frame), style: pen(width: 2.4, status: status), random: &random))
        return result
    }

    private static func segment(_ from: BoardPoint, _ to: BoardPoint) -> [InkCommand] { [.move(from), .line(to)] }

    /// Axes, tick marks and lines only; every word of a plot is a text placed by the compiler. The frame is
    /// the plot area, mapped with `BoardPlotScale`, so the lines meet the tick words.
    /// Word tiles, at most three to a row.
    static func tiles(_ count: Int, in frame: BoardRect) -> [BoardRect] {
        let count = min(6, max(0, count))
        guard count > 0 else { return [] }
        let columns = min(3, count)
        let rows = (count + columns - 1) / columns
        let width = min(96, (frame.width - Double(columns - 1) * 6) / Double(columns))
        let height = min(48, (frame.height - Double(rows - 1) * 8) / Double(rows))
        return (0..<count).map { index in
            let row = index / columns
            let inRow = min(columns, count - row * columns)
            let left = frame.midX - (Double(inRow) * width + Double(inRow - 1) * 6) / 2
            let top = frame.midY - (Double(rows) * height + Double(rows - 1) * 8) / 2
            return BoardRect(x: left + Double(index % columns) * (width + 6), y: top + Double(row) * (height + 8),
                             width: width, height: height)
        }
    }

    private static func tileComposition(_ words: [String], frame: BoardRect, random: inout InkRandom) -> Composition {
        var result = Composition()
        for (word, box) in zip(words, tiles(words.count, in: frame)) {
            let outline: [InkCommand] = [
                .move(BoardPoint(x: box.minX, y: box.minY)), .line(BoardPoint(x: box.maxX, y: box.minY)),
                .line(BoardPoint(x: box.maxX, y: box.maxY)), .line(BoardPoint(x: box.minX, y: box.maxY)), .close,
            ]
            result.add(InkPen.marks(outline, style: InkPenStyle(width: 2.2, overshoot: false), random: &random))
            let text = String(word.prefix(10))
            let wide = BoardFonts.width(BoardFonts.line(text, font: BoardFonts.font(.label), color: nil, kern: 0))
            let scale = min(1, max(0.5, (box.width - 8) / max(1, wide)))
            result.runs.append(Composition.Run(text: text, style: .label, scale: scale,
                                               x: box.midX - wide * scale / 2, baseline: box.midY + 8 * scale,
                                               role: .neutral))
        }
        return result
    }

    private static func plotComposition(_ spec: PlotSpec, frame: BoardRect, status: FactStatus, upTo: Double?,
                                        random: inout InkRandom) -> Composition {
        var result = Composition()
        let series = spec.series.prefix(ShowLimits.plotSeries).map { one in
            (role: one.role,
             samples: one.samples.prefix(ShowLimits.plotSamples).filter { $0.x.isFinite && $0.y.isFinite })
        }
        guard series.contains(where: { !$0.samples.isEmpty }), frame.width > 80, frame.height > 70 else { return result }
        let across = BoardPlotScale.x(spec)
        let up = BoardPlotScale.y(spec)
        func x(_ value: Double) -> Double { frame.minX + min(1, max(0, across.fraction(value))) * frame.width }
        func y(_ value: Double) -> Double { frame.maxY - min(1, max(0, up.fraction(value))) * frame.height }
        let axis = InkPenStyle(width: 1.8, jitter: 0.6)
        let zero = y(min(max(0, up.lower), up.upper))
        result.add(InkPen.marks(segment(BoardPoint(x: frame.minX, y: frame.maxY), BoardPoint(x: frame.minX, y: frame.minY)),
                                style: axis, random: &random), role: .neutral)
        result.add(InkPen.marks(segment(BoardPoint(x: frame.minX, y: zero), BoardPoint(x: frame.maxX, y: zero)),
                                style: axis, random: &random), role: .neutral)
        for tick in up.ticks {
            result.add(InkPen.marks(segment(BoardPoint(x: frame.minX - 4, y: y(tick)), BoardPoint(x: frame.minX, y: y(tick))),
                                    style: axis, random: &random), role: .neutral)
        }
        for tick in across.ticks {
            result.add(InkPen.marks(segment(BoardPoint(x: x(tick), y: zero), BoardPoint(x: x(tick), y: zero + 4)),
                                    style: axis, random: &random), role: .neutral)
        }
        for (index, one) in series.enumerated() where !one.samples.isEmpty {
            var samples = one.samples.sorted { $0.x < $1.x }
            // A line revealed so far ends exactly at the limit.
            if let upTo, let after = samples.firstIndex(where: { $0.x > upTo }) {
                if spec.kind == .line, after > 0, samples[after].x > samples[after - 1].x {
                    var end = samples[after]
                    let t = (upTo - samples[after - 1].x) / (end.x - samples[after - 1].x)
                    end.y = samples[after - 1].y + (end.y - samples[after - 1].y) * t
                    end.x = upTo
                    samples = samples[..<after] + [end]
                } else {
                    samples = Array(samples[..<after])
                }
                if samples.isEmpty { continue }
            }
            if spec.kind == .bar {
                let gap = samples.count > 1 ? zip(samples, samples.dropFirst()).map { $1.x - $0.x }.min() ?? 1 : 1
                let room = across.upper > across.lower ? gap / (across.upper - across.lower) * frame.width : frame.width
                let slot = max(3, room * 0.72 / Double(series.count))
                for sample in samples {
                    let left = x(sample.x) - slot * Double(series.count) / 2 + slot * Double(index)
                    let top = y(sample.y)
                    let outline: [InkCommand] = [
                        .move(BoardPoint(x: left, y: zero)), .line(BoardPoint(x: left, y: top)),
                        .line(BoardPoint(x: left + slot * 0.86, y: top)), .line(BoardPoint(x: left + slot * 0.86, y: zero)),
                    ]
                    result.add(InkPen.marks(outline, style: pen(width: 2.4, status: status), random: &random), role: one.role)
                    result.add(InkPen.hatch(outline + [.close], random: &random), role: one.role)
                }
            } else {
                let points = samples.map { BoardPoint(x: x($0.x), y: y($0.y)) }
                var line: [InkCommand] = [.move(points[0])]
                line.append(contentsOf: points.dropFirst().map { InkCommand.line($0) })
                var style = InkPenStyle(width: 3, overshoot: false)
                // Each further series is dashed, so the lines differ without colour.
                if index > 0 { style = InkPenStyle(width: 2.6, passes: 1, overshoot: false, dash: index == 1 ? [9, 6] : [2, 5]) }
                result.add(InkPen.marks(line, style: style, random: &random), role: one.role)
            }
        }
        return result
    }

    /// A number written for people: grouped thousands, a decimal comma in French.
    static func formatted(_ value: Double, decimals: Int, french: Bool) -> String {
        value.isFinite ? BoardWords.figure(value, decimals: decimals, french: french) : "?"
    }

    private static func composition(for arrow: BoardArrow) -> Composition {
        var result = Composition()
        var random = InkRandom(seed: InkRandom.seed(arrow.id))
        let corners = arrow.via.prefix(4).map(clamped)
        let from = corners.last ?? clamped(arrow.from)
        let to = clamped(arrow.to)
        let length = InkGeometry.distance(from, to)
        guard length > 1 else { return result }
        let ux = (to.x - from.x) / length
        let uy = (to.y - from.y) / length
        func back(_ along: Double, _ side: Double) -> BoardPoint {
            BoardPoint(x: to.x - ux * along - uy * side, y: to.y - uy * along + ux * side)
        }
        let force = arrow.relation?.isForce == true
        let leader = arrow.relation == nil
        var style = pen(width: force ? 3.6 : (leader ? 1.4 : 2.4), status: arrow.status)
        style.overshoot = false
        if leader {
            style.passes = 1
            style.jitter = 0.5
        }
        let head = min(length * 0.45, force ? 17.0 : 12.0)
        let shaftEnd = force ? back(head * 0.8, 0) : to
        // Straight legs up to the last corner, then the leg that carries the head.
        let stops = corners.isEmpty ? [] : [clamped(arrow.from)] + corners
        for (a, b) in zip(stops, stops.dropFirst()) {
            result.add(InkPen.marks(segment(a, b), style: style, random: &random))
        }
        result.add(InkPen.marks(segment(from, shaftEnd), style: style, random: &random))
        if force {
            result.add(InkPen.solid([.move(to), .line(back(head, head * 0.56)), .line(back(head * 0.74, 0)),
                                     .line(back(head, -head * 0.56)), .close]))
        } else if leader {
            let dot = 2.6
            result.add(InkPen.solid([
                .move(BoardPoint(x: to.x - dot, y: to.y)),
                .quad(control: BoardPoint(x: to.x - dot, y: to.y - dot), to: BoardPoint(x: to.x, y: to.y - dot)),
                .quad(control: BoardPoint(x: to.x + dot, y: to.y - dot), to: BoardPoint(x: to.x + dot, y: to.y)),
                .quad(control: BoardPoint(x: to.x + dot, y: to.y + dot), to: BoardPoint(x: to.x, y: to.y + dot)),
                .quad(control: BoardPoint(x: to.x - dot, y: to.y + dot), to: BoardPoint(x: to.x - dot, y: to.y)),
            ]))
        } else {
            var barb = InkPenStyle(width: 2.4, jitter: 0.4, overshoot: false)
            barb.passes = 2
            result.add(InkPen.marks([.move(back(head, head * 0.55)), .line(to), .line(back(head, -head * 0.55))],
                                    style: barb, random: &random))
        }
        return result
    }

    // MARK: Painting

    private static func paint(_ composition: Composition, progress: Double, alpha: Double, role: BoardRole,
                              theme: BoardTheme, in context: CGContext) {
        guard alpha > 0 else { return }
        context.saveGState()
        defer { context.restoreGState() }
        let shown = composition.sketch.partial(progress)
        // A faded element is composited as one, so crossing lines do not darken. The layer is kept to
        // the element's own area: a sheet-sized layer for each would be far too slow.
        let layer = alpha < 1 ? bounds(of: shown, runs: composition.runs) : nil
        if let layer {
            context.setAlpha(alpha)
            context.beginTransparencyLayer(in: layer, auxiliaryInfo: nil)
        }
        defer { if layer != nil { context.endTransparencyLayer() } }
        for (index, mark) in shown.marks.enumerated() {
            let own = index < composition.roles.count ? composition.roles[index] : nil
            let base = theme.color(for: own ?? role)
            context.setFillColor(color(base, alpha: mark.tone == .hatch ? 0.5 : 1))
            if mark.tone == .void && theme.id == .night {
                context.setFillColor(color(BoardColor(hex: 0x000000)))
            }
            if mark.tone == .solid || mark.tone == .void {
                fill(mark.fill, in: context)
            } else {
                for (pass, stroke) in mark.passes.enumerated() {
                    if pass > 0 { context.setFillColor(color(base, alpha: 0.7)) }
                    ribbon(stroke, in: context)
                }
            }
        }
        for run in composition.runs where progress > 0.4 {
            let tone = run.role.map { theme.color(for: $0) } ?? theme.inkSecondary
            put(run.text, font: BoardFonts.font(run.style, scale: run.scale), color: color(tone, alpha: ramp(progress, from: 0.4, over: 0.4)),
                x: run.x, baseline: run.baseline, in: context)
        }
    }

    private static func bounds(of sketch: InkSketch, runs: [Composition.Run]) -> CGRect {
        var box = CGRect.null
        func add(_ x: Double, _ y: Double) { box = box.union(CGRect(x: x, y: y, width: 0.1, height: 0.1)) }
        for mark in sketch.marks {
            for point in mark.fill { add(point.x, point.y) }
            for stroke in mark.passes {
                for point in stroke.points { add(point.x, point.y) }
            }
        }
        for run in runs {
            add(run.x, run.baseline - 50)
            add(run.x + Double(run.text.count) * 30, run.baseline + 16)
        }
        return box.isNull ? .zero : box.insetBy(dx: -8, dy: -8)
    }

    private static func fill(_ points: [BoardPoint], in context: CGContext) {
        guard points.count > 2 else { return }
        context.beginPath()
        context.addLines(between: points.map { CGPoint(x: $0.x, y: $0.y) })
        context.closePath()
        context.fillPath()
    }

    /// A stroke of varying width: its two edges as one filled outline, with round ends.
    private static func ribbon(_ stroke: InkStroke, in context: CGContext) {
        let points = stroke.points
        guard points.count > 1, stroke.widths.count == points.count else { return }
        var left: [CGPoint] = []
        var right: [CGPoint] = []
        left.reserveCapacity(points.count)
        right.reserveCapacity(points.count)
        for index in points.indices {
            let previous = points[max(0, index - 1)]
            let next = points[min(points.count - 1, index + 1)]
            var span = InkGeometry.distance(previous, next)
            if span < 0.0001 { span = 1 }
            let half = stroke.widths[index] / 2
            let nx = -(next.y - previous.y) / span * half
            let ny = (next.x - previous.x) / span * half
            left.append(CGPoint(x: points[index].x + nx, y: points[index].y + ny))
            right.append(CGPoint(x: points[index].x - nx, y: points[index].y - ny))
        }
        context.beginPath()
        context.addLines(between: left + right.reversed())
        context.closePath()
        context.fillPath()
        for index in [0, points.count - 1] {
            let radius = stroke.widths[index] / 2
            context.fillEllipse(in: CGRect(x: points[index].x - radius, y: points[index].y - radius,
                                           width: radius * 2, height: radius * 2))
        }
    }

    private static func put(_ text: String, font: CTFont, color: CGColor, x: Double, baseline: Double,
                            kern: Double = 0, squeeze: Double = 1, in context: CGContext) {
        let line = BoardFonts.line(text, font: font, color: color, kern: kern)
        context.saveGState()
        context.textMatrix = CGAffineTransform(scaleX: squeeze, y: -1)
        context.textPosition = CGPoint(x: x, y: baseline)
        CTLineDraw(line, context)
        context.restoreGState()
    }

    private static func texts(_ drawing: BoardDrawing, at time: BoardTime, theme: BoardTheme,
                              options: BoardRenderOptions, in context: CGContext) {
        let recap = drawing.recapBeat == time.beat
        var visible: [(text: BoardPlacedText, alpha: Double, entry: Double)] = []
        for text in drawing.texts.prefix(maxElements * 2) {
            guard isOnSheet(text.cue, at: time) else { continue }
            var entry = 1.0
            if text.cue.beat == time.beat, !options.reduceMotion {
                entry = ramp(time.seconds, from: text.cue.start.isFinite ? text.cue.start : 0, over: 0.16)
            }
            guard entry > 0 else { continue }
            // Title, subtitle and provenance stay at full strength.
            let furniture = text.itemID == nil && (text.style == .title || text.style == .caption || text.style == .tag)
            // On the closing beat the earlier words step back, so the one thing to remember stands out.
            let about = drawing.subjectID != nil && text.itemID == drawing.subjectID
            let keeps = furniture || (recap ? !text.id.hasPrefix("label.") : about)
            let alpha = entry * elementAlpha(text.cue, at: time, keeps: keeps, old: recap ? 0.6 : 0.8, options: options)
            visible.append((text, alpha, entry))
        }
        let newest = visible.filter { $0.text.style == .label && $0.text.cue.beat == time.beat }
            .enumerated()
            .max { ($0.element.text.cue.start, $0.offset) < ($1.element.text.cue.start, $1.offset) }?
            .element.text.id
        let highlighted: Set<String> = options.highlightedTextIDs ?? Set([newest].compactMap { $0 })

        for item in visible {
            let text = item.text
            let frame = clamped(text.frame)
            let drawn = text.style.drawnPointSize(viewScale: options.viewScale ?? 1)
            let floor = drawn / text.style.pointSize
            let font = BoardFonts.font(text.style, scale: floor)
            let kern = BoardFonts.kern(text.style)
            let marked = highlighted.contains(text.id)
            let tone: BoardColor = marked && theme.highlighter != nil ? theme.ink
                : (text.style == .caption && text.role == .neutral ? theme.inkSecondary : theme.color(for: text.role))
            let leading = text.style == .title || text.style == .caption
            if text.style == .tag, text.itemID != nil, text.id.hasPrefix("tag.") {
                chip(frame, alpha: item.alpha, theme: theme, in: context)
            }
            let cap = Double(CTFontGetCapHeight(font))
            let lines = String(text.text.prefix(600)).split(separator: "\n", omittingEmptySubsequences: false).prefix(12)
            var widest = 0.0
            var lastBaseline = frame.minY
            for (index, raw) in lines.enumerated() {
                let string = String(raw)
                let natural = BoardFonts.width(BoardFonts.line(string, font: font, color: nil, kern: kern))
                let squeeze = natural > frame.width + 1 && frame.width > 0 ? max(0.8, frame.width / natural) : 1
                let width = natural * squeeze
                let x = leading ? frame.minX : frame.midX - width / 2
                let baseline = frame.minY + (Double(index) + 0.5) * text.style.lineHeight * floor + cap / 2
                if marked {
                    marker(x: x, width: width, baseline: baseline, cap: cap, entry: item.entry, alpha: item.alpha,
                           theme: theme, in: context)
                }
                put(string, font: font, color: color(tone, alpha: item.alpha), x: x, baseline: baseline, kern: kern,
                    squeeze: squeeze, in: context)
                widest = max(widest, width)
                lastBaseline = baseline
            }
            if text.style == .title, widest > 0 { titleRule(text.id, x: frame.minX, width: widest, y: lastBaseline + 13, alpha: item.alpha, theme: theme, in: context) }
        }
    }

    private static func titleRule(_ id: String, x: Double, width: Double, y: Double, alpha: Double, theme: BoardTheme,
                                  in context: CGContext) {
        var random = InkRandom(seed: InkRandom.seed(id))
        let marks = InkPen.marks(segment(BoardPoint(x: x, y: y), BoardPoint(x: x + width, y: y - 1)),
                                 style: InkPenStyle(width: 1.6), random: &random)
        var composition = Composition()
        composition.add(marks)
        context.saveGState()
        paint(composition, progress: 1, alpha: alpha, role: .neutral, theme: theme, in: context)
        context.restoreGState()
    }

    private static func marker(x: Double, width: Double, baseline: Double, cap: Double, entry: Double, alpha: Double,
                               theme: BoardTheme, in context: CGContext) {
        let reach = width * entry
        if let highlighter = theme.highlighter {
            context.setFillColor(color(highlighter, alpha: alpha))
            fill([BoardPoint(x: x - 7, y: baseline - cap - 3), BoardPoint(x: x + reach + 8, y: baseline - cap - 5),
                  BoardPoint(x: x + reach + 5, y: baseline + 6), BoardPoint(x: x - 4, y: baseline + 7)], in: context)
        } else {
            context.setFillColor(color(theme.energy, alpha: alpha))
            context.fill([CGRect(x: x, y: baseline + 6, width: reach, height: 2)])
        }
    }

    private static func chip(_ frame: BoardRect, alpha: Double, theme: BoardTheme, in context: CGContext) {
        let box = CGRect(x: frame.minX - 4, y: frame.minY, width: frame.width + 8, height: frame.height)
        context.saveGState()
        defer { context.restoreGState() }
        context.setStrokeColor(color(theme.inkSecondary, alpha: alpha))
        context.setLineWidth(1.2)
        context.addPath(CGPath(roundedRect: box, cornerWidth: min(5, box.width / 2), cornerHeight: min(5, box.height / 2),
                               transform: nil))
        context.strokePath()
    }

    private static func nib(_ pen: (point: BoardPoint, start: Double, live: Bool)?, options: BoardRenderOptions,
                            theme: BoardTheme, in context: CGContext) {
        guard !options.reduceMotion else { return }
        var lift = 0.0
        let point: BoardPoint
        switch options.nib {
        case .hidden:
            return
        case .whileDrawing:
            guard let pen, pen.live else { return }
            point = pen.point
        case .resting:
            guard let pen else { return }
            point = pen.point
        case .tapping(let seconds):
            let phase = seconds.isFinite ? seconds.truncatingRemainder(dividingBy: 0.9) / 0.9 : 0
            lift = 5 * abs(sin(phase * .pi))
            point = pen?.point ?? BoardPoint(x: BoardMetrics.margin, y: 130)
        }
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: point.x + lift * 0.6, y: point.y - lift)
        context.rotate(by: 0.7)
        context.setFillColor(color(theme.ink))
        fill([BoardPoint(x: 0, y: 0), BoardPoint(x: 3, y: -8), BoardPoint(x: 3, y: -22), BoardPoint(x: -3, y: -22),
              BoardPoint(x: -3, y: -8)], in: context)
        context.setFillColor(color(theme.paper))
        context.fill([CGRect(x: -0.5, y: -8, width: 1, height: 6), CGRect(x: -3, y: -18, width: 6, height: 1.2)])
    }

    // MARK: Small things

    static func color(_ value: BoardColor, alpha: Double = 1) -> CGColor {
        CGColor(srgbRed: value.red, green: value.green, blue: value.blue, alpha: alpha)
    }

    private static func clamped(_ value: Double, _ limit: Double) -> Double {
        value.isFinite ? min(limit, max(-limit, value)) : 0
    }

    private static func clamped(_ point: BoardPoint) -> BoardPoint {
        BoardPoint(x: clamped(point.x, maxPixels), y: clamped(point.y, maxPixels))
    }

    private static func clamped(_ size: BoardSize) -> BoardSize {
        BoardSize(width: clamped(size.width, maxPixels), height: clamped(size.height, maxPixels))
    }

    private static func clamped(_ rect: BoardRect) -> BoardRect {
        let origin = clamped(rect.origin)
        return BoardRect(origin: origin, size: BoardSize(width: clamped(rect.width, 2400), height: clamped(rect.height, 2400)))
    }
}
#endif
