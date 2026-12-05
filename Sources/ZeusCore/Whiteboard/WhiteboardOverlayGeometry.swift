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
        let next = min(WhiteboardLimits.maxZoom, max(WhiteboardLimits.minZoom, zoom * factor))
        guard next != zoom, zoom > 0 else { return self }
        let board = boardPoint(fromPanel: panelAnchor)
        return WhiteboardCamera(
            originX: board.x - panelAnchor.x / next,
            originY: board.y - panelAnchor.y / next,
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

func whiteboardDistance(_ a: WhiteboardPoint, _ b: WhiteboardPoint) -> Double {
    let dx = a.x - b.x
    let dy = a.y - b.y
    return (dx * dx + dy * dy).squareRoot()
}
