import Foundation

/// General rules for section 13 visuals. They sit on the existing scene kinds.
/// A guidance mark never becomes a click, a scroll, or a hover.
public enum VisualGuidance: String, CaseIterable, Equatable, Sendable {
    case scroll, hover, click
}

public enum VisualMarkPolicy {
    public static let clickThrough = true
    public static func performsUserAction(_ guidance: VisualGuidance) -> Bool { false }
}

public struct VisualRect: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double
    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x; self.y = y; self.width = width; self.height = height
    }
    public var maxX: Double { x + width }
    public var maxY: Double { y + height }
    public func contains(_ other: VisualRect) -> Bool {
        other.x >= x && other.y >= y && other.maxX <= maxX && other.maxY <= maxY
    }
    public func overlaps(_ other: VisualRect) -> Bool {
        x < other.maxX && other.x < maxX && y < other.maxY && other.y < maxY
    }
    public func outset(by amount: Double) -> VisualRect {
        .init(x: x - amount, y: y - amount, width: width + amount * 2, height: height + amount * 2)
    }
    public func inset(by amount: Double) -> VisualRect {
        .init(x: x + amount, y: y + amount, width: max(0, width - amount * 2), height: max(0, height - amount * 2))
    }
}

public enum VisualBoundHug {
    /// The frame is the control bounds expanded by `offset`. The text rect stays inside the control,
    /// so the outline does not cover it. Corner radius cannot exceed half the shorter frame side.
    public static func hug(bounds: VisualRect, offset: Double, cornerRadius: Double) -> (frame: VisualRect, cornerRadius: Double, textRect: VisualRect) {
        let outset = min(max(offset.isFinite ? offset : 0, 0), 64)
        let frame = bounds.outset(by: outset)
        let limit = max(0, min(frame.width, frame.height) / 2)
        let radius = min(max(cornerRadius.isFinite ? cornerRadius : 0, 0), limit)
        let inset = min(2, min(bounds.width, bounds.height) / 4)
        return (frame, radius, bounds.inset(by: inset))
    }

    public static func outlineCoversText(bounds: VisualRect, text: VisualRect) -> Bool {
        !bounds.contains(text)
    }
}

public enum VisualResize {
    /// Canvas points divided by the canvas size. A uniform resize of the canvas and the points leaves this unchanged.
    public static func normalized(_ points: [ExplanationVector3], canvas: ExplanationSize2) -> [ExplanationVector3] {
        guard canvas.width > 0, canvas.height > 0 else { return [] }
        return points.map { .init(x: $0.x / canvas.width, y: $0.y / canvas.height, z: 0) }
    }
}

public enum VisualArrowhead {
    /// Three points: tip, then the two wings. The tip is the end of the stroke.
    public static func head(tail: ExplanationVector3, tip: ExplanationVector3, length: Double = 14) -> [ExplanationVector3] {
        let dx = tip.x - tail.x, dy = tip.y - tail.y
        let span = sqrt(dx * dx + dy * dy)
        guard span > 0.001, length.isFinite, length > 0 else { return [tip] }
        let ux = dx / span, uy = dy / span
        let px = -uy, py = ux
        let baseX = tip.x - ux * length, baseY = tip.y - uy * length
        let wing = length * 0.45
        return [
            tip,
            .init(x: baseX + px * wing, y: baseY + py * wing, z: 0),
            .init(x: baseX - px * wing, y: baseY - py * wing, z: 0),
        ]
    }
}

public enum VisualPillPlacement {
    public struct Choice: Equatable, Sendable {
        public var center: ExplanationVector3
        /// True when every full-size slot hit an obstacle or the canvas edge.
        public var compact: Bool
        public init(center: ExplanationVector3, compact: Bool) {
            self.center = center
            self.compact = compact
        }
    }

    /// Right, left, above, below, then the same order at a compact size. The first slot that
    /// clears the anchor, the obstacles, and the canvas wins. If none do, the compact pill
    /// stays inside the canvas at the top-left inset.
    public static func place(anchor: VisualRect, pillSize: ExplanationSize2, obstacles: [VisualRect],
                             canvas: VisualRect, gap: Double = 8) -> Choice {
        let full = pillSize
        let compact = ExplanationSize2(width: min(max(pillSize.width, 1), 44), height: min(max(pillSize.height, 1), 22))
        for (size, isCompact) in [(full, false), (compact, true)] {
            let slots = candidates(anchor: anchor, size: size, gap: gap)
            for center in slots {
                let rect = rect(center: center, size: size)
                guard canvas.contains(rect), !rect.overlaps(anchor), obstacles.allSatisfy({ !rect.overlaps($0) }) else { continue }
                return Choice(center: .init(x: center.x, y: center.y, z: 0), compact: isCompact)
            }
        }
        return Choice(center: .init(x: canvas.x + 8 + compact.width / 2, y: canvas.y + 8 + compact.height / 2, z: 0), compact: true)
    }

    private static func candidates(anchor: VisualRect, size: ExplanationSize2, gap: Double) -> [(x: Double, y: Double)] {
        let midX = anchor.x + anchor.width / 2
        let midY = anchor.y + anchor.height / 2
        return [
            (anchor.maxX + gap + size.width / 2, midY),
            (anchor.x - gap - size.width / 2, midY),
            (midX, anchor.y - gap - size.height / 2),
            (midX, anchor.maxY + gap + size.height / 2),
        ]
    }

    private static func rect(center: (x: Double, y: Double), size: ExplanationSize2) -> VisualRect {
        .init(x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height)
    }
}

public enum VisualCardText {
    /// The first line is the heading. Later lines wrap on spaces. A partial reveal shows the heading only.
    public static func visible(_ text: String, reveal: Double, width: Int = 28) -> String {
        let parts = text.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        let heading = parts.first ?? ""
        let body = parts.count > 1 ? wrap(parts[1], width: width) : []
        guard reveal >= 1 || body.isEmpty else { return heading }
        return ([heading] + body).filter { !$0.isEmpty }.joined(separator: "\n")
    }

    public static func wrap(_ text: String, width: Int) -> [String] {
        let limit = max(1, width)
        var lines: [String] = []
        var line = ""
        for word in text.split(separator: " ") {
            let word = String(word)
            if line.isEmpty {
                line = word
            } else if line.count + 1 + word.count <= limit {
                line += " " + word
            } else {
                lines.append(line)
                line = word
            }
        }
        if !line.isEmpty { lines.append(line) }
        return lines
    }
}

public struct VisualAssetRecord: Equatable, Sendable {
    public enum Kind: String, Equatable, Sendable { case userProvided, licensed, generated, programmatic }
    public var id: String
    public var kind: Kind
    public var pixelWidth: Double
    public var pixelHeight: Double
    public var attribution: String
    public var consent: Bool
    public var spendingApproved: Bool
    public var bytesPresent: Bool
    public init(id: String, kind: Kind, pixelWidth: Double, pixelHeight: Double, attribution: String,
                consent: Bool = false, spendingApproved: Bool = false, bytesPresent: Bool = true) {
        self.id = id
        self.kind = kind
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.attribution = attribution
        self.consent = consent
        self.spendingApproved = spendingApproved
        self.bytesPresent = bytesPresent
    }
    public var aspect: Double { pixelHeight > 0 ? pixelWidth / pixelHeight : 0 }
}

public enum VisualAssetDecision: Equatable, Sendable {
    case show(aspect: Double, caption: String)
    case fallback(String)
}

public enum VisualAssetPolicy {
    /// In-memory records only. This does not fetch a URL. A generated image needs consent and
    /// spending approval, and its caption says it is not a documentary photo.
    public static func decide(_ record: VisualAssetRecord?) -> VisualAssetDecision {
        guard let record else { return .fallback("Image unavailable") }
        if record.kind == .generated {
            guard record.consent, record.spendingApproved else {
                return .fallback("Generated image needs consent and spending approval")
            }
            guard record.bytesPresent, record.aspect > 0 else { return .fallback("Generated image unavailable") }
            return .show(aspect: record.aspect, caption: "Generated image. Not a documentary photo. \(record.attribution)")
        }
        guard record.bytesPresent, record.aspect > 0 else {
            let credit = record.attribution.isEmpty ? "" : " \(record.attribution)"
            return .fallback("Image unavailable.\(credit)")
        }
        return .show(aspect: record.aspect, caption: record.attribution)
    }

    /// Contain the asset aspect inside the geometry box. The result has the asset's aspect.
    public static func fit(containerWidth: Double, containerHeight: Double, aspect: Double) -> (width: Double, height: Double) {
        guard aspect > 0, containerWidth > 0, containerHeight > 0 else { return (0, 0) }
        if containerWidth / containerHeight > aspect {
            return (containerHeight * aspect, containerHeight)
        }
        return (containerWidth, containerWidth / aspect)
    }
}

public struct VisualChartSummary: Equatable, Sendable {
    public var values: [Double]
    public var labels: [String]
    public var units: String?
    public var includesBaseline: Bool
    public var provenance: String
    public var accessible: String
}

public enum VisualChartReadout {
    /// Nil when the chart math refuses the series. Refused charts contribute no bar values.
    public static func summarize(kind: ExplanationGeometry.Kind, values: [Double], labels: [String],
                                axis: ExplanationChartAxis?, accessible: String) -> VisualChartSummary? {
        guard case .plan(let chart) = ExplanationChartMath.plan(kind: kind, values: values, labels: labels, axis: axis) else {
            return nil
        }
        let units = axis?.units
        let baseline = chart.zeroNormalized != nil || (kind == .chart && (axis?.includeZero ?? true))
        let unitSentence = units.map { " Units \($0)." } ?? ""
        return VisualChartSummary(values: chart.marks.map(\.value), labels: chart.marks.map(\.label),
                                  units: units, includesBaseline: baseline, provenance: chart.sourceNote,
                                  accessible: accessible + " " + chart.sourceNote + "." + unitSentence)
    }
}

public enum VisualAnchor {
    public static func center(_ bounds: VisualRect) -> ExplanationVector3 {
        .init(x: bounds.x + bounds.width / 2, y: bounds.y + bounds.height / 2, z: 0)
    }
}

/// Removes only the requested ids that are not persistent. A persistent mark stays.
public enum VisualScopeClear {
    public static func idsToRemove(_ requested: Set<String>, persistent: Set<String>) -> Set<String> {
        requested.subtracting(persistent)
    }
}

public enum VisualComposerRefusal: Error, Equatable, Sendable {
    case refused(String)
}

/// Caller-supplied control bounds. There is no stored screenshot rectangle.
public struct VisualComposerGrounding: Equatable, Sendable {
    public var targetId: String
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double
    public var cornerRadius: Double

    public init(targetId: String, x: Double, y: Double, width: Double, height: Double, cornerRadius: Double) throws {
        let bytes = Array(targetId.utf8)
        let identifier = (1...64).contains(bytes.count) && bytes.allSatisfy {
            (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 95
        }
        guard identifier, [x, y, width, height, cornerRadius].allSatisfy(\.isFinite),
              width > 0, height > 0, cornerRadius > 0 else {
            throw VisualComposerRefusal.refused("grounding")
        }
        self.targetId = targetId
        self.x = x
        self.y = y
        self.width = width
        self.height = height
        self.cornerRadius = cornerRadius
    }

    public var bounds: VisualRect { .init(x: x, y: y, width: width, height: height) }
}

/// Highlight and badge for the Message Zeus composer. The outline does not send.
public struct VisualComposerOutline: Equatable, Sendable {
    public var frame: ExplanationObject
    public var pill: ExplanationObject
    public var targetId: String
    public var offsetPt: Double
    public var cornerRadius: Double
    public var sendsMessage: Bool
    public var passiveClickThrough: Bool
}

public enum VisualComposerFixture {
    public static let offsetPt = 2.0
    public static let pillText = "Message Zeus"
    public static let frameID = "composer-frame"
    public static let pillID = "composer-pill"
    public static let pillDiameter = 28.0
    /// No screenshot rectangle is checked in. Callers pass the bounds they measured.
    public static let storedScreenshot: VisualRect? = nil

    public static func edgeDeviationPt(bounds: VisualRect, frame: VisualRect) -> (median: Double, max: Double) {
        let edges = [
            bounds.x - frame.x, frame.maxX - bounds.maxX,
            bounds.y - frame.y, frame.maxY - bounds.maxY,
        ].sorted()
        return ((edges[1] + edges[2]) / 2, edges[3])
    }

    /// The frame is the control expanded by `offsetPt`. The pill uses the existing slot order
    /// and must sit outside the control. A canvas with no free slot is refused.
    public static func outline(grounding: VisualComposerGrounding, canvas: VisualRect) throws -> VisualComposerOutline {
        let bounds = grounding.bounds
        guard canvas.width > 0, canvas.height > 0, [canvas.x, canvas.y, canvas.width, canvas.height].allSatisfy(\.isFinite),
              canvas.contains(bounds) else {
            throw VisualComposerRefusal.refused("bounds")
        }
        let hugged = VisualBoundHug.hug(bounds: bounds, offset: offsetPt, cornerRadius: grounding.cornerRadius)
        guard hugged.cornerRadius > 0 else { throw VisualComposerRefusal.refused("corner") }
        let placed = VisualPillPlacement.place(
            anchor: bounds,
            pillSize: .init(width: pillDiameter, height: pillDiameter),
            obstacles: [],
            canvas: canvas)
        let pillRect = VisualRect(x: placed.center.x - pillDiameter / 2, y: placed.center.y - pillDiameter / 2,
                                  width: pillDiameter, height: pillDiameter)
        guard canvas.contains(pillRect), !pillRect.overlaps(bounds),
              placed.center.x != 0 || placed.center.y != 0 else {
            throw VisualComposerRefusal.refused("pill")
        }
        let frame = ExplanationObject(
            id: frameID,
            geometry: .init(kind: .highlight, size: .init(x: bounds.width, y: bounds.height, z: 0), radius: hugged.cornerRadius),
            transform: .init(position: .init(x: bounds.x, y: bounds.y, z: 0)),
            style: .init(fill: .clear, stroke: .red, lineWidth: offsetPt),
            accessibleDescription: "Outline of the message composer for \(grounding.targetId).")
        let pill = ExplanationObject(
            id: pillID,
            geometry: .init(kind: .badge, radius: pillDiameter / 2),
            transform: .init(position: placed.center),
            style: .init(fill: .red, stroke: .red, lineWidth: 1),
            text: pillText,
            accessibleDescription: pillText)
        return VisualComposerOutline(frame: frame, pill: pill, targetId: grounding.targetId, offsetPt: offsetPt,
                                     cornerRadius: hugged.cornerRadius, sendsMessage: false, passiveClickThrough: true)
    }
}

/// What the fixed-audio run and the live provider each established.
public struct RoadsterAlignmentReport: Equatable, Sendable {
    public var fixedAudio: String
    public var liveProvider: String
    public var liveProviderReason: String
    public init(fixedAudio: String, liveProvider: String, liveProviderReason: String) {
        self.fixedAudio = fixedAudio
        self.liveProvider = liveProvider
        self.liveProviderReason = liveProviderReason
    }
}

public enum VisualShade {
    /// Fixed light, Y-up normal. Unspecified metalness uses 0.2. The result stays in 0.15...1.
    public static func factor(metalness: Double?) -> Double {
        let metal = min(max(metalness ?? 0.2, 0), 1)
        let lightY = 0.9 / sqrt(0.2 * 0.2 + 0.9 * 0.9 + 0.4 * 0.4)
        return min(1, max(0.15, lightY * (1 - 0.35 * metal)))
    }
}
