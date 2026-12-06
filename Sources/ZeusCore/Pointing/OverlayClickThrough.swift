import Foundation

/// Whether a desktop overlay accepts the pointer.
///
/// Rings, ink, explanation drawings, shades and the other passive overlays pass the click
/// through. Show-me is the one overlay that captures it, and only for a point inside its view.
public enum OverlayClickThrough {
    /// True means the window ignores the mouse. A capture accepts it.
    public static func ignoresMouseEvents(capturingMouse: Bool) -> Bool {
        capturingMouse == false
    }

    /// The overlay view claims the hit only while it is capturing, and only inside its bounds.
    /// A click-through overlay claims nothing, so a full-screen panel cannot swallow the desktop.
    public static func claimsHit(capturingMouse: Bool, pointInside: Bool) -> Bool {
        capturingMouse && pointInside
    }
}
