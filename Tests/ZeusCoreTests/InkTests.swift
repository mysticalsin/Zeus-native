import Foundation
import Testing
@testable import ZeusCore
#if canImport(CoreGraphics) && canImport(CoreText) && canImport(ImageIO)
import CoreGraphics
#endif

/// The glyphs the design asks for, one for each drawing on the contact sheet.
private let requiredGlyphs = [
    "sportsCar", "airTank", "thrusterNozzle", "wheel", "wing", "fan", "jetEngine", "propeller", "rocket", "sun",
    "earth", "atmosphere", "cloud", "lightRay", "prism", "eye", "leaf", "waterDrop", "co2", "o2", "glucose", "tree",
    "cell", "mrna", "virus", "heart", "brain", "neuron", "chip", "phone", "laptop", "server", "database",
    "networkPacket", "tokenBlock", "coinStack", "growthCurve", "house", "person", "star", "blackHole", "battery",
    "magnet", "gear",
]

private let commands: [InkCommand] = InkPathParser.parse("M 5 5 L 95 5 L 95 95 C 60 60 40 60 5 95 Z") ?? []

private func marks(seed: String, style: InkPenStyle = InkPenStyle()) -> [InkMark] {
    var random = InkRandom(seed: InkRandom.seed(seed))
    return InkPen.marks(commands, style: style, random: &random)
}

@Suite("Show ink: strokes, paths, glyphs and theme")
struct InkTests {
    @Test func sameSeedSameStrokes() {
        #expect(!marks(seed: "car").isEmpty)
        #expect(marks(seed: "car") == marks(seed: "car"))
        #expect(marks(seed: "car") != marks(seed: "tank"))
        #expect(InkRandom.seed("car") == InkRandom.seed("car"))
        // Pinned, so a replay on another launch or machine draws the same lines.
        #expect(InkRandom.seed("a") == 0xAF63_DC4C_8601_EC8C)
        #expect(marks(seed: "car").allSatisfy { $0.passes.count == 2 })
    }

    @Test func strokesStayNearTheirPathAndVaryInWidth() {
        let outline = InkPathParser.parse("M 0 50 L 100 50") ?? []
        var random = InkRandom(seed: 7)
        let drawn = InkPen.marks(outline, style: InkPenStyle(), random: &random)
        let stroke = drawn[0].passes[0]
        #expect(stroke.points.allSatisfy { abs($0.y - 50) <= 0.8001 })
        #expect(stroke.points.first!.x < 0 && stroke.points.last!.x > 100, "no overshoot")
        #expect(stroke.widths.max()! > stroke.widths.min()! + 0.3)
    }

    @Test func partialDrawingFollowsThePen() {
        let sketch = InkSketch(marks: marks(seed: "partial"))
        #expect(sketch.partial(0).marks.isEmpty)
        #expect(sketch.partial(1) == sketch)
        #expect(sketch.partial(.nan).marks.isEmpty)
        let half = sketch.partial(0.5)
        let shown = half.marks.reduce(0) { $0 + ($1.passes.first?.length ?? 0) }
        #expect(abs(shown - sketch.length * 0.5) < 2)
        #expect(sketch.tip(at: 0.5) == half.marks.last?.passes.first?.points.last)
        #expect(sketch.tip(at: 0) == sketch.marks.first?.passes.first?.points.first)
        #expect((0.18...0.9).contains(sketch.duration))
    }

    @Test func dashedStatusLeavesGaps() {
        let line = InkPathParser.parse("M 0 50 L 100 50") ?? []
        var random = InkRandom(seed: 3)
        let dashed = InkPen.marks(line, style: InkPenStyle(dash: [8, 5]), random: &random)
        #expect(dashed.count == 8)
        #expect(dashed.allSatisfy { $0.passes.count == 1 && $0.length <= 8.6 })
    }

    @Test func hatchingStaysInsideItsShape() {
        let square = InkPathParser.parse("M 10 10 L 90 10 L 90 90 L 10 90 Z") ?? []
        var random = InkRandom(seed: 3)
        let hatch = InkPen.hatch(square, random: &random)
        #expect(hatch.count > 8)
        let points = hatch.flatMap { $0.passes.flatMap(\.points) }
        #expect(points.allSatisfy { $0.x > 9 && $0.x < 91 && $0.y > 9 && $0.y < 91 })
        #expect(hatch.allSatisfy { $0.tone == .hatch })
    }

    @Test func pathParserRejectsUnknownCommands() {
        #expect(InkPathParser.parse("M 0 0 L 100 100") != nil)
        #expect(InkPathParser.parse("M0,0 C 10 10 20 20 30 30 Q 40 40 50 50 Z")?.count == 4)
        let bad = [
            "", "M 0 0", "M 0 0 Z", "L 0 0", "M 0 0 H 10", "M 0 0 V 10", "M 0 0 A 1 1 0 0 1 2 2", "M 0 0 S 1 1 2 2",
            "M 0 0 T 1 1", "m 0 0 l 1 1", "M 0 0 l 1 1", "M 0 0 10 10", "M 0 0 L 10", "M 0 0 L 101 0",
            "M 0 0 L -1 0", "M 0 0 L 1e2 0", "M 0 0 L nan 0", "M 0 0 L inf 0", "M 0 0 L 1.2.3 4",
            "M 0 0 L 0000000000001 1", "M 0 0 L 1 1 <script>", "M 0 0 L ١ ١",
            "M 0 0" + String(repeating: " L 1 1", count: 60),
            "M 0 0 L 1 1" + String(repeating: " ", count: ShowLimits.path),
        ]
        for text in bad {
            #expect(InkPathParser.parse(text) == nil, "accepted \(text.prefix(40))")
        }
        #expect(InkPathParser.parse("M 0 0" + String(repeating: " L 1 1", count: 59))?.count == 60)
    }

    @Test func everyRequiredGlyphIsDrawn() {
        #expect(Set(requiredGlyphs).subtracting(InkGlyphs.names).isEmpty)
        #expect(InkGlyphs.all.count >= 40)
        #expect(Set(InkGlyphs.names).count == InkGlyphs.all.count)
        for glyph in InkGlyphs.all {
            #expect(!glyph.parts.isEmpty, "\(glyph.name)")
            for part in glyph.parts {
                // An empty list means the part's path text did not parse.
                #expect(!part.commands.isEmpty, "\(glyph.name) \(part.name)")
                #expect(!part.name.isEmpty)
            }
            let box = BoardRect(x: -0.5, y: -0.5, width: glyph.box.width + 1, height: glyph.box.height + 1)
            for part in glyph.parts {
                for command in part.commands {
                    let end: BoardPoint? = switch command {
                    case .move(let p), .line(let p): p
                    case .quad(_, let p): p
                    case .cubic(_, _, let p): p
                    case .close: nil
                    }
                    if let end {
                        #expect(box.contains(BoardRect(origin: end, size: .zero)), "\(glyph.name) \(part.name) \(end)")
                    }
                }
            }
            for (name, point) in glyph.anchors {
                #expect(box.contains(BoardRect(origin: point, size: .zero)), "\(glyph.name) anchor \(name)")
            }
        }
    }

    @Test func glyphsAreFoundByOtherNamesAndFitTheirFrame() {
        #expect(InkGlyphs.glyph(named: "Sports Car")?.name == "sportsCar")
        #expect(InkGlyphs.glyph(named: "car")?.name == "sportsCar")
        #expect(InkGlyphs.glyph(named: "CO2")?.name == "co2")
        #expect(InkGlyphs.glyph(named: "unicorn") == nil)
        #expect(InkGlyphs.glyph(named: String(repeating: "x", count: 100_000)) == nil)
        let frame = BoardRect(x: 100, y: 100, width: 300, height: 300)
        let car = InkGlyphs.glyph(named: "car")!
        #expect(frame.contains(car.fitted(in: frame)))
        #expect(car.fitted(in: frame).width == 300)
        #expect(car.anchor("nose", in: frame)!.x < car.anchor("tail", in: frame)!.x)
    }

    @Test func themeTokensAreTheDesign() {
        #expect(BoardTheme.day.paper == BoardColor(hex: 0xE6EFDC))
        #expect(BoardTheme.day.grid == BoardColor(hex: 0xC3D3B6))
        #expect(BoardTheme.day.ink == BoardColor(hex: 0x14213D))
        #expect(BoardTheme.day.inkSecondary == BoardColor(hex: 0x47546B))
        #expect(BoardTheme.day.force == BoardColor(hex: 0xA61B29))
        #expect(BoardTheme.day.flow == BoardColor(hex: 0x1B55A8))
        #expect(BoardTheme.day.energy == BoardColor(hex: 0x7A4E00))
        #expect(BoardTheme.day.highlighter == BoardColor(hex: 0xFFE66B))
        #expect(BoardTheme.night.paper == BoardColor(hex: 0x10201C))
        #expect(BoardTheme.night.grid == BoardColor(hex: 0x21382F))
        #expect(BoardTheme.night.ink == BoardColor(hex: 0xE6F0E2))
        #expect(BoardTheme.night.inkSecondary == BoardColor(hex: 0xA9BDB1))
        #expect(BoardTheme.night.force == BoardColor(hex: 0xFF8E86))
        #expect(BoardTheme.night.flow == BoardColor(hex: 0x8FBCFF))
        #expect(BoardTheme.night.energy == BoardColor(hex: 0xF0C04A))
        #expect(BoardTheme.night.highlighter == nil)
        #expect(abs(BoardColor(hex: 0).contrast(with: BoardColor(hex: 0xFFFFFF)) - 21) < 0.001)
    }

    @Test func renderedTextMeetsContrast() throws {
        for theme in [BoardTheme.day, .night] {
            for colour in theme.textColors {
                #expect(colour.contrast(with: theme.paper) >= 6, "\(theme.id) \(colour)")
            }
        }
        let marker = try #require(BoardTheme.day.highlighter)
        #expect(BoardTheme.day.ink.contrast(with: marker) >= 6)
        #if canImport(CoreGraphics) && canImport(CoreText) && canImport(ImageIO)
        // What actually lands on the paper, for every text colour and style.
        for theme in [BoardTheme.day, .night] {
            for role in BoardRole.allCases {
                for style in [BoardTextStyle.label, .caption, .tag] {
                    let text = BoardPlacedText(id: "t", text: "HHHH", style: style,
                                               frame: BoardRect(x: 40, y: 40, width: 200, height: 40), role: role,
                                               cue: BoardCue(beat: 0))
                    let drawing = BoardDrawing(size: BoardSize(width: 260, height: 130), beatCount: 1, texts: [text])
                    let image = try #require(BoardRenderer.image(drawing, at: .end(ofBeat: 0), theme: theme, scale: 2,
                                                                options: BoardRenderOptions(highlightedTextIDs: [])))
                    let pixels = try bytes(of: image)
                    var best = 1.0
                    for y in 80..<160 {
                        for x in 80..<480 {
                            let at = (y * image.width + x) * 4
                            var seen = BoardColor(hex: 0)
                            seen.red = Double(pixels[at]) / 255
                            seen.green = Double(pixels[at + 1]) / 255
                            seen.blue = Double(pixels[at + 2]) / 255
                            best = max(best, seen.contrast(with: theme.paper))
                        }
                    }
                    #expect(best >= 4.5, "\(theme.id) \(role) \(style): \(best)")
                }
            }
        }
        #endif
    }
}

#if canImport(CoreGraphics) && canImport(CoreText) && canImport(ImageIO)

private func bytes(of image: CGImage) throws -> [UInt8] {
    var data = [UInt8](repeating: 0, count: image.width * image.height * 4)
    let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    try data.withUnsafeMutableBytes { buffer in
        let context = try #require(CGContext(data: buffer.baseAddress, width: image.width, height: image.height,
                                             bitsPerComponent: 8, bytesPerRow: image.width * 4, space: space,
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    }
    return data
}

private func ink(_ id: String, _ source: InkSource, _ x: Double, _ y: Double, _ w: Double, _ h: Double,
                 role: BoardRole = .neutral, status: FactStatus = .real, beat: Int = 0, start: Double = 0,
                 duration: Double = 0) -> BoardPlacedInk {
    BoardPlacedInk(id: id, source: source, frame: BoardRect(x: x, y: y, width: w, height: h), role: role,
                   status: status, cue: BoardCue(beat: beat, start: start, duration: duration))
}

/// A hand-placed sheet standing in for what the compiler will produce.
private func sampleBoard() -> BoardDrawing {
    let measure = CoreTextBoardTextMeasurer()
    func text(_ id: String, _ string: String, _ style: BoardTextStyle, _ x: Double, _ y: Double, item: String? = nil,
              role: BoardRole = .neutral, beat: Int = 0, start: Double = 0, centred: Bool = false) -> BoardPlacedText {
        let size = measure.size(string, style: style)
        return BoardPlacedText(id: id, itemID: item, text: string, style: style,
                               frame: BoardRect(x: centred ? x - size.width / 2 : x, y: y, width: size.width, height: size.height),
                               role: role, cue: BoardCue(beat: beat, start: start))
    }
    func arrow(_ id: String, _ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double, _ kind: BoardRelationKind?,
               role: BoardRole = .neutral, beat: Int = 0, start: Double = 0) -> BoardArrow {
        BoardArrow(id: id, from: BoardPoint(x: x0, y: y0), to: BoardPoint(x: x1, y: y1), relation: kind, role: role,
                   cue: BoardCue(beat: beat, start: start, duration: 0.4))
    }
    let speed = PlotSpec(kind: .line, xLabel: "seconds", yLabel: "height, cm", series: [
        PlotSeries(name: "hop", role: .energy, samples: [0.0, 0.2, 0.4, 0.6, 0.8, 1.0].map { PlotSample(x: $0, y: $0 * (1 - $0) * 120) }),
        PlotSeries(name: "flight", role: .neutral, samples: [PlotSample(x: 0, y: 0), PlotSample(x: 1, y: 0)]),
    ])
    return BoardDrawing(beatCount: 2, inks: [
        ink("car", .glyph("sportsCar"), 300, 190, 500, 210),
        ink("nozzle", .glyph("thrusterNozzle"), 505, 372, 80, 100, role: .flow, beat: 1, start: 0.0),
        ink("tank", .glyph("airTank"), 80, 430, 230, 150, beat: 1, start: 0.3),
        ink("mass", .stat(StatSpec(value: 2000, unit: "kg", caption: "roughly what it has to lift", status: .estimate)),
            900, 130, 250, 150, status: .estimate, beat: 1, start: 0.8),
        ink("plot", .plot(speed), 820, 330, 340, 230, beat: 1, start: 1.0),
        ink("wing", .glyph("wing"), 390, 560, 150, 96, status: .claimed, beat: 1, start: 0.9),
        ink("prop", .glyph("propeller"), 610, 560, 120, 108, status: .prototype, beat: 1, start: 1.1),
        ink("rocket", .glyph("rocket"), 750, 565, 80, 116, status: .hypothetical, beat: 1, start: 1.2),
    ], arrows: [
        arrow("weight", 540, 130, 540, 208, .pushesDown, role: .force, start: 0.7),
        arrow("thrust", 548, 560, 548, 482, .pushesUp, role: .force, beat: 1, start: 1.4),
        arrow("air", 318, 505, 495, 440, .flowsTo, role: .flow, beat: 1, start: 1.5),
        arrow("leader", 225, 242, 322, 285, nil, start: 0.8),
    ], texts: [
        text("title", "A Tesla can hop, but it cannot fly", .title, 48, 40),
        text("sub", "How can a Tesla car fly?", .caption, 48, 82),
        text("weightLabel", "weight pulls down", .label, 562, 138, item: "car", role: .force, start: 0.9),
        text("carLabel", "no wings at all", .label, 130, 220, item: "car", start: 1.0),
        text("tankLabel", "compressed air tank", .label, 195, 588, item: "tank", beat: 1, start: 0.7, centred: true),
        text("nozzleLabel", "gas blasts down", .label, 640, 492, item: "nozzle", role: .flow, beat: 1, start: 1.7, centred: true),
        text("provenance", "Offscreen render. Roadster prototype claims, as of 2026. Estimates are marked.", .tag, 48, 727),
    ])
}

/// The test process registers the bundled font once, before any picture, so two renders cannot differ
/// because another test registered it between them.
private let bundledFont: Bool = {
    guard let path = ProcessInfo.processInfo.environment["ZEUS_INK_FONT"] else { return false }
    return BoardFonts.register(fontFile: URL(fileURLWithPath: path))
}()

@Suite("Show ink: board renderer", .serialized)
struct InkRendererTests {
    init() { _ = bundledFont }

    private func dark(_ image: CGImage) throws -> Int {
        let pixels = try bytes(of: image)
        return stride(from: 0, to: pixels.count, by: 4).filter { pixels[$0 + 3] == 255 && pixels[$0] < 0x80 && pixels[$0 + 1] < 0x80 }.count
    }

    /// How much ink is on the paper.
    private func weight(_ image: CGImage) throws -> Int {
        let pixels = try bytes(of: image)
        return stride(from: 0, to: pixels.count, by: 4).reduce(0) { $0 + max(0, 0xE6 - Int(pixels[$1])) }
    }

    private func render(_ drawing: BoardDrawing, _ time: BoardTime, options: BoardRenderOptions = BoardRenderOptions()) throws -> CGImage {
        try #require(BoardRenderer.image(drawing, at: time, theme: .day, options: options))
    }

    @Test func thePenDrawsOverTimeAndEarlierBeatsDim() throws {
        let drawing = BoardDrawing(size: BoardSize(width: 220, height: 220), beatCount: 2,
                                   inks: [ink("g", .glyph("gear"), 10, 10, 200, 200, start: 0.2, duration: 1)])
        let hidden = BoardRenderOptions(nib: .hidden)
        let before = try dark(render(drawing, BoardTime(beat: 0, seconds: 0.1), options: hidden))
        let middle = try dark(render(drawing, BoardTime(beat: 0, seconds: 0.7), options: hidden))
        let done = try dark(render(drawing, .end(ofBeat: 0), options: hidden))
        #expect(before == 0 && middle > 200 && done > middle + 200)
        // An earlier beat steps back but stays readable.
        let full = try weight(render(drawing, .end(ofBeat: 0), options: hidden))
        let receded = try weight(render(drawing, .end(ofBeat: 1), options: hidden))
        #expect(receded < full * 9 / 10 && receded > full / 2, "\(receded) of \(full)")
        let still = try dark(render(drawing, BoardTime(beat: 0, seconds: 0.2), options: BoardRenderOptions(reduceMotion: true)))
        #expect(still == done, "reduce motion shows the beat complete")
        #expect(BoardRenderer.penTip(in: drawing, at: BoardTime(beat: 0, seconds: 0.7)) != nil)
        #expect(BoardRenderer.penTip(in: drawing, at: .end(ofBeat: 0)) == nil)
    }

    @Test func sameDrawingSamePicture() throws {
        let a = try render(sampleBoard(), .end(ofBeat: 1))
        let b = try render(sampleBoard(), .end(ofBeat: 1))
        #expect(try bytes(of: a) == bytes(of: b))
    }

    @Test func hostileDrawingsDoNotCrash() throws {
        let plot = PlotSpec(series: [PlotSeries(name: String(repeating: "n", count: 10_000),
                                                samples: [PlotSample(x: 1e15, y: -1e15), PlotSample(x: -1e15, y: 1e15)])])
        let flat = PlotSpec(kind: .bar, series: [PlotSeries(name: "", samples: [PlotSample(x: 1, y: 1)])])
        let drawing = BoardDrawing(size: BoardSize(width: 1e18, height: 1e18), beatCount: 1, inks: [
            ink("huge", .glyph("sun"), -1e15, -1e15, 1e15, 1e15),
            ink("unknown", .glyph("unicorn"), 0, 0, 10, 10),
            ink("badPath", .path("M 0 0 A 1"), 0, 0, 100, 100),
            ink("zero", .glyph("sun"), 10, 10, 0, 0, status: .claimed),
            ink("plot", .plot(plot), 0, 0, 500, 300),
            ink("flat", .plot(flat), 0, 0, 500, 300),
            ink("stat", .stat(StatSpec(value: 1e15, unit: "u", caption: String(repeating: "word ", count: 500))), 0, 0, 1, 1),
        ], arrows: [
            BoardArrow(id: "a", from: BoardPoint(x: -1e15, y: 0), to: BoardPoint(x: 1e15, y: 0),
                       relation: .pushesUp, cue: BoardCue(beat: 0)),
            BoardArrow(id: "b", from: .zero, to: .zero, cue: BoardCue(beat: 0, start: .nan, duration: .infinity)),
        ], texts: [
            BoardPlacedText(id: "t", text: String(repeating: "long\n", count: 10_000), style: .label,
                            frame: .zero, cue: BoardCue(beat: 0)),
        ])
        let image = try #require(BoardRenderer.image(drawing, at: .end(ofBeat: 0), theme: .night, scale: 100))
        #expect(image.width <= 4096 && image.height <= 4096)
        #expect(BoardRenderer.image(drawing, at: .end(ofBeat: 0), theme: .day, scale: .nan) == nil)
    }

    @Test func aFullBoardDrawsQuickly() throws {
        let drawing = sampleBoard()
        let size = drawing.size
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try #require(CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
                                             bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let clock = ContinuousClock()
        var times: [Duration] = []
        for frame in 0..<15 {
            times.append(clock.measure {
                BoardRenderer.draw(drawing, at: BoardTime(beat: 1, seconds: Double(frame) * 0.15), theme: .day, in: context)
            })
        }
        print("median draw: \(times.sorted()[7])")
        #expect(times.sorted()[7] < .milliseconds(250), "far slower than a frame")
    }

    @Test func statusWordsAndNumbersFollowTheLanguage() {
        let french = BoardRenderOptions(language: "fr-CA")
        #expect(french.word(for: .claimed) == "Annoncé")
        #expect(french.word(for: .hypothetical) == "Et si")
        #expect(BoardRenderOptions().word(for: .real) == nil)
        #expect(BoardRenderOptions().word(for: .prototype) == "Prototype")
        #expect(BoardRenderer.formatted(1_234_567.5, decimals: 1, french: false) == "1,234,567.5")
        #expect(BoardRenderer.formatted(-2000, decimals: 0, french: true) == "-2\u{202F}000")
        #expect(BoardRenderer.formatted(.infinity, decimals: 0, french: false) == "?")
    }

    @Test func measurerMatchesItsLines() {
        let measure = CoreTextBoardTextMeasurer()
        let one = measure.size("weight pulls down", style: .label)
        let two = measure.size("weight\npulls down", style: .label)
        #expect(one.height == BoardTextStyle.label.lineHeight && two.height == 2 * BoardTextStyle.label.lineHeight)
        #expect(two.width < one.width && two.width > 40)
    }

    /// Writes the contact sheets and the sample board into `ZEUS_INK_OUT`; does nothing without it.
    @Test func writeEvidence() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let path = environment["ZEUS_INK_OUT"], !path.isEmpty else { return }
        print("Jakarta available: \(BoardFonts.jakartaAvailable)")
        let out = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

        func save(_ drawing: BoardDrawing, _ time: BoardTime, _ theme: BoardTheme, _ name: String, scale: Double) throws {
            let image = try #require(BoardRenderer.image(drawing, at: time, theme: theme, scale: scale))
            let data = try #require(BoardRenderer.png(image))
            try data.write(to: out.appendingPathComponent(name))
        }

        // Shuffled, so neighbours give no clue.
        var glyphs = InkGlyphs.all
        var random = InkRandom(seed: 2026)
        for index in stride(from: glyphs.count - 1, to: 0, by: -1) {
            glyphs.swapAt(index, Int(random.next() % UInt64(index + 1)))
        }
        func sheet(_ slice: ArraySlice<InkGlyph>, columns: Int, cell: BoardSize, first: Int) -> BoardDrawing {
            var inks: [BoardPlacedInk] = []
            var texts: [BoardPlacedText] = []
            for (offset, glyph) in slice.enumerated() {
                let x = Double(offset % columns) * cell.width
                let y = Double(offset / columns) * cell.height
                inks.append(ink(glyph.name, .glyph(glyph.name), x + 20, y + 24, cell.width - 40, cell.height - 40))
                texts.append(BoardPlacedText(id: "n\(offset)", text: "\(first + offset)", style: .tag,
                                             frame: BoardRect(x: x + 8, y: y + 4, width: 30, height: 18), cue: BoardCue(beat: 0)))
            }
            let rows = (slice.count + columns - 1) / columns
            return BoardDrawing(size: BoardSize(width: cell.width * Double(columns), height: cell.height * Double(rows) + 28),
                                beatCount: 1, inks: inks, texts: texts)
        }
        let full = sheet(glyphs[...], columns: 8, cell: BoardSize(width: 210, height: 180), first: 1)
        try save(full, .end(ofBeat: 0), .day, "contact-day.png", scale: 1.5)
        try save(full, .end(ofBeat: 0), .night, "contact-night.png", scale: 1.5)
        for start in stride(from: 0, to: glyphs.count, by: 12) {
            let slice = glyphs[start..<min(start + 12, glyphs.count)]
            try save(sheet(slice, columns: 4, cell: BoardSize(width: 300, height: 240), first: start + 1),
                     .end(ofBeat: 0), .day, "detail-\(start / 12 + 1).png", scale: 1.25)
        }
        let key = glyphs.enumerated().map { index, glyph in
            "\(index + 1) (row \(index / 8 + 1), column \(index % 8 + 1)): \(glyph.name)"
        }
        try (key.joined(separator: "\n") + "\n").write(to: out.appendingPathComponent("answer-key.txt"),
                                                     atomically: true, encoding: .utf8)

        try save(sampleBoard(), .end(ofBeat: 0), .day, "sample-beat1-day.png", scale: 1)
        try save(sampleBoard(), .end(ofBeat: 1), .day, "sample-day.png", scale: 1)
        try save(sampleBoard(), .end(ofBeat: 1), .night, "sample-night.png", scale: 1)
        try save(sampleBoard(), BoardTime(beat: 1, seconds: 0.35), .day, "sample-drawing-day.png", scale: 1)
    }
}
#endif
