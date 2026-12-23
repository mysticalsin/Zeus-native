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
    /// Height kept under an item for its status word.
    private static let tagStrip = 24.0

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

        let tagged = taggedItems(drawing)
        var tags: [(word: String, frame: BoardRect, alpha: Double)] = []

        for ink in drawing.inks.prefix(maxElements) {
            guard isOnSheet(ink.cue, at: time) else { continue }
            let word = tagged.contains(ink.id) ? nil : options.word(for: ink.status)
            let frame = clamped(ink.frame)
            let art = artFrame(ink, tagged: tagged, options: options)
            let composition = composition(for: ink, frame: art, options: options)
            let progress = strokeProgress(ink.cue, at: time, natural: composition.sketch.duration, options: options)
            guard progress > 0 else { continue }
            let alpha = elementAlpha(ink.cue, at: time, dims: true, options: options)
            paint(composition, progress: progress, alpha: alpha * (ink.status == .hypothetical ? 0.55 : 1),
                  role: ink.role, theme: theme, in: context)
            if ink.cue.beat == time.beat { track(composition.sketch.tip(at: progress), ink.cue.start, progress) }
            if let word {
                var under = frame
                if let bottom = composition.contentBottom {
                    under.size = BoardSize(width: frame.width, height: max(0, min(frame.maxY, bottom + 27) - frame.minY))
                }
                tags.append((word, under, alpha * ramp(progress, from: 0.7, over: 0.3)))
            }
        }

        for arrow in drawing.arrows.prefix(maxElements) {
            guard isOnSheet(arrow.cue, at: time) else { continue }
            let composition = composition(for: arrow)
            let progress = strokeProgress(arrow.cue, at: time, natural: composition.sketch.duration, options: options)
            guard progress > 0 else { continue }
            let alpha = elementAlpha(arrow.cue, at: time, dims: true, options: options)
            let role: BoardRole = arrow.relation?.isForce == true && arrow.role == .neutral ? .force : arrow.role
            paint(composition, progress: progress, alpha: alpha * (arrow.status == .hypothetical ? 0.55 : 1),
                  role: role, theme: theme, in: context)
            if arrow.cue.beat == time.beat { track(composition.sketch.tip(at: progress), arrow.cue.start, progress) }
        }

        texts(drawing, at: time, theme: theme, options: options, in: context)
        for tag in tags { statusChip(tag.word, under: tag.frame, alpha: tag.alpha, theme: theme, in: context) }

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
        let tagged = taggedItems(drawing)
        for ink in drawing.inks.prefix(maxElements) {
            let art = artFrame(ink, tagged: tagged, options: options)
            consider(composition(for: ink, frame: art, options: options), ink.cue)
        }
        for arrow in drawing.arrows.prefix(maxElements) { consider(composition(for: arrow), arrow.cue) }
        return best?.point
    }

    /// Seconds the pen takes over an item whose cue gives no duration.
    public static func naturalDuration(for ink: BoardPlacedInk) -> Double {
        composition(for: ink, frame: clamped(ink.frame), options: BoardRenderOptions()).sketch.duration
    }

    /// Items the drawing already gives a status word.
    private static func taggedItems(_ drawing: BoardDrawing) -> Set<String> {
        Set(drawing.texts.filter { $0.style == .tag }.compactMap(\.itemID))
    }

    /// The item's frame, less the strip for its status word when the renderer has to write one.
    private static func artFrame(_ ink: BoardPlacedInk, tagged: Set<String>, options: BoardRenderOptions) -> BoardRect {
        var frame = clamped(ink.frame)
        if !tagged.contains(ink.id), options.word(for: ink.status) != nil {
            frame.size = BoardSize(width: frame.width, height: max(0, frame.height - tagStrip))
        }
        return frame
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

    private static func elementAlpha(_ cue: BoardCue, at time: BoardTime, dims: Bool,
                                     options: BoardRenderOptions) -> Double {
        if cue.beat == time.beat { return options.reduceMotion ? ramp(time.seconds, from: 0, over: 0.12) : 1 }
        guard dims, options.dimsEarlierBeats else { return 1 }
        if cue.beat < time.beat - 1 { return 0.38 }
        let fade = options.reduceMotion ? 0.12 : 0.24
        return 1 - 0.62 * ramp(time.seconds, from: 0, over: fade)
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
        /// Where the drawing ends when that is well above its frame's bottom, for the status word.
        var contentBottom: Double?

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

    static func composition(for ink: BoardPlacedInk, frame: BoardRect, options: BoardRenderOptions) -> Composition {
        let key = "\(ink.id.prefix(ShowLimits.identifier))|\(frame.minX),\(frame.minY),\(frame.width),\(frame.height)"
            + "|\(ink.status.rawValue)|\(options.french)"
        return cache.value(key, source: ink.source) {
            var random = InkRandom(seed: InkRandom.seed(ink.id))
            switch ink.source {
            case .glyph(let name):
                guard let glyph = InkGlyphs.glyph(named: name) else { return Composition() }
                return glyphComposition(glyph, frame: frame, status: ink.status, random: &random)
            case .path(let text):
                return pathComposition(text, frame: frame, status: ink.status, random: &random)
            case .plot(let spec):
                return plotComposition(spec, frame: frame, status: ink.status, random: &random)
            case .stat(let spec):
                return statComposition(spec, frame: frame, status: ink.status, options: options, random: &random)
            }
        }
    }

    private static func pen(width: Double, status: FactStatus) -> InkPenStyle {
        switch status {
        case .prototype: InkPenStyle(width: width, jitter: 0.5, passes: 1, overshoot: false, dash: [8, 5])
        case .claimed: InkPenStyle(width: width * 1.2, jitter: 0.4, passes: 1, overshoot: false, dash: [0.8, 5.5])
        case .real, .estimate, .hypothetical: InkPenStyle(width: width)
        }
    }

    private static func glyphComposition(_ glyph: InkGlyph, frame: BoardRect, status: FactStatus,
                                         random: inout InkRandom) -> Composition {
        var result = Composition()
        let fit = glyph.fitted(in: frame)
        // Small drawings take a finer pen so their details stay open.
        let weight = min(1, max(0.55, max(fit.width, fit.height) / 170))
        let shaded = status == .real || status == .estimate
        for part in glyph.parts {
            let commands = glyph.placed(part.commands, in: frame)
            switch part.kind {
            case .main:
                result.add(InkPen.marks(commands, style: pen(width: 2.4 * weight, status: status), random: &random))
            case .detail:
                var style = pen(width: 1.4 * weight, status: status)
                style.jitter *= 0.6
                result.add(InkPen.marks(commands, style: style, random: &random))
            case .hatch:
                if shaded {
                    result.add(InkPen.hatch(commands, spacing: max(4, 7 * weight), width: 1.1 * weight, random: &random))
                }
            case .solid:
                result.add(InkPen.solid(commands))
            case .void:
                result.add(InkPen.solid(commands, tone: .void))
            }
        }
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

    private static func plotComposition(_ spec: PlotSpec, frame: BoardRect, status: FactStatus,
                                        random: inout InkRandom) -> Composition {
        var result = Composition()
        let series = spec.series.prefix(ShowLimits.plotSeries).map { one in
            (name: String(one.name.prefix(24)), role: one.role,
             samples: one.samples.prefix(ShowLimits.plotSamples).filter { $0.x.isFinite && $0.y.isFinite })
        }
        let all = series.flatMap(\.samples)
        guard !all.isEmpty, frame.width > 80, frame.height > 70 else { return result }
        let named = series.contains { !$0.name.isEmpty }
        let left = frame.minX + 14
        let right = frame.maxX - (named ? min(110, frame.width * 0.22) : 12)
        let top = frame.minY + 30
        let bottom = frame.maxY - 28
        let xLow = all.map(\.x).min() ?? 0
        let xHigh = all.map(\.x).max() ?? 1
        let yLow = min(0, all.map(\.y).min() ?? 0)
        let yHigh = max(all.map(\.y).max() ?? 1, yLow + 1e-9)
        let bars = spec.kind == .bar
        let inset: Double = bars ? (right - left) / Double(2 * max(1, series.map(\.samples.count).max() ?? 1)) : 0
        func place(_ sample: PlotSample) -> BoardPoint {
            let tx = xHigh > xLow ? (sample.x - xLow) / (xHigh - xLow) : 0.5
            let ty = (sample.y - yLow) / (yHigh - yLow)
            return BoardPoint(x: left + inset + tx * (right - left - 2 * inset - 6), y: bottom - ty * (bottom - top))
        }
        let axis = InkPenStyle(width: 1.8, jitter: 0.6)
        let zero = bottom - (0 - yLow) / (yHigh - yLow) * (bottom - top)
        result.add(InkPen.marks(segment(BoardPoint(x: left, y: bottom + 2), BoardPoint(x: left, y: top - 12)),
                                style: axis, random: &random), role: .neutral)
        result.add(InkPen.marks([.move(BoardPoint(x: left - 4, y: top - 5)), .line(BoardPoint(x: left, y: top - 13)),
                                 .line(BoardPoint(x: left + 4, y: top - 5))], style: axis, random: &random), role: .neutral)
        result.add(InkPen.marks(segment(BoardPoint(x: left - 3, y: zero), BoardPoint(x: right + 4, y: zero)),
                                style: axis, random: &random), role: .neutral)
        var labelYs: [Double] = []
        for (index, one) in series.enumerated() where !one.samples.isEmpty {
            let points = one.samples.sorted { $0.x < $1.x }.map(place)
            if bars {
                let slot = max(3, inset * 1.5 / Double(series.count))
                for point in points {
                    let x = point.x - slot * Double(series.count) / 2 + slot * Double(index)
                    let outline: [InkCommand] = [
                        .move(BoardPoint(x: x, y: zero)), .line(BoardPoint(x: x, y: point.y)),
                        .line(BoardPoint(x: x + slot * 0.82, y: point.y)), .line(BoardPoint(x: x + slot * 0.82, y: zero)),
                    ]
                    result.add(InkPen.marks(outline, style: pen(width: 1.8, status: status), random: &random), role: one.role)
                    result.add(InkPen.hatch(outline + [.close], random: &random), role: one.role)
                }
            } else {
                var line: [InkCommand] = [.move(points[0])]
                line.append(contentsOf: points.dropFirst().map { InkCommand.line($0) })
                var style = pen(width: 2.4, status: status)
                style.overshoot = false
                // Each further series is dashed, so the lines differ without colour.
                if index > 0, style.dash == nil { style = InkPenStyle(width: 2.4, passes: 1, overshoot: false, dash: index == 1 ? [9, 6] : [2, 5]) }
                result.add(InkPen.marks(line, style: style, random: &random), role: one.role)
            }
            if !one.name.isEmpty, let last = points.last {
                var y = max(top, min(bottom - 4, last.y + 5))
                while labelYs.contains(where: { abs($0 - y) < 18 }) { y += 18 }
                labelYs.append(y)
                result.runs.append(.init(text: one.name, style: .tag, scale: 1, x: right + 10, baseline: y, role: one.role))
            }
        }
        if !spec.yLabel.isEmpty {
            result.runs.append(.init(text: String(spec.yLabel.prefix(40)), style: .tag, scale: 1, x: left + 8,
                                     baseline: frame.minY + 15, role: nil))
        }
        if !spec.xLabel.isEmpty {
            let text = String(spec.xLabel.prefix(40))
            let line = BoardFonts.line(text, font: BoardFonts.font(.tag), color: nil, kern: 0)
            result.runs.append(.init(text: text, style: .tag, scale: 1, x: right - BoardFonts.width(line),
                                     baseline: bottom + 22, role: nil))
        }
        return result
    }

    /// A number written for people: grouped thousands, a decimal comma in French.
    static func formatted(_ value: Double, decimals: Int, french: Bool) -> String {
        guard value.isFinite else { return "?" }
        if abs(value) >= 1e12 { return String(format: "%.3g", value) }
        let plain = String(format: "%.*f", min(4, max(0, decimals)), abs(value))
        let pieces = plain.split(separator: ".", maxSplits: 1)
        var whole = String(pieces.first ?? "0")
        var index = whole.count - 3
        while index > 0 {
            whole.insert(french ? "\u{202F}" : ",", at: whole.index(whole.startIndex, offsetBy: index))
            index -= 3
        }
        let fraction = pieces.count > 1 ? (french ? "," : ".") + String(pieces[1]) : ""
        return (value < 0 ? "-" : "") + whole + fraction
    }

    private static func statComposition(_ spec: StatSpec, frame: BoardRect, status: FactStatus,
                                        options: BoardRenderOptions, random: inout InkRandom) -> Composition {
        var result = Composition()
        let estimate = status == .estimate || spec.status == .estimate
        let pieces: [(String, BoardTextStyle)] = [
            (estimate ? (options.french ? "environ" : "about") : "", .unit),
            (formatted(spec.value, decimals: spec.decimals, french: options.french), .number),
            (String(spec.unit.prefix(ShowLimits.unit)), .unit),
        ].filter { !$0.0.isEmpty }
        func width(_ text: String, _ style: BoardTextStyle, _ scale: Double) -> Double {
            BoardFonts.width(BoardFonts.line(text, font: BoardFonts.font(style, scale: scale), color: nil, kern: 0))
        }
        let gap = 8.0
        let natural = pieces.reduce(0) { $0 + width($1.0, $1.1, 1) } + gap * Double(pieces.count - 1)
        // Never below 15 rendered for the unit beside it.
        let scale = natural > frame.width && natural > 0 ? max(0.75, frame.width / natural) : 1
        var x = frame.midX - natural * scale / 2
        let baseline = frame.midY
        for (text, style) in pieces {
            result.runs.append(.init(text: text, style: style, scale: scale, x: x, baseline: baseline,
                                     role: style == .number ? .neutral : nil))
            x += width(text, style, scale) + gap * scale
        }
        let half = min(frame.width, natural * scale) / 2
        result.add(InkPen.marks([.move(BoardPoint(x: frame.midX - half, y: baseline + 10)),
                                 .quad(control: BoardPoint(x: frame.midX, y: baseline + 7),
                                       to: BoardPoint(x: frame.midX + half, y: baseline + 9))],
                                style: pen(width: 2.4, status: status), random: &random))
        var lines: [String] = []
        for word in spec.caption.prefix(ShowLimits.caption).split(separator: " ") {
            let joined = lines.last.map { $0 + " " + word }
            if let joined, width(joined, .caption, 1) <= frame.width {
                lines[lines.count - 1] = joined
            } else {
                lines.append(String(word))
            }
        }
        for (index, text) in lines.prefix(2).enumerated() {
            result.runs.append(.init(text: text, style: .caption, scale: 1, x: frame.midX - width(text, .caption, 1) / 2,
                                     baseline: baseline + 34 + Double(index) * BoardTextStyle.caption.lineHeight, role: nil))
        }
        result.contentBottom = baseline + 18 + Double(min(2, lines.count)) * BoardTextStyle.caption.lineHeight
        return result
    }

    private static func composition(for arrow: BoardArrow) -> Composition {
        var result = Composition()
        var random = InkRandom(seed: InkRandom.seed(arrow.id))
        let from = clamped(arrow.from)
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
            let alpha = entry * elementAlpha(text.cue, at: time, dims: !furniture, options: options)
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
            let font = BoardFonts.font(text.style)
            let kern = BoardFonts.kern(text.style)
            let marked = highlighted.contains(text.id)
            let tone: BoardColor = marked && theme.highlighter != nil ? theme.ink
                : (text.style == .caption && text.role == .neutral ? theme.inkSecondary : theme.color(for: text.role))
            let leading = text.style == .title || text.style == .caption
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
                let baseline = frame.minY + (Double(index) + 0.5) * text.style.lineHeight + cap / 2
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

    private static func statusChip(_ word: String, under frame: BoardRect, alpha: Double, theme: BoardTheme,
                                   in context: CGContext) {
        guard alpha > 0 else { return }
        let font = BoardFonts.font(.tag)
        let width = BoardFonts.width(BoardFonts.line(word, font: font, color: nil, kern: 0))
        let box = CGRect(x: frame.midX - width / 2 - 8, y: frame.maxY - 21, width: width + 16, height: 21)
        context.saveGState()
        context.setFillColor(color(theme.paper, alpha: alpha))
        context.setStrokeColor(color(theme.inkSecondary, alpha: alpha))
        context.setLineWidth(1.2)
        let path = CGPath(roundedRect: box, cornerWidth: 4, cornerHeight: 4, transform: nil)
        context.addPath(path)
        context.fillPath()
        context.addPath(path)
        context.strokePath()
        context.restoreGState()
        put(word, font: font, color: color(theme.inkSecondary, alpha: alpha), x: frame.midX - width / 2,
            baseline: frame.maxY - 5.5, in: context)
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
