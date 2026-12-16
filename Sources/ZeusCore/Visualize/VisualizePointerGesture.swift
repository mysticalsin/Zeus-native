import Foundation

/// What a pointer gesture does on the hologram panel. Pure so the mapping is tested.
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
        /// Left-drag: orbit the object.
        case orbit
        /// Right-drag: pan the object.
        case pan
        /// Scroll: zoom the object.
        case zoom
        /// Option + left-drag anywhere, or a left-drag on the move handle: move the whole panel.
        case moveWindow
    }

    public static func action(button: Button, modifiers: Modifiers, overHandle: Bool) -> Action {
        switch button {
        case .scroll:
            return .zoom
        case .right:
            return .pan
        case .left:
            return (modifiers.contains(.option) || overHandle) ? .moveWindow : .orbit
        }
    }

    /// Only moving the panel is done by the app (`performDrag`); the rest goes to the scene camera.
    public static func isHandledByWindow(_ action: Action) -> Bool {
        action == .moveWindow
    }
}
