import Foundation

/// The Music note stays gray. The selected pill and the word Music carry the selection,
/// with an accessibility value so the gray is not the only signal. The empty album tile
/// uses the same gray note and is not a selection.
public enum MusicIconSelection {
    public static let symbol = "music.note"
    /// On the gray pill. Below full white, so the note stays gray.
    public static let selectedOpacity = 0.62
    /// Music in the tab row when another page is open.
    public static let idleOpacity = 0.42
    /// Album tile when nothing is playing.
    public static let placeholderOpacity = 0.46

    public struct Paint: Equatable, Sendable {
        public var opacity: Double
        public var accessibilityValue: String
        public var drawsSelectionPill: Bool

        public init(opacity: Double, accessibilityValue: String, drawsSelectionPill: Bool) {
            self.opacity = opacity
            self.accessibilityValue = accessibilityValue
            self.drawsSelectionPill = drawsSelectionPill
        }
    }

    public static func paint(selected: Bool) -> Paint {
        if selected {
            return Paint(opacity: selectedOpacity, accessibilityValue: "Selected", drawsSelectionPill: true)
        }
        return Paint(opacity: idleOpacity, accessibilityValue: "", drawsSelectionPill: false)
    }
}
