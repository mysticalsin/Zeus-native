import Foundation

/// An opaque sRGB colour with the WCAG 2 contrast arithmetic.
public struct BoardColor: Equatable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double

    public init(hex: UInt32) {
        red = Double((hex >> 16) & 0xFF) / 255
        green = Double((hex >> 8) & 0xFF) / 255
        blue = Double(hex & 0xFF) / 255
    }

    public var relativeLuminance: Double {
        func linear(_ value: Double) -> Double {
            value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        let r = 0.2126 * linear(red)
        let g = 0.7152 * linear(green)
        let b = 0.0722 * linear(blue)
        return r + g + b
    }

    /// 1 (same) to 21 (black on white).
    public func contrast(with other: BoardColor) -> Double {
        let a = relativeLuminance
        let b = other.relativeLuminance
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }
}

/// The paper board's colours: a pale green computation pad by day, a dark one at night.
public struct BoardTheme: Equatable, Sendable {
    public var id: BoardThemeID
    public var paper: BoardColor
    public var grid: BoardColor
    public var ink: BoardColor
    public var inkSecondary: BoardColor
    public var force: BoardColor
    public var flow: BoardColor
    public var energy: BoardColor
    /// The marker under ink text. Night has none and underlines in energy instead.
    public var highlighter: BoardColor?

    public static let day = BoardTheme(
        id: .day, paper: BoardColor(hex: 0xE6EFDC), grid: BoardColor(hex: 0xC3D3B6),
        ink: BoardColor(hex: 0x14213D), inkSecondary: BoardColor(hex: 0x47546B),
        force: BoardColor(hex: 0xA61B29), flow: BoardColor(hex: 0x1B55A8), energy: BoardColor(hex: 0x7A4E00),
        highlighter: BoardColor(hex: 0xFFE66B))

    public static let night = BoardTheme(
        id: .night, paper: BoardColor(hex: 0x10201C), grid: BoardColor(hex: 0x21382F),
        ink: BoardColor(hex: 0xE6F0E2), inkSecondary: BoardColor(hex: 0xA9BDB1),
        force: BoardColor(hex: 0xFF8E86), flow: BoardColor(hex: 0x8FBCFF), energy: BoardColor(hex: 0xF0C04A),
        highlighter: nil)

    public static func theme(_ id: BoardThemeID) -> BoardTheme { id == .day ? day : night }

    public func color(for role: BoardRole) -> BoardColor {
        switch role {
        case .neutral: ink
        case .force: force
        case .flow: flow
        case .energy: energy
        }
    }

    /// Every colour text is written in.
    public var textColors: [BoardColor] { [ink, inkSecondary, force, flow, energy] }
}
