import Foundation

/// Spoken captions for the Roadster example, as cards on the explain drawing.
///
/// A talk caption is otherwise a one-point label. The canvas parks that label
/// beside the pen and hides it when the ring, the arrow, or the ink is in the way.
/// This example is the traveling sketch for a Tesla Roadster, this Tesla, or a car
/// asked to fly. Each caption is a chip: the words sit inside the box. The chip
/// stays on the image and off those strokes. It appears with the sentence that is
/// speaking. A bird, bread, or any other ask is not this example and keeps the label.
public enum RoadsterExplainCards {
    public static let cardLineWidth = 1.0
    public static let cardCornerRadius = 8.0
    /// Gap kept between a chip and a ring, an arrow, the ink, or another chip.
    public static let clearance = 12.0
    /// The search for a clear slot stops after this distance.
    public static let searchLimit = 240.0

    public struct Chip: Equatable, Sendable {
        public var markIndex: Int
        public var text: String
        public var beat: Int
        public var x: Double
        public var y: Double
        public var width: Double
        public var height: Double

        public init(markIndex: Int, text: String, beat: Int, x: Double, y: Double, width: Double, height: Double) {
            self.markIndex = markIndex
            self.text = text
            self.beat = beat
            self.x = x
            self.y = y
            self.width = width
            self.height = height
        }
    }

    /// The Roadster fly example only. Other requests, including another flying subject, are not.
    public static func isExample(_ request: String) -> Bool {
        guard let plan = ExplainShowcase.plan(for: request) else { return false }
        return isExample(plan)
    }

    public static func isExample(_ plan: ExplainShowcase) -> Bool {
        guard plan.travels else { return false }
        guard askedEnd(plan) == "fly?" else { return false }
        let line = plan.sentences.first?.lowercased() ?? ""
        if line.contains("roadster") || line.contains("tesla") { return true }
        return line.hasPrefix("car stays") || line.hasPrefix("a car is on the screen")
    }

    /// Sentence indexes whose caption may show.
    ///
    /// While replies are spoken, a caption waits until that sentence's audio has
    /// started. With speech off, captions follow the pen beat already on screen.
    public static func captionBeats(speak: Bool, audioStarts: [TimeInterval?], elapsed: TimeInterval, scheduledBeat: Int) -> Set<Int> {
        if speak {
            let time = elapsed.isFinite && elapsed > 0 ? elapsed : 0
            var beats = Set<Int>()
            for (index, start) in audioStarts.enumerated() {
                guard let start, start.isFinite, time >= start else { continue }
                beats.insert(index)
            }
            return beats
        }
        let last = min(max(scheduledBeat, -1), TalkDraw.maxSentenceIndex)
        guard last >= 0 else { return [] }
        return Set(0...last)
    }

    /// The same marks, without caption cards whose sentence has not started.
    public static func keepingCards(in draw: TalkDraw, beats: Set<Int>) -> TalkDraw {
        let marks = draw.marks.filter { mark in
            guard case .card = mark.shape else { return true }
            return beats.contains(mark.at)
        }
        return TalkDraw(screen: draw.screen, marks: marks)
    }

    /// One chip per caption card. The box is the chip's top-left and size, in image pixels.
    public static func chips(in draw: TalkDraw, imageWidth: Double, imageHeight: Double) -> [Chip] {
        var blocked = strokeBoxes(marks: draw.marks)
        var chips: [Chip] = []
        for (index, mark) in draw.marks.enumerated() {
            guard case .card(let origin, let text) = mark.shape, !text.isEmpty else { continue }
            let chip = place(origin: origin, text: text, blocked: blocked, imageWidth: imageWidth, imageHeight: imageHeight)
            let placed = Chip(markIndex: index, text: text, beat: mark.at,
                              x: chip.x, y: chip.y, width: chip.width, height: chip.height)
            chips.append(placed)
            blocked.append(inflated(placed))
        }
        return chips
    }

    /// True when every chip misses the rings, arrows, ink, and the other chips.
    public static func clearOfStrokes(_ chips: [Chip], marks: [TalkDraw.Mark]) -> Bool {
        let strokes = strokeBoxes(marks: marks)
        for (index, chip) in chips.enumerated() {
            if hits(chip, strokes) { return false }
            for other in chips.enumerated() where other.offset != index {
                if hits(chip, [rect(other.element)]) { return false }
            }
        }
        return true
    }

    private static func askedEnd(_ plan: ExplainShowcase) -> String {
        for mark in plan.draw.marks.reversed() {
            if case .card(_, let text) = mark.shape, mark.at == 2 { return text }
        }
        return ""
    }

    /// One line until the caption would pass 220 points, then two. Padding is inside the box.
    static func cardSize(text: String) -> (width: Double, height: Double) {
        let count = max(text.count, 1)
        let content = min(220, max(36, Double(count) * 7.2))
        let width = content + 24
        let lines = Double(count) * 7.2 > 220 ? 2.0 : 1.0
        return (width, lines == 1 ? 32 : 52)
    }

    private struct Box: Equatable {
        var x: Double
        var y: Double
        var width: Double
        var height: Double
    }

    private static func place(origin: TalkDraw.Point, text: String, blocked: [Box], imageWidth: Double, imageHeight: Double) -> Box {
        var size = cardSize(text: text)
        let imageW = imageWidth.isFinite && imageWidth > 0 ? imageWidth : 0
        let imageH = imageHeight.isFinite && imageHeight > 0 ? imageHeight : 0
        size.width = min(size.width, max(imageW, 1))
        size.height = min(size.height, max(imageH, 1))
        let start = clamp(x: origin.x, y: origin.y, cardWidth: size.width, cardHeight: size.height, imageWidth: imageW, imageHeight: imageH)
        let asked = Box(x: start.x, y: start.y, width: size.width, height: size.height)
        if !hits(asked, blocked) { return asked }
        let steps: [(Double, Double)] = [(0, -1), (1, 0), (0, 1), (-1, 0), (1, -1), (-1, -1), (1, 1), (-1, 1)]
        var distance = clearance
        while distance <= searchLimit {
            for step in steps {
                let moved = clamp(x: start.x + step.0 * distance, y: start.y + step.1 * distance,
                                  cardWidth: size.width, cardHeight: size.height, imageWidth: imageW, imageHeight: imageH)
                let candidate = Box(x: moved.x, y: moved.y, width: size.width, height: size.height)
                if !hits(candidate, blocked) { return candidate }
            }
            distance += clearance
        }
        return asked
    }

    private static func strokeBoxes(marks: [TalkDraw.Mark]) -> [Box] {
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

    private static func segment(_ a: TalkDraw.Point, _ b: TalkDraw.Point) -> [Box] {
        guard [a.x, a.y, b.x, b.y].allSatisfy(\.isFinite), a != b else { return [] }
        let minX = min(a.x, b.x)
        let minY = min(a.y, b.y)
        let spanX = max(abs(b.x - a.x), 1)
        let spanY = max(abs(b.y - a.y), 1)
        return [Box(x: minX - clearance, y: minY - clearance, width: spanX + clearance * 2, height: spanY + clearance * 2)]
    }

    private static func inflated(_ chip: Chip) -> Box {
        Box(x: chip.x - clearance, y: chip.y - clearance, width: chip.width + clearance * 2, height: chip.height + clearance * 2)
    }

    private static func rect(_ chip: Chip) -> Box {
        Box(x: chip.x, y: chip.y, width: chip.width, height: chip.height)
    }

    private static func clamp(x: Double, y: Double, cardWidth: Double, cardHeight: Double, imageWidth: Double, imageHeight: Double) -> (x: Double, y: Double) {
        let roomX = max(0, imageWidth - cardWidth)
        let roomY = max(0, imageHeight - cardHeight)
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

    private static func hits(_ chip: Chip, _ blocked: [Box]) -> Bool {
        hits(Box(x: chip.x, y: chip.y, width: chip.width, height: chip.height), blocked)
    }
}
