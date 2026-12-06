import Foundation

/// Where a transparent glass whiteboard sits, and which marks it is allowed to show.
///
/// The board is a slab on one display, not a full-screen capture layer and not a solid card.
/// Chrome rectangles use AppKit global points, origin at the bottom left. Mark points are
/// local to the slab, origin at the top left, the same direction as a talk drawing.
/// This plans the host. It does not open a window, capture the screen, or take a click.
public enum GlassWhiteboardHost {
    public static let preferredWidth = 720.0
    public static let preferredHeight = 480.0
    public static let minimumWidth = 320.0
    public static let minimumHeight = 220.0
    public static let edgeMargin = 24.0
    public static let contentInset = 28.0
    public static let cornerRadius = 28.0
    public static let dismissSize = 28.0
    public static let dismissInset = 8.0
    public static let logicalWidth = 1280.0
    public static let logicalHeight = 720.0
    public static let glassTintAlpha = 0.28
    public static let glassStrokeAlpha = 0.42
    public static let fadeMilliseconds = 180
    /// Solid text on the window fill must clear this ratio. Glass does not claim it:
    /// the desktop behind a see-through slab is unknown.
    public static let minimumSolidContrast = 4.5

    /// Menu bar and Dock from the gap between a display frame and its visible frame.
    /// A visible frame that is not inside the display, or a non-finite value, yields an
    /// empty display so the board stays hidden.
    public static func reading(frame: GlassWhiteboardRect, visible: GlassWhiteboardRect) -> GlassWhiteboardDisplay {
        guard frame.isFinite, visible.isFinite, frame.width > 0, frame.height > 0,
              visible.width > 0, visible.height > 0,
              visible.x >= frame.x - 0.5, visible.y >= frame.y - 0.5,
              visible.maxX <= frame.maxX + 0.5, visible.maxY <= frame.maxY + 0.5 else {
            return GlassWhiteboardDisplay(frame: .init(x: 0, y: 0, width: 0, height: 0), menuBarHeight: 0, dock: nil)
        }
        let menu = max(0, frame.maxY - visible.maxY)
        let bottom = max(0, visible.y - frame.y)
        let left = max(0, visible.x - frame.x)
        let right = max(0, frame.maxX - visible.maxX)
        let dock: GlassWhiteboardDock?
        if bottom >= left && bottom >= right && bottom > 0.5 {
            dock = .bottom(height: bottom)
        } else if left >= right && left > 0.5 {
            dock = .left(width: left)
        } else if right > 0.5 {
            dock = .right(width: right)
        } else {
            dock = nil
        }
        return GlassWhiteboardDisplay(frame: frame, menuBarHeight: menu, dock: dock)
    }

    /// Nil when the display cannot hold the board, or when no revealed mark lands on it.
    public static func layout(draw: TalkDraw, revealed: Set<Int>, display: GlassWhiteboardDisplay,
                              appearance: WindowGlassPalette.Resolved, reduceTransparency: Bool,
                              reduceMotion: Bool, visibleInShare: Bool) -> GlassWhiteboardFrame? {
        guard let board = boardRect(on: display) else { return nil }
        let marks = placed(draw.marks, revealed: revealed, board: board)
        guard !marks.isEmpty else { return nil }
        let palette = WindowGlassPalette.tokens(appearance)
        let material = surface(palette, reduceTransparency: reduceTransparency)
        let ink = inkColor(palette, reduceTransparency: reduceTransparency)
        let halo = haloColor(reduceTransparency: reduceTransparency)
        let dismiss = dismissRect(board: board, display: display.frame)
        let cards = marks.compactMap { mark -> String? in
            if case .card(_, let text) = mark.kind { return text }
            return nil
        }
        return GlassWhiteboardFrame(
            chrome: GlassWhiteboardChrome(
                frame: board,
                dismiss: dismiss,
                cornerRadius: min(Self.cornerRadius, min(board.width, board.height) / 4),
                material: material,
                ink: ink,
                halo: halo,
                ignoresMouseEvents: true,
                dismissIgnoresMouseEvents: false,
                canBecomeKey: false,
                canBecomeMain: false,
                visibleInShare: visibleInShare,
                fadeMilliseconds: reduceMotion ? 0 : Self.fadeMilliseconds,
                levelName: "floating"),
            marks: marks,
            summary: cards.isEmpty ? "Drawing" : cards.joined(separator: ". "))
    }

    private static func boardRect(on display: GlassWhiteboardDisplay) -> GlassWhiteboardRect? {
        guard display.frame.isFinite, display.frame.width > 0, display.frame.height > 0,
              display.menuBarHeight.isFinite, display.menuBarHeight >= 0,
              let dock = dockInsets(display.dock) else { return nil }
        let top = display.frame.maxY - display.menuBarHeight
        let bottom = display.frame.y + dock.bottom
        let left = display.frame.x + dock.left
        let right = display.frame.maxX - dock.right
        var usable = GlassWhiteboardRect(x: left, y: bottom, width: right - left, height: top - bottom)
        usable.x += edgeMargin
        usable.y += edgeMargin
        usable.width -= edgeMargin * 2
        usable.height -= edgeMargin * 2
        guard usable.width >= minimumWidth, usable.height >= minimumHeight else { return nil }
        let width = min(preferredWidth, usable.width)
        let height = min(preferredHeight, usable.height)
        return GlassWhiteboardRect(
            x: usable.x + (usable.width - width) / 2,
            y: usable.y + (usable.height - height) / 2,
            width: width,
            height: height)
    }

    private static func dockInsets(_ dock: GlassWhiteboardDock?) -> (left: Double, right: Double, bottom: Double)? {
        guard let dock else { return (0, 0, 0) }
        switch dock {
        case .bottom(let height):
            guard height.isFinite, height >= 0 else { return nil }
            return (0, 0, height)
        case .left(let width):
            guard width.isFinite, width >= 0 else { return nil }
            return (width, 0, 0)
        case .right(let width):
            guard width.isFinite, width >= 0 else { return nil }
            return (0, width, 0)
        }
    }

    private static func dismissRect(board: GlassWhiteboardRect, display: GlassWhiteboardRect) -> GlassWhiteboardRect {
        let size = dismissSize
        var x = board.maxX - dismissInset - size
        var y = board.maxY - dismissInset - size
        x = min(max(x, max(board.x, display.x)), min(board.maxX, display.maxX) - size)
        y = min(max(y, max(board.y, display.y)), min(board.maxY, display.maxY) - size)
        return GlassWhiteboardRect(x: x, y: y, width: size, height: size)
    }

    private static func surface(_ palette: WindowGlassPalette.Tokens, reduceTransparency: Bool) -> GlassWhiteboardMaterial {
        if reduceTransparency {
            return .solid(
                fill: GlassWhiteboardColor(palette.window, alpha: 1),
                text: GlassWhiteboardColor(palette.text, alpha: 1),
                stroke: GlassWhiteboardColor(palette.panelStroke, alpha: 1))
        }
        return .glass(
            tint: GlassWhiteboardColor(palette.window, alpha: glassTintAlpha),
            stroke: GlassWhiteboardColor(red: 255, green: 255, blue: 255, alpha: glassStrokeAlpha))
    }

    private static func inkColor(_ palette: WindowGlassPalette.Tokens, reduceTransparency: Bool) -> GlassWhiteboardColor {
        if reduceTransparency { return GlassWhiteboardColor(palette.text, alpha: 1) }
        return GlassWhiteboardColor(red: 241, green: 243, blue: 248, alpha: 0.94)
    }

    private static func haloColor(reduceTransparency: Bool) -> GlassWhiteboardColor {
        reduceTransparency
            ? GlassWhiteboardColor(red: 0, green: 0, blue: 0, alpha: 0)
            : GlassWhiteboardColor(red: 0, green: 0, blue: 0, alpha: 0.55)
    }

    private static func placed(_ marks: [TalkDraw.Mark], revealed: Set<Int>, board: GlassWhiteboardRect) -> [GlassWhiteboardMark] {
        let contentWidth = board.width - contentInset * 2
        let contentHeight = board.height - contentInset * 2
        guard contentWidth > 1, contentHeight > 1 else { return [] }
        let scale = min(contentWidth / logicalWidth, contentHeight / logicalHeight)
        guard scale.isFinite, scale > 0 else { return [] }
        let drawnWidth = logicalWidth * scale
        let drawnHeight = logicalHeight * scale
        let originX = contentInset + (contentWidth - drawnWidth) / 2
        let originY = contentInset + (contentHeight - drawnHeight) / 2
        func map(_ point: TalkDraw.Point) -> TalkDraw.Point? {
            guard point.x.isFinite, point.y.isFinite,
                  point.x >= 0, point.y >= 0,
                  point.x <= logicalWidth, point.y <= logicalHeight else { return nil }
            return TalkDraw.Point(x: originX + point.x * scale, y: originY + point.y * scale)
        }
        var placed: [GlassWhiteboardMark] = []
        for mark in marks where revealed.contains(mark.at) {
            switch mark.shape {
            case .ring(let center, let radius):
                guard radius.isFinite, radius > 0, let local = map(center) else { continue }
                placed.append(.init(kind: .ring(center: local, radius: max(4, radius * scale)), sentence: mark.at))
            case .arrow(let from, let to):
                guard let start = map(from), let end = map(to) else { continue }
                placed.append(.init(kind: .arrow(from: start, to: end), sentence: mark.at))
            case .ink(let points):
                let local = points.compactMap(map)
                guard local.count >= 2 else { continue }
                placed.append(.init(kind: .ink(local), sentence: mark.at))
            case .card(let origin, let text):
                let trimmed = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(TalkDraw.maxTextCharacters))
                guard !trimmed.isEmpty, let local = map(origin) else { continue }
                placed.append(.init(kind: .card(origin: local, text: trimmed), sentence: mark.at))
            }
        }
        return placed
    }
}

public struct GlassWhiteboardRect: Equatable, Sendable {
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

    public var maxX: Double { x + width }
    public var maxY: Double { y + height }
    public var isFinite: Bool { x.isFinite && y.isFinite && width.isFinite && height.isFinite }

    public func contains(_ other: GlassWhiteboardRect) -> Bool {
        other.x >= x - 0.01 && other.y >= y - 0.01 && other.maxX <= maxX + 0.01 && other.maxY <= maxY + 0.01
    }
}

public enum GlassWhiteboardDock: Equatable, Sendable {
    case bottom(height: Double)
    case left(width: Double)
    case right(width: Double)
}

public struct GlassWhiteboardDisplay: Equatable, Sendable {
    public var frame: GlassWhiteboardRect
    public var menuBarHeight: Double
    public var dock: GlassWhiteboardDock?

    public init(frame: GlassWhiteboardRect, menuBarHeight: Double, dock: GlassWhiteboardDock?) {
        self.frame = frame
        self.menuBarHeight = menuBarHeight
        self.dock = dock
    }
}

public struct GlassWhiteboardColor: Equatable, Sendable {
    public var red: UInt8
    public var green: UInt8
    public var blue: UInt8
    public var alpha: Double

    public init(red: UInt8, green: UInt8, blue: UInt8, alpha: Double) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    public init(_ rgb: WindowGlassPalette.RGB, alpha: Double) {
        self.init(red: rgb.red, green: rgb.green, blue: rgb.blue, alpha: alpha)
    }

    public var rgb: WindowGlassPalette.RGB { .init(red, green, blue) }
}

public enum GlassWhiteboardMaterial: Equatable, Sendable {
    /// See-through tint. The window blurs the desktop behind this colour. Alpha stays below one.
    case glass(tint: GlassWhiteboardColor, stroke: GlassWhiteboardColor)
    /// Reduce Transparency. Opaque fill from the window palette.
    case solid(fill: GlassWhiteboardColor, text: GlassWhiteboardColor, stroke: GlassWhiteboardColor)

    public var isSolid: Bool {
        if case .solid = self { return true }
        return false
    }
}

public struct GlassWhiteboardChrome: Equatable, Sendable {
    public var frame: GlassWhiteboardRect
    public var dismiss: GlassWhiteboardRect
    public var cornerRadius: Double
    public var material: GlassWhiteboardMaterial
    public var ink: GlassWhiteboardColor
    public var halo: GlassWhiteboardColor
    public var ignoresMouseEvents: Bool
    public var dismissIgnoresMouseEvents: Bool
    public var canBecomeKey: Bool
    public var canBecomeMain: Bool
    public var visibleInShare: Bool
    public var fadeMilliseconds: Int
    public var levelName: String

    public init(frame: GlassWhiteboardRect, dismiss: GlassWhiteboardRect, cornerRadius: Double,
                material: GlassWhiteboardMaterial, ink: GlassWhiteboardColor, halo: GlassWhiteboardColor,
                ignoresMouseEvents: Bool, dismissIgnoresMouseEvents: Bool, canBecomeKey: Bool,
                canBecomeMain: Bool, visibleInShare: Bool, fadeMilliseconds: Int, levelName: String) {
        self.frame = frame
        self.dismiss = dismiss
        self.cornerRadius = cornerRadius
        self.material = material
        self.ink = ink
        self.halo = halo
        self.ignoresMouseEvents = ignoresMouseEvents
        self.dismissIgnoresMouseEvents = dismissIgnoresMouseEvents
        self.canBecomeKey = canBecomeKey
        self.canBecomeMain = canBecomeMain
        self.visibleInShare = visibleInShare
        self.fadeMilliseconds = fadeMilliseconds
        self.levelName = levelName
    }
}

public struct GlassWhiteboardMark: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case ring(center: TalkDraw.Point, radius: Double)
        case arrow(from: TalkDraw.Point, to: TalkDraw.Point)
        case ink([TalkDraw.Point])
        case card(origin: TalkDraw.Point, text: String)
    }

    public var kind: Kind
    public var sentence: Int

    public init(kind: Kind, sentence: Int) {
        self.kind = kind
        self.sentence = sentence
    }
}

public struct GlassWhiteboardFrame: Equatable, Sendable {
    public var chrome: GlassWhiteboardChrome
    public var marks: [GlassWhiteboardMark]
    public var summary: String

    public init(chrome: GlassWhiteboardChrome, marks: [GlassWhiteboardMark], summary: String) {
        self.chrome = chrome
        self.marks = marks
        self.summary = summary
    }
}

/// One turn owns the board. A later callback from an older turn cannot show or hide it.
/// After the owner closes it, the same turn stays hidden until a new turn begins.
public struct GlassWhiteboardSession: Equatable, Sendable {
    public private(set) var token: UUID?
    public private(set) var ownerDismissed: Bool
    public private(set) var frame: GlassWhiteboardFrame?

    public init() {
        token = nil
        ownerDismissed = false
        frame = nil
    }

    public enum Update: Equatable, Sendable {
        case ignored
        case hidden
        case shown(GlassWhiteboardFrame)
    }

    public mutating func begin(_ token: UUID) {
        self.token = token
        ownerDismissed = false
        frame = nil
    }

    public mutating func end() {
        token = nil
        ownerDismissed = false
        frame = nil
    }

    public mutating func dismiss() {
        guard token != nil else { return }
        ownerDismissed = true
        frame = nil
    }

    public mutating func show(token: UUID, draw: TalkDraw, revealed: Set<Int>, display: GlassWhiteboardDisplay,
                              appearance: WindowGlassPalette.Resolved, reduceTransparency: Bool,
                              reduceMotion: Bool, visibleInShare: Bool) -> Update {
        guard self.token == token, !ownerDismissed else { return .ignored }
        guard let next = GlassWhiteboardHost.layout(
            draw: draw, revealed: revealed, display: display, appearance: appearance,
            reduceTransparency: reduceTransparency, reduceMotion: reduceMotion,
            visibleInShare: visibleInShare) else {
            frame = nil
            return .hidden
        }
        frame = next
        return .shown(next)
    }
}
