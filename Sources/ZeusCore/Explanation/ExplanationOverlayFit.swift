import Foundation

/// Bands the desktop explanation card must leave clear, in AppKit points (bottom-left origin).
/// The app supplies the live Home panel and closed-notch sizes. This type does not read a screen.
public enum ExplanationNotchClearance {
    /// One island. `drop` is how far its top sits below the screen top: 0 for the open Home panel,
    /// the closed bar's top-bar offset otherwise. `offset` shifts it sideways with a drawn notch.
    public struct Island: Equatable, Sendable {
        public var width: Double
        public var height: Double
        public var offset: Double
        public var drop: Double

        public init(width: Double, height: Double, offset: Double = 0, drop: Double = 0) {
            self.width = width
            self.height = height
            self.offset = offset
            self.drop = drop
        }
    }

    /// The open Home panel, plus a closed notch that hangs outside that panel.
    /// A size that is not finite, or a band that misses the screen, is left out.
    public static func bands(screen: ExplanationRect, home: Island, closed: Island?) -> [ExplanationRect] {
        guard let homeBand = band(screen: screen, island: home) else { return [] }
        guard let closed, let closedBand = band(screen: screen, island: closed),
              !contains(homeBand, closedBand) else { return [homeBand] }
        return [homeBand, closedBand]
    }

    /// The on-screen part of one island. A drawn offset may push part of the panel off the display;
    /// only the part that still lies on the screen can cover a card.
    public static func band(screen: ExplanationRect, island: Island) -> ExplanationRect? {
        let numbers = [screen.x, screen.y, screen.width, screen.height,
                       island.width, island.height, island.offset, island.drop]
        guard numbers.allSatisfy(\.isFinite), screen.width > 0, screen.height > 0,
              island.width > 0, island.height > 0, island.drop >= 0 else { return nil }
        let width = min(island.width, screen.width)
        let height = min(island.height, screen.height)
        let x = screen.x + (screen.width - width) / 2 + island.offset
        let y = screen.y + screen.height - island.drop - height
        return intersection(ExplanationRect(x: x, y: y, width: width, height: height), screen)
    }

    private static func contains(_ outer: ExplanationRect, _ inner: ExplanationRect) -> Bool {
        inner.x >= outer.x - 0.001 && inner.y >= outer.y - 0.001
            && inner.x + inner.width <= outer.x + outer.width + 0.001
            && inner.y + inner.height <= outer.y + outer.height + 0.001
    }

    private static func intersection(_ a: ExplanationRect, _ b: ExplanationRect) -> ExplanationRect? {
        let x = max(a.x, b.x), y = max(a.y, b.y)
        let maxX = min(a.x + a.width, b.x + b.width), maxY = min(a.y + a.height, b.y + b.height)
        guard maxX > x, maxY > y else { return nil }
        return ExplanationRect(x: x, y: y, width: maxX - x, height: maxY - y)
    }
}

/// What the SceneKit host may spend. The desktop card is click-through and sits beside Home,
/// so it draws less often and without multisampling. The chat pane keeps the fuller picture.
/// The overlay clock host uses the same overlay numbers and does not start its own display link.
/// These are budgets, not a measured frame time.
public enum ExplanationSceneRenderBudget: Equatable, Sendable {
    case interactive
    case overlay

    public var minimumFrameRate: Int { self == .overlay ? 15 : 30 }
    public var maximumFrameRate: Int { self == .overlay ? 30 : 60 }
    public var preferredFrameRate: Int { self == .overlay ? 30 : 60 }
    /// Sphere, cylinder and cone radial detail.
    public var radialSegments: Int { self == .overlay ? 12 : 24 }
    /// 0 is no multisampling. 4 is the interactive pane.
    public var antialiasingSamples: Int { self == .overlay ? 0 : 4 }
    public var sweepsCamera: Bool { self == .interactive }
    public var clearsBackground: Bool { self == .overlay }
    public var simpleLighting: Bool { self == .overlay }

    /// Card, close control, and connector. A turn does not open a fourth overlay panel.
    public static let maxPanels = 3
    /// The card's area may not exceed this fraction of the usable screen.
    public static let maxAreaFraction = 0.25
    public static let maxWorldHeight = 220.0
    public static let compactWorldHeight = 190.0
    public static let minimumWorldHeight = 170.0

    public static func worldHeight(tier: ExplanationCardTier) -> Double {
        switch tier {
        case .full: return maxWorldHeight
        case .compact: return compactWorldHeight
        case .minimum: return minimumWorldHeight
        }
    }

    public static func allows(cardWidth: Double, cardHeight: Double, usable: ExplanationRect) -> Bool {
        guard cardWidth.isFinite, cardHeight.isFinite, cardWidth > 0, cardHeight > 0 else { return false }
        let budget = usable.width * usable.height * maxAreaFraction
        guard budget.isFinite, budget > 0 else { return false }
        return cardWidth * cardHeight <= budget + 0.001
    }
}
