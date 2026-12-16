import Foundation

public enum VisualizePointerGesture {
    public enum Button: Equatable, Sendable {
        case left
        case right
        case scroll
    }

    public struct Modifiers: OptionSet, Equatable, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let option = Modifiers(rawValue: 1 << 0)
        public static let shift = Modifiers(rawValue: 1 << 1)
        public static let control = Modifiers(rawValue: 1 << 2)
        public static let command = Modifiers(rawValue: 1 << 3)
    }

    public enum Action: Equatable, Sendable {
        case orbit
        case pan
        case zoom
        case moveWindow
    }

    /// STUB (fail-first): always orbits.
    public static func action(button: Button, modifiers: Modifiers, overHandle: Bool) -> Action { .orbit }

    public static func isHandledByWindow(_ action: Action) -> Bool { false }
}
