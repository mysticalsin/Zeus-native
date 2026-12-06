import Foundation

/// Clear-glass marks for the desktop board: hollow shapes, an arrow whose head sits past the shaft,
/// freehand ink, and a translucent sticky. Nothing here opens a window or reads the screen.
/// The sheet itself stays at opacity 0, including when Reduce Transparency is on.
public enum GlassBoardPolish {
    public static let sheetOpacity = 0.0
    public static let minimumTravel = 4.0
    public static let minimumSpan = 2.0
    public static let maximumInkPoints = 64
    public static let bow = 3.0
    public static let cornerRadius = 10.0
    public static let stickyWash = 140.0 / 255.0
    public static let stickyFold = 14.0
    public static let stickyInset = 12.0
    public static let stickyWidth = 180.0
    public static let stickyHeight = 160.0
    public static let characterWidth = 7.2
    public static let lineHeight = 18.0
    public static let chipButton = 72.0
    public static let chipGap = 6.0
    public static let chipCount = 9.0
    /// `NSWindow.Level.statusBar`. Above the Dock, and the panel is only the visible frame.
    public static let panelLevel = 25
    /// tan(0.45). A literal so the head does not depend on libm.
    public static let arrowWing = 0.483055065
    public static let minimumArrowLength = 8.0
    public static let maximumArrowLength = 18.0

    public static func sheetOpacity(reduceTransparency: Bool) -> Double {
        _ = reduceTransparency
        return sheetOpacity
    }

    public static func sanitizedWeight(_ weight: Double) -> Double {
        guard weight.isFinite else { return 3 }
        return min(24, max(1, weight))
    }

    public static func gap(dash: GlassDash, weight: Double) -> Double {
        let width = sanitizedWeight(weight)
        switch dash {
        case .solid: return 0
        case .dashed: return max(4, width * 2)
        case .dotted: return width * 2
        }
    }

    public static func dashPattern(dash: GlassDash, weight: Double) -> (on: Double, off: Double) {
        let width = sanitizedWeight(weight)
        let off = gap(dash: dash, weight: width)
        switch dash {
        case .solid: return (0, 0)
        case .dashed: return (width * 3, off)
        case .dotted: return (width, off)
        }
    }

    public static func distance(_ a: GlassPoint, _ b: GlassPoint) -> Double {
        guard a.finite, b.finite else { return .infinity }
        return hypot(a.x - b.x, a.y - b.y)
    }

    public static func serialNumber(_ id: String) -> Int? {
        guard id.first == "g", let number = Int(id.dropFirst()), number > 0 else { return nil }
        return number
    }

    public static func chipFrame(on screen: GlassScreen) -> GlassRect {
        let visible = screen.visible
        let width = chipCount * chipButton + (chipCount - 1) * chipGap
        let height = chipButton
        var x = visible.midX - width / 2
        var y = visible.maxY - height - 12
        if x < visible.minX { x = visible.minX }
        if y < visible.minY { y = visible.minY }
        return GlassRect(
            x: x, y: y,
            width: min(width, max(0, visible.width)),
            height: min(height, max(0, visible.height)))
    }

    public static func coversCanvas(_ rect: GlassRect, canvas: GlassRect) -> Bool {
        guard rect.width > 0, rect.height > 0, canvas.width > 0, canvas.height > 0 else { return false }
        return rect.width >= canvas.width - 0.5 && rect.height >= canvas.height - 0.5
    }

    public static func acceptsShape(_ rect: GlassRect, canvas: GlassRect) -> Bool {
        guard rect.width.isFinite, rect.height.isFinite else { return false }
        guard rect.width >= minimumSpan, rect.height >= minimumSpan else { return false }
        return !coversCanvas(rect, canvas: canvas)
    }

    public static func textBounds(in rect: GlassRect) -> GlassRect {
        GlassRect(
            x: rect.minX + stickyInset,
            y: rect.minY + stickyInset,
            width: max(0, rect.width - stickyInset * 2 - stickyFold),
            height: max(0, rect.height - stickyInset * 2))
    }

    public static func isOnlyURL(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.unicodeScalars.allSatisfy({ !CharacterSet.whitespacesAndNewlines.contains($0) }) else {
            return false
        }
        guard let url = URL(string: trimmed), let scheme = url.scheme?.lowercased() else { return false }
        guard scheme == "http" || scheme == "https" else { return false }
        guard let host = url.host, !host.isEmpty else { return false }
        return true
    }

    public static func fitLines(_ text: String, width: Double, height: Double) -> [String] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard width >= characterWidth, height >= lineHeight, !trimmed.isEmpty else { return [] }
        let maxLines = max(1, Int(height / lineHeight))
        let capacity = max(1, Int(width / characterWidth))
        var remaining = trimmed
        var lines: [String] = []
        while !remaining.isEmpty, lines.count < maxLines {
            let last = lines.count + 1 == maxLines
            let taken = takeLine(remaining, capacity: capacity, finish: last)
            lines.append(taken.line)
            if taken.stopped || taken.rest.count >= remaining.count { break }
            remaining = taken.rest
        }
        return lines
    }

    public static func arrowGeometry(
        from start: GlassPoint, to end: GlassPoint, weight: Double, reducedMotion: Bool
    ) -> GlassArrowGeometry? {
        guard start.finite, end.finite else { return nil }
        let span = distance(start, end)
        guard span >= minimumTravel else { return nil }
        let ux = (end.x - start.x) / span
        let uy = (end.y - start.y) / span
        let scaled = min(maximumArrowLength, max(minimumArrowLength, sanitizedWeight(weight) * 3))
        let length = min(span * 0.45, scaled)
        guard length > 0.5 else { return nil }
        let shaftEnd = GlassPoint(x: end.x - ux * length, y: end.y - uy * length)
        let px = -uy
        let py = ux
        let wing = length * arrowWing
        let left = GlassPoint(x: shaftEnd.x + px * wing, y: shaftEnd.y + py * wing)
        let right = GlassPoint(x: shaftEnd.x - px * wing, y: shaftEnd.y - py * wing)
        let mid = GlassPoint(x: (start.x + shaftEnd.x) / 2, y: (start.y + shaftEnd.y) / 2)
        let bend = reducedMotion
            ? mid
            : GlassPoint(x: mid.x + px * bow, y: mid.y + py * bow)
        let samples = reducedMotion ? [start, shaftEnd] : [start, bend, shaftEnd]
        return GlassArrowGeometry(samples: samples, shaftEnd: shaftEnd, tip: end, left: left, right: right)
    }

    public static func inkSamples(_ points: [GlassPoint], reducedMotion: Bool) -> [GlassPoint]? {
        guard points.count >= 2, points.count <= maximumInkPoints, points.allSatisfy(\.finite) else { return nil }
        var length = 0.0
        for index in 1..<points.count {
            length += distance(points[index - 1], points[index])
        }
        guard length >= minimumTravel else { return nil }
        if reducedMotion { return points }
        var drawn: [GlassPoint] = [points[0]]
        for index in 1..<points.count {
            let start = points[index - 1]
            let end = points[index]
            let span = distance(start, end)
            if span > 1e-6, drawn.count + 2 <= maximumInkPoints {
                let px = -(end.y - start.y) / span
                let py = (end.x - start.x) / span
                drawn.append(GlassPoint(
                    x: (start.x + end.x) / 2 + px * bow,
                    y: (start.y + end.y) / 2 + py * bow))
            }
            guard drawn.count < maximumInkPoints else { break }
            drawn.append(end)
        }
        return drawn.count >= 2 ? drawn : nil
    }

    public static func makeSticky(text: String, at origin: GlassPoint, canvas: GlassRect) -> GlassStickyDraft? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isOnlyURL(trimmed), origin.finite else { return nil }
        guard canvas.width >= stickyWidth + 1, canvas.height >= stickyHeight + 1 else { return nil }
        var x = origin.x
        var y = origin.y
        if x + stickyWidth > canvas.maxX { x = canvas.maxX - stickyWidth }
        if y + stickyHeight > canvas.maxY { y = canvas.maxY - stickyHeight }
        if x < canvas.minX { x = canvas.minX }
        if y < canvas.minY { y = canvas.minY }
        let rect = GlassRect(x: x, y: y, width: stickyWidth, height: stickyHeight)
        guard !coversCanvas(rect, canvas: canvas) else { return nil }
        let bounds = textBounds(in: rect)
        return GlassStickyDraft(
            rect: rect,
            text: trimmed,
            lines: fitLines(trimmed, width: bounds.width, height: bounds.height),
            wash: stickyWash)
    }

    public static func hits(_ mark: GlassMark, _ point: GlassPoint) -> Bool {
        guard point.finite else { return false }
        switch mark {
        case .shape(let shape):
            let band = slop(shape.stroke.weight)
            switch shape.kind {
            case .box:
                return abs(roundedDistance(point, rect: shape.rect)) <= band
            case .oval:
                return ellipseDistance(point, rect: shape.rect) <= band
            case .diamond:
                return diamondDistance(point, rect: shape.rect) <= band
            }
        case .arrow(let arrow):
            let band = slop(arrow.stroke.weight)
            if pointInTriangle(point, arrow.tip, arrow.left, arrow.right) { return true }
            if polylineDistance(point, arrow.samples) <= band { return true }
            if segmentDistance(point, arrow.left, arrow.tip) <= band { return true }
            if segmentDistance(point, arrow.right, arrow.tip) <= band { return true }
            return false
        case .ink(let ink):
            return polylineDistance(point, ink.samples) <= slop(ink.stroke.weight)
        case .sticky(let note):
            return note.rect.contains(point)
        }
    }

    public static func hitsSelectionRing(_ rect: GlassRect, _ point: GlassPoint) -> Bool {
        let ring = rect.insetBy(-5)
        guard ring.width > 0, ring.height > 0, point.finite else { return false }
        let outsideX = max(ring.minX - point.x, 0, point.x - ring.maxX)
        let outsideY = max(ring.minY - point.y, 0, point.y - ring.maxY)
        if outsideX > 0 || outsideY > 0 { return hypot(outsideX, outsideY) <= 1.5 }
        let inside = min(point.x - ring.minX, ring.maxX - point.x, point.y - ring.minY, ring.maxY - point.y)
        return inside <= 1.5
    }

    public static func bounds(of mark: GlassMark) -> GlassRect {
        switch mark {
        case .shape(let shape): return shape.rect
        case .sticky(let note): return note.rect
        case .arrow(let arrow):
            return bounds(of: arrow.samples + [arrow.tip, arrow.left, arrow.right, arrow.shaftEnd])
        case .ink(let ink):
            return bounds(of: ink.samples)
        }
    }

    public static func paint(_ marks: [GlassMark], selected: String?) -> [GlassPaint] {
        var ops: [GlassPaint] = []
        for mark in marks {
            switch mark {
            case .shape(let shape):
                let pattern = dashPattern(dash: shape.stroke.dash, weight: shape.stroke.weight)
                switch shape.kind {
                case .box:
                    ops.append(.box(rect: shape.rect, radius: cornerRadius, weight: shape.stroke.weight,
                                    dashOn: pattern.on, dashOff: pattern.off))
                case .oval:
                    ops.append(.oval(rect: shape.rect, weight: shape.stroke.weight,
                                     dashOn: pattern.on, dashOff: pattern.off))
                case .diamond:
                    ops.append(.stroke(points: diamondLoop(shape.rect), weight: shape.stroke.weight,
                                       dashOn: pattern.on, dashOff: pattern.off, role: .shape))
                }
            case .arrow(let arrow):
                let pattern = dashPattern(dash: arrow.stroke.dash, weight: arrow.stroke.weight)
                ops.append(.stroke(points: arrow.samples, weight: arrow.stroke.weight,
                                   dashOn: pattern.on, dashOff: pattern.off, role: .arrow))
                ops.append(.stroke(points: [arrow.left, arrow.tip, arrow.right], weight: arrow.stroke.weight,
                                   dashOn: 0, dashOff: 0, role: .head))
            case .ink(let ink):
                let pattern = dashPattern(dash: ink.stroke.dash, weight: ink.stroke.weight)
                ops.append(.stroke(points: ink.samples, weight: ink.stroke.weight,
                                   dashOn: pattern.on, dashOff: pattern.off, role: .ink))
            case .sticky(let note):
                ops.append(.sticky(rect: note.rect, fold: stickyFold, wash: note.wash, lines: note.lines))
            }
            if mark.id == selected {
                ops.append(.selection(rect: bounds(of: mark).insetBy(-5)))
            }
        }
        return ops
    }

    private static func slop(_ weight: Double) -> Double { sanitizedWeight(weight) / 2 + 1 }

    private static func takeLine(_ text: String, capacity: Int, finish: Bool) -> (line: String, rest: String, stopped: Bool) {
        if text.count <= capacity, !finish || text.count <= capacity {
            let needsEllipsis = finish && text.count > capacity
            if !needsEllipsis { return (text, "", false) }
        }
        if finish {
            let keep = max(1, capacity - 1)
            return (String(text.prefix(keep)) + "…", "", true)
        }
        let chunk = String(text.prefix(capacity))
        if let space = chunk.lastIndex(of: " "), space != chunk.startIndex {
            let line = String(chunk[..<space])
            let offset = chunk.distance(from: chunk.startIndex, to: space)
            let rest = String(text.dropFirst(offset)).trimmingCharacters(in: .whitespaces)
            return (line, rest, false)
        }
        let rest = String(text.dropFirst(min(capacity, text.count))).trimmingCharacters(in: .whitespaces)
        return (chunk, rest, false)
    }

    private static func roundedDistance(_ point: GlassPoint, rect: GlassRect) -> Double {
        let halfW = rect.width / 2
        let halfH = rect.height / 2
        let radius = min(cornerRadius, min(halfW, halfH))
        let qx = abs(point.x - rect.midX) - halfW + radius
        let qy = abs(point.y - rect.midY) - halfH + radius
        return hypot(max(qx, 0), max(qy, 0)) + min(max(qx, qy), 0) - radius
    }

    private static func ellipseDistance(_ point: GlassPoint, rect: GlassRect) -> Double {
        let rx = rect.width / 2
        let ry = rect.height / 2
        guard rx > 1e-9, ry > 1e-9 else { return .infinity }
        let radial = hypot((point.x - rect.midX) / rx, (point.y - rect.midY) / ry)
        return abs(radial - 1) * min(rx, ry)
    }

    private static func diamondDistance(_ point: GlassPoint, rect: GlassRect) -> Double {
        let loop = diamondLoop(rect)
        guard loop.count >= 2 else { return .infinity }
        var best = Double.infinity
        for index in 0..<(loop.count - 1) {
            best = min(best, segmentDistance(point, loop[index], loop[index + 1]))
        }
        return best
    }

    private static func diamondLoop(_ rect: GlassRect) -> [GlassPoint] {
        let top = GlassPoint(x: rect.midX, y: rect.minY)
        let right = GlassPoint(x: rect.maxX, y: rect.midY)
        let bottom = GlassPoint(x: rect.midX, y: rect.maxY)
        let left = GlassPoint(x: rect.minX, y: rect.midY)
        return [top, right, bottom, left, top]
    }

    private static func polylineDistance(_ point: GlassPoint, _ points: [GlassPoint]) -> Double {
        guard points.count >= 2 else { return .infinity }
        var best = Double.infinity
        for index in 1..<points.count {
            best = min(best, segmentDistance(point, points[index - 1], points[index]))
        }
        return best
    }

    private static func segmentDistance(_ point: GlassPoint, _ a: GlassPoint, _ b: GlassPoint) -> Double {
        let abx = b.x - a.x
        let aby = b.y - a.y
        let length = abx * abx + aby * aby
        if length < 1e-12 { return distance(point, a) }
        let t = min(1, max(0, ((point.x - a.x) * abx + (point.y - a.y) * aby) / length))
        return distance(point, GlassPoint(x: a.x + abx * t, y: a.y + aby * t))
    }

    private static func pointInTriangle(_ p: GlassPoint, _ a: GlassPoint, _ b: GlassPoint, _ c: GlassPoint) -> Bool {
        func sign(_ p1: GlassPoint, _ p2: GlassPoint, _ p3: GlassPoint) -> Double {
            (p1.x - p3.x) * (p2.y - p3.y) - (p2.x - p3.x) * (p1.y - p3.y)
        }
        let d1 = sign(p, a, b)
        let d2 = sign(p, b, c)
        let d3 = sign(p, c, a)
        let hasNeg = d1 < 0 || d2 < 0 || d3 < 0
        let hasPos = d1 > 0 || d2 > 0 || d3 > 0
        return !(hasNeg && hasPos)
    }

    private static func bounds(of points: [GlassPoint]) -> GlassRect {
        guard let first = points.first else { return GlassRect(x: 0, y: 0, width: 0, height: 0) }
        var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
        for point in points.dropFirst() where point.finite {
            minX = min(minX, point.x)
            maxX = max(maxX, point.x)
            minY = min(minY, point.y)
            maxY = max(maxY, point.y)
        }
        return GlassRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }
}

public struct GlassPoint: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
    public var finite: Bool { x.isFinite && y.isFinite }
}

public struct GlassRect: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double
    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
    public init(from a: GlassPoint, to b: GlassPoint) {
        self.init(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
    }
    public var minX: Double { x }
    public var minY: Double { y }
    public var maxX: Double { x + width }
    public var maxY: Double { y + height }
    public var midX: Double { x + width / 2 }
    public var midY: Double { y + height / 2 }
    public func contains(_ point: GlassPoint) -> Bool {
        point.x >= minX && point.x <= maxX && point.y >= minY && point.y <= maxY
    }
    public func insetBy(_ amount: Double) -> GlassRect {
        GlassRect(x: x + amount, y: y + amount, width: width - amount * 2, height: height - amount * 2)
    }
    public func offsetBy(dx: Double, dy: Double) -> GlassRect {
        GlassRect(x: x + dx, y: y + dy, width: width, height: height)
    }
}

public enum GlassDockSide: String, Equatable, Sendable {
    case bottom, left, right
}

public struct GlassScreen: Equatable, Sendable {
    public var full: GlassRect
    public var menuBar: Double
    public var dock: Double
    public var dockSide: GlassDockSide
    public init(full: GlassRect, menuBar: Double, dock: Double, dockSide: GlassDockSide) {
        self.full = full
        self.menuBar = menuBar.isFinite ? max(0, menuBar) : 0
        self.dock = dock.isFinite ? max(0, dock) : 0
        self.dockSide = dockSide
    }
    public var visible: GlassRect {
        switch dockSide {
        case .bottom:
            return GlassRect(x: full.x, y: full.y + menuBar, width: full.width,
                             height: max(0, full.height - menuBar - dock))
        case .left:
            return GlassRect(x: full.x + dock, y: full.y + menuBar, width: max(0, full.width - dock),
                             height: max(0, full.height - menuBar))
        case .right:
            return GlassRect(x: full.x, y: full.y + menuBar, width: max(0, full.width - dock),
                             height: max(0, full.height - menuBar))
        }
    }
}

public enum GlassDash: String, Equatable, Sendable {
    case solid, dashed, dotted
}

public struct GlassStrokeStyle: Equatable, Sendable {
    public var weight: Double
    public var dash: GlassDash
    public init(weight: Double = 3, dash: GlassDash = .solid) {
        self.weight = GlassBoardPolish.sanitizedWeight(weight)
        self.dash = dash
    }
}

public enum GlassShapeKind: String, Equatable, Sendable {
    case box, oval, diamond
}

public enum GlassOwner: String, Equatable, Sendable {
    case user, assistant
}

public enum GlassTool: String, CaseIterable, Equatable, Sendable {
    case select, box, oval, diamond, arrow, pen, note, erase
    public var title: String {
        switch self {
        case .select: "Select"
        case .box: "Box"
        case .oval: "Oval"
        case .diamond: "Diamond"
        case .arrow: "Arrow"
        case .pen: "Pen"
        case .note: "Note"
        case .erase: "Erase"
        }
    }
    public var draws: Bool { self != .select }
}

public enum GlassRole: String, Equatable, Sendable {
    case shape, arrow, ink, head
}

public enum GlassPaint: Equatable, Sendable {
    case stroke(points: [GlassPoint], weight: Double, dashOn: Double, dashOff: Double, role: GlassRole)
    case box(rect: GlassRect, radius: Double, weight: Double, dashOn: Double, dashOff: Double)
    case oval(rect: GlassRect, weight: Double, dashOn: Double, dashOff: Double)
    case sticky(rect: GlassRect, fold: Double, wash: Double, lines: [String])
    case selection(rect: GlassRect)
}

public struct GlassArrowGeometry: Equatable, Sendable {
    public var samples: [GlassPoint]
    public var shaftEnd: GlassPoint
    public var tip: GlassPoint
    public var left: GlassPoint
    public var right: GlassPoint
    public init(samples: [GlassPoint], shaftEnd: GlassPoint, tip: GlassPoint, left: GlassPoint, right: GlassPoint) {
        self.samples = samples
        self.shaftEnd = shaftEnd
        self.tip = tip
        self.left = left
        self.right = right
    }
}

public struct GlassStickyDraft: Equatable, Sendable {
    public var rect: GlassRect
    public var text: String
    public var lines: [String]
    public var wash: Double
    public init(rect: GlassRect, text: String, lines: [String], wash: Double) {
        self.rect = rect
        self.text = text
        self.lines = lines
        self.wash = wash
    }
}

public struct GlassShapeMark: Equatable, Sendable {
    public var id: String
    public var owner: GlassOwner
    public var kind: GlassShapeKind
    public var rect: GlassRect
    public var stroke: GlassStrokeStyle
    public init(id: String, owner: GlassOwner, kind: GlassShapeKind, rect: GlassRect, stroke: GlassStrokeStyle) {
        self.id = id
        self.owner = owner
        self.kind = kind
        self.rect = rect
        self.stroke = stroke
    }
}

public struct GlassArrowMark: Equatable, Sendable {
    public var id: String
    public var owner: GlassOwner
    public var samples: [GlassPoint]
    public var shaftEnd: GlassPoint
    public var tip: GlassPoint
    public var left: GlassPoint
    public var right: GlassPoint
    public var stroke: GlassStrokeStyle
    public init(id: String, owner: GlassOwner, geometry: GlassArrowGeometry, stroke: GlassStrokeStyle) {
        self.id = id
        self.owner = owner
        self.samples = geometry.samples
        self.shaftEnd = geometry.shaftEnd
        self.tip = geometry.tip
        self.left = geometry.left
        self.right = geometry.right
        self.stroke = stroke
    }
}

public struct GlassInkMark: Equatable, Sendable {
    public var id: String
    public var owner: GlassOwner
    public var samples: [GlassPoint]
    public var stroke: GlassStrokeStyle
    public var bowed: Bool
    public init(id: String, owner: GlassOwner, samples: [GlassPoint], stroke: GlassStrokeStyle, bowed: Bool) {
        self.id = id
        self.owner = owner
        self.samples = samples
        self.stroke = stroke
        self.bowed = bowed
    }
}

public struct GlassStickyMark: Equatable, Sendable {
    public var id: String
    public var owner: GlassOwner
    public var rect: GlassRect
    public var text: String
    public var lines: [String]
    public var wash: Double
    public init(id: String, owner: GlassOwner, draft: GlassStickyDraft) {
        self.id = id
        self.owner = owner
        self.rect = draft.rect
        self.text = draft.text
        self.lines = draft.lines
        self.wash = draft.wash
    }
}

public enum GlassMark: Equatable, Sendable, Identifiable {
    case shape(GlassShapeMark)
    case arrow(GlassArrowMark)
    case ink(GlassInkMark)
    case sticky(GlassStickyMark)

    public var id: String {
        switch self {
        case .shape(let mark): mark.id
        case .arrow(let mark): mark.id
        case .ink(let mark): mark.id
        case .sticky(let mark): mark.id
        }
    }
    public var owner: GlassOwner {
        switch self {
        case .shape(let mark): mark.owner
        case .arrow(let mark): mark.owner
        case .ink(let mark): mark.owner
        case .sticky(let mark): mark.owner
        }
    }
}

public enum GlassClaim: Equatable, Sendable {
    case pass
    case chip
    case mark(String)
    case draw
}

public struct GlassBoardDesk: Equatable, Sendable {
    public private(set) var marks: [GlassMark] = []
    public private(set) var tool: GlassTool = .select
    public private(set) var selected: String?
    public var reduceMotion: Bool
    public var screen: GlassScreen
    public private(set) var chip: GlassRect
    private var serial = 1
    private var claimed: Set<String> = []
    private var anchor: GlassPoint?
    private var inkPath: [GlassPoint] = []
    private var movingID: String?
    private var movingSource: GlassMark?

    public init(screen: GlassScreen, reduceMotion: Bool = false) {
        self.screen = screen
        self.reduceMotion = reduceMotion
        self.chip = GlassBoardPolish.chipFrame(on: screen)
    }

    public var fillOpacity: Double { GlassBoardPolish.sheetOpacity(reduceTransparency: false) }

    public func claim(_ point: GlassPoint) -> GlassClaim {
        guard screen.visible.contains(point) else { return .pass }
        if chip.contains(point) { return .chip }
        if let id = hitMark(point) { return .mark(id) }
        if tool.draws { return .draw }
        return .pass
    }

    public func paint() -> [GlassPaint] { GlassBoardPolish.paint(marks, selected: selected) }

    public mutating func relayout(_ screen: GlassScreen) {
        self.screen = screen
        chip = GlassBoardPolish.chipFrame(on: screen)
    }

    public mutating func choose(_ tool: GlassTool) {
        self.tool = tool
        anchor = nil
        inkPath = []
        movingID = nil
        movingSource = nil
    }

    public mutating func finish() {
        choose(.select)
    }

    public mutating func adopt(_ id: String) {
        claimed.insert(id)
        if let number = GlassBoardPolish.serialNumber(id), number >= serial {
            serial = number + 1
        }
    }

    public mutating func begin(at point: GlassPoint) {
        guard point.finite, screen.visible.contains(point), !chip.contains(point) else { return }
        switch tool {
        case .select:
            if let id = hitMark(point), let source = marks.first(where: { $0.id == id }) {
                selected = id
                movingID = id
                movingSource = source
                anchor = point
            } else {
                selected = nil
                movingID = nil
                movingSource = nil
                anchor = nil
            }
        case .erase:
            anchor = point
            erase(at: point)
        case .pen:
            anchor = point
            inkPath = [point]
        case .box, .oval, .diamond, .arrow, .note:
            anchor = point
        }
    }

    public mutating func move(to point: GlassPoint) {
        guard point.finite, let anchor else { return }
        switch tool {
        case .pen:
            if let last = inkPath.last, GlassBoardPolish.distance(last, point) >= 1.5 {
                inkPath.append(point)
            }
        case .erase:
            erase(at: point)
        case .select:
            guard movingID != nil, let movingSource else { return }
            let dx = point.x - anchor.x
            let dy = point.y - anchor.y
            replace(translate(movingSource, dx: dx, dy: dy))
        default:
            break
        }
    }

    public mutating func end(at point: GlassPoint) {
        let start = anchor
        let path = inkPath
        anchor = nil
        inkPath = []
        movingID = nil
        movingSource = nil
        guard let start, point.finite else { return }
        let travel = GlassBoardPolish.distance(start, point)
        switch tool {
        case .select:
            if travel < GlassBoardPolish.minimumTravel, let id = hitMark(point) {
                selected = id
            }
        case .erase:
            tool = .select
        case .pen:
            var samples = path
            if samples.isEmpty { samples = [start] }
            if let last = samples.last, GlassBoardPolish.distance(last, point) >= 0.5 {
                samples.append(point)
            }
            guard let drawn = GlassBoardPolish.inkSamples(samples, reducedMotion: reduceMotion) else { return }
            let id = mint()
            marks.append(.ink(GlassInkMark(id: id, owner: .user, samples: drawn,
                                           stroke: GlassStrokeStyle(), bowed: !reduceMotion)))
            selected = id
            tool = .select
        case .box, .oval, .diamond:
            guard travel >= GlassBoardPolish.minimumTravel else { return }
            let rect = GlassRect(from: start, to: point)
            guard GlassBoardPolish.acceptsShape(rect, canvas: screen.visible) else { return }
            let kind: GlassShapeKind = switch tool {
            case .oval: .oval
            case .diamond: .diamond
            default: .box
            }
            let id = mint()
            marks.append(.shape(GlassShapeMark(id: id, owner: .user, kind: kind, rect: rect, stroke: GlassStrokeStyle())))
            selected = id
            tool = .select
        case .arrow:
            guard let geometry = GlassBoardPolish.arrowGeometry(from: start, to: point, weight: 3, reducedMotion: reduceMotion) else { return }
            let id = mint()
            marks.append(.arrow(GlassArrowMark(id: id, owner: .user, geometry: geometry, stroke: GlassStrokeStyle())))
            selected = id
            tool = .select
        case .note:
            guard travel < GlassBoardPolish.minimumTravel else { return }
            guard let draft = GlassBoardPolish.makeSticky(text: "Note", at: start, canvas: screen.visible) else { return }
            let id = mint()
            marks.append(.sticky(GlassStickyMark(id: id, owner: .user, draft: draft)))
            selected = id
            tool = .select
        }
    }

    public mutating func revise(id: String, text: String) -> Bool {
        guard let index = marks.firstIndex(where: { $0.id == id }) else { return false }
        guard case .sticky(let note) = marks[index] else { return false }
        guard let draft = GlassBoardPolish.makeSticky(text: text, at: GlassPoint(x: note.rect.x, y: note.rect.y), canvas: screen.visible) else {
            return false
        }
        var kept = note
        kept.text = draft.text
        kept.lines = GlassBoardPolish.fitLines(draft.text, width: GlassBoardPolish.textBounds(in: note.rect).width,
                                               height: GlassBoardPolish.textBounds(in: note.rect).height)
        kept.wash = GlassBoardPolish.stickyWash
        kept.rect = note.rect
        marks[index] = .sticky(kept)
        return true
    }

    /// A model patch may not replace ink the person drew.
    public mutating func applyAssistant(id: String, points: [GlassPoint]) -> Bool {
        guard let mark = marks.first(where: { $0.id == id }) else { return false }
        if mark.owner == .user { return false }
        _ = points
        return false
    }

    private func hitMark(_ point: GlassPoint) -> String? {
        for mark in marks.reversed() {
            if GlassBoardPolish.hits(mark, point) { return mark.id }
            if mark.id == selected, GlassBoardPolish.hitsSelectionRing(GlassBoardPolish.bounds(of: mark), point) {
                return mark.id
            }
        }
        return nil
    }

    private mutating func erase(at point: GlassPoint) {
        let gone = marks.filter { GlassBoardPolish.hits($0, point) }.map(\.id)
        guard !gone.isEmpty else { return }
        marks.removeAll { gone.contains($0.id) }
        if let selected, gone.contains(selected) { self.selected = nil }
    }

    private mutating func mint() -> String {
        while true {
            let id = "g\(serial)"
            serial += 1
            if claimed.insert(id).inserted { return id }
        }
    }

    private mutating func replace(_ mark: GlassMark) {
        guard let index = marks.firstIndex(where: { $0.id == mark.id }) else { return }
        marks[index] = mark
    }

    private func translate(_ mark: GlassMark, dx: Double, dy: Double) -> GlassMark {
        let bounds = GlassBoardPolish.bounds(of: mark)
        var x = bounds.x + dx
        var y = bounds.y + dy
        let visible = screen.visible
        if bounds.width <= visible.width {
            if x < visible.minX { x = visible.minX }
            if x + bounds.width > visible.maxX { x = visible.maxX - bounds.width }
        }
        if bounds.height <= visible.height {
            if y < visible.minY { y = visible.minY }
            if y + bounds.height > visible.maxY { y = visible.maxY - bounds.height }
        }
        let appliedX = x - bounds.x
        let appliedY = y - bounds.y
        return shift(mark, dx: appliedX, dy: appliedY)
    }

    private func shift(_ mark: GlassMark, dx: Double, dy: Double) -> GlassMark {
        switch mark {
        case .shape(var shape):
            shape.rect = shape.rect.offsetBy(dx: dx, dy: dy)
            return .shape(shape)
        case .sticky(var note):
            note.rect = note.rect.offsetBy(dx: dx, dy: dy)
            return .sticky(note)
        case .arrow(var arrow):
            arrow.samples = arrow.samples.map { GlassPoint(x: $0.x + dx, y: $0.y + dy) }
            arrow.shaftEnd = GlassPoint(x: arrow.shaftEnd.x + dx, y: arrow.shaftEnd.y + dy)
            arrow.tip = GlassPoint(x: arrow.tip.x + dx, y: arrow.tip.y + dy)
            arrow.left = GlassPoint(x: arrow.left.x + dx, y: arrow.left.y + dy)
            arrow.right = GlassPoint(x: arrow.right.x + dx, y: arrow.right.y + dy)
            return .arrow(arrow)
        case .ink(var ink):
            ink.samples = ink.samples.map { GlassPoint(x: $0.x + dx, y: $0.y + dy) }
            return .ink(ink)
        }
    }
}
