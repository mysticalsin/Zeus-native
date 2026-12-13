import Foundation

/// Overlay coordinates for the glass whiteboard.
///
/// Display-local points use a top-left origin and y down, in logical points.
/// That is the same plane as explanation canvas space and as a normalized
/// `u = x / width`, `v = y / height` point. AppKit global points stay bottom-left,
/// so the conversion flips y the same way `ExplanationCaptureGeometry.globalPoint` does.
/// Backing scale is recorded and is not a substitute for logical points.
public struct WhiteboardPoint: Equatable, Sendable, Codable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    public static let zero = WhiteboardPoint(x: 0, y: 0)

    public func moved(by delta: WhiteboardPoint) -> WhiteboardPoint {
        WhiteboardPoint(x: x + delta.x, y: y + delta.y)
    }
}

public struct WhiteboardSize: Equatable, Sendable, Codable {
    public var width: Double
    public var height: Double

    public init(width: Double, height: Double) {
        self.width = width
        self.height = height
    }
}

public struct WhiteboardRect: Equatable, Sendable, Codable {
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

    public var midX: Double { x + width / 2 }
    public var midY: Double { y + height / 2 }
    public var maxX: Double { x + width }
    public var maxY: Double { y + height }

    public func contains(_ point: WhiteboardPoint) -> Bool {
        point.x >= x && point.y >= y && point.x <= maxX && point.y <= maxY
    }

    public func insetBy(dx: Double, dy: Double) -> WhiteboardRect {
        WhiteboardRect(x: x + dx, y: y + dy, width: width - dx * 2, height: height - dy * 2)
    }

    public func contains(_ other: WhiteboardRect) -> Bool {
        other.width >= -0.001 && other.height >= -0.001
            && other.x >= x - 0.001 && other.y >= y - 0.001
            && other.maxX <= maxX + 0.001 && other.maxY <= maxY + 0.001
    }

    public func intersects(_ other: WhiteboardRect) -> Bool {
        width > 0 && height > 0 && other.width > 0 && other.height > 0
            && x < other.maxX && maxX > other.x && y < other.maxY && maxY > other.y
    }

    public func intersection(_ other: WhiteboardRect) -> WhiteboardRect {
        let left = max(x, other.x)
        let top = max(y, other.y)
        let right = min(maxX, other.maxX)
        let bottom = min(maxY, other.maxY)
        return WhiteboardRect(x: left, y: top, width: max(0, right - left), height: max(0, bottom - top))
    }
}

/// One display in AppKit global points. Origins may be negative.
public struct WhiteboardDisplayFrame: Equatable, Sendable, Codable {
    public var displayID: UInt32
    public var globalX: Double
    public var globalY: Double
    public var width: Double
    public var height: Double
    public var backingScale: Double

    public init(displayID: UInt32, globalX: Double, globalY: Double, width: Double, height: Double, backingScale: Double) {
        self.displayID = displayID
        self.globalX = globalX
        self.globalY = globalY
        self.width = width
        self.height = height
        self.backingScale = backingScale
    }

    public var isUsable: Bool {
        displayID != 0 && width > 1 && height > 1 && width <= WhiteboardLimits.coordinate
            && height <= WhiteboardLimits.coordinate
            && [globalX, globalY, backingScale].allSatisfy(\.isFinite)
            && (0.5...8).contains(backingScale)
    }
}

/// Board points are display-local and ignore pan and zoom.
/// Panel points are the glass view's top-left, y-down pixels after the camera.
public struct WhiteboardCamera: Equatable, Sendable, Codable {
    public var originX: Double
    public var originY: Double
    public var zoom: Double

    public init(originX: Double = 0, originY: Double = 0, zoom: Double = 1) {
        self.originX = originX
        self.originY = originY
        self.zoom = zoom
    }

    public static let identity = WhiteboardCamera()

    public func panelPoint(fromBoard point: WhiteboardPoint) -> WhiteboardPoint {
        WhiteboardPoint(x: (point.x - originX) * zoom, y: (point.y - originY) * zoom)
    }

    public func boardPoint(fromPanel point: WhiteboardPoint) -> WhiteboardPoint {
        WhiteboardPoint(x: originX + point.x / zoom, y: originY + point.y / zoom)
    }

    /// Keeps the board point under `panelAnchor` fixed while zoom changes.
    public func zoomed(by factor: Double, around panelAnchor: WhiteboardPoint) -> WhiteboardCamera {
        guard factor.isFinite, factor > 0, zoom.isFinite, zoom > 0,
              WhiteboardCoordinates.finite(panelAnchor) else { return self }
        let next = min(WhiteboardLimits.maxZoom, max(WhiteboardLimits.minZoom, zoom * factor))
        guard next != zoom, next.isFinite, next > 0 else { return self }
        let board = boardPoint(fromPanel: panelAnchor)
        let originX = board.x - panelAnchor.x / next
        let originY = board.y - panelAnchor.y / next
        guard originX.isFinite, originY.isFinite else { return self }
        return WhiteboardCamera(
            originX: originX,
            originY: originY,
            zoom: next)
    }
}

public enum WhiteboardLimits {
    public static let coordinate = 16_384.0
    public static let marks = 256
    public static let points = 1_024
    public static let textBytes = 1_024
    public static let minZoom = 0.25
    public static let maxZoom = 6.0
    public static let undoDepth = 40
    /// Shape and note washes stay translucent. The glass itself is never filled.
    public static let maxFillOpacity = 0.4
}

public enum WhiteboardCoordinates {
    public static func global(fromLocal point: WhiteboardPoint, display: WhiteboardDisplayFrame) -> WhiteboardPoint {
        WhiteboardPoint(
            x: display.globalX + point.x,
            y: display.globalY + display.height - point.y)
    }

    public static func local(fromGlobal point: WhiteboardPoint, display: WhiteboardDisplayFrame) -> WhiteboardPoint {
        WhiteboardPoint(
            x: point.x - display.globalX,
            y: display.globalY + display.height - point.y)
    }

    /// Normalized overlay point, top-left origin, y down. `u = x / width`, `v = y / height`.
    public static func normalized(fromLocal point: WhiteboardPoint, display: WhiteboardDisplayFrame) -> WhiteboardPoint {
        WhiteboardPoint(x: point.x / display.width, y: point.y / display.height)
    }

    public static func local(fromNormalized point: WhiteboardPoint, display: WhiteboardDisplayFrame) -> WhiteboardPoint {
        WhiteboardPoint(x: point.x * display.width, y: point.y * display.height)
    }

    public static func finite(_ value: Double) -> Bool {
        value.isFinite && abs(value) <= WhiteboardLimits.coordinate
    }

    public static func finite(_ point: WhiteboardPoint) -> Bool {
        finite(point.x) && finite(point.y)
    }
}

/// Final frame for a label, badge, or pill.
///
/// `compact` is true when no full-size candidate sits inside `display` and clear of the other marks.
/// The frame is then clamped inside the display, and scaled down when it is larger than the display.
/// This value is the final frame. The function does not animate. A caller that would otherwise travel
/// snaps here when Reduce Motion is on.
public struct WhiteboardLabelPlacement: Equatable, Sendable {
    public static let gap = 8.0

    public var bounds: WhiteboardRect
    public var compact: Bool

    /// Candidates are above, below, left, right, then the four diagonals, each `gap` away from `anchor`.
    /// The score prefers a frame inside the display, then one that misses `occupied`, then the earlier candidate.
    /// The same inputs therefore keep the same frame.
    ///
    /// `reduceMotion` does not add a traveling sample. Both values return this final frame so the caller can snap.
    public static func place(anchor: WhiteboardPoint, size: WhiteboardSize, display: WhiteboardRect,
                             occupied: [WhiteboardRect], gap: Double = WhiteboardLabelPlacement.gap,
                             reduceMotion: Bool = false) -> WhiteboardLabelPlacement {
        let placed = choose(anchor: anchor, size: size, display: display, occupied: occupied, gap: gap)
        if reduceMotion { return placed }
        return placed
    }

    private static let sides = ["above", "below", "left", "right", "aboveLeft", "aboveRight", "belowLeft", "belowRight"]

    private static func choose(anchor: WhiteboardPoint, size: WhiteboardSize, display: WhiteboardRect,
                               occupied: [WhiteboardRect], gap: Double) -> WhiteboardLabelPlacement {
        guard [anchor.x, anchor.y, size.width, size.height, display.x, display.y, display.width, display.height].allSatisfy(\.isFinite),
              display.width > 0, display.height > 0 else {
            return WhiteboardLabelPlacement(bounds: WhiteboardRect(x: 0, y: 0, width: 0, height: 0), compact: true)
        }
        let spacing = gap.isFinite && gap >= 0 ? gap : Self.gap
        let width = size.width.isFinite ? max(size.width, 1) : 1
        let height = size.height.isFinite ? max(size.height, 1) : 1
        let fitsDisplay = width <= display.width + 0.001 && height <= display.height + 0.001
        let scale = min(1, display.width / width, display.height / height)
        let used = WhiteboardSize(width: width * scale, height: height * scale)
        let shrunk = !fitsDisplay || size.width < 1 || size.height < 1
        let obstacles = occupied.filter { rect in
            [rect.x, rect.y, rect.width, rect.height].allSatisfy(\.isFinite) && rect.width >= 0 && rect.height >= 0
        }
        let candidates = sides.enumerated().map { index, side in
            (index, rect(anchor: anchor, size: used, gap: spacing, side: side))
        }
        let best = candidates.max { lhs, rhs in
            let left = score(lhs.1, index: lhs.0, display: display, occupied: obstacles)
            let right = score(rhs.1, index: rhs.0, display: display, occupied: obstacles)
            if left != right { return left < right }
            return lhs.0 > rhs.0
        }
        guard let best else {
            return WhiteboardLabelPlacement(bounds: clamp(WhiteboardRect(x: display.x, y: display.y, width: used.width, height: used.height), to: display), compact: true)
        }
        let clear = obstacles.allSatisfy { !$0.intersects(best.1) }
        if !shrunk && display.contains(best.1) && clear {
            return WhiteboardLabelPlacement(bounds: best.1, compact: false)
        }
        return WhiteboardLabelPlacement(bounds: clamp(best.1, to: display), compact: true)
    }

    private static func score(_ rect: WhiteboardRect, index: Int, display: WhiteboardRect, occupied: [WhiteboardRect]) -> Int {
        let inside = insideScore(rect, display: display)
        let clear = occupied.allSatisfy { !$0.intersects(rect) } ? 1 : 0
        let preference = sides.count - index
        return inside * 100 + clear * 10 + preference
    }

    private static func insideScore(_ rect: WhiteboardRect, display: WhiteboardRect) -> Int {
        if display.contains(rect) { return 1_000 }
        let area = rect.width * rect.height
        guard area.isFinite, area > 0 else { return 0 }
        let overlap = rect.intersection(display)
        let fraction = (overlap.width * overlap.height) / area
        guard fraction.isFinite else { return 0 }
        return Int((min(1, max(0, fraction)) * 999).rounded(.down))
    }

    private static func rect(anchor: WhiteboardPoint, size: WhiteboardSize, gap: Double, side: String) -> WhiteboardRect {
        let width = size.width
        let height = size.height
        let x: Double
        let y: Double
        switch side {
        case "below":
            x = anchor.x - width / 2
            y = anchor.y + gap
        case "left":
            x = anchor.x - gap - width
            y = anchor.y - height / 2
        case "right":
            x = anchor.x + gap
            y = anchor.y - height / 2
        case "aboveLeft":
            x = anchor.x - gap - width
            y = anchor.y - gap - height
        case "aboveRight":
            x = anchor.x + gap
            y = anchor.y - gap - height
        case "belowLeft":
            x = anchor.x - gap - width
            y = anchor.y + gap
        case "belowRight":
            x = anchor.x + gap
            y = anchor.y + gap
        default:
            x = anchor.x - width / 2
            y = anchor.y - gap - height
        }
        return WhiteboardRect(x: x, y: y, width: width, height: height)
    }

    private static func clamp(_ rect: WhiteboardRect, to display: WhiteboardRect) -> WhiteboardRect {
        let safeDisplayW = display.width.isFinite ? max(0, display.width) : 0
        let safeDisplayH = display.height.isFinite ? max(0, display.height) : 0
        let rawW = rect.width.isFinite ? rect.width : 0
        let rawH = rect.height.isFinite ? rect.height : 0
        let width = min(max(rawW, 0), safeDisplayW)
        let height = min(max(rawH, 0), safeDisplayH)
        var x = rect.x.isFinite ? rect.x : display.x
        var y = rect.y.isFinite ? rect.y : display.y
        if x < display.x { x = display.x }
        if y < display.y { y = display.y }
        if x + width > display.maxX { x = display.maxX - width }
        if y + height > display.maxY { y = display.maxY - height }
        return WhiteboardRect(x: x, y: y, width: width, height: height)
    }
}

public func whiteboardDistance(_ a: WhiteboardPoint, _ b: WhiteboardPoint) -> Double {
    hypot(a.x - b.x, a.y - b.y)
}
