import Foundation

/// How the round Record button is drawn and whether a press is offered.
///
/// A grayed idle button uses the same selection treatment as Music before the player
/// has answered: the secondary cloud at `ToggleOnLook.grayedOpacity`, and the selection
/// border at `ToggleOnLook.strokeOpacity`. That state does not grow or shrink.
/// A ready, countdown, or recording button uses the shared press scale. Reduce Motion
/// keeps every state still. Saving stays quiet in the view; this type only supplies
/// strength and motion. Nothing here starts or stops a recording.
public enum RecordButtonAffordance {
    public enum Phase: Equatable, Sendable {
        case idle
        case countdown
        case starting
        case recording
        case stopping
    }

    public struct Look: Equatable, Sendable {
        /// Stroke strength. On a grayed idle button this is the Music selection border.
        public var ringOpacity: Double
        /// Glyph strength. Grayed, starting, and saving use Music's unknown-mode opacity.
        public var glyphOpacity: Double
        /// Idle and not allowed: secondary cloud and the selection border, not a white ring.
        public var grayedSelection: Bool
        /// A press is offered. Stopping, and a grayed idle button, are not.
        public var pressable: Bool
        /// 1 when the button is grayed, stopping, or Reduce Motion is on.
        public var pressScale: Double
        /// 1 when the button is grayed, stopping, or Reduce Motion is on.
        public var hoverScale: Double

        public init(
            ringOpacity: Double, glyphOpacity: Double, grayedSelection: Bool, pressable: Bool,
            pressScale: Double, hoverScale: Double
        ) {
            self.ringOpacity = ringOpacity
            self.glyphOpacity = glyphOpacity
            self.grayedSelection = grayedSelection
            self.pressable = pressable
            self.pressScale = pressScale
            self.hoverScale = hoverScale
        }
    }

    /// The ready ring. A grayed idle button does not use this.
    public static let readyRingOpacity = 0.9
    /// Hover lift while the button can be pressed and motion is allowed.
    public static let readyHoverScale = 1.02

    public static func look(phase: Phase, enabled: Bool, reduceMotion: Bool) -> Look {
        let pressable = phase != .stopping && enabled
        let grayedSelection = phase == .idle && !enabled
        let moves = pressable && !reduceMotion
        let glyph: Double
        let ring: Double
        switch phase {
        case .idle where !enabled:
            glyph = ToggleOnLook.grayedOpacity
            ring = ToggleOnLook.strokeOpacity
        case .starting, .stopping:
            glyph = ToggleOnLook.grayedOpacity
            ring = readyRingOpacity
        case .idle, .countdown, .recording:
            glyph = 1
            ring = readyRingOpacity
        }
        return Look(
            ringOpacity: ring,
            glyphOpacity: glyph,
            grayedSelection: grayedSelection,
            pressable: pressable,
            pressScale: moves ? MotionTokens.pressScale : 1,
            hoverScale: moves ? readyHoverScale : 1
        )
    }
}
