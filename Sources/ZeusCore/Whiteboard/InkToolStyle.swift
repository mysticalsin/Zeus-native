import Foundation

/// Ink for a whiteboard mark. Weight, colour, and dash are the whole style card.
/// The board behind the ink stays clear; this type does not describe a page fill.
public struct InkToolStyle: Equatable, Sendable {
    public var weight: Double
    public var color: InkToolColor
    public var dash: InkToolDash

    public init(weight: Double = 2.5, color: InkToolColor = .ink, dash: InkToolDash = .solid) {
        let resolved = weight.isFinite ? weight : 2.5
        self.weight = min(max(resolved, 1), 24)
        self.color = color
        self.dash = dash
    }

    /// Local wash for a sticky note. The rest of the overlay is not painted.
    public static let stickyWashAlpha = 0.55
}

public enum InkToolDash: String, CaseIterable, Codable, Sendable, Equatable {
    case solid
    case dashed
    case dotted

    /// On and off lengths in overlay points at the default weight. Empty means a continuous stroke.
    public var intervals: [Double] { intervals(weight: 2.5) }

    /// Gaps stay wider than the stroke, so a heavy dotted line does not close into a solid bar.
    public func intervals(weight: Double) -> [Double] {
        let weight = min(max(weight.isFinite ? weight : 2.5, 1), 24)
        switch self {
        case .solid:
            return []
        case .dashed:
            return [max(10, weight * 2), max(8, weight + 3)]
        case .dotted:
            return [max(1.5, weight * 0.45), max(6, weight + 4)]
        }
    }

    public var title: String {
        switch self {
        case .solid: "Solid"
        case .dashed: "Dashed"
        case .dotted: "Dotted"
        }
    }
}

public struct InkToolColor: Equatable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double

    public init(red: Double, green: Double, blue: Double) {
        self.red = Self.clamp(red)
        self.green = Self.clamp(green)
        self.blue = Self.clamp(blue)
    }

    public init?(hex: String) {
        let cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        let digits = cleaned.count == 3
            ? cleaned.map { String($0) + String($0) }.joined()
            : cleaned
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else { return nil }
        self.init(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }

    public var hex: String {
        String(format: "#%02X%02X%02X", Self.byte(red), Self.byte(green), Self.byte(blue))
    }

    public static let ink = InkToolColor(red: 0.122, green: 0.141, blue: 0.188)
    public static let red = InkToolColor(red: 0.890, green: 0.259, blue: 0.259)
    public static let blue = InkToolColor(red: 0.231, green: 0.510, blue: 0.965)
    public static let green = InkToolColor(red: 0.133, green: 0.545, blue: 0.392)
    public static let amber = InkToolColor(red: 0.910, green: 0.580, blue: 0.180)

    public static let palette: [InkToolColor] = [.ink, .red, .blue, .green, .amber]

    private static func clamp(_ channel: Double) -> Double {
        guard channel.isFinite else { return 0 }
        return min(max(channel, 0), 1)
    }

    private static func byte(_ channel: Double) -> Int {
        Int((clamp(channel) * 255).rounded())
    }
}

public struct InkToolPoint: Equatable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    public static let zero = InkToolPoint(x: 0, y: 0)

    public var isFinite: Bool { x.isFinite && y.isFinite }

    public func offset(dx: Double, dy: Double) -> InkToolPoint {
        InkToolPoint(x: x + dx, y: y + dy)
    }

    public func distance(to other: InkToolPoint) -> Double {
        let dx = x - other.x
        let dy = y - other.y
        return (dx * dx + dy * dy).squareRoot()
    }
}

public struct InkToolBox: Equatable, Sendable {
    public var start: InkToolPoint
    public var end: InkToolPoint

    public init(start: InkToolPoint, end: InkToolPoint) {
        self.start = start
        self.end = end
    }

    public var minX: Double { min(start.x, end.x) }
    public var minY: Double { min(start.y, end.y) }
    public var maxX: Double { max(start.x, end.x) }
    public var maxY: Double { max(start.y, end.y) }
    public var width: Double { maxX - minX }
    public var height: Double { maxY - minY }

    public func contains(_ point: InkToolPoint) -> Bool {
        point.x >= minX && point.x <= maxX && point.y >= minY && point.y <= maxY
    }
}
