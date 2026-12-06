import Foundation

/// Which Recordly display is selected, how it is named, and where its tile sits, as `Double`
/// edges. The caller supplies the list. This type does not read a screen, a pointer, or a clock.
public enum RecordlyDisplayChoiceBox {
    public struct Choice: Equatable, Sendable {
        public var id: UInt32
        public var stableID: String?
        public var isMain: Bool

        public init(id: UInt32, stableID: String? = nil, isMain: Bool = false) {
            self.id = id
            self.stableID = stableID
            self.isMain = isMain
        }
    }

    public enum Source: String, Equatable, Sendable {
        /// The display the owner already chose in this session and that is still connected.
        case current
        /// The display the owner chose last time, found again by its stable identity.
        case remembered
        /// The display with the menu bar.
        case main
        case firstAvailable
        case none
    }

    public struct Decision: Equatable, Sendable {
        public var selected: UInt32?
        public var source: Source
        /// The current choice was set but is no longer connected.
        public var lostCurrent: Bool

        public init(selected: UInt32?, source: Source, lostCurrent: Bool) {
            self.selected = selected
            self.source = source
            self.lostCurrent = lostCurrent
        }
    }

    public struct Frame: Equatable, Sendable {
        public var id: UInt32
        public var x: Double
        public var y: Double
        public var width: Double
        public var height: Double

        public init(id: UInt32, x: Double, y: Double, width: Double, height: Double) {
            self.id = id
            self.x = x
            self.y = y
            self.width = width
            self.height = height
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
    }

    public struct Tile: Equatable, Sendable {
        public var id: UInt32
        public var rect: Rect

        public init(id: UInt32, rect: Rect) {
            self.id = id
            self.rect = rect
        }
    }

    /// Order: the owner's current choice, then the remembered display, then the main display,
    /// then the first one. An id of zero is never a display.
    public static func decide(displays: [Choice], current: UInt32?, remembered: String?) -> Decision {
        let usable = displays.filter { $0.id != 0 }
        let lost = current.map { id in !usable.contains { $0.id == id } } ?? false
        if let current, usable.contains(where: { $0.id == current }) {
            return Decision(selected: current, source: .current, lostCurrent: false)
        }
        if let remembered, !remembered.isEmpty,
           let match = usable.first(where: { $0.stableID == remembered }) {
            return Decision(selected: match.id, source: .remembered, lostCurrent: lost)
        }
        if let main = usable.first(where: \.isMain) {
            return Decision(selected: main.id, source: .main, lostCurrent: lost)
        }
        if let first = usable.first {
            return Decision(selected: first.id, source: .firstAvailable, lostCurrent: lost)
        }
        return Decision(selected: nil, source: .none, lostCurrent: lost)
    }

    /// The trimmed name, or "Display N" when the system gave none. `position` is zero-based.
    public static func title(name: String?, position: Int) -> String {
        let trimmed = RecordlyDisplayNameBox.trimmedName(name ?? "")
        return trimmed.isEmpty ? "Display \(position + 1)" : trimmed
    }

    /// "1512 x 982" using the multiplication sign. Halves round away from zero.
    public static func size(width: Double, height: Double) -> String {
        "\(Int(width.rounded())) \u{00D7} \(Int(height.rounded()))"
    }

    /// The compact single-display row: "Built-in Retina Display, Main".
    public static func compactLine(name: String?, position: Int, isMain: Bool) -> String {
        let label = title(name: name, position: position)
        return isMain ? "\(label), Main" : label
    }

    /// What VoiceOver reads for one display.
    public static func spokenLabel(name: String?, position: Int, width: Double, height: Double, isMain: Bool) -> String {
        let base = "\(title(name: name, position: position)), \(size(width: width, height: height))"
        return isMain ? "\(base), main display" : base
    }

    public struct Point: Equatable, Sendable {
        public var x: Double
        public var y: Double

        public init(x: Double, y: Double) {
            self.x = x
            self.y = y
        }
    }

    /// Rectangles proportional to the frames, centred in the bounds. Frames use a top-left origin.
    /// Each tile is inset by `gap / 2`, and never by more than a quarter of the tile.
    /// A gap that is not a positive finite number is treated as none. A tile that is not finite,
    /// has no area, or leaves the preview bounds is dropped. A repeated id keeps the first tile.
    public static func arrangement(displays: [Frame], boundsWidth: Double, boundsHeight: Double, gap: Double = 3) -> [Tile] {
        let gap = gap.isFinite && gap > 0 ? gap : 0
        let usable = displays.filter { frame in
            frame.id != 0 && frame.width > 0 && frame.height > 0
                && frame.x.isFinite && frame.y.isFinite
                && frame.width.isFinite && frame.height.isFinite
        }
        guard let first = usable.first,
              boundsWidth.isFinite, boundsHeight.isFinite, boundsWidth > 0, boundsHeight > 0 else { return [] }
        let combined = usable.dropFirst().reduce(rect(first)) { united($0, rect($1)) }
        guard combined.width.isFinite, combined.height.isFinite, combined.width > 0, combined.height > 0 else { return [] }
        let scale = min(boundsWidth / combined.width, boundsHeight / combined.height)
        guard scale.isFinite, scale > 0 else { return [] }
        let offsetX = (boundsWidth - combined.width * scale) / 2
        let offsetY = (boundsHeight - combined.height * scale) / 2
        guard offsetX.isFinite, offsetY.isFinite else { return [] }
        var seen = Set<UInt32>()
        var tiles: [Tile] = []
        for display in usable {
            guard seen.insert(display.id).inserted else { continue }
            let placed = Rect(
                x: offsetX + (display.x - combined.x) * scale,
                y: offsetY + (display.y - combined.y) * scale,
                width: display.width * scale,
                height: display.height * scale)
            guard placed.x.isFinite, placed.y.isFinite, placed.width.isFinite, placed.height.isFinite,
                  placed.width > 0, placed.height > 0 else { continue }
            let inset = min(gap / 2, placed.width / 4, placed.height / 4)
            guard inset.isFinite, inset >= 0 else { continue }
            let drawn = insetBy(placed, dx: inset, dy: inset)
            guard drawn.x.isFinite, drawn.y.isFinite, drawn.width.isFinite, drawn.height.isFinite,
                  drawn.width > 0, drawn.height > 0,
                  drawn.x >= -0.000_001, drawn.y >= -0.000_001,
                  drawn.x + drawn.width <= boundsWidth + 0.000_001,
                  drawn.y + drawn.height <= boundsHeight + 0.000_001 else { continue }
            tiles.append(Tile(id: display.id, rect: drawn))
        }
        return tiles
    }

    /// Pixel size of a monitor still that keeps the display's point aspect. The longer edge is
    /// `maxEdge`. Nil when the frame is not a finite positive rectangle.
    public static func thumbnailPixels(width: Double, height: Double, maxEdge: Int = 640) -> (width: Int, height: Int)? {
        guard width.isFinite, height.isFinite, width > 0, height > 0, maxEdge > 0 else { return nil }
        let scale = Double(maxEdge) / max(width, height)
        let pixelWidth = (width * scale).rounded()
        let pixelHeight = (height * scale).rounded()
        guard pixelWidth.isFinite, pixelHeight.isFinite, pixelWidth >= 1, pixelHeight >= 1,
              pixelWidth <= Double(Int.max), pixelHeight <= Double(Int.max) else { return nil }
        return (Int(pixelWidth), Int(pixelHeight))
    }

    /// A point in the drawn tile, mapped onto the display frame. Both spaces use a top-left origin
    /// and y down. The minimum edges are inside. The maximum edges are outside.
    public static func displayPoint(previewX: Double, previewY: Double, tile: Rect, display: Frame) -> Point? {
        guard let unit = unitPoint(x: previewX, y: previewY, in: tile) else { return nil }
        return finitePoint(x: display.x + unit.x * display.width, y: display.y + unit.y * display.height, frame: display)
    }

    /// The inverse of `displayPoint`. Nil when the point is outside the display frame.
    public static func previewPoint(displayX: Double, displayY: Double, tile: Rect, display: Frame) -> Point? {
        guard let unit = unitPoint(x: displayX, y: displayY, in: rect(display)) else { return nil }
        return finitePoint(x: tile.x + unit.x * tile.width, y: tile.y + unit.y * tile.height, frame: Frame(
            id: display.id, x: tile.x, y: tile.y, width: tile.width, height: tile.height))
    }

    private static func rect(_ frame: Frame) -> Rect {
        Rect(x: frame.x, y: frame.y, width: frame.width, height: frame.height)
    }

    /// Unit position inside a rectangle. The minimum edges are inside. The maximum edges are outside.
    private static func unitPoint(x: Double, y: Double, in box: Rect) -> Point? {
        guard x.isFinite, y.isFinite, box.x.isFinite, box.y.isFinite,
              box.width.isFinite, box.height.isFinite, box.width > 0, box.height > 0,
              x >= box.x, y >= box.y, x < box.x + box.width, y < box.y + box.height else { return nil }
        return Point(x: (x - box.x) / box.width, y: (y - box.y) / box.height)
    }

    private static func finitePoint(x: Double, y: Double, frame: Frame) -> Point? {
        guard x.isFinite, y.isFinite, frame.width > 0, frame.height > 0,
              x >= frame.x, y >= frame.y, x < frame.x + frame.width, y < frame.y + frame.height else { return nil }
        return Point(x: x, y: y)
    }

    private static func united(_ lhs: Rect, _ rhs: Rect) -> Rect {
        let minX = min(lhs.x, rhs.x)
        let minY = min(lhs.y, rhs.y)
        let maxX = max(lhs.x + lhs.width, rhs.x + rhs.width)
        let maxY = max(lhs.y + lhs.height, rhs.y + rhs.height)
        return Rect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    private static func insetBy(_ rect: Rect, dx: Double, dy: Double) -> Rect {
        Rect(x: rect.x + dx, y: rect.y + dy, width: rect.width - dx * 2, height: rect.height - dy * 2)
    }
}
