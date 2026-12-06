/// Second polish of an explain drawing.
///
/// The ring, the arrow, and the ink share one stroke weight. A caption is a card
/// with its own box, kept on the image and off those strokes. The search stays
/// near the requested origin: a caption that cannot clear the pen in a short
/// step stays where it was clamped, rather than jumping across the screen.
public enum ExplainDrawPolish {
    /// Shared stroke for a ring, an arrow, and the ink.
    public static let markLineWidth = 2.0
    /// Hairline around a caption card.
    public static let cardLineWidth = 1.0
    public static let cardCornerRadius = 8.0
    /// Gap kept between a card and a ring, an arrow, the ink, or another card.
    public static let clearance = 12.0

    public struct Box: Equatable, Sendable {
        public var x: Double
        public var y: Double
        public var width: Double
        public var height: Double

        public init(x: Double, y: Double, width: Double, height: Double) {
            self.x = x
            self.y = y
            self.width = width
            self.height = height
        }
    }

    /// One line until the caption would pass 220 points, then two. Padding is inside the box.
    public static func cardSize(text: String) -> (width: Double, height: Double) {
        let count = max(text.count, 1)
        let content = min(220, max(36, Double(count) * 7.2))
        let width = content + 24
        let lines = Double(count) * 7.2 > 220 ? 2.0 : 1.0
        return (width, lines == 1 ? 32 : 52)
    }

    /// Inflated boxes of rings, arrows, and ink. Cards are not included; the caller
    /// adds each placed card so the next caption clears the one before it.
    public static func strokeBoxes(marks: [TalkDraw.Mark]) -> [Box] {
        var boxes: [Box] = []
        for mark in marks {
            switch mark.shape {
            case .ring(let center, let radius):
                guard radius.isFinite, radius > 0, center.x.isFinite, center.y.isFinite else { continue }
                let reach = radius + clearance
                boxes.append(Box(x: center.x - reach, y: center.y - reach, width: reach * 2, height: reach * 2))
            case .arrow(let from, let to):
                boxes.append(contentsOf: segment(from, to))
            case .ink(let points):
                for pair in zip(points, points.dropFirst()) where pair.0 != pair.1 {
                    boxes.append(contentsOf: segment(pair.0, pair.1))
                }
            case .card:
                break
            }
        }
        return boxes
    }

    /// Top-left of the caption. A finite image clamps the box inside it. The nearest
    /// clear slot wins; at the same distance, above is tried before right, below, and left.
    /// The search stops after 240 points.
    public static func placeCard(origin: TalkDraw.Point, text: String, blocked: [Box], imageWidth: Double, imageHeight: Double) -> Box {
        let size = cardSize(text: text)
        let start = clamp(x: origin.x, y: origin.y, cardWidth: size.width, cardHeight: size.height, imageWidth: imageWidth, imageHeight: imageHeight)
        let asked = Box(x: start.x, y: start.y, width: size.width, height: size.height)
        if !hits(asked, blocked) { return asked }
        let steps: [(Double, Double)] = [(0, -1), (1, 0), (0, 1), (-1, 0), (1, -1), (-1, -1), (1, 1), (-1, 1)]
        var distance = clearance
        let limit = clearance * 20
        while distance <= limit {
            for step in steps {
                let moved = clamp(x: start.x + step.0 * distance, y: start.y + step.1 * distance, cardWidth: size.width, cardHeight: size.height, imageWidth: imageWidth, imageHeight: imageHeight)
                let candidate = Box(x: moved.x, y: moved.y, width: size.width, height: size.height)
                if !hits(candidate, blocked) { return candidate }
            }
            distance += clearance
        }
        return asked
    }

    private static func segment(_ a: TalkDraw.Point, _ b: TalkDraw.Point) -> [Box] {
        guard [a.x, a.y, b.x, b.y].allSatisfy(\.isFinite), a != b else { return [] }
        let minX = min(a.x, b.x)
        let minY = min(a.y, b.y)
        let spanX = max(abs(b.x - a.x), 1)
        let spanY = max(abs(b.y - a.y), 1)
        return [Box(x: minX - clearance, y: minY - clearance, width: spanX + clearance * 2, height: spanY + clearance * 2)]
    }

    private static func clamp(x: Double, y: Double, cardWidth: Double, cardHeight: Double, imageWidth: Double, imageHeight: Double) -> (x: Double, y: Double) {
        let roomX = max(0, (imageWidth.isFinite ? imageWidth : 0) - cardWidth)
        let roomY = max(0, (imageHeight.isFinite ? imageHeight : 0) - cardHeight)
        let px = x.isFinite ? x : 0
        let py = y.isFinite ? y : 0
        return (min(max(0, px), roomX), min(max(0, py), roomY))
    }

    private static func hits(_ box: Box, _ blocked: [Box]) -> Bool {
        blocked.contains { other in
            box.x < other.x + other.width && box.x + box.width > other.x
                && box.y < other.y + other.height && box.y + box.height > other.y
        }
    }
}
