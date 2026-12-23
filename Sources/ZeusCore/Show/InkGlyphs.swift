import Foundation

/// One named stroke (or set of strokes) of a glyph, in the glyph's own box.
public struct InkGlyphPart: Equatable, Sendable {
    public enum Kind: String, Sendable {
        /// The silhouette, drawn with the main pen.
        case main
        /// Finer lines inside it.
        case detail
        /// A closed region shaded with parallel lines.
        case hatch
        /// A filled spot.
        case solid
        /// A filled spot that is dark on both papers.
        case void
    }

    public var name: String
    public var kind: Kind
    public var commands: [InkCommand]
}

/// An original vector drawing built from ordered strokes: part order is the order the pen draws.
public struct InkGlyph: Equatable, Sendable {
    public var name: String
    /// The drawing box; y runs down.
    public var box: BoardSize
    public var parts: [InkGlyphPart]
    /// Named points in box coordinates for arrows and labels.
    public var anchors: [String: BoardPoint]
    /// A ball in the drawing, when it has one: a line from outside stops at its surface.
    public var disc: (centre: BoardPoint, radius: Double)? {
        name == "tiltedEarth" ? (BoardPoint(x: 60, y: 68), 46) : nil
    }

    /// The largest rectangle with the box's shape that fits in `frame`, centred.
    public func fitted(in frame: BoardRect) -> BoardRect {
        guard box.width > 0, box.height > 0 else { return frame }
        let scale = min(frame.width / box.width, frame.height / box.height)
        let width = box.width * scale
        let height = box.height * scale
        return BoardRect(x: frame.midX - width / 2, y: frame.midY - height / 2, width: width, height: height)
    }

    public func point(_ boxPoint: BoardPoint, in frame: BoardRect) -> BoardPoint {
        let target = fitted(in: frame)
        let scale = box.width > 0 ? target.width / box.width : 0
        return BoardPoint(x: target.minX + boxPoint.x * scale, y: target.minY + boxPoint.y * scale)
    }

    /// A named anchor placed on the sheet.
    public func anchor(_ name: String, in frame: BoardRect) -> BoardPoint? {
        anchors[name].map { point($0, in: frame) }
    }

    /// Parts that are the ground the drawing stands on: they stay put when the rest rises.
    public static let groundParts: Set<String> = ["road", "ground"]

    /// The top of the ground line in box coordinates, when the drawing has one.
    public var groundLine: Double? {
        anchors["ground"]?.y
    }

    /// Where a script's named part is, in box coordinates: an anchor, a part of the drawing (its
    /// middle), or "top", "bottom", "left", "right", "centre" of the drawing. Unknown names give nil.
    public func location(of name: String) -> BoardPoint? {
        let key = String(name.prefix(ShowLimits.glyphName)).lowercased()
        if let found = anchors.first(where: { $0.key.lowercased() == key }) { return found.value }
        var low = BoardPoint(x: .greatestFiniteMagnitude, y: .greatestFiniteMagnitude)
        var high = BoardPoint(x: -.greatestFiniteMagnitude, y: -.greatestFiniteMagnitude)
        for part in parts where part.name.lowercased() == key {
            for command in part.commands {
                let end: BoardPoint? = switch command {
                case .move(let p), .line(let p): p
                case .quad(_, let p): p
                case .cubic(_, _, let p): p
                case .close: nil
                }
                guard let end else { continue }
                low = BoardPoint(x: min(low.x, end.x), y: min(low.y, end.y))
                high = BoardPoint(x: max(high.x, end.x), y: max(high.y, end.y))
            }
        }
        if low.x <= high.x { return BoardPoint(x: (low.x + high.x) / 2, y: (low.y + high.y) / 2) }
        switch key {
        case "top": return BoardPoint(x: box.width / 2, y: 0)
        case "bottom": return BoardPoint(x: box.width / 2, y: box.height)
        case "left": return BoardPoint(x: 0, y: box.height / 2)
        case "right": return BoardPoint(x: box.width, y: box.height / 2)
        case "centre", "center": return BoardPoint(x: box.width / 2, y: box.height / 2)
        default: return nil
        }
    }

    /// Box commands moved onto the sheet.
    public func placed(_ commands: [InkCommand], in frame: BoardRect) -> [InkCommand] {
        commands.map { command in
            switch command {
            case .move(let p): .move(point(p, in: frame))
            case .line(let p): .line(point(p, in: frame))
            case .quad(let c, let p): .quad(control: point(c, in: frame), to: point(p, in: frame))
            case .cubic(let a, let b, let p):
                .cubic(control1: point(a, in: frame), control2: point(b, in: frame), to: point(p, in: frame))
            case .close: .close
            }
        }
    }
}

/// The built-in drawings. All original work for Zeus.
public enum InkGlyphs {
    public static var names: [String] { all.map(\.name) }

    /// Finds a glyph by name or a common other word for it, ignoring case, spaces, "-" and "_".
    public static func glyph(named name: String) -> InkGlyph? {
        let key = normalized(name)
        if let found = all.first(where: { normalized($0.name) == key }) { return found }
        guard let canonical = aliases[key] else { return nil }
        return all.first { $0.name == canonical }
    }

    private static func normalized(_ text: String) -> String {
        String(text.prefix(ShowLimits.glyphName)).lowercased().filter { $0.isLetter || $0.isNumber }
    }

    private static let aliases: [String: String] = [
        "car": "sportsCar", "roadster": "sportsCar", "tank": "airTank", "gascylinder": "airTank",
        "nozzle": "thrusterNozzle", "thruster": "thrusterNozzle", "tyre": "wheel", "tire": "wheel",
        "airfoil": "wing", "aerofoil": "wing", "jet": "jetEngine", "turbine": "jetEngine", "turbofan": "jetEngine",
        "prop": "propeller", "globe": "earth", "planet": "earth", "air": "atmosphere", "sky": "atmosphere",
        "ray": "lightRay", "mirror": "lightRay", "drop": "waterDrop", "water": "waterDrop",
        "carbondioxide": "co2", "oxygen": "o2", "sugar": "glucose", "rna": "mrna", "germ": "virus",
        "neurone": "neuron", "nerve": "neuron", "cpu": "chip", "processor": "chip", "smartphone": "phone",
        "computer": "laptop", "db": "database", "packet": "networkPacket", "token": "tokenBlock",
        "tokens": "tokenBlock", "coins": "coinStack", "money": "coinStack", "growth": "growthCurve",
        "chart": "growthCurve", "home": "house", "human": "person", "magnetism": "magnet", "cog": "gear",
        "snow": "snowball", "earthaxis": "tiltedEarth", "neuralnetwork": "network",
        "model": "network", "vaccine": "syringe", "needle": "syringe", "antibodies": "antibody",
        "spike": "spikeProtein", "protein": "spikeProtein",
    ]

    public static let all: [InkGlyph] = vehicles + flight + nature + lifeScience + technology + things + teaching

    // MARK: - Vehicles and hardware

    private static let vehicles: [InkGlyph] = [sportsCar, airTank, thrusterNozzle, wheel]

    private static var sportsCar: InkGlyph {
        let body: String = "M 9 60 C 3 59 2 50 7 46 C 16 39 36 34 62 32 C 76 22 92 13 114 13 C 134 13 152 20 170 30 "
            + "C 180 31 188 30 195 27 C 199 36 199 50 193 58 L 177 60 C 177 47 168 37 155 37 C 142 37 133 47 133 60 "
            + "L 68 60 C 68 47 59 37 46 37 C 33 37 24 47 24 60 Z"
        var parts: [InkGlyphPart] = [
            main("body", body),
            main("window", "M 70 32 C 82 23 95 18 112 18 C 128 18 141 23 153 30 Z"),
            detail("pillar", "M 112 18 L 115 31"),
            detail("door", "M 76 35 C 70 42 70 50 73 55 L 127 55 C 132 48 133 40 128 33"),
            detail("handle", "M 115 38 L 124 38"),
            detail("headlight", "M 8 47 C 14 42 22 41 29 42 C 22 47 15 48 8 47"),
            detail("taillight", "M 186 35 L 196 36 M 188 40 L 196 41"),
            detail("mirror", "M 74 32 L 68 28 L 77 26"),
            detail("sill", "M 74 61 L 127 61"),
        ]
        for (name, x) in [("frontWheel", 46.0), ("rearWheel", 155.0)] {
            parts.append(main(name, circle(x, 60, 17)))
            parts.append(hatch(name + "Tyre", circle(x, 60, 17) + circle(x, 60, 10)))
            parts.append(detail(name + "Rim", circle(x, 60, 10)))
            parts.append(detail(name + "Spokes", spokes(x, 60, 3, 10, 5, -90)))
        }
        parts.append(detail("road", "M 2 79 L 198 79"))
        return glyph("sportsCar", 200, 84, parts,
                     ["nose": (4, 50), "tail": (197, 40), "roof": (114, 13), "underside": (100, 61),
                      "underFront": (72, 61), "underRear": (130, 61), "cabin": (142, 34), "floor": (100, 52),
                      "front": (30, 46), "rear": (170, 48), "ground": (100, 79), "centre": (100, 40),
                      "top": (100, 8), "bottom": (100, 80)])
    }

    private static var airTank: InkGlyph {
        let shell: String = "M 30 34 L 98 34 C 114 34 122 44 122 57 C 122 70 114 80 98 80 L 30 80 "
            + "C 14 80 6 70 6 57 C 6 44 14 34 30 34 Z"
        return glyph("airTank", 144, 88, [
            main("shell", shell),
            detail("seams", "M 31 34 C 24 46 24 68 31 80 M 97 34 C 104 46 104 68 97 80"),
            detail("straps", "M 45 34 L 45 80 M 52 34 L 52 80 M 76 34 L 76 80 M 83 34 L 83 80"),
            main("valve", "M 122 52 L 132 52 L 132 62 L 122 62"),
            main("handwheel", "M 138 45 L 138 69"),
            detail("stem", "M 132 57 L 138 57"),
            main("gaugeStem", "M 64 34 L 64 26"),
            main("gauge", circle(64, 14, 12)),
            detail("gaugeTicks", spokes(64, 14, 8.5, 11, 7, 150, 40)),
            detail("needle", "M 64 14 L 70 8"),
            solid("needleHub", circle(64, 14, 1.8)),
            hatch("shade", "M 12 69 C 40 75 88 75 116 69 C 112 76 106 80 98 80 L 30 80 C 22 80 15 75 12 69 Z"),
        ], ["outlet": (138, 57), "gauge": (64, 14), "top": (64, 2), "bottom": (64, 80)])
    }

    private static var thrusterNozzle: InkGlyph {
        // A cut through a converging and diverging nozzle: gas speeds up, so the arrows grow.
        let left: String = "M 24 8 L 24 40 C 24 54 44 58 44 68 C 44 84 22 108 12 132 L 2 132 C 10 102 34 84 34 68 "
            + "C 34 58 12 56 12 40 L 12 8 Z"
        let right: String = "M 86 8 L 86 40 C 86 54 66 58 66 68 C 66 84 88 108 98 132 L 108 132 C 100 102 76 84 76 68 "
            + "C 76 58 98 56 98 40 L 98 8 Z"
        return glyph("thrusterNozzle", 110, 168, [
            main("leftWall", left),
            hatch("leftSection", left),
            main("rightWall", right),
            hatch("rightSection", right),
            detail("cap", "M 24 8 L 86 8"),
            main("inflow", "M 40 16 L 40 34 M 55 16 L 55 34 M 70 16 L 70 34"),
            detail("inflowHeads", "M 36 29 L 40 35 L 44 29 M 51 29 L 55 35 L 59 29 M 66 29 L 70 35 L 74 29"),
            main("throatFlow", "M 55 54 L 55 86"),
            solid("throatHead", "M 49 83 L 55 96 L 61 83 Z"),
            main("jet", "M 55 108 L 55 156 M 42 110 L 30 150 M 68 110 L 80 150"),
            solid("jetHeads", "M 48 153 L 55 167 L 62 153 Z M 24 146 L 27 162 L 37 150 Z M 86 146 L 83 162 L 73 150 Z"),
        ], ["inlet": (55, 8), "throat": (55, 68), "exit": (55, 132), "exhaust": (55, 164)])
    }

    private static var wheel: InkGlyph {
        var parts: [InkGlyphPart] = [
            main("tyre", circle(50, 50, 47)),
            main("tyreInner", circle(50, 50, 34)),
            hatch("rubber", circle(50, 50, 47) + circle(50, 50, 34)),
            detail("rim", circle(50, 50, 30)),
            main("hub", circle(50, 50, 9)),
            solid("axle", circle(50, 50, 3)),
        ]
        for i in 0..<5 {
            let a: Double = -90 + Double(i) * 72
            let left: String = "M " + polar(50, 50, 10, a - 20) + " L " + polar(50, 50, 29, a - 8)
            let right: String = " M " + polar(50, 50, 10, a + 20) + " L " + polar(50, 50, 29, a + 8)
            parts.append(detail("spoke", left + right))
            parts.append(solid("nut", circle(50 + 15 * cos((a + 36) * .pi / 180), 50 + 15 * sin((a + 36) * .pi / 180), 1.6)))
        }
        return glyph("wheel", 100, 100, parts, ["hub": (50, 50), "top": (50, 3), "bottom": (50, 97)])
    }

    // MARK: - Flight

    private static let flight: [InkGlyph] = [wing, fan, jetEngine, propeller, rocket]

    private static var wing: InkGlyph {
        let foil: String = "M 26 66 C 26 50 48 40 76 43 C 106 46 138 62 170 73 C 132 74 80 76 50 76 C 34 76 26 73 26 66 Z"
        return glyph("wing", 190, 112, [
            main("airfoil", foil),
            hatch("section", foil),
            detail("chord", "M 27 67 L 170 73"),
            detail("overFlow", "M 4 46 C 34 44 46 24 82 24 C 122 24 146 50 186 58"),
            detail("overArrow", "M 177 50 L 187 58 L 175 61"),
            detail("highFlow", "M 4 26 C 34 26 50 7 84 7 C 122 7 148 28 186 32"),
            detail("highArrow", "M 177 25 L 187 32 L 176 37"),
            detail("underFlow", "M 4 88 C 50 88 130 86 186 86"),
            detail("underArrow", "M 176 80 L 187 86 L 176 92"),
            detail("lowFlow", "M 4 104 L 186 103"),
            detail("lowArrow", "M 176 97 L 187 103 L 176 109"),
        ], ["leadingEdge": (26, 66), "trailingEdge": (170, 73), "top": (80, 43), "bottom": (90, 76)])
    }

    private static var fan: InkGlyph {
        var parts: [InkGlyphPart] = [
            main("cage", circle(50, 44, 42)),
            detail("innerRing", circle(50, 44, 36)),
        ]
        for i in 0..<3 {
            let a: Double = -90 + Double(i) * 120
            let blade: String = "M " + polar(50, 44, 8, a - 25)
                + " C " + polar(50, 44, 30, a - 38) + " " + polar(50, 44, 40, a - 6) + " " + polar(50, 44, 31, a + 22)
                + " C " + polar(50, 44, 24, a + 40) + " " + polar(50, 44, 13, a + 40) + " " + polar(50, 44, 8, a + 30)
            parts.append(main("blade", blade))
            parts.append(hatch("bladeShade", blade + " Z"))
        }
        parts.append(main("hub", circle(50, 44, 8)))
        parts.append(solid("boss", circle(50, 44, 3)))
        parts.append(detail("guard", spokes(50, 44, 36, 42, 12, 15)))
        parts.append(main("neck", "M 45 86 L 44 108 M 55 86 L 56 108"))
        parts.append(main("base", "M 24 118 C 24 110 34 108 50 108 C 66 108 76 110 76 118 Z"))
        parts.append(detail("switches", "M 40 114 L 44 114 M 50 114 L 54 114 M 60 114 L 64 114"))
        return glyph("fan", 100, 122, parts, ["hub": (50, 44), "front": (92, 44), "back": (8, 44)])
    }

    private static var jetEngine: InkGlyph {
        let top: String = "M 30 26 C 34 18 50 16 74 17 C 112 18 148 26 172 39 L 170 44 C 140 36 100 31 64 31 C 48 31 34 32 30 26 Z"
        let bottom: String = "M 30 98 C 34 106 50 108 74 107 C 112 106 148 98 172 85 L 170 80 C 140 88 100 93 64 93 C 48 93 34 92 30 98 Z"
        var parts: [InkGlyphPart] = [
            main("pylon", "M 72 17 L 92 3 L 150 3 L 126 23"),
            hatch("pylonShade", "M 72 17 L 92 3 L 150 3 L 126 23 L 100 19 Z"),
            main("cowlTop", top),
            hatch("cowlShadeTop", top),
            main("cowlBottom", bottom),
            hatch("cowlShadeBottom", bottom),
            main("spinner", "M 46 50 C 33 52 22 58 18 62 C 22 66 33 72 46 74 Z"),
            main("fan", "M 46 32 L 56 32 C 52 48 52 76 56 92 L 46 92 C 50 76 50 48 46 32 Z"),
            detail("fanBlades", "M 44 40 L 58 36 M 44 48 L 56 44 M 44 82 L 56 78 M 44 90 L 58 86"),
            main("core", "M 56 47 C 80 49 96 53 104 53 M 56 77 C 80 75 96 71 104 71"),
        ]
        // Rows of blades that get shorter as the air is squeezed.
        var compressor: String = ""
        for i in 0..<6 {
            let x: Double = 61 + Double(i) * 6.5
            let tip: Double = 36 + Double(i) * 2.4
            compressor += "M \(x) \(tip) L \(x + 2) 57 M \(x) \(124 - tip) L \(x + 2) 67 "
        }
        parts.append(main("compressor", compressor))
        parts.append(main("combustor", "M 103 38 L 124 36 L 126 55 L 103 53 Z M 103 86 L 124 88 L 126 69 L 103 71 Z"))
        parts.append(detail("flames", "M 107 46 L 122 41 L 115 46 L 124 48 L 114 50 M 107 78 L 122 83 L 115 78 L 124 76 L 114 74"))
        parts.append(main("turbine", "M 131 37 L 133 57 M 140 41 L 142 57 M 131 87 L 133 67 M 140 83 L 142 67"))
        parts.append(main("cone", "M 146 54 C 160 56 176 60 188 62 C 176 64 160 68 146 70 Z"))
        parts.append(detail("shaft", "M 56 58 L 146 58 M 56 66 L 146 66"))
        parts.append(detail("intake", "M 1 46 L 17 46 M 11 42 L 18 46 L 11 50 M 1 78 L 17 78 M 11 74 L 18 78 L 11 82"))
        parts.append(detail("exhaust", "M 176 48 L 198 46 M 191 42 L 199 46 L 192 51 M 176 76 L 198 78 M 191 82 L 199 78 L 192 73"))
        return glyph("jetEngine", 200, 110, parts,
                     ["intake": (20, 62), "fan": (51, 32), "compressor": (78, 40), "combustor": (114, 37),
                      "turbine": (136, 39), "exhaust": (190, 62)])
    }

    private static var propeller: InkGlyph {
        var parts: [InkGlyphPart] = []
        for i in 0..<3 {
            let a: Double = -90 + Double(i) * 120
            let blade: String = "M " + polar(50, 50, 11, a - 26)
                + " C " + polar(50, 50, 28, a - 20) + " " + polar(50, 50, 40, a - 13) + " " + polar(50, 50, 48, a - 3)
                + " C " + polar(50, 50, 50, a + 3) + " " + polar(50, 50, 46, a + 9) + " " + polar(50, 50, 38, a + 10)
                + " C " + polar(50, 50, 26, a + 12) + " " + polar(50, 50, 17, a + 16) + " " + polar(50, 50, 11, a + 24)
            parts.append(main("blade", blade))
            let stripe: String = "M " + polar(50, 50, 39, a - 12) + " L " + polar(50, 50, 39, a + 9)
            parts.append(detail("tipStripe", stripe))
            parts.append(detail("twist", "M " + polar(50, 50, 14, a) + " Q " + polar(50, 50, 28, a + 6) + " " + polar(50, 50, 36, a - 2)))
        }
        parts.append(main("spinner", circle(50, 50, 11)))
        parts.append(detail("boss", circle(50, 50, 5)))
        parts.append(solid("shaft", circle(50, 50, 2)))
        parts.append(detail("spin", arc(50, 50, 47, -52, -14) + " M " + polar(50, 50, 43, -22) + " L "
                            + polar(50, 50, 47, -13) + " L " + polar(50, 50, 52, -21)))
        return glyph("propeller", 100, 100, parts, ["hub": (50, 50), "tip": (50, 2)])
    }

    private static var rocket: InkGlyph {
        let hull: String = "M 40 2 C 54 14 58 30 58 46 L 56 92 L 24 92 L 22 46 C 22 30 26 14 40 2 Z"
        return glyph("rocket", 80, 130, [
            main("hull", hull),
            detail("noseSeam", "M 27 22 C 34 26 46 26 53 22"),
            main("porthole", circle(40, 44, 10)),
            detail("portholeInner", circle(40, 44, 6.5)),
            main("leftFin", "M 23 66 C 10 74 6 88 6 104 L 24 90"),
            main("rightFin", "M 57 66 C 70 74 74 88 74 104 L 56 90"),
            main("engine", "M 30 92 L 26 102 L 54 102 L 50 92"),
            detail("centreFin", "M 40 70 L 40 92"),
            main("flame", "M 29 103 C 24 114 34 118 36 128 C 40 120 42 118 44 122 C 48 114 56 112 51 103"),
            detail("core", "M 35 104 C 34 110 40 112 40 118 C 42 112 46 110 45 104"),
            hatch("shade", "M 40 2 C 54 14 58 30 58 46 L 56 92 L 47 92 L 49 46 C 49 28 46 14 40 2 Z"),
        ], ["nose": (40, 2), "engine": (40, 102), "flame": (40, 126)])
    }

    // MARK: - Sky, earth and light

    private static let nature: [InkGlyph] = [sun, earth, atmosphere, cloud, lightRay, prism, waterDrop, leaf, tree, star, blackHole]

    private static var sun: InkGlyph {
        var rays: String = ""
        for i in 0..<12 {
            let a: Double = Double(i) * 30
            let outer: Double = i % 2 == 0 ? 49 : 41
            rays += "M " + polar(50, 50, 30, a) + " L " + polar(50, 50, outer, a) + " "
        }
        return glyph("sun", 100, 100, [
            main("disc", circle(50, 50, 23)),
            main("rays", rays),
            detail("shade", arc(50, 50, 17, 10, 100)),
            detail("shade2", arc(50, 50, 12, 20, 85)),
        ], ["centre": (50, 50), "bottom": (50, 73), "right": (73, 50)])
    }

    private static var earth: InkGlyph {
        let africa: String = "M 43 39 C 50 34 58 37 64 38 C 68 39 69 45 72 49 C 75 52 80 49 81 52 C 78 56 74 60 73 64 "
            + "C 73 69 70 72 67 76 C 64 83 59 88 56 83 C 53 77 57 70 53 65 C 51 62 52 59 48 59 C 42 60 36 61 34 55 "
            + "C 32 48 36 42 43 39 Z"
        let eurasia: String = "M 40 33 C 39 28 43 26 47 27 C 47 23 51 22 53 24 C 55 18 62 14 66 9 C 75 11 85 18 90 27 "
            + "C 86 29 85 34 88 40 C 85 45 82 42 80 37 C 76 36 74 41 76 46 C 72 47 68 40 66 36 C 62 37 60 33 56 34 "
            + "C 54 31 51 33 50 36 C 48 32 45 31 43 34 Z"
        let america: String = "M 5 40 C 11 39 14 45 20 46 C 27 49 30 54 26 58 C 22 62 22 68 19 72 C 17 77 15 79 15 84 C 8 76 3 64 3 52 Z"
        return glyph("earth", 100, 100, [
            main("globe", circle(50, 50, 47)),
            main("africa", africa),
            hatch("africaShade", africa),
            main("eurasia", eurasia),
            hatch("eurasiaShade", eurasia),
            main("america", america),
            hatch("americaShade", america),
            detail("island", "M 73 73 C 76 70 77 76 73 81 C 71 79 71 75 73 73 Z M 22 18 C 26 12 34 11 36 15 C 33 21 28 24 25 22 Z"),
        ], ["centre": (50, 50), "surface": (50, 3), "bottom": (50, 97)])
    }

    private static var atmosphere: InkGlyph {
        var dots: [InkGlyphPart] = []
        let spots: [(Double, Double)] = [(40, 80), (64, 72), (116, 70), (140, 82), (98, 64), (56, 59), (126, 53), (84, 45), (30, 67), (150, 66), (104, 38), (58, 34), (132, 28), (90, 79)]
        for (x, y) in spots { dots.append(solid("molecule", circle(x, y, 1.9))) }
        let ground: String = "M 2 118 C 45 90 135 90 178 118 Z"
        return glyph("atmosphere", 180, 120, [
            main("ground", ground),
            hatch("soil", ground),
            detail("low", "M 2 92 C 48 58 132 58 178 92"),
            detail("middle", "M 2 66 C 48 30 132 30 178 66"),
            detail("high", "M 2 40 C 48 2 132 2 178 40"),
        ] + dots, ["surface": (90, 97), "top": (90, 12), "lower": (90, 76)])
    }

    private static var cloud: InkGlyph {
        let outline: String = "M 30 76 C 10 78 4 54 26 49 C 22 30 46 20 59 33 C 64 8 108 6 113 36 "
            + "C 130 28 147 42 137 55 C 154 58 150 78 130 76 Z"
        return glyph("cloud", 160, 90, [
            main("outline", outline),
            detail("puffs", "M 59 33 C 64 36 67 40 68 45 M 113 36 C 113 43 109 48 104 51 M 137 55 C 132 56 128 58 126 62"),
            hatch("belly", "M 16 66 C 50 70 110 70 147 64 C 146 72 140 77 130 76 L 30 76 C 23 77 18 72 16 66 Z"),
        ], ["top": (86, 12), "bottom": (80, 76)])
    }

    private static var lightRay: InkGlyph {
        glyph("lightRay", 160, 110, [
            main("mirror", "M 8 88 L 152 88"),
            hatch("backing", "M 8 90 L 152 90 L 152 102 L 8 102 Z"),
            detail("normal", "M 80 84 L 80 74 M 80 66 L 80 56 M 80 48 L 80 38 M 80 30 L 80 20 M 80 12 L 80 6"),
            main("incoming", "M 16 16 L 80 87"),
            solid("incomingHead", "M 54 58 L 40 51 L 47 45 Z"),
            main("outgoing", "M 80 87 L 144 16"),
            solid("outgoingHead", "M 118 45 L 111 59 L 104 52 Z"),
            detail("angleIn", arc(80, 87, 30, -132, -90)),
            detail("angleOut", arc(80, 87, 34, -90, -48)),
        ], ["source": (16, 16), "hit": (80, 88), "end": (144, 16)])
    }

    private static var prism: InkGlyph {
        glyph("prism", 170, 110, [
            main("front", "M 74 14 L 118 92 L 30 92 Z"),
            main("depth", "M 74 14 L 90 6 L 134 82 L 118 92"),
            detail("edge", "M 134 82 L 122 83"),
            hatch("side", "M 74 14 L 90 6 L 134 82 L 118 92 Z"),
            main("beam", "M 2 68 L 51 56"),
            detail("beamHead", "M 24 58 L 33 60 L 26 67"),
            detail("inside", "M 51 56 L 96 57"),
            detail("red", "M 97 55 L 168 46"),
            detail("orange", "M 99 58 L 168 58"),
            detail("yellow", "M 100 60 L 168 71"),
            detail("blue", "M 102 63 L 168 85"),
            detail("violet", "M 103 66 L 168 99"),
        ], ["entry": (51, 56), "exit": (100, 60), "white": (2, 68), "spectrum": (168, 72)])
    }

    private static var waterDrop: InkGlyph {
        let drop: String = "M 40 4 C 48 28 72 52 72 76 C 72 96 58 108 40 108 C 22 108 8 96 8 76 C 8 52 32 28 40 4 Z"
        return glyph("waterDrop", 80, 112, [
            main("drop", drop),
            detail("shine", "M 20 72 C 19 84 25 94 35 97"),
            detail("shine2", "M 24 63 L 27 57"),
            hatch("shade", "M 72 76 C 72 96 58 108 40 108 C 56 100 66 90 64 66 C 69 70 72 72 72 76 Z"),
        ], ["top": (40, 4), "centre": (40, 74), "bottom": (40, 108)])
    }

    private static var leaf: InkGlyph {
        let blade: String = "M 20 92 C 10 60 30 28 66 18 C 90 12 108 12 126 4 C 124 26 122 58 98 80 C 76 100 44 104 20 92 Z"
        return glyph("leaf", 134, 116, [
            main("blade", blade),
            main("stem", "M 20 92 C 14 98 10 104 4 112"),
            main("midrib", "M 20 92 C 50 72 82 42 122 8"),
            detail("veinsUp", "M 38 79 C 33 66 34 56 38 46 M 56 65 C 51 50 54 38 61 29 M 76 49 C 72 37 76 29 82 22 M 95 32 C 93 26 96 21 100 17"),
            detail("veinsDown", "M 38 79 C 54 84 66 83 78 80 M 56 65 C 74 70 88 67 100 62 M 76 49 C 90 52 101 49 112 43 M 95 32 C 104 33 112 30 119 25"),
        ], ["tip": (126, 4), "stem": (4, 112), "surface": (66, 50)])
    }

    private static var tree: InkGlyph {
        let crown: String = "M 34 70 C 14 74 2 54 18 44 C 8 26 30 12 44 20 C 48 2 80 0 86 18 C 104 10 120 30 108 44 "
            + "C 124 56 110 76 90 70 C 84 82 64 82 58 72 C 52 80 38 80 34 70 Z"
        return glyph("tree", 122, 132, [
            main("trunk", "M 53 76 C 56 96 54 112 42 124 M 71 76 C 68 96 70 112 82 124"),
            main("crown", crown),
            detail("branches", "M 62 112 L 62 76 M 62 96 C 54 88 48 86 42 76 M 62 90 C 70 84 76 82 82 74"),
            detail("leaves", "M 30 40 Q 36 34 42 40 M 70 28 Q 76 22 82 28 M 82 52 Q 90 48 94 54 M 46 56 Q 52 52 56 58"),
            detail("bark", "M 59 118 L 60 104 M 68 116 L 66 108"),
            detail("ground", "M 16 126 C 40 122 84 122 110 126"),
            hatch("trunkShade", "M 71 76 C 68 96 70 112 82 124 L 72 124 C 66 110 64 94 65 76 Z"),
        ], ["crown": (62, 36), "trunk": (62, 100), "roots": (62, 124)])
    }

    private static var star: InkGlyph {
        var outline: String = "M " + polar(50, 53, 49, -90)
        var facets: String = ""
        for i in 0..<5 {
            let a: Double = -90 + Double(i) * 72
            outline += " L " + polar(50, 53, 20, a + 36) + " L " + polar(50, 53, 49, a + 72)
            facets += "M 50 53 L " + polar(50, 53, 49, a) + " "
        }
        var shade: String = ""
        for i in 0..<5 {
            let a: Double = -90 + Double(i) * 72
            shade += "M 50 53 L " + polar(50, 53, 49, a) + " L " + polar(50, 53, 20, a + 36) + " Z "
        }
        return glyph("star", 100, 98, [
            main("outline", outline + " Z"),
            detail("facets", facets),
            hatch("shade", shade),
        ], ["centre": (50, 53), "top": (50, 4)])
    }

    private static var blackHole: InkGlyph {
        // The black sphere is filled above and below the disc, so the disc reads as passing in front.
        let cap: String = "M 60 68 C 57 44 70 34 90 34 C 110 34 123 44 120 68 C 100 72 80 72 60 68 Z"
        let chin: String = "M 64 82 C 80 85 100 85 116 82 C 110 92 101 95 90 95 C 79 95 70 92 64 82 Z"
        return glyph("blackHole", 180, 130, [
            main("haloOuter", "M 40 68 C 34 28 58 10 90 10 C 122 10 146 28 140 68"),
            main("haloInner", "M 50 66 C 46 36 66 23 90 23 C 114 23 134 36 130 66"),
            detail("haloLines", "M 45 66 C 40 31 62 16 90 16 C 118 16 140 31 135 66"),
            dark("horizon", cap),
            dark("shadow", chin),
            main("horizonEdge", cap + " " + chin),
            main("diskFar", "M 40 68 C 20 69 4 71 2 75 C 20 72 40 71 60 72 C 80 75 100 75 120 72 C 140 71 160 72 178 75 C 176 71 160 69 140 68"),
            main("diskNear", "M 2 75 C 10 84 46 80 90 80 C 134 80 170 84 178 75"),
            detail("streaks", "M 16 76 C 40 74 60 76 90 77 C 120 76 140 74 164 76 M 30 78 C 50 77 70 79 90 79 M 110 79 C 128 78 140 77 154 78"),
            detail("underHalo", "M 52 86 C 58 112 122 112 128 86 M 60 89 C 68 104 112 104 120 89"),
            detail("stars", "M 12 22 L 12 34 M 6 28 L 18 28 M 164 14 L 164 24 M 159 19 L 169 19 M 20 110 L 20 118 M 16 114 L 24 114 M 160 104 L 160 116 M 154 110 L 166 110"),
        ], ["horizon": (90, 52), "disk": (176, 75), "top": (90, 10)])
    }

    // MARK: - Life and chemistry

    private static let lifeScience: [InkGlyph] = [eye, co2, o2, glucose, cell, mrna, virus, heart, brain, neuron]

    private static var eye: InkGlyph {
        // Lashes start on the upper lid and sweep outwards.
        let lashes: String = "M 22 39 Q 17 33 12 31 M 38 29 Q 35 21 30 17 M 55 24 Q 54 15 51 10 M 74 22 Q 75 13 74 8 "
            + "M 94 24 Q 97 15 99 11 M 112 30 Q 118 23 122 19 M 129 39 Q 136 34 141 32"
        return glyph("eye", 150, 100, [
            main("upperLid", "M 6 56 C 34 18 108 14 144 52"),
            main("lowerLid", "M 6 56 C 40 90 108 90 144 52"),
            main("lashes", lashes),
            detail("lidFold", "M 16 58 C 44 31 104 27 134 53"),
            main("iris", circle(76, 57, 22)),
            detail("irisLines", spokes(76, 57, 13, 20, 14, 8)),
            dark("pupil", "M 76 47 C 82 47 86 51 86 57 C 86 63 82 67 76 67 C 70 67 66 63 66 57 C 66 55 67 53 68 52 C 72 56 78 52 74 47 Z"),
            detail("brow", "M 20 12 C 50 -1 100 -1 134 14"),
        ], ["pupil": (76, 57), "cornea": (98, 57), "front": (6, 56)])
    }

    private static var co2: InkGlyph {
        glyph("co2", 160, 64, [
            main("leftOxygen", circle(27, 32, 25)),
            main("carbon", circle(80, 32, 19)),
            main("rightOxygen", circle(133, 32, 25)),
            main("bonds", "M 52 27 L 62 27 M 52 37 L 62 37 M 98 27 L 108 27 M 98 37 L 108 37"),
            main("letters", lettering("O", 27, 32, 18) + lettering("C", 80, 32, 16) + lettering("O", 133, 32, 18)),
            hatch("carbonShade", circle(80, 32, 19) + circle(80, 32, 12)),
        ], ["carbon": (80, 32), "left": (2, 32), "right": (158, 32)])
    }

    private static var o2: InkGlyph {
        glyph("o2", 132, 64, [
            main("first", circle(29, 32, 27)),
            main("second", circle(103, 32, 27)),
            main("letters", lettering("O", 29, 32, 21) + lettering("O", 103, 32, 21)),
            main("bonds", "M 55 26 L 77 26 M 55 38 L 77 38"),
            detail("shine", arc(29, 32, 21, 195, 255) + " " + arc(103, 32, 21, 195, 255)),
        ], ["centre": (66, 32), "left": (2, 32), "right": (130, 32)])
    }

    private static var glucose: InkGlyph {
        glyph("glucose", 170, 124, [
            main("ring", "M 40 62 L 62 40 L 100 40 M 120 45 L 138 62 L 114 84 L 62 84 L 40 62"),
            solid("front", "M 62 82 L 114 82 L 114 88 L 62 88 Z"),
            solid("leftWedge", "M 40 61 L 64 82 L 61 88 Z"),
            solid("rightWedge", "M 138 61 L 114 82 L 115 88 Z"),
            main("ringOxygen", lettering("O", 110, 40, 15)),
            main("arm", "M 62 40 L 62 22"),
            main("methanol", lettering("CH2OH", 71, 11, 13)),
            main("bonds", "M 40 62 L 27 62 M 138 62 L 143 62 M 62 84 L 62 100 M 114 84 L 114 100"),
            main("hydroxyls", lettering("HO", 14, 62, 13) + lettering("OH", 156, 62, 13)
                + lettering("OH", 62, 111, 13) + lettering("OH", 114, 111, 13)),
        ], ["ring": (88, 62), "top": (71, 2), "bottom": (88, 118)])
    }

    private static var cell: InkGlyph {
        let membrane: String = "M 12 52 C 12 22 42 6 82 8 C 124 4 170 22 166 56 C 172 92 132 114 90 110 C 48 116 8 90 12 52 Z"
        let inner: String = "M 17 53 C 17 26 44 12 82 13 C 122 9 164 26 161 56 C 166 88 130 108 90 105 C 50 110 14 87 17 53 Z"
        var dots: [InkGlyphPart] = []
        for (x, y) in [(42.0, 62.0), (100.0, 24.0), (146.0, 66.0), (68.0, 92.0), (30.0, 46.0), (128.0, 96.0)] {
            dots.append(solid("ribosome", circle(x, y, 2)))
        }
        let parts: [InkGlyphPart] = [
            main("membrane", membrane),
            detail("innerMembrane", inner),
            main("nucleus", circle(82, 56, 25)),
            detail("nuclearRing", circle(82, 56, 21)),
            solid("nucleolus", circle(89, 50, 6)),
            detail("chromatin", "M 68 58 C 74 52 74 70 82 64 C 88 58 92 72 96 62"),
            main("mitochondrion", oval(134, 40, 19, 11, 30)),
            detail("cristae", "M 122 34 L 128 40 L 130 34 L 137 46 L 140 40 L 146 48"),
            main("mitochondrion2", oval(52, 90, 17, 10, -15)),
            detail("cristae2", "M 40 92 L 46 86 L 50 94 L 55 84 L 59 92 L 64 86"),
            detail("reticulum", "M 110 68 C 118 72 114 80 122 84 M 116 62 C 126 68 120 76 132 80 M 106 76 C 112 80 108 86 114 90"),
            main("vesicle", circle(46, 36, 9)),
        ]
        return glyph("cell", 180, 118, parts + dots,
                     ["nucleus": (82, 56), "membrane": (90, 8), "mitochondrion": (134, 40), "cytoplasm": (130, 82)])
    }

    private static var mrna: InkGlyph {
        let backbone: String = "M 8 44 C 28 8 52 8 72 36 C 92 64 116 64 136 36 C 150 16 166 14 186 26"
        var ticks: String = ""
        var letters: String = ""
        let bases: [(Double, Double, Double, String)] = [
            (22, 24, 30, "A"), (40, 16, 30, "U"), (58, 21, 30, "G"), (76, 42, 30, "G"), (94, 55, 26, "C"),
            (112, 56, 26, "A"), (130, 44, 30, "U"), (148, 24, 32, "G"), (168, 19, 32, "C"),
        ]
        for (x, y, drop, base) in bases {
            ticks += "M \(x) \(y) L \(x) \(y + drop) "
            letters += lettering(base, x, y + drop + 10, 11)
        }
        return glyph("mrna", 194, 102, [
            main("backbone", backbone),
            main("cap", circle(8, 45, 6)),
            main("bases", ticks),
            detail("letters", letters),
        ], ["start": (8, 44), "end": (186, 26), "middle": (94, 55)])
    }

    private static var virus: InkGlyph {
        var parts: [InkGlyphPart] = [main("envelope", circle(60, 60, 34))]
        for i in 0..<12 {
            let a: Double = Double(i) * 30 + 8
            parts.append(main("spike", "M " + polar(60, 60, 34, a) + " L " + polar(60, 60, 49, a)))
            let cap: String = "M " + polar(60, 60, 50, a - 6) + " Q " + polar(60, 60, 60, a) + " " + polar(60, 60, 50, a + 6)
            parts.append(main("spikeHead", cap + " Z"))
        }
        parts.append(detail("genome", "M 42 56 C 46 40 60 44 58 56 C 56 68 70 68 70 56 C 70 46 82 50 78 64 C 74 78 56 84 50 72"))
        for (x, y) in [(46.0, 72.0), (68.0, 40.0), (76.0, 76.0), (50.0, 36.0)] {
            parts.append(detail("protein", circle(x, y, 3.5)))
        }
        parts.append(detail("shade", arc(60, 60, 28, 20, 110)))
        return glyph("virus", 120, 120, parts, ["centre": (60, 60), "spike": (60, 6)])
    }

    private static var heart: InkGlyph {
        let outline: String = "M 60 30 C 52 4 6 4 8 40 C 10 66 40 82 60 104 C 80 82 110 66 112 40 C 114 4 68 4 60 30 Z"
        return glyph("heart", 120, 108, [
            main("outline", outline),
            detail("shine", "M 20 40 C 19 26 29 17 40 18"),
            main("pulse", "M 2 56 L 34 56 L 42 44 L 52 74 L 62 34 L 72 64 L 79 56 L 118 56"),
            hatch("shade", "M 112 40 C 110 66 80 82 60 104 C 72 84 98 66 100 36 C 108 36 112 34 112 40 Z"),
        ], ["centre": (60, 56), "top": (60, 30), "bottom": (60, 104)])
    }

    private static var brain: InkGlyph {
        let outline: String = "M 24 70 C 8 68 4 52 14 44 C 8 30 22 18 34 20 C 38 8 58 4 68 11 C 78 2 100 4 106 15 "
            + "C 120 11 134 22 132 34 C 145 40 146 58 134 65 C 136 76 124 82 114 78 C 108 72 96 74 90 78 "
            + "C 80 90 56 90 46 82 C 36 86 26 80 24 70 Z"
        let cerebellum: String = "M 100 77 C 106 72 130 74 134 80 C 136 94 108 102 98 90 C 96 86 96 80 100 77 Z"
        return glyph("brain", 148, 112, [
            main("cortex", outline),
            main("cerebellum", cerebellum),
            detail("folia", "M 100 83 C 110 86 122 85 133 82 M 100 89 C 108 93 120 92 129 88 M 104 79 C 112 81 120 79 128 78"),
            main("stem", "M 82 84 C 88 92 88 100 86 108 M 97 86 C 97 94 98 100 100 106"),
            main("lateralFissure", "M 40 66 C 52 56 68 62 80 52 C 88 45 98 46 104 40"),
            main("centralSulcus", "M 74 9 C 66 18 80 26 70 34 C 62 40 74 46 68 56"),
            detail("frontalFolds", "M 14 44 C 24 40 22 52 34 50 C 42 48 38 38 48 36 M 34 20 C 34 30 46 26 48 36 C 50 44 60 42 58 52 M 55 10 C 50 18 62 22 56 30 M 18 60 C 28 56 30 66 40 66"),
            detail("parietalFolds", "M 92 10 C 86 20 98 24 90 34 C 84 40 94 42 90 48 M 118 20 C 108 24 112 36 100 34 M 132 34 C 122 34 126 46 114 46 C 106 46 112 56 102 56 M 136 62 C 126 56 122 68 112 62"),
            detail("temporalFolds", "M 50 74 C 62 68 70 78 82 70 C 90 64 96 68 102 66 M 36 74 C 40 72 44 74 46 82"),
        ], ["front": (10, 50), "back": (142, 52), "top": (78, 6), "stem": (92, 106)])
    }

    private static var neuron: InkGlyph {
        let soma: String = "M 40 36 C 46 44 56 42 62 38 C 58 48 62 56 74 60 C 62 64 58 72 62 84 C 54 76 46 76 38 84 "
            + "C 42 72 36 66 24 64 C 36 58 42 48 40 36 Z"
        var sheaths: [InkGlyphPart] = []
        for x in [92.0, 122.0, 152.0] {
            sheaths.append(main("myelin", "M \(x - 8) 52 C \(x - 12) 52 \(x - 12) 68 \(x - 8) 68 L \(x + 12) 68 C \(x + 16) 68 \(x + 16) 52 \(x + 12) 52 Z"))
        }
        let parts: [InkGlyphPart] = [
            main("soma", soma),
            solid("nucleus", circle(49, 60, 6)),
            main("dendrites", "M 40 36 C 36 24 30 20 22 6 M 33 22 L 38 8 M 27 14 L 12 12 M 62 38 C 66 26 66 18 76 8 M 66 24 L 58 10 "
                + "M 24 64 C 16 62 12 54 2 50 M 14 57 L 4 66 M 38 84 C 32 92 24 94 18 108 M 29 93 L 14 90 M 62 84 C 66 94 64 102 72 112 M 65 96 L 78 100"),
            main("axon", "M 74 60 L 84 60 M 108 60 L 114 60 M 138 60 L 144 60 M 168 60 L 180 60"),
            main("terminals", "M 180 60 C 188 56 190 46 200 40 M 180 60 L 202 60 M 180 60 C 188 64 190 74 200 80"),
            solid("boutons", circle(203, 38, 4.5) + circle(206, 60, 4.5) + circle(203, 82, 4.5)),
        ]
        return glyph("neuron", 212, 116, parts + sheaths, ["soma": (50, 60), "axon": (124, 52), "terminal": (206, 60), "dendrite": (10, 12)])
    }

    // MARK: - Technology

    private static let technology: [InkGlyph] = [chip, phone, laptop, server, database, networkPacket, tokenBlock]

    private static var chip: InkGlyph {
        var pins: String = ""
        for i in 0..<5 {
            let p: Double = 30 + Double(i) * 10
            pins += "M \(p) 20 L \(p) 4 M \(p) 80 L \(p) 96 M 20 \(p) L 4 \(p) M 80 \(p) L 96 \(p) "
        }
        return glyph("chip", 100, 100, [
            main("package", rounded(20, 20, 60, 60, 5)),
            main("die", rounded(34, 34, 32, 32, 2)),
            main("pins", pins),
            detail("pinPads", pinPads()),
            solid("pinOne", circle(27, 27, 2.4)),
            detail("circuit", "M 40 42 L 50 42 L 55 47 L 60 47 M 40 50 L 46 50 L 52 56 L 60 56 M 40 58 L 44 58 L 46 60"),
        ], ["centre": (50, 50), "left": (4, 50), "right": (96, 50), "top": (50, 4)])
    }

    private static var phone: InkGlyph {
        var apps: String = ""
        for row in 0..<3 {
            for column in 0..<3 {
                apps += rounded(16 + Double(column) * 13, 30 + Double(row) * 15, 9, 9, 2) + " "
            }
        }
        return glyph("phone", 66, 124, [
            main("body", rounded(5, 3, 54, 118, 11)),
            detail("screen", rounded(10, 9, 44, 106, 7)),
            solid("island", rounded(23, 13, 18, 6, 3)),
            detail("apps", apps),
            detail("dock", rounded(14, 90, 36, 14, 4)),
            main("homeBar", "M 23 110 L 41 110"),
            main("buttons", "M 61 30 L 61 48 M 3 26 L 3 34 M 3 40 L 3 52"),
        ], ["screen": (32, 62), "top": (32, 3), "bottom": (32, 121)])
    }

    private static var laptop: InkGlyph {
        var keys: String = ""
        for row in 0..<3 {
            let y: Double = 82 + Double(row) * 5
            let inset: Double = 34 - Double(row) * 5
            keys += "M \(inset) \(y) L \(170 - inset) \(y) "
        }
        var ticks: String = ""
        for i in 0..<10 {
            let x: Double = 40 + Double(i) * 10
            ticks += "M \(x) 80 L \(x - 4 + Double(i)) 94 "
        }
        return glyph("laptop", 170, 112, [
            main("lid", rounded(30, 4, 110, 72, 6)),
            detail("screen", rounded(36, 10, 98, 60, 2)),
            main("base", "M 30 76 L 6 102 L 164 102 L 140 76"),
            main("front", "M 6 102 C 6 108 10 109 16 109 L 154 109 C 160 109 164 108 164 102"),
            detail("keys", keys),
            detail("keyColumns", ticks),
            detail("trackpad", "M 72 96 L 98 96 L 100 100 L 70 100 Z"),
            detail("lines", "M 46 24 L 86 24 M 52 33 L 108 33 M 52 42 L 94 42 M 46 51 L 76 51"),
            solid("camera", circle(85, 7, 1.4)),
        ], ["screen": (85, 40), "keyboard": (85, 90)])
    }

    private static var server: InkGlyph {
        var parts: [InkGlyphPart] = [
            main("cabinet", rounded(8, 4, 84, 118, 4)),
            main("feet", "M 16 122 L 16 129 L 26 129 L 26 122 M 74 122 L 74 129 L 84 129 L 84 122"),
        ]
        for i in 0..<4 {
            let y: Double = 10 + Double(i) * 28
            parts.append(main("unit", rounded(14, y, 72, 22, 2)))
            var vents: String = ""
            for k in 0..<6 {
                let x: Double = 20 + Double(k) * 6
                vents += "M \(x) \(y + 6) L \(x) \(y + 16) "
            }
            parts.append(detail("vents", vents))
            parts.append(solid("light", circle(69, y + 11, 2.5)))
            parts.append(detail("light2", circle(78, y + 11, 2.5)))
        }
        return glyph("server", 100, 132, parts, ["front": (50, 60), "left": (8, 62), "right": (92, 62)])
    }

    private static var database: InkGlyph {
        glyph("database", 100, 120, [
            main("top", oval(50, 18, 42, 13)),
            main("sides", "M 8 18 L 8 100 C 8 107 26 113 50 113 C 74 113 92 107 92 100 L 92 18"),
            main("bands", "M 8 46 C 8 53 26 59 50 59 C 74 59 92 53 92 46 M 8 73 C 8 80 26 86 50 86 C 74 86 92 80 92 73"),
            detail("lights", "M 18 39 L 28 41 M 18 66 L 28 68 M 18 93 L 28 95"),
            hatch("shade", "M 92 18 L 92 100 C 92 105 84 108 74 111 L 74 29 C 84 26 92 23 92 18 Z"),
        ], ["top": (50, 5), "bottom": (50, 113), "left": (8, 62), "right": (92, 62)])
    }

    private static var networkPacket: InkGlyph {
        glyph("networkPacket", 190, 74, [
            main("frame", "M 40 14 L 186 14 L 186 60 L 40 60 Z"),
            main("fields", "M 68 14 L 68 60 M 96 14 L 96 60"),
            main("addressFrom", lettering("IP", 54, 37, 13)),
            main("addressTo", lettering("TCP", 82, 37, 9)),
            main("payload", lettering("101101", 141, 27, 12) + lettering("011010", 141, 47, 12)),
            hatch("header", "M 40 14 L 96 14 L 96 24 L 40 24 Z M 40 50 L 96 50 L 96 60 L 40 60 Z"),
            main("motion", "M 4 24 L 30 24 M 12 37 L 32 37 M 2 50 L 28 50"),
        ], ["header": (68, 14), "payload": (141, 37), "front": (186, 37), "back": (40, 37)])
    }

    private static var tokenBlock: InkGlyph {
        let tiles: [(Double, Double, String, String)] = [(4, 50, "THE", "12"), (62, 50, "CAT", "87"), (120, 50, "SAT", "40")]
        var parts: [InkGlyphPart] = []
        for (x, width, word, number) in tiles {
            let middle: Double = x + width / 2
            parts.append(main("tile", rounded(x, 12, width, 36, 5)))
            parts.append(main("word", lettering(word, middle, 30, 15)))
            parts.append(detail("depth", "M \(x + 4) 53 L \(x + width - 2) 53 L \(x + width + 4) 47 L \(x + width + 4) 18"))
            parts.append(detail("link", "M \(middle) 56 L \(middle) 66 M \(middle - 4) 62 L \(middle) 67 L \(middle + 4) 62"))
            parts.append(detail("id", lettering(number, middle, 80, 12)))
        }
        return glyph("tokenBlock", 178, 90, parts, ["first": (29, 30), "middle": (87, 30), "last": (145, 30)])
    }

    // MARK: - Everyday things

    private static let things: [InkGlyph] = [coinStack, growthCurve, house, person, battery, magnet, gear]

    private static var coinStack: InkGlyph {
        var parts: [InkGlyphPart] = []
        for (x, coins) in [(32.0, 3), (86.0, 6)] {
            for i in 0..<coins {
                let y: Double = 100 - Double(i) * 13
                parts.append(main("edge", "M \(x - 25) \(y - 11) L \(x - 25) \(y) C \(x - 25) \(y + 12) \(x + 25) \(y + 12) \(x + 25) \(y) L \(x + 25) \(y - 11)"))
                var ridges: String = ""
                for k in 0..<5 {
                    let rx: Double = x - 16 + Double(k) * 8
                    let drop: Double = k == 0 || k == 4 ? 4 : (k == 2 ? 8 : 6.5)
                    ridges += "M \(rx) \(y + drop - 6) L \(rx) \(y + drop) "
                }
                parts.append(detail("ridges", ridges))
            }
            let top: Double = 100 - Double(coins - 1) * 13 - 11
            parts.append(main("top", oval(x, top, 25, 9)))
            parts.append(detail("topRing", oval(x, top, 17, 5.5)))
        }
        parts.append(main("coin", circle(134, 88, 20)))
        parts.append(detail("coinRing", circle(134, 88, 15)))
        parts.append(main("dollar", "M 140 81 C 134 76 125 82 132 87 C 144 92 138 101 127 95 M 134 75 L 134 101"))
        return glyph("coinStack", 158, 112, parts, ["top": (86, 24), "bottom": (80, 110), "coin": (134, 88)])
    }

    private static var growthCurve: InkGlyph {
        let curve: String = "M 18 100 C 70 96 110 80 130 56 C 144 40 150 24 154 8"
        var points: [InkGlyphPart] = []
        for (x, y) in [(46.0, 96.6), (78.0, 90.0), (108.0, 76.0), (130.0, 56.0), (145.0, 33.0)] {
            points.append(solid("point", circle(x, y, 3.4)))
        }
        return glyph("growthCurve", 174, 118, [
            main("axes", "M 16 6 L 16 104 L 168 104"),
            main("axisHeads", "M 11 14 L 16 4 L 21 14 M 160 99 L 170 104 L 160 109"),
            detail("ticks", "M 46 104 L 46 110 M 78 104 L 78 110 M 108 104 L 108 110 M 138 104 L 138 110 M 16 76 L 10 76 M 16 48 L 10 48 M 16 22 L 10 22"),
            main("curve", curve),
            hatch("area", curve + " L 154 104 L 18 104 Z"),
        ] + points, ["start": (18, 100), "end": (154, 8), "origin": (16, 104)])
    }

    private static var house: InkGlyph {
        glyph("house", 130, 114, [
            main("roof", "M 6 52 L 65 8 L 124 52"),
            main("walls", "M 20 43 L 20 108 L 110 108 L 110 43"),
            main("chimney", "M 88 25 L 88 10 L 102 10 L 102 36"),
            main("door", "M 54 108 L 54 72 L 76 72 L 76 108"),
            solid("knob", circle(71, 91, 2)),
            main("leftWindow", "M 29 64 L 46 64 L 46 81 L 29 81 Z"),
            main("rightWindow", "M 84 64 L 101 64 L 101 81 L 84 81 Z"),
            detail("panes", "M 37.5 64 L 37.5 81 M 29 72.5 L 46 72.5 M 92.5 64 L 92.5 81 M 84 72.5 L 101 72.5"),
            hatch("roofShade", "M 20 43 L 65 10 L 110 43 Z"),
            detail("ground", "M 4 108 L 126 108"),
        ], ["roof": (65, 8), "door": (65, 90), "chimney": (95, 10)])
    }

    private static var person: InkGlyph {
        let body: String = "M 33 34 C 20 36 15 42 13 54 L 6 82 C 4 89 13 92 16 85 L 25 58 L 26 80 L 21 126 "
            + "C 20 134 33 134 34 127 L 39 90 L 41 90 L 46 127 C 47 134 60 134 59 126 L 54 80 L 55 58 L 64 85 "
            + "C 67 92 76 89 74 82 L 67 54 C 65 42 60 36 47 34 C 43 37 37 37 33 34 Z"
        return glyph("person", 80, 136, [
            main("head", circle(40, 17, 15)),
            main("body", body),
            detail("collar", "M 33 35 L 40 44 L 47 35"),
            detail("belt", "M 26 80 L 54 80"),
        ], ["head": (40, 17), "chest": (40, 56), "feet": (40, 133)])
    }

    private static var battery: InkGlyph {
        var cells: [InkGlyphPart] = []
        for i in 0..<3 {
            let x: Double = 18 + Double(i) * 30
            let bar: String = "M \(x) 20 L \(x + 23) 20 L \(x + 23) 58 L \(x) 58 Z"
            cells.append(detail("charge", bar))
            cells.append(hatch("chargeShade", bar))
        }
        return glyph("battery", 156, 88, [
            main("case", rounded(10, 12, 130, 54, 7)),
            main("terminal", "M 140 28 L 150 28 L 150 50 L 140 50"),
            main("signs", "M 130 76 L 144 76 M 137 69 L 137 83 M 12 76 L 26 76"),
        ] + cells, ["plus": (150, 39), "minus": (10, 39), "top": (75, 12)])
    }

    private static var magnet: InkGlyph {
        let body: String = "M 30 96 L 30 46 C 30 14 50 4 70 4 C 90 4 110 14 110 46 L 110 96 L 86 96 L 86 48 "
            + "C 86 34 78 28 70 28 C 62 28 54 34 54 48 L 54 96 Z"
        return glyph("magnet", 140, 132, [
            main("horseshoe", body),
            main("poleLines", "M 30 76 L 54 76 M 86 76 L 110 76"),
            hatch("arch", "M 30 76 L 30 46 C 30 14 50 4 70 4 C 90 4 110 14 110 46 L 110 76 L 86 76 L 86 48 C 86 34 78 28 70 28 C 62 28 54 34 54 48 L 54 76 Z"),
            main("north", lettering("N", 42, 86, 13)),
            main("south", lettering("S", 98, 86, 13)),
            detail("field", "M 44 102 C 48 126 92 126 96 102 M 32 102 C 30 142 110 142 108 102 M 58 102 C 60 110 80 110 82 102"),
        ], ["north": (42, 96), "south": (98, 96), "top": (70, 4)])
    }

    private static var gear: InkGlyph {
        var outline: String = "M " + polar(60, 60, 45, -8)
        for i in 0..<10 {
            let a: Double = Double(i) * 36
            outline += " L " + polar(60, 60, 57, a - 5) + " L " + polar(60, 60, 57, a + 7)
            outline += " L " + polar(60, 60, 45, a + 15) + " Q " + polar(60, 60, 43, a + 21) + " " + polar(60, 60, 45, a + 28)
        }
        var holes: String = ""
        for i in 0..<5 {
            let a: Double = Double(i) * 72 - 90
            holes += circle(60 + 24 * cos(a * .pi / 180), 60 + 24 * sin(a * .pi / 180), 7) + " "
        }
        return glyph("gear", 120, 120, [
            main("teeth", outline + " Z"),
            detail("ring", circle(60, 60, 36)),
            main("holes", holes),
            main("hub", circle(60, 60, 13)),
            main("bore", circle(60, 60, 6)),
            hatch("boss", circle(60, 60, 13) + circle(60, 60, 6)),
        ], ["centre": (60, 60), "top": (60, 3), "right": (117, 60)])
    }

    // MARK: - Teaching props

    private static let teaching: [InkGlyph] = [balloon, snowball, tiltedEarth, network, syringe, antibody,
                                               ribosome, spikeProtein]

    private static var balloon: InkGlyph {
        let skin: String = "M 50 4 C 80 4 94 24 94 46 C 94 72 70 88 54 92 L 46 92 C 30 88 6 72 6 46 C 6 24 20 4 50 4 Z"
        return glyph("balloon", 100, 112, [
            main("skin", skin),
            main("neck", "M 46 92 L 41 104 L 59 104 L 54 92"),
            detail("lip", "M 41 104 L 59 104"),
            detail("shine", "M 22 38 C 24 24 34 16 46 14"),
        ], ["mouth": (50, 106), "centre": (50, 46), "top": (50, 4)])
    }

    private static var snowball: InkGlyph {
        // The same ball three times, bigger each time it rolls further down.
        glyph("snowball", 180, 130, [
            main("ground", "M 2 38 L 178 122"),
            main("small", circle(20, 36, 10)),
            main("middle", circle(64, 44, 22)),
            main("ball", circle(130, 58, 42)),
            detail("packed", "M 108 46 C 114 32 128 28 142 34 M 52 40 C 56 32 64 30 72 34"),
            hatch("shade", circle(130, 58, 42)),
        ], ["centre": (130, 58), "bottom": (130, 100)])
    }

    private static var tiltedEarth: InkGlyph {
        // The axis leans 23 degrees; the north end is on top.
        let axis: String = "M " + polar(60, 68, 62, -67) + " L " + polar(60, 68, 46, -67)
            + " M " + polar(60, 68, 46, 113) + " L " + polar(60, 68, 62, 113)
        let spin: String = "M " + polar(60, 68, 46, -67) + " L " + polar(60, 68, 46, 113)
        return glyph("tiltedEarth", 120, 136, [
            main("globe", circle(60, 68, 46)),
            main("axis", axis),
            detail("axisInside", spin),
            detail("equator", "M 18 50 C 30 76 76 96 102 86"),
            detail("tropic", "M 26 36 C 40 52 70 66 100 62"),
            hatch("southShade", "M 24 98 C 44 116 80 118 98 98 C 80 104 46 98 24 80 Z"),
            main("letter", lettering("N", 94, 12, 13)),
        ], ["north": (90, 44), "south": (90, 95), "pole": (78, 26), "centre": (60, 68)])
    }

    private static var network: InkGlyph {
        let layers: [(Double, [Double])] = [(20, [26, 60, 94]), (80, [14, 45, 76, 107]), (140, [26, 60, 94])]
        var links = ""
        var nodes = ""
        for index in 0..<(layers.count - 1) {
            for from in layers[index].1 {
                for to in layers[index + 1].1 {
                    links += "M \(layers[index].0 + 9) \(from) L \(layers[index + 1].0 - 9) \(to) "
                }
            }
        }
        for (x, ys) in layers { for y in ys { nodes += circle(x, y, 9) } }
        return glyph("network", 160, 122, [main("nodes", nodes), detail("links", links)],
                     ["input": (11, 60), "output": (149, 60), "middle": (80, 60)])
    }

    private static var syringe: InkGlyph {
        glyph("syringe", 180, 64, [
            main("barrel", "M 44 18 L 128 18 L 128 46 L 44 46 Z"),
            detail("marks", "M 62 18 L 62 28 M 78 18 L 78 28 M 94 18 L 94 28 M 110 18 L 110 28"),
            hatch("dose", "M 82 20 L 126 20 L 126 44 L 82 44 Z"),
            main("plunger", "M 82 20 L 82 44 M 82 32 L 18 32 M 18 16 L 18 48"),
            main("flange", "M 44 8 L 44 56"),
            main("hub", "M 128 24 L 140 24 L 140 40 L 128 40"),
            main("needle", "M 140 32 L 176 32"),
        ], ["tip": (176, 32), "barrel": (90, 32)])
    }

    private static var antibody: InkGlyph {
        glyph("antibody", 100, 110, [
            main("body", "M 42 106 L 42 62 L 8 20 L 20 10 L 50 48 L 80 10 L 92 20 L 58 62 L 58 106 Z"),
            detail("arms", "M 4 32 L 34 70 M 96 32 L 66 70"),
            hatch("stem", "M 42 62 L 58 62 L 58 106 L 42 106 Z"),
        ], ["tips": (50, 12), "stem": (50, 104)])
    }

    private static var ribosome: InkGlyph {
        glyph("ribosome", 130, 104, [
            main("small", oval(68, 30, 40, 22)),
            main("large", oval(62, 74, 56, 27)),
            hatch("shade", oval(62, 74, 56, 27)),
            detail("tunnel", "M 40 72 C 52 62 74 62 86 72"),
        ], ["slot": (64, 51), "exit": (110, 82), "top": (68, 8)])
    }

    private static var spikeProtein: InkGlyph {
        // Three clubs on one stalk, standing in a membrane.
        let middle: String = "M 36 58 C 26 34 26 6 40 6 C 54 6 54 34 44 58 Z"
        let leftClub: String = "M 34 60 C 14 52 0 32 9 24 C 19 16 34 36 38 56 Z"
        let rightClub: String = "M 46 60 C 66 52 80 32 71 24 C 61 16 46 36 42 56 Z"
        return glyph("spikeProtein", 80, 112, [
            main("head", middle + " " + leftClub + " " + rightClub),
            hatch("shade", middle),
            main("stalk", "M 35 60 L 34 96 M 45 60 L 46 96"),
            main("foot", "M 4 98 L 76 98 M 4 108 L 76 108"),
        ], ["head": (40, 28), "foot": (40, 108)])
    }

    // MARK: - Building blocks

    private static func glyph(_ name: String, _ width: Double, _ height: Double, _ parts: [InkGlyphPart],
                              _ anchors: [String: (Double, Double)]) -> InkGlyph {
        var points: [String: BoardPoint] = ["centre": BoardPoint(x: width / 2, y: height / 2)]
        for (key, value) in anchors { points[key] = BoardPoint(x: value.0, y: value.1) }
        return InkGlyph(name: name, box: BoardSize(width: width, height: height), parts: parts, anchors: points)
    }

    private static func part(_ name: String, _ kind: InkGlyphPart.Kind, _ path: String) -> InkGlyphPart {
        InkGlyphPart(name: name, kind: kind,
                     commands: InkPathParser.read(path, limit: 4000, range: -1000...1000) ?? [])
    }
    private static func main(_ name: String, _ path: String) -> InkGlyphPart { part(name, .main, path) }
    private static func detail(_ name: String, _ path: String) -> InkGlyphPart { part(name, .detail, path) }
    private static func hatch(_ name: String, _ path: String) -> InkGlyphPart { part(name, .hatch, path) }
    private static func solid(_ name: String, _ path: String) -> InkGlyphPart { part(name, .solid, path) }
    private static func dark(_ name: String, _ path: String) -> InkGlyphPart { part(name, .void, path) }

    private static func number(_ value: Double) -> String {
        String((value * 100).rounded() / 100)
    }

    private static func pair(_ x: Double, _ y: Double) -> String { number(x) + " " + number(y) }

    /// A point at `radius` from a centre; 0 degrees is right and 90 is down.
    private static func polar(_ cx: Double, _ cy: Double, _ radius: Double, _ degrees: Double) -> String {
        let a: Double = degrees * .pi / 180
        return pair(cx + radius * cos(a), cy + radius * sin(a))
    }

    private static func oval(_ cx: Double, _ cy: Double, _ rx: Double, _ ry: Double, _ tilt: Double = 0) -> String {
        let t: Double = tilt * .pi / 180
        func at(_ x: Double, _ y: Double) -> String {
            pair(cx + x * cos(t) - y * sin(t), cy + x * sin(t) + y * cos(t))
        }
        let kx: Double = rx * 0.5523
        let ky: Double = ry * 0.5523
        var path: String = "M " + at(-rx, 0)
        path += " C " + at(-rx, -ky) + " " + at(-kx, -ry) + " " + at(0, -ry)
        path += " C " + at(kx, -ry) + " " + at(rx, -ky) + " " + at(rx, 0)
        path += " C " + at(rx, ky) + " " + at(kx, ry) + " " + at(0, ry)
        path += " C " + at(-kx, ry) + " " + at(-rx, ky) + " " + at(-rx, 0)
        return path + " Z "
    }

    private static func circle(_ cx: Double, _ cy: Double, _ r: Double) -> String { oval(cx, cy, r, r) }

    /// An open arc from one angle to a larger one, in degrees.
    private static func arc(_ cx: Double, _ cy: Double, _ r: Double, _ from: Double, _ to: Double) -> String {
        var path: String = "M " + polar(cx, cy, r, from)
        let steps = max(2, Int((to - from) / 8))
        for i in 1...steps { path += " L " + polar(cx, cy, r, from + (to - from) * Double(i) / Double(steps)) }
        return path
    }

    private static func spokes(_ cx: Double, _ cy: Double, _ inner: Double, _ outer: Double, _ count: Int,
                               _ start: Double, _ step: Double? = nil) -> String {
        var path: String = ""
        for i in 0..<count {
            let a: Double = start + Double(i) * (step ?? 360 / Double(count))
            path += "M " + polar(cx, cy, inner, a) + " L " + polar(cx, cy, outer, a) + " "
        }
        return path
    }

    private static func rounded(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ r: Double) -> String {
        let right: Double = x + w
        let bottom: Double = y + h
        var path: String = "M " + pair(x + r, y) + " L " + pair(right - r, y)
        path += " Q " + pair(right, y) + " " + pair(right, y + r) + " L " + pair(right, bottom - r)
        path += " Q " + pair(right, bottom) + " " + pair(right - r, bottom) + " L " + pair(x + r, bottom)
        path += " Q " + pair(x, bottom) + " " + pair(x, bottom - r) + " L " + pair(x, y + r)
        path += " Q " + pair(x, y) + " " + pair(x + r, y)
        return path + " Z"
    }

    private static func pinPads() -> String {
        var path: String = ""
        for i in 0..<5 {
            let p: Double = 30 + Double(i) * 10
            path += "M \(p - 2) 4 L \(p + 2) 4 M \(p - 2) 96 L \(p + 2) 96 M 4 \(p - 2) L 4 \(p + 2) M 96 \(p - 2) L 96 \(p + 2) "
        }
        return path
    }

    /// Single-stroke engineering capitals and digits, centred on a point.
    private static func lettering(_ text: String, _ cx: Double, _ cy: Double, _ height: Double) -> String {
        let scale: Double = height / 10
        let advance: Double = 8.4
        let width: Double = (Double(text.count) * advance - 2.4) * scale
        var x: Double = cx - width / 2
        var path: String = ""
        for character in text {
            for stroke in letterStrokes[character] ?? [] {
                for (index, point) in stroke.enumerated() {
                    path += (index == 0 ? " M " : " L ") + pair(x + point.0 * scale, cy - height / 2 + point.1 * scale)
                }
            }
            x += advance * scale
        }
        return path + " "
    }

    private static let letterStrokes: [Character: [[(Double, Double)]]] = [
        "A": [[(0, 10), (3, 0), (6, 10)], [(1.2, 6.5), (4.8, 6.5)]],
        "C": [[(6, 1.8), (4.4, 0.2), (2, 0.2), (0.3, 2.4), (0, 5), (0.3, 7.6), (2, 9.8), (4.4, 9.8), (6, 8.2)]],
        "E": [[(6, 0), (0, 0), (0, 10), (6, 10)], [(0, 5), (4.5, 5)]],
        "G": [[(6, 1.8), (4.4, 0.2), (2, 0.2), (0.3, 2.4), (0, 5), (0.3, 7.6), (2, 9.8), (4.4, 9.8), (6, 8), (6, 5.4), (3.4, 5.4)]],
        "H": [[(0, 0), (0, 10)], [(6, 0), (6, 10)], [(0, 5), (6, 5)]],
        "I": [[(3, 0), (3, 10)], [(1, 0), (5, 0)], [(1, 10), (5, 10)]],
        "N": [[(0, 10), (0, 0), (6, 10), (6, 0)]],
        "O": [[(3, -0.1), (0.8, 0.5), (-0.8, 2.6), (-1.1, 5), (-0.8, 7.4), (0.8, 9.5), (3, 10.1), (5.2, 9.5), (6.8, 7.4), (7.1, 5), (6.8, 2.6), (5.2, 0.5), (3, -0.1)]],
        "P": [[(0, 10), (0, 0), (4.4, 0), (6, 1.6), (6, 3.8), (4.4, 5.4), (0, 5.4)]],
        "S": [[(5.8, 1.4), (4, 0), (2, 0), (0.3, 1.4), (0.4, 3.6), (2, 4.8), (4.2, 5.4), (5.8, 6.6), (5.8, 8.8), (4, 10), (1.8, 10), (0, 8.6)]],
        "T": [[(0, 0), (6, 0)], [(3, 0), (3, 10)]],
        "U": [[(0, 0), (0, 7.4), (1.6, 9.6), (3, 10), (4.4, 9.6), (6, 7.4), (6, 0)]],
        "0": [[(3, 0), (1, 1.6), (0.8, 5), (1, 8.4), (3, 10), (5, 8.4), (5.2, 5), (5, 1.6), (3, 0)]],
        "1": [[(1, 2.2), (3.4, 0), (3.4, 10)], [(1.2, 10), (5.4, 10)]],
        "2": [[(0.4, 2.2), (1.8, 0.2), (4.2, 0.2), (5.8, 2), (5.4, 4.4), (0, 10), (6, 10)]],
        "4": [[(4.4, 10), (4.4, 0), (0, 7), (6, 7)]],
        "7": [[(0, 0), (6, 0), (2, 10)]],
        "8": [[(3, 0), (0.8, 1.2), (0.8, 3.6), (3, 4.8), (5.4, 6.4), (5.4, 8.6), (3, 10), (0.6, 8.6), (0.6, 6.4), (3, 4.8), (5.2, 3.6), (5.2, 1.2), (3, 0)]],
    ]
}
