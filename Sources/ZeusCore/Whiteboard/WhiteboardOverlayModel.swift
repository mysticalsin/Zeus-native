import Foundation

public enum WhiteboardOwner: String, Codable, Sendable {
    case user
    case assistant
}

public enum WhiteboardScope: String, Codable, Sendable {
    case turn
    case persistent
}

/// Host mark kinds. `explanationKind` is the existing scene-protocol kind a sibling
/// should build. This host does not add a wire kind and does not decode model code.
public enum WhiteboardMarkKind: String, Codable, Sendable, CaseIterable {
    case point, ring, frame, highlight, path, underline, arrow, connector
    case label, badge, pill, card
    case rectangle, ellipse, diamond, line, ink

    public var explanationKind: String {
        switch self {
        case .point: "point"
        case .ring: "ring"
        case .frame, .rectangle: "roundedRectangle"
        case .highlight: "highlight"
        case .path, .ellipse, .diamond, .line, .ink: "path"
        case .underline: "underline"
        case .arrow: "arrow"
        case .connector: "connector"
        case .label: "label"
        case .badge, .pill: "badge"
        case .card: "card"
        }
    }

    public var drawsClosedOutline: Bool {
        switch self {
        case .frame, .highlight, .rectangle, .ellipse, .diamond, .card, .badge, .pill:
            return true
        default:
            return false
        }
    }

    public var isTextBox: Bool {
        switch self {
        case .label, .badge, .pill, .card: return true
        default: return false
        }
    }
}

public enum WhiteboardInkColor: String, Codable, Sendable, CaseIterable {
    case ink, red, blue, green, orange, purple, cyan, clear

    public static func allowed(_ name: String) -> Bool {
        Self(rawValue: name) != nil
    }
}

public struct WhiteboardStyle: Equatable, Sendable, Codable {
    public var stroke: String
    public var fill: String
    public var lineWidth: Double
    public var dashed: Bool
    public var roughness: Double
    public var fillOpacity: Double
    public var opacity: Double

    public init(stroke: String = WhiteboardInkColor.ink.rawValue,
                fill: String = WhiteboardInkColor.clear.rawValue,
                lineWidth: Double = 2.5, dashed: Bool = false, roughness: Double = 0.35,
                fillOpacity: Double = 0, opacity: Double = 1) {
        self.stroke = stroke
        self.fill = fill
        self.lineWidth = lineWidth
        self.dashed = dashed
        self.roughness = roughness
        self.fillOpacity = fillOpacity
        self.opacity = opacity
    }

    public static let glassStroke = WhiteboardStyle()

    public var isValid: Bool {
        WhiteboardInkColor.allowed(stroke) && WhiteboardInkColor.allowed(fill)
            && lineWidth.isFinite && (0.5...16).contains(lineWidth)
            && roughness.isFinite && (0...1).contains(roughness)
            && fillOpacity.isFinite && (0...WhiteboardLimits.maxFillOpacity).contains(fillOpacity)
            && opacity.isFinite && (0...1).contains(opacity)
    }

    public func cycledColor() -> WhiteboardStyle {
        var copy = self
        let cycle = [WhiteboardInkColor.ink, .red, .blue, .green, .orange, .purple, .cyan]
        let index = cycle.firstIndex { $0.rawValue == stroke } ?? 0
        copy.stroke = cycle[(index + 1) % cycle.count].rawValue
        return copy
    }

    public func cycledWeight() -> WhiteboardStyle {
        var copy = self
        let cycle = [1.5, 2.5, 4.0, 7.0]
        let index = cycle.firstIndex { abs($0 - lineWidth) < 0.2 } ?? 0
        copy.lineWidth = cycle[(index + 1) % cycle.count]
        return copy
    }
}

public struct WhiteboardMark: Equatable, Sendable, Codable, Identifiable {
    public var id: String
    public var revision: Int
    public var owner: WhiteboardOwner
    public var scope: WhiteboardScope
    public var kind: WhiteboardMarkKind
    public var displayID: UInt32
    public var origin: WhiteboardPoint
    public var size: WhiteboardSize
    public var points: [WhiteboardPoint]
    public var radius: Double
    public var text: String
    public var fromID: String?
    public var toID: String?
    public var style: WhiteboardStyle
    public var z: Int
    public var seed: UInt64
    public var userLocked: Bool
    public var accessibleDescription: String

    public init(id: String, revision: Int = 1, owner: WhiteboardOwner = .user,
                scope: WhiteboardScope = .persistent, kind: WhiteboardMarkKind, displayID: UInt32,
                origin: WhiteboardPoint = .zero, size: WhiteboardSize = .init(width: 0, height: 0),
                points: [WhiteboardPoint] = [], radius: Double = 0, text: String = "",
                fromID: String? = nil, toID: String? = nil, style: WhiteboardStyle = .glassStroke,
                z: Int = 0, seed: UInt64 = 1, userLocked: Bool = false, accessibleDescription: String? = nil) {
        self.id = id
        self.revision = revision
        self.owner = owner
        self.scope = scope
        self.kind = kind
        self.displayID = displayID
        self.origin = origin
        self.size = size
        self.points = points
        self.radius = radius
        self.text = text
        self.fromID = fromID
        self.toID = toID
        self.style = style
        self.z = z
        self.seed = seed
        self.userLocked = userLocked
        self.accessibleDescription = accessibleDescription ?? Self.defaultDescription(kind: kind, text: text)
    }

    public static func defaultDescription(kind: WhiteboardMarkKind, text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        switch kind {
        case .point: return "A point on the glass"
        case .ring: return "A ring on the glass"
        case .frame, .rectangle: return "A rectangle on the glass"
        case .highlight: return "A highlight on the glass"
        case .ellipse: return "An ellipse on the glass"
        case .diamond: return "A diamond on the glass"
        case .arrow: return "An arrow on the glass"
        case .line, .path, .ink, .underline: return "A stroke on the glass"
        case .connector: return "A connector on the glass"
        case .label: return "Text on the glass"
        case .badge, .pill: return "A label on the glass"
        case .card: return "A note on the glass"
        }
    }

    public var bounds: WhiteboardRect {
        switch kind {
        case .point, .ring:
            let r = max(radius, kind == .point ? 5 : 1)
            return WhiteboardRect(x: origin.x - r, y: origin.y - r, width: r * 2, height: r * 2)
        case .label, .badge, .pill:
            let estimated = Self.textSize(text)
            return WhiteboardRect(x: origin.x, y: origin.y, width: estimated.width, height: estimated.height)
        case .rectangle, .frame, .highlight, .ellipse, .diamond, .card:
            return WhiteboardRect(x: origin.x, y: origin.y, width: max(size.width, 0), height: max(size.height, 0))
        case .path, .underline, .arrow, .line, .ink, .connector:
            guard let first = points.first else {
                return WhiteboardRect(x: origin.x, y: origin.y, width: 0, height: 0)
            }
            var minX = first.x, minY = first.y, maxX = first.x, maxY = first.y
            for point in points {
                minX = min(minX, point.x); minY = min(minY, point.y)
                maxX = max(maxX, point.x); maxY = max(maxY, point.y)
            }
            return WhiteboardRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        }
    }

    public static func textSize(_ text: String) -> WhiteboardSize {
        let count = max(1, text.count)
        return WhiteboardSize(width: min(280, Double(count) * 8 + 20), height: text.contains("\n") ? 52 : 28)
    }

    public func contains(_ point: WhiteboardPoint, tolerance: Double) -> Bool {
        let pad = max(6, style.lineWidth * 0.5 + tolerance)
        switch kind {
        case .point:
            return whiteboardDistance(point, origin) <= max(radius, 5) + pad
        case .ring:
            let distance = abs(whiteboardDistance(point, origin) - max(radius, 1))
            return distance <= pad
        case .label, .badge, .pill, .card, .highlight:
            return bounds.insetBy(dx: -4, dy: -4).contains(point)
        case .rectangle, .frame, .ellipse, .diamond:
            if style.fillOpacity > 0.04 && bounds.contains(point) { return true }
            return outlineHit(point, tolerance: pad)
        case .path, .underline, .arrow, .line, .ink:
            return polylineHit(points, point: point, tolerance: pad)
        case .connector:
            return false
        }
    }

    private func outlineHit(_ point: WhiteboardPoint, tolerance: Double) -> Bool {
        let outline: [WhiteboardPoint]
        switch kind {
        case .ellipse:
            outline = WhiteboardSketch.ellipse(in: bounds, samples: 24)
        case .diamond:
            outline = WhiteboardSketch.diamond(in: bounds)
        default:
            outline = WhiteboardSketch.roundedRectangle(in: bounds, cornerRadius: kind == .rectangle ? 4 : 10, samples: 2)
        }
        return polylineHit(outline, point: point, tolerance: tolerance)
    }

    private func polylineHit(_ line: [WhiteboardPoint], point: WhiteboardPoint, tolerance: Double) -> Bool {
        guard line.count >= 2 else { return false }
        for index in 1..<line.count {
            if distance(point, toSegment: line[index - 1], line[index]) <= tolerance { return true }
        }
        return false
    }

    private func distance(_ point: WhiteboardPoint, toSegment a: WhiteboardPoint, _ b: WhiteboardPoint) -> Double {
        let dx = b.x - a.x
        let dy = b.y - a.y
        let lengthSquared = dx * dx + dy * dy
        if lengthSquared <= 0.000_001 { return whiteboardDistance(point, a) }
        let t = min(1, max(0, ((point.x - a.x) * dx + (point.y - a.y) * dy) / lengthSquared))
        return whiteboardDistance(point, WhiteboardPoint(x: a.x + dx * t, y: a.y + dy * t))
    }
}

public enum WhiteboardHit: Equatable, Sendable {
    case none
    case mark(String)
    case chip(String)

    public var kindName: String {
        switch self {
        case .none: "none"
        case .mark: "mark"
        case .chip: "chip"
        }
    }
}

public enum WhiteboardInteraction: String, Codable, Sendable {
    case passive
    case armed
    case drawing
    case editingText
}

/// What the panel should do with the pointer. The board fill is always clear.
public struct WhiteboardChromePolicy: Equatable, Sendable {
    public static let boardFillOpacity = 0.0
    public static let chipFillOpacity = 0.28
    public static let labelWashOpacity = 0.42
    public static let panelIsOpaque = false
    public static let canBecomeMain = false
    /// Panel points a press must travel before empty glass leaves click-through.
    /// A click shorter than this is not a stroke.
    public static let emptyGlassDrawDistance = 4.0

    public var ignoresMouseEvents: Bool
    public var canBecomeKey: Bool
    public var boardFillOpacity: Double

    public init(ignoresMouseEvents: Bool, canBecomeKey: Bool, boardFillOpacity: Double = WhiteboardChromePolicy.boardFillOpacity) {
        self.ignoresMouseEvents = ignoresMouseEvents
        self.canBecomeKey = canBecomeKey
        self.boardFillOpacity = boardFillOpacity
    }

    /// Passive glass passes clicks through. Arming a tool does not capture empty glass.
    /// A stroke in progress (`.drawing`) does. Ink, the editor, and the chip are hits.
    /// Text editing is key only while the pointer is on the editor or the chip.
    /// Empty glass is not the key window, so the click reaches the desktop.
    public static func resolve(interaction: WhiteboardInteraction, hit: WhiteboardHit, capturesEmptyGlass: Bool) -> WhiteboardChromePolicy {
        _ = capturesEmptyGlass
        switch interaction {
        case .editingText:
            let live = hit != .none
            return WhiteboardChromePolicy(ignoresMouseEvents: !live, canBecomeKey: live)
        case .drawing:
            // A stroke is already traveling. Mouse-down on empty glass stays `.armed`
            // and click-through until the pointer moves `emptyGlassDrawDistance`.
            return WhiteboardChromePolicy(ignoresMouseEvents: false, canBecomeKey: false)
        case .armed, .passive:
            return WhiteboardChromePolicy(ignoresMouseEvents: hit == .none, canBecomeKey: false)
        }
    }
}

/// Which monitor delivered a click the glass itself did not own.
public enum WhiteboardPointerRoute: String, Sendable {
    case local
    case global
}

/// What VoiceOver should land on. Empty glass is the desktop. The chip and a live editor stay
/// named even while the panel is ignoring the mouse.
public enum WhiteboardAccessibilityTarget: Equatable, Sendable {
    case desktop
    case chip(String)
    case mark(String)
    case editor(String)
}

public enum WhiteboardGlassHost {
    public static func accessibilityTarget(hit: WhiteboardHit, editingID: String?) -> WhiteboardAccessibilityTarget {
        switch hit {
        case .none:
            return .desktop
        case .chip(let id):
            return .chip(id)
        case .mark(let id):
            if editingID == id { return .editor(id) }
            return .mark(id)
        }
    }

    /// A press on empty glass is remembered from the monitor that saw it.
    /// The window behind the glass may belong to this app (local) or another app (global).
    /// The panel does not enter drawing until the pointer travels.
    public static func tracksEmptyGlassPress(
        route: WhiteboardPointerRoute,
        panelIgnoresMouse: Bool,
        interaction: WhiteboardInteraction,
        capturesEmptyGlass: Bool,
        hit: WhiteboardHit
    ) -> Bool {
        switch route {
        case .local, .global:
            return panelIgnoresMouse && interaction == .armed && capturesEmptyGlass && hit == .none
        }
    }
}

public struct WhiteboardChipButton: Equatable, Sendable {
    public var id: String
    public var title: String
    public var frame: WhiteboardRect

    public init(id: String, title: String, frame: WhiteboardRect) {
        self.id = id
        self.title = title
        self.frame = frame
    }
}

public struct WhiteboardChipLayout: Equatable, Sendable {
    public var frame: WhiteboardRect
    public var buttons: [WhiteboardChipButton]

    public init(frame: WhiteboardRect, buttons: [WhiteboardChipButton]) {
        self.frame = frame
        self.buttons = buttons
    }

    public static let empty = WhiteboardChipLayout(frame: .init(x: 0, y: 0, width: 0, height: 0), buttons: [])

    public func hit(_ point: WhiteboardPoint) -> String? {
        buttons.last { $0.frame.contains(point) }?.id
    }

    /// A compact chip inside `visible` when the Dock or menu bar covers part of the panel.
    /// `visible` is panel-local, top-left origin, y down. Nil uses the whole panel.
    public static func layout(panel: WhiteboardSize, buttons: [(id: String, title: String)],
                             visible: WhiteboardRect? = nil) -> WhiteboardChipLayout {
        let area = visible ?? WhiteboardRect(x: 0, y: 0, width: panel.width, height: panel.height)
        let margin = 20.0
        let gap = 6.0
        let rowHeight = 28.0
        let maxWidth = max(120, area.width - margin * 2)
        var rows: [[(id: String, title: String, width: Double)]] = [[]]
        var rowWidth = 0.0
        for button in buttons {
            let width = min(160, max(36, Double(button.title.count) * 7 + 16))
            let needed = (rows[rows.count - 1].isEmpty ? 0 : gap) + width
            if rowWidth + needed > maxWidth && !rows[rows.count - 1].isEmpty {
                rows.append([])
                rowWidth = 0
            }
            let used = rows[rows.count - 1].isEmpty ? width : gap + width
            rows[rows.count - 1].append((button.id, button.title, width))
            rowWidth += used
        }
        let contentWidth = rows.map { row in
            row.reduce(0) { $0 + $1.width } + gap * Double(max(0, row.count - 1))
        }.max() ?? 0
        let contentHeight = Double(rows.count) * rowHeight + gap * Double(max(0, rows.count - 1))
        let originX = area.x + margin
        let originY = max(area.y + margin, area.maxY - margin - contentHeight - 12)
        var placed: [WhiteboardChipButton] = []
        for (rowIndex, row) in rows.enumerated() {
            var x = originX + 8
            let y = originY + 6 + Double(rowIndex) * (rowHeight + gap)
            for button in row {
                placed.append(WhiteboardChipButton(
                    id: button.id, title: button.title,
                    frame: WhiteboardRect(x: x, y: y, width: button.width, height: rowHeight)))
                x += button.width + gap
            }
        }
        let frame = WhiteboardRect(x: originX, y: originY, width: contentWidth + 16, height: contentHeight + 12)
        return WhiteboardChipLayout(frame: frame, buttons: placed)
    }
}

/// The text field and its hit rect are the same rectangle. A field that is wider
/// than the callout still accepts the pointer; there is no ignore gap over the editor.
public enum WhiteboardEditorFrame {
    public static let minimumWidth = 80.0
    public static let minimumHeight = 28.0

    public static func bounds(around callout: WhiteboardRect) -> WhiteboardRect {
        WhiteboardRect(x: callout.x, y: callout.y,
                       width: max(callout.width, minimumWidth),
                       height: max(callout.height, minimumHeight))
    }
}

public struct WhiteboardPresentedMark: Equatable, Sendable {
    public var id: String
    public var kind: WhiteboardMarkKind
    public var points: [WhiteboardPoint]
    public var bounds: WhiteboardRect
    public var text: String
    public var stroke: String
    public var fill: String
    public var lineWidth: Double
    public var dashed: Bool
    public var opacity: Double
    public var fillOpacity: Double
    public var arrow: Bool
    public var accessibleDescription: String

    public init(id: String, kind: WhiteboardMarkKind, points: [WhiteboardPoint], bounds: WhiteboardRect,
                text: String, stroke: String, fill: String, lineWidth: Double, dashed: Bool,
                opacity: Double, fillOpacity: Double, arrow: Bool, accessibleDescription: String) {
        self.id = id
        self.kind = kind
        self.points = points
        self.bounds = bounds
        self.text = text
        self.stroke = stroke
        self.fill = fill
        self.lineWidth = lineWidth
        self.dashed = dashed
        self.opacity = opacity
        self.fillOpacity = fillOpacity
        self.arrow = arrow
        self.accessibleDescription = accessibleDescription
    }
}

public struct WhiteboardOverlaySnapshot: Equatable, Sendable {
    public var displayID: UInt32
    public var boardFillOpacity: Double
    public var marks: [WhiteboardPresentedMark]
    public var chip: WhiteboardChipLayout
    public var policy: WhiteboardChromePolicy
    public var playheadMs: Double
    public var interaction: WhiteboardInteraction
    public var armedToolTitle: String?

    public init(displayID: UInt32, boardFillOpacity: Double = WhiteboardChromePolicy.boardFillOpacity,
                marks: [WhiteboardPresentedMark], chip: WhiteboardChipLayout, policy: WhiteboardChromePolicy,
                playheadMs: Double, interaction: WhiteboardInteraction, armedToolTitle: String?) {
        self.displayID = displayID
        self.boardFillOpacity = boardFillOpacity
        self.marks = marks
        self.chip = chip
        self.policy = policy
        self.playheadMs = playheadMs
        self.interaction = interaction
        self.armedToolTitle = armedToolTitle
    }
}

/// The document a sibling scene-protocol agent can turn into explanation objects.
/// Geometry is display-local, top-left, y down. This is not a model wire event.
public struct WhiteboardSceneProjection: Equatable, Sendable, Codable {
    public static let typeName = "zeus.whiteboard.overlay"
    public static let version = 1

    public var type: String
    public var version: Int
    public var space: String
    public var displayID: UInt32
    public var width: Double
    public var height: Double
    public var backingScale: Double
    public var objects: [WhiteboardProjectedObject]

    public init(type: String = WhiteboardSceneProjection.typeName, version: Int = WhiteboardSceneProjection.version,
                space: String = "overlayLocalTopLeftYDown", displayID: UInt32, width: Double, height: Double,
                backingScale: Double, objects: [WhiteboardProjectedObject]) {
        self.type = type
        self.version = version
        self.space = space
        self.displayID = displayID
        self.width = width
        self.height = height
        self.backingScale = backingScale
        self.objects = objects
    }
}

public struct WhiteboardProjectedObject: Equatable, Sendable, Codable {
    public var id: String
    public var revision: Int
    public var owner: String
    public var scope: String
    public var hostKind: String
    public var explanationKind: String
    public var origin: [Double]
    public var size: [Double]
    public var points: [[Double]]
    public var radius: Double
    public var text: String
    public var fromID: String?
    public var toID: String?
    public var stroke: String
    public var fill: String
    public var lineWidth: Double
    public var dashed: Bool
    public var roughness: Double
    public var fillOpacity: Double
    public var opacity: Double
    public var z: Int
    public var seed: UInt64
    public var userLocked: Bool
    public var accessibleDescription: String

    public init(mark: WhiteboardMark) {
        id = mark.id
        revision = mark.revision
        owner = mark.owner.rawValue
        scope = mark.scope.rawValue
        hostKind = mark.kind.rawValue
        explanationKind = mark.kind.explanationKind
        origin = [mark.origin.x, mark.origin.y]
        size = [mark.size.width, mark.size.height]
        points = mark.points.map { [$0.x, $0.y] }
        radius = mark.radius
        text = mark.text
        fromID = mark.fromID
        toID = mark.toID
        stroke = mark.style.stroke
        fill = mark.style.fill
        lineWidth = mark.style.lineWidth
        dashed = mark.style.dashed
        roughness = mark.style.roughness
        fillOpacity = mark.style.fillOpacity
        opacity = mark.style.opacity
        z = mark.z
        seed = mark.seed
        userLocked = mark.userLocked
        accessibleDescription = mark.accessibleDescription
    }
}
