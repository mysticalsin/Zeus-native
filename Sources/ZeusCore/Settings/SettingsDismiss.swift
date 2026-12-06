import Foundation

/// How Settings steps back, then closes.
///
/// Escape releases the front layer and leaves the window up. With nothing in front, Escape closes.
/// The in-window Close control, the red traffic light, and Command-W close immediately, and they
/// also release every layer so a recorder does not keep the keys.
///
/// Nothing here opens a window or reads the screen.
public enum SettingsDismiss {
    public enum Request: String, Sendable, Equatable {
        /// Escape.
        case escape
        /// Close, the red button, or Command-W.
        case systemClose
    }

    /// Something sitting in front of the window. Earlier cases win on Escape.
    public enum Layer: String, Sendable, Equatable, CaseIterable {
        /// A sheet, such as third-party notices, is in front.
        case sheet
        /// A shortcut recorder is listening.
        case shortcut
        /// A text field is editing.
        case field
        /// Sidebar search still has text.
        case search
        /// A section reset is armed and waiting for a second press.
        case reset
    }

    public enum Effect: String, Sendable, Equatable {
        case dismissSheet
        case cancelShortcut
        case endFieldEditing
        case clearSearch
        case cancelReset
        case closeWindow
    }

    /// Pressed Close. Opacity stays the signal when motion is reduced; the scale stays put.
    public struct Press: Equatable, Sendable {
        public var opacity: Double
        public var scale: Double

        public init(opacity: Double, scale: Double) {
            self.opacity = opacity
            self.scale = scale
        }
    }

    /// Sheet, then the recorder, then the field, then search, then an armed reset.
    public static let peelOrder: [Layer] = [.sheet, .shortcut, .field, .search, .reset]

    /// Pressed opacity. Still readable, and it does not depend on motion.
    public static let pressedOpacity = 0.72

    public static func plan(request: Request, layers: [Layer]) -> [Effect] {
        var seen = Set<Layer>()
        let present = peelOrder.filter { layer in
            guard layers.contains(layer), seen.insert(layer).inserted else { return false }
            return true
        }
        switch request {
        case .escape:
            guard let front = present.first else { return [.closeWindow] }
            return [effect(front)]
        case .systemClose:
            return present.map(effect) + [.closeWindow]
        }
    }

    public static func closePress(pressed: Bool, reduceMotion: Bool) -> Press {
        guard pressed else { return Press(opacity: 1, scale: 1) }
        return Press(opacity: pressedOpacity, scale: reduceMotion ? 1 : MotionTokens.pressScale)
    }

    private static func effect(_ layer: Layer) -> Effect {
        switch layer {
        case .sheet: .dismissSheet
        case .shortcut: .cancelShortcut
        case .field: .endFieldEditing
        case .search: .clearSearch
        case .reset: .cancelReset
        }
    }
}
