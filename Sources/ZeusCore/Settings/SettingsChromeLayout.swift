import Foundation

/// Settings window chrome: the top window band, the traffic-light Close button, and the notch header discs.
///
/// Coordinates are points, origin at the top-left, y downward. Nothing here opens a window.
public enum SettingsChromeLayout {
    public static let windowWidth = 1080.0
    public static let windowHeight = 780.0

    /// The strip under the menu bar and above the sidebar mark. Traffic lights live here.
    public static let bandHeight = 40.0
    /// Leading width reserved for Close, miniaturize, and zoom. The rest of the band drags the window.
    public static let trafficWidth = 78.0
    /// The system titlebar hairline is not drawn across the band.
    public static let showsTitlebarSeparator = false

    /// Close is the leading traffic light. Measured for a standard macOS titlebar button.
    public static let closeButton = Rect(x: 8, y: 7, width: 14, height: 14)
    public static let miniaturizeButton = Rect(x: 28, y: 7, width: 14, height: 14)
    public static let zoomButton = Rect(x: 48, y: 7, width: 14, height: 14)

    /// Sidebar mascot. It starts below the band so it does not cover Close.
    public static let mark = Rect(x: 26, y: 48, width: 48, height: 48)
    public static let wordmark = Point(x: 90, y: 51)

    /// Page panel. Its top edge sits on or below the band.
    public static let panel = Rect(x: 218.5, y: 42, width: 845, height: 722)

    /// Open-notch header disc. 30 matches `GlanceTopBar.moreSize`. Crowded rows use 28.
    public static let openDiameter = 30.0
    public static let crowdedDiameter = 28.0

    public enum HeaderRole: String, Sendable {
        case settings
        case close
        case more
    }

    public struct HeaderControl: Equatable, Sendable {
        public var diameter: Double
        public var rimOpacity: Double
        public var symbolOpacity: Double
        /// The disc fill stays black on the black notch. The rim is what makes it readable.
        public var fillIsBlack: Bool
    }

    public struct Point: Equatable, Sendable {
        public var x: Double
        public var y: Double

        public init(x: Double, y: Double) {
            self.x = x
            self.y = y
        }
    }

    public struct Rect: Equatable, Sendable {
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

        public var minX: Double { x }
        public var minY: Double { y }
        public var maxX: Double { x + width }
        public var maxY: Double { y + height }

        public func contains(_ point: Point) -> Bool {
            point.x >= minX && point.x < maxX && point.y >= minY && point.y < maxY
        }
    }

    public static func band(width: Double = windowWidth) -> Rect {
        Rect(x: 0, y: 0, width: width, height: bandHeight)
    }

    public static func overlaps(_ a: Rect, _ b: Rect) -> Bool {
        a.minX < b.maxX && b.minX < a.maxX && a.minY < b.maxY && b.minY < a.maxY
    }

    /// Drag the window band everywhere except the traffic-light cluster.
    public static func bandAcceptsDrag(at point: Point, width: Double = windowWidth) -> Bool {
        let strip = band(width: width)
        guard strip.contains(point) else { return false }
        return point.x >= trafficWidth
    }

    public static func background(_ resolved: WindowGlassPalette.Resolved) -> WindowGlassPalette.RGB {
        WindowGlassPalette.tokens(resolved).window
    }

    public static func headerControl(_ role: HeaderRole, crowded: Bool) -> HeaderControl {
        let close = role == .close
        return HeaderControl(
            diameter: crowded ? crowdedDiameter : openDiameter,
            rimOpacity: close ? 0.34 : 0.18,
            symbolOpacity: close ? 0.95 : 0.85,
            fillIsBlack: true)
    }
}
