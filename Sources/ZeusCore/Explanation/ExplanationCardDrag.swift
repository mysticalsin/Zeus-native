import Foundation

/// Owner-driven moving of the desktop explanation card. Stub: the behaviour lands after the tests.
public struct ExplanationCardDragSession: Equatable, Sendable {
    public var startFrame: ExplanationRect
    public var startPointerX: Double
    public var startPointerY: Double
    public init(frame: ExplanationRect, pointerX: Double, pointerY: Double) {
        startFrame = frame; startPointerX = pointerX; startPointerY = pointerY
    }
    public func frame(pointerX: Double, pointerY: Double) -> ExplanationRect { startFrame }
}

public enum ExplanationCardDrag {
    public static let minimumVisible = 80.0
    public static let closeControlSize = 28.0
    public static let closeControlInset = 6.0
    public static func closeControlRect(card: ExplanationRect) -> ExplanationRect { card }
    public static func hitRect(card: ExplanationRect) -> ExplanationRect { card }
    public static func grabsCard(x: Double, y: Double, card: ExplanationRect) -> Bool { false }
    public static func clamp(_ frame: ExplanationRect, screens: [ExplanationRect]) -> ExplanationRect { frame }
    public static func retained(moved: ExplanationRect, resizedTo size: ExplanationSize2,
                                screens: [ExplanationRect]) -> ExplanationRect { moved }
}
