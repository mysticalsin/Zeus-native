import Foundation

/// Where a transparent glass whiteboard sits on one display.
///
/// The veil covers the whole display and stays click-through, the same job as the pointing
/// overlay: the pointer keeps working underneath. The glass board is centered in the area
/// that remains after the caller subtracts the menu bar and dock. This type does not read a
/// screen, open a window, capture pixels, or perform a click. The numbers are Zeus's own.
/// No reference recording was compared, and nothing here is another product's layout.
public enum GlassWhiteboardHost {
    public static let margin = 24.0
    public static let minimumBoard = Size(width: 280, height: 180)
    /// Below the preferred size, a display may still host a smaller board.
    public static let tightMargin = 12.0
    public static let smallestBoard = Size(width: 120, height: 80)
    public static let preferredBoard = Size(width: 960, height: 600)
    public static let contentInset = 18.0
    public static let cornerRadius = 22.0
    /// Translucent veil. The view tints it with `Glass.canvas`.
    public static let veilOpacity = 0.42
    /// Solid enough to read when Reduce Transparency is on. Not a measured contrast ratio.
    public static let solidVeilOpacity = 0.96
    /// Requested frost radius. Zero when Reduce Transparency is on. Not a measured blur.
    public static let frostRadius = 18.0
    public static let glassFillOpacity = 0.22
    public static let solidGlassOpacity = 1.0
    public static let hairlineOpacity = 0.16
    public static let solidHairlineOpacity = 0.28
    public static let fadeSeconds = 0.18
    public static let strokeWidth = 3.0
    /// Matches `Glass.text`. The view paints that token.
    public static let strokeOpacity = 0.94
    public static let maxStrokes = 32
    public static let maxPoints = 64
    public static let maxCaptionCharacters = 80
    public static let accessibilityName = "Whiteboard"
    /// `NSWindow.Level.screenSaver`, the level `MarkOverlay` already uses to sit above menus.
    public static let windowLevelName = "screenSaver"
    public static let panelIgnoresMouseEvents = true
    public static let isOpaque = false
    public static let canBecomeKey = false
    public static let canBecomeMain = false
    public static let capturesScreen = false
    public static let performsUserAction = false
    public static let sharingHiddenByDefault = true

    public struct Point: Equatable, Sendable {
        public var x: Double
        public var y: Double
        public init(x: Double, y: Double) { self.x = x; self.y = y }
    }

    public struct Size: Equatable, Sendable {
        public var width: Double
        public var height: Double
        public init(width: Double, height: Double) { self.width = width; self.height = height }
    }

    /// AppKit global points, or panel-local points. Minimum edges are inside. Maximum edges are outside.
    public struct Rect: Equatable, Sendable {
        public var x: Double
        public var y: Double
        public var width: Double
        public var height: Double
        public init(x: Double, y: Double, width: Double, height: Double) {
            self.x = x; self.y = y; self.width = width; self.height = height
        }
        public var minX: Double { x }
        public var minY: Double { y }
        public var maxX: Double { x + width }
        public var maxY: Double { y + height }
        public var midX: Double { x + width / 2 }
        public var midY: Double { y + height / 2 }
        public func contains(_ point: Point) -> Bool {
            point.x >= minX && point.x < maxX && point.y >= minY && point.y < maxY
        }
        public func insetBy(dx: Double, dy: Double) -> Rect {
            Rect(x: x + dx, y: y + dy, width: width - 2 * dx, height: height - 2 * dy)
        }
        public func intersects(_ other: Rect) -> Bool {
            !(maxX <= other.minX || other.maxX <= minX || maxY <= other.minY || other.maxY <= minY)
        }
    }

    /// Bands already occupied by system chrome, in points. The host does not measure them.
    public struct Chrome: Equatable, Sendable {
        public var top: Double
        public var bottom: Double
        public var leading: Double
        public var trailing: Double
        public init(top: Double, bottom: Double, leading: Double, trailing: Double) {
            self.top = top; self.bottom = bottom; self.leading = leading; self.trailing = trailing
        }
        public static let none = Chrome(top: 0, bottom: 0, leading: 0, trailing: 0)
    }

    public struct Display: Equatable, Sendable {
        public var id: String
        public var frame: Rect
        public var chrome: Chrome
        public init(id: String, frame: Rect, chrome: Chrome) {
            self.id = id; self.frame = frame; self.chrome = chrome
        }
    }

    /// One stroke in canvas points. The origin is the top-left of the canvas, and y grows downward.
    public struct Stroke: Equatable, Sendable {
        public var points: [Point]
        public init(points: [Point]) { self.points = points }
    }

    public enum Region: Equatable, Sendable {
        case outside
        case veil
        case board
    }

    public struct Placement: Equatable, Sendable {
        public var displayID: String
        /// Full display, AppKit global points. The panel uses this frame.
        public var panelFrame: Rect
        /// Glass board in AppKit global points.
        public var boardGlobal: Rect
        /// Menu bar, dock, and side bands the board must not enter.
        public var reserved: [Rect]
        public var veilClickThrough: Bool
        public var frostRadius: Double
        public var veilOpacity: Double
        public var glassOpacity: Double
        public var hairlineOpacity: Double
        public var solidGlass: Bool
        public var fadeSeconds: Double
        public var cornerRadius: Double
        /// Panel size. The origin of `board` and `content` is the panel's top-left, y downward.
        public var panelSize: Size
        public var board: Rect
        public var content: Rect
    }

    /// Placements for every display that can host a board. A later duplicate id is dropped.
    /// An empty id, a non-finite frame, a negative chrome band, or an area too small is skipped.
    public static func place(displays: [Display], reduceMotion: Bool, reduceTransparency: Bool) -> [Placement] {
        var seen: Set<String> = []
        var placed: [Placement] = []
        for display in displays {
            guard !display.id.isEmpty, seen.insert(display.id).inserted else { continue }
            guard let placement = place(display: display, reduceMotion: reduceMotion, reduceTransparency: reduceTransparency) else { continue }
            placed.append(placement)
        }
        return placed
    }

    public static func place(display: Display, reduceMotion: Bool, reduceTransparency: Bool) -> Placement? {
        guard !display.id.isEmpty, finite(display.frame), display.frame.width > 0, display.frame.height > 0 else { return nil }
        let chrome = display.chrome
        guard [chrome.top, chrome.bottom, chrome.leading, chrome.trailing].allSatisfy({ $0.isFinite && $0 >= 0 }) else { return nil }
        let usableWidth = display.frame.width - chrome.leading - chrome.trailing
        let usableHeight = display.frame.height - chrome.top - chrome.bottom
        guard usableWidth > 0, usableHeight > 0 else { return nil }
        guard let boardSize = boardSize(usableWidth: usableWidth, usableHeight: usableHeight) else { return nil }

        let usableX = display.frame.x + chrome.leading
        let usableY = display.frame.y + chrome.bottom
        let board = Rect(
            x: usableX + (usableWidth - boardSize.width) / 2,
            y: usableY + (usableHeight - boardSize.height) / 2,
            width: boardSize.width,
            height: boardSize.height)
        let inset = min(contentInset, max(0, min(board.width, board.height) / 2 - 8))
        let content = board.insetBy(dx: inset, dy: inset)
        guard content.width > 0, content.height > 0, finite(board), finite(content) else { return nil }

        let localBoard = Rect(x: board.x - display.frame.x, y: board.y - display.frame.y, width: board.width, height: board.height)
        let localContent = Rect(x: content.x - display.frame.x, y: content.y - display.frame.y, width: content.width, height: content.height)
        let solid = reduceTransparency
        return Placement(
            displayID: display.id,
            panelFrame: display.frame,
            boardGlobal: board,
            reserved: reservedBands(display.frame, chrome),
            veilClickThrough: true,
            frostRadius: solid ? 0 : frostRadius,
            veilOpacity: solid ? solidVeilOpacity : veilOpacity,
            glassOpacity: solid ? solidGlassOpacity : glassFillOpacity,
            hairlineOpacity: solid ? solidHairlineOpacity : hairlineOpacity,
            solidGlass: solid,
            fadeSeconds: reduceMotion ? 0 : fadeSeconds,
            cornerRadius: min(cornerRadius, min(board.width, board.height) / 2),
            panelSize: Size(width: display.frame.width, height: display.frame.height),
            board: topLeft(localBoard, panelHeight: display.frame.height),
            content: topLeft(localContent, panelHeight: display.frame.height))
    }

    /// Canvas point to the panel's top-left content rect. Nil when the canvas or the point is unusable,
    /// or when the point lies outside the canvas.
    public static func map(_ point: Point, canvas: Size, content: Rect) -> Point? {
        guard canvas.width > 0, canvas.height > 0, canvas.width.isFinite, canvas.height.isFinite,
              point.x.isFinite, point.y.isFinite,
              point.x >= 0, point.y >= 0, point.x <= canvas.width, point.y <= canvas.height,
              finite(content), content.width > 0, content.height > 0 else { return nil }
        return Point(
            x: content.x + (point.x / canvas.width) * content.width,
            y: content.y + (point.y / canvas.height) * content.height)
    }

    public static func admittedStrokes(_ strokes: [Stroke]) -> [Stroke] {
        strokes.prefix(maxStrokes).map { stroke in
            Stroke(points: Array(stroke.points.prefix(maxPoints)))
        }.filter { $0.points.count >= 2 }
    }

    public static func clippedCaption(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > maxCaptionCharacters else { return trimmed }
        return String(trimmed.prefix(maxCaptionCharacters))
    }

    public static func accessibilityLabel(caption: String) -> String {
        let text = clippedCaption(caption)
        return text.isEmpty ? accessibilityName : text
    }

    /// Global AppKit point. The board is distinct from the veil, and both still pass clicks.
    public static func region(_ point: Point, panelFrame: Rect, boardGlobal: Rect) -> Region {
        guard point.x.isFinite, point.y.isFinite, panelFrame.contains(point) else { return .outside }
        return boardGlobal.contains(point) ? .board : .veil
    }

    /// AppKit bottom-left rect to a top-left rect in a panel of `panelHeight`.
    public static func topLeft(_ rect: Rect, panelHeight: Double) -> Rect {
        Rect(x: rect.x, y: panelHeight - (rect.y + rect.height), width: rect.width, height: rect.height)
    }

    private static func boardSize(usableWidth: Double, usableHeight: Double) -> Size? {
        let margin = min(Self.margin, max(0, min(usableWidth, usableHeight) / 4))
        var width = min(preferredBoard.width, usableWidth - 2 * margin)
        var height = min(preferredBoard.height, usableHeight - 2 * margin)
        if width >= minimumBoard.width, height >= minimumBoard.height {
            return Size(width: width, height: height)
        }
        let tight = min(tightMargin, max(0, min(usableWidth, usableHeight) / 4))
        width = usableWidth - 2 * tight
        height = usableHeight - 2 * tight
        guard width >= smallestBoard.width, height >= smallestBoard.height else { return nil }
        return Size(width: width, height: height)
    }

    private static func reservedBands(_ frame: Rect, _ chrome: Chrome) -> [Rect] {
        var bands: [Rect] = []
        if chrome.top > 0 {
            bands.append(Rect(x: frame.x, y: frame.maxY - chrome.top, width: frame.width, height: chrome.top))
        }
        if chrome.bottom > 0 {
            bands.append(Rect(x: frame.x, y: frame.y, width: frame.width, height: chrome.bottom))
        }
        if chrome.leading > 0 {
            bands.append(Rect(x: frame.x, y: frame.y, width: chrome.leading, height: frame.height))
        }
        if chrome.trailing > 0 {
            bands.append(Rect(x: frame.maxX - chrome.trailing, y: frame.y, width: chrome.trailing, height: frame.height))
        }
        return bands
    }

    private static func finite(_ rect: Rect) -> Bool {
        rect.x.isFinite && rect.y.isFinite && rect.width.isFinite && rect.height.isFinite
    }
}
