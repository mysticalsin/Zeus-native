import Foundation

/// One owner drag of the desktop explanation card. The card moves by exactly the pointer's travel since
/// the press, so it never jumps to put its corner under the pointer. All values are AppKit global points
/// (bottom-left origin), the space the card's frame already lives in.
public struct ExplanationCardDragSession: Equatable, Sendable {
    public var startFrame: ExplanationRect
    public var startPointerX: Double
    public var startPointerY: Double
    public init(frame: ExplanationRect, pointerX: Double, pointerY: Double) {
        startFrame = frame; startPointerX = pointerX; startPointerY = pointerY
    }

    /// The card where the pointer now is: same size, origin shifted by the pointer's travel.
    public func frame(pointerX: Double, pointerY: Double) -> ExplanationRect {
        ExplanationRect(x: startFrame.x + (pointerX - startPointerX), y: startFrame.y + (pointerY - startPointerY),
                        width: startFrame.width, height: startFrame.height)
    }
}

/// Pure rules for moving the card: what takes the mouse, and where the card may rest.
public enum ExplanationCardDrag {
    /// At least this much of the card, in each direction, stays on a display.
    public static let minimumVisible = 80.0
    public static let closeControlSize = 28.0
    public static let closeControlInset = 6.0

    /// The close control's frame for a card frame: the top-right corner (y grows upward).
    public static func closeControlRect(card: ExplanationRect) -> ExplanationRect {
        ExplanationRect(x: card.x + card.width - closeControlSize - closeControlInset,
                        y: card.y + card.height - closeControlSize - closeControlInset,
                        width: closeControlSize, height: closeControlSize)
    }

    /// The only region that takes the mouse is the card itself.
    public static func hitRect(card: ExplanationRect) -> ExplanationRect { card }

    /// Whether a press at this point starts a drag: on the card, but not on the close control.
    public static func grabsCard(x: Double, y: Double, card: ExplanationRect) -> Bool {
        func inside(_ rect: ExplanationRect) -> Bool {
            x >= rect.x && x <= rect.x + rect.width && y >= rect.y && y <= rect.y + rect.height
        }
        return inside(hitRect(card: card)) && !inside(closeControlRect(card: card))
    }

    /// Moves the frame the least that keeps `minimumVisible` points (or the whole card, if smaller)
    /// on one display in both directions, with its top and right edges no further out than that
    /// display's visible top and right, so the close control (top-right corner) lies wholly on the
    /// same display. A frame that already qualifies is returned unchanged. Any display may be the one
    /// it rests on, so the card can be carried across displays; the rules are checked per display so
    /// the control never ends up over a gap beside a shorter or narrower neighbour.
    public static func clamp(_ frame: ExplanationRect, screens: [ExplanationRect]) -> ExplanationRect {
        let valid = screens.filter { $0.width > 0 && $0.height > 0 }
        guard !valid.isEmpty, [frame.x, frame.y, frame.width, frame.height].allSatisfy(\.isFinite) else { return frame }
        var best = frame
        var bestDistance = Double.infinity
        for screen in valid {
            let needX = min(minimumVisible, frame.width, screen.width)
            let needY = min(minimumVisible, frame.height, screen.height)
            let minX = screen.x + needX - frame.width, maxX = screen.x + screen.width - frame.width
            let minY = screen.y + needY - frame.height, maxY = screen.y + screen.height - frame.height
            let x = min(max(frame.x, minX), max(minX, maxX))
            let y = min(max(frame.y, minY), max(minY, maxY))
            let distance = hypot(x - frame.x, y - frame.y)
            if distance < bestDistance {
                bestDistance = distance
                best = ExplanationRect(x: x, y: y, width: frame.width, height: frame.height)
            }
        }
        return best
    }

    /// A later beat may resize the card. It keeps the corner the owner left it by (top-left), then is
    /// brought back onto a display if the new size would push it off.
    public static func retained(moved: ExplanationRect, resizedTo size: ExplanationSize2,
                                screens: [ExplanationRect]) -> ExplanationRect {
        clamp(ExplanationRect(x: moved.x, y: moved.y + moved.height - size.height,
                              width: size.width, height: size.height), screens: screens)
    }
}
