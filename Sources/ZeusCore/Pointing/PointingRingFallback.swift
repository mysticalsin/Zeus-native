import Foundation

/// A point ask that names a ring and matches neither an accessibility control nor an OCR line.
/// The explain overlay still draws a ring, an arrow, and ink at the pointer. A secret ask does not.
public enum PointingRingFallback {
    public static let spoken = "The ring is right here."
    public static let bolt = "Ring"

    public static func usesPointerRing(utterance: String, matched: Bool) -> Bool {
        guard !matched else { return false }
        guard SpokenPointingAsk.isAsk(utterance) else { return false }
        guard SpokenPointingAsk.held(utterance) != SpokenPointingAsk.secret else { return false }
        return SpokenPointingAsk.words(in: utterance).contains("ring")
    }
}

/// A point ask that can see on-screen controls or text does not answer with the not-found line.
/// The overlay rings the pointer instead of leaving the screen blank.
public enum PointingVisibleMiss {
    public static let spoken = "Here."
    public static let bolt = "Here"

    public static func drawsAnyway(isPointAsk: Bool, sawLabels: Bool) -> Bool {
        isPointAsk && sawLabels
    }
}
