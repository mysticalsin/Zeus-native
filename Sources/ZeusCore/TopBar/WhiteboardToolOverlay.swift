import Foundation

/// Layout contract for the screenshot whiteboard tools.
///
/// The tools float on a clear card over the picture. Selection is a name and a
/// contrasting ring, so a white swatch is not marked with a white stroke.
public enum WhiteboardToolOverlay {
    /// Floating card. The picture stays visible through and around it.
    public static let placement = Placement.clearOverlay
    /// Smallest control. Stroke width is not the hit target.
    public static let minimumHit = 28.0

    public enum Placement: String, Equatable, Sendable {
        case clearOverlay
    }

    public enum Band: String, Equatable, Sendable {
        case mark
        case cover
    }

    /// Edge that stays visible on the swatch fill.
    public enum ContrastRing: String, Equatable, Sendable {
        case light
        case dark

        public var hex: String {
            switch self {
            case .light: "#F4F6F8"
            case .dark: "#111827"
            }
        }
    }

    public struct Chip: Equatable, Sendable, Identifiable {
        public var tool: ScreenshotTool
        public var band: Band
        public var title: String
        public var symbol: String
        public var key: String
        public var gesture: String

        public var id: String { tool.rawValue }
    }

    public struct Swatch: Equatable, Sendable, Identifiable {
        public var hex: String
        public var name: String
        public var ring: ContrastRing

        public var id: String { hex }
    }

    public struct Stroke: Equatable, Sendable, Identifiable {
        public var points: Double
        public var title: String

        public var id: Double { points }
    }

    public struct Palette: Equatable, Sendable {
        public var chips: [Chip]
        public var swatches: [Swatch]
        public var strokes: [Stroke]
    }

    public static let palette = Palette(
        chips: [
            chip(.arrow, .mark, "1", "Drag from the tail to the tip."),
            chip(.rect, .mark, "2", "Drag the box."),
            chip(.ellipse, .mark, "3", "Drag the oval."),
            chip(.highlight, .mark, "4", "Drag a see-through wash."),
            chip(.freehand, .mark, "5", "Draw the stroke."),
            chip(.text, .mark, "6", "Click where the label sits."),
            chip(.stepBadge, .mark, "7", "Click to drop the next number."),
            chip(.blurRedact, .cover, "8", "Drag what to blur."),
            chip(.pixelateRedact, .cover, "9", "Drag what to pixelate."),
            chip(.crop, .cover, "0", "Drag the area to keep."),
        ],
        swatches: [
            swatch("#F59E0B", "Amber"),
            swatch("#EF4444", "Coral"),
            swatch("#3B82F6", "Sky"),
            swatch("#10B981", "Mint"),
            swatch("#FFFFFF", "White"),
            swatch("#111827", "Charcoal"),
        ],
        strokes: [
            Stroke(points: 2, title: "Fine"),
            Stroke(points: 3, title: "Medium"),
            Stroke(points: 5, title: "Bold"),
        ]
    )

    /// Glass fill. Reduce Transparency uses an opaque card so the tools stay readable.
    public static func fillOpacity(reduceTransparency: Bool) -> Double {
        reduceTransparency ? 1 : 0.72
    }

    public static func chips(in band: Band) -> [Chip] {
        palette.chips.filter { $0.band == band }
    }

    public static func chip(forKey key: String) -> Chip? {
        guard key.count == 1 else { return nil }
        return palette.chips.first { $0.key == key }
    }

    /// Spoken and visible selection. The title is in the sentence, not only a color.
    public static func announces(_ tool: ScreenshotTool) -> String {
        guard let chip = palette.chips.first(where: { $0.tool == tool }) else { return "" }
        return "\(chip.title). \(chip.gesture)"
    }

    /// Perceived luminance in thousandths. A light fill gets a dark ring.
    public static func ring(forHex hex: String) -> ContrastRing {
        guard let (red, green, blue) = channels(hex) else { return .light }
        let luminance = (2126 * red + 7152 * green + 722 * blue) / 255
        return luminance >= 6200 ? .dark : .light
    }

    private static func chip(_ tool: ScreenshotTool, _ band: Band, _ key: String, _ gesture: String) -> Chip {
        Chip(tool: tool, band: band, title: tool.title, symbol: tool.symbol, key: key, gesture: gesture)
    }

    private static func swatch(_ hex: String, _ name: String) -> Swatch {
        Swatch(hex: hex, name: name, ring: ring(forHex: hex))
    }

    private static func channels(_ hex: String) -> (Int, Int, Int)? {
        let raw = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard raw.count == 6, let value = Int(raw, radix: 16), value >= 0 else { return nil }
        return ((value >> 16) & 0xFF, (value >> 8) & 0xFF, value & 0xFF)
    }
}
