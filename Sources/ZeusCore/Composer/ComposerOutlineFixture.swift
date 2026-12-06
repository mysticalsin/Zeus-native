import CoreGraphics
import Foundation

/// Golden fixture B: a red rounded outline and a "Message Zeus" pill on the live composer.
///
/// Geometry, placement, and motion are pure. The app supplies grounded bounds.
/// Proposed budgets, not observed reference measurements: median edge error ≤ 3 pt,
/// maximum ≤ 6 pt, corner-radius difference ≤ 4 pt.
public enum ComposerOutlineFixture {
    public static let identifier = "chat.message"
    public static let pillText = "Message Zeus"
    public static let compactPillText = "Message"
    /// Matches `Theme.cardRadius` on the chat composer. The live probe reports the real radius.
    public static let controlCornerRadiusPt = 12.0
    public static let outlineOffsetPt = 3.0
    public static let strokeWidthPt = 2.0
    public static let revealDuration = 0.4
    public static let clearDuration = 0.2
    public static let pillGapPt = 8.0
    public static let safeInsetPt = 8.0
    public static let frameAccessibility = "Red outline around the Message Zeus field. Typing still reaches the field."

    public static func plan(grounding: ComposerGrounding, layout: GuidanceDisplayLayout, reduceMotion: Bool,
                            timestamp: TimeInterval = 0, stroke: GuidanceColor = .composerRed,
                            cue: ComposerOutlineCue = .staticFallback,
                            retention: ComposerOutlineRetention = .clearOnFollowUp) -> ComposerOutlinePlan? {
        let capture = GuidanceCaptureRecord.boundsOnly(
            revision: grounding.captureRevision, timestamp: timestamp, sourceID: identifier,
            displayID: grounding.displayID, windowID: grounding.windowID, sourceBounds: grounding.desktopRect,
            layoutRevision: layout.revision,
            backingScale: layout.display(id: grounding.displayID)?.backingScale ?? 1,
            excludesOverlay: true)
        guard let capture else { return nil }
        let transform = GuidanceCoordinates.overlayTransform(displayID: grounding.displayID, layout: layout)
        guard grounding.drawsOutline else {
            return ComposerOutlinePlan(grounding: grounding, capture: capture, layout: layout, slices: [],
                                       measurement: .failed, pill: .unplaced(displayID: grounding.displayID, mock: grounding.labeledMock),
                                       policy: .passive(space: .activeSpace), store: GuidanceMarkStore(),
                                       sendsMessage: false, reduceMotion: reduceMotion, draws: false,
                                       cue: cue, retention: retention, overlayTransform: transform, stroke: stroke)
        }
        let outline = grounding.desktopRect.insetBy(dx: CGFloat(-outlineOffsetPt), dy: CGFloat(-outlineOffsetPt))
        guard GuidanceGeometry.rect(outline) else { return nil }
        let slices = GuidanceCoordinates.clip(desktopRect: outline, layout: layout)
        guard !slices.isEmpty else { return nil }
        let radius = min(grounding.cornerRadiusPt + outlineOffsetPt, Double(min(outline.width, outline.height)) / 2)
        let measurement = ComposerGeometryMeasurement.measure(
            control: grounding.desktopRect, outline: outline,
            controlRadius: grounding.cornerRadiusPt, outlineRadius: radius,
            uncertaintyPt: grounding.uncertaintyPt)
        let centerDisplay = slices.max { lhs, rhs in
            lhs.desktopRect.width * lhs.desktopRect.height < rhs.desktopRect.width * rhs.desktopRect.height
        }?.displayID ?? grounding.displayID
        let pill = placePill(grounding: grounding, layout: layout, displayID: centerDisplay)
        var store = GuidanceMarkStore()
        for slice in slices {
            let id = slices.count == 1 ? "composer-frame" : "composer-frame-\(slice.displayID)"
            store.upsert(GuidanceFrameMark(
                id: id, scope: .turn, displayID: slice.displayID, overlayRect: slice.overlayRect,
                cornerRadiusPt: radius, strokeWidthPt: strokeWidthPt, color: stroke,
                accessibilityLabel: frameAccessibility))
        }
        if let pillRect = pill.overlayRect {
            store.upsert(GuidancePillMark(
                id: "composer-pill", scope: .turn, displayID: pill.displayID, overlayRect: pillRect,
                text: pill.text, accessibilityLabel: pill.accessibilityLabel))
        }
        return ComposerOutlinePlan(grounding: grounding, capture: capture, layout: layout, slices: slices,
                                   measurement: measurement, pill: pill, policy: .passive(space: .activeSpace),
                                   store: store, sendsMessage: false, reduceMotion: reduceMotion, draws: true,
                                   cue: cue, retention: retention, overlayTransform: transform, stroke: stroke)
    }

    /// A mark never authorizes a click or a send, including when the geometry is confident.
    public static func authorizeClick(_ plan: ComposerOutlinePlan) -> Bool { false }

    /// A follow-up keeps the outline only when the scene policy says to retain it.
    public static func followUp(_ plan: ComposerOutlinePlan) -> ComposerOutlineUpdate {
        switch plan.retention {
        case .clearOnFollowUp: return .clear(.followUp)
        case .retainForFollowUp: return .keep
        }
    }

    /// Re-check the window, scroll offset, occlusion, and display before the mark stays up.
    /// A failed check clears the mark. It does not click the control.
    public static func revalidate(_ plan: ComposerOutlinePlan, check: ComposerTargetCheck,
                                  layout: GuidanceDisplayLayout) -> ComposerOutlineUpdate {
        guard layout.display(id: check.displayID) != nil else { return .clear(.displayRemoved) }
        if check.covered || plan.grounding.covered { return .clear(.covered) }
        if check.windowID != plan.grounding.windowID { return .clear(.windowChanged) }
        if check.layoutRevision != plan.layout.revision || check.layoutRevision != plan.grounding.layoutRevision {
            return .clear(.stale)
        }
        let scroll = max(abs(check.scrollOffset.x - plan.grounding.scrollOffset.x),
                         abs(check.scrollOffset.y - plan.grounding.scrollOffset.y))
        if Double(scroll) > ComposerGeometryMeasurement.maxBudget { return .clear(.scrolled) }
        return .keep
    }

    /// A labeled mock rectangle near the bottom of a display, used only when live bounds are missing.
    public static func mockDesktopRect(on display: GuidanceDisplay) -> CGRect {
        let width = min(420, max(120, display.frame.width - 48))
        let height: CGFloat = 44
        let x = display.frame.midX - width / 2
        let y = display.frame.minY + 24
        return CGRect(x: x, y: y, width: width, height: height)
    }

    public static func reconcile(plan: ComposerOutlinePlan, latest: ComposerGrounding?,
                                 layout: GuidanceDisplayLayout, reduceMotion: Bool) -> ComposerOutlineUpdate {
        guard let latest else { return .clear(.targetMissing) }
        guard layout.display(id: latest.displayID) != nil else { return .clear(.displayRemoved) }
        guard latest.drawsOutline else { return .clear(.stale) }
        let moved = edgeMovement(plan.grounding.desktopRect, latest.desktopRect)
        let revisionChanged = latest.layoutRevision != plan.grounding.layoutRevision
            || latest.captureRevision != plan.grounding.captureRevision
            || layout.revision != plan.layout.revision
        if !revisionChanged, moved <= ComposerGeometryMeasurement.maxBudget {
            return .keep
        }
        guard latest.confident || latest.labeledMock else { return .clear(.stale) }
        guard let next = self.plan(grounding: latest, layout: layout, reduceMotion: reduceMotion,
                                   timestamp: latest.timestamp, stroke: plan.stroke,
                                   cue: plan.cue, retention: plan.retention) else {
            return .clear(.stale)
        }
        return .reacquire(next)
    }

    private static func edgeMovement(_ previous: CGRect, _ next: CGRect) -> Double {
        let deltas = [
            abs(previous.minX - next.minX), abs(previous.minY - next.minY),
            abs(previous.maxX - next.maxX), abs(previous.maxY - next.maxY),
        ]
        return Double(deltas.max() ?? 0)
    }

    private static func placePill(grounding: ComposerGrounding, layout: GuidanceDisplayLayout, displayID: Int) -> GuidancePillPlacement {
        guard let display = layout.display(id: displayID),
              let target = GuidanceCoordinates.convert(rect: grounding.desktopRect, from: .desktop, to: .overlay,
                                                       layout: layout, context: GuidanceMapContext(displayID: displayID)) else {
            return .unplaced(displayID: displayID, mock: grounding.labeledMock)
        }
        let bounds = CGRect(x: 0, y: 0, width: display.frame.width, height: display.frame.height)
        if let placed = candidate(target: target, bounds: bounds, size: CGSize(width: 112, height: 24), text: pillText, compact: false, mock: grounding.labeledMock, displayID: displayID) {
            return placed
        }
        if let compact = candidate(target: target, bounds: bounds, size: CGSize(width: 78, height: 20), text: compactPillText, compact: true, mock: grounding.labeledMock, displayID: displayID) {
            return compact
        }
        return .unplaced(displayID: displayID, mock: grounding.labeledMock)
    }

    private static func candidate(target: CGRect, bounds: CGRect, size: CGSize, text: String, compact: Bool,
                                  mock: Bool, displayID: Int) -> GuidancePillPlacement? {
        let gap = CGFloat(pillGapPt)
        let safe = bounds.insetBy(dx: CGFloat(safeInsetPt), dy: CGFloat(safeInsetPt))
        guard safe.width >= size.width, safe.height >= size.height else { return nil }
        let options: [(CGRect, Int)] = [
            (CGRect(x: target.minX, y: target.minY - gap - size.height, width: size.width, height: size.height), 30),
            (CGRect(x: target.maxX - size.width, y: target.minY - gap - size.height, width: size.width, height: size.height), 24),
            (CGRect(x: target.midX - size.width / 2, y: target.minY - gap - size.height, width: size.width, height: size.height), 20),
            (CGRect(x: target.minX, y: target.maxY + gap, width: size.width, height: size.height), 14),
            (CGRect(x: target.midX - size.width / 2, y: target.maxY + gap, width: size.width, height: size.height), 10),
            (CGRect(x: target.maxX + gap, y: target.midY - size.height / 2, width: size.width, height: size.height), 6),
            (CGRect(x: target.minX - gap - size.width, y: target.midY - size.height / 2, width: size.width, height: size.height), 4),
        ]
        let keepOut = target.insetBy(dx: -gap, dy: -gap)
        let ranked = options.enumerated().compactMap { index, option -> (CGRect, Int)? in
            let rect = option.0
            guard safe.contains(rect), !GuidanceGeometry.overlaps(rect, keepOut), !GuidanceGeometry.overlaps(rect, target) else { return nil }
            return (rect, option.1 * 10 - index)
        }
        guard let best = ranked.max(by: { $0.1 < $1.1 }) else { return nil }
        return GuidancePillPlacement(overlayRect: best.0, displayID: displayID, text: text, compact: compact,
                                     accessibleFallback: accessibility(mock: mock, compact: compact, placed: true),
                                     coversTarget: false)
    }

    public static func accessibility(mock: Bool, compact: Bool, placed: Bool) -> String {
        if !placed {
            return mock ? "Message Zeus. Mock coordinates, not a live measurement." : "Message Zeus"
        }
        if mock { return "Message Zeus. Mock coordinates, not a live measurement." }
        if compact { return "Message Zeus" }
        return "Message Zeus"
    }
}

public struct GuidancePillPlacement: Equatable, Sendable {
    public var overlayRect: CGRect?
    public var displayID: Int
    public var text: String
    public var compact: Bool
    public var accessibleFallback: String
    /// Spoken name for the pill mark. Same string as `accessibleFallback`.
    public var accessibilityLabel: String { accessibleFallback }
    public var coversTarget: Bool

    public static func unplaced(displayID: Int, mock: Bool) -> GuidancePillPlacement {
        GuidancePillPlacement(overlayRect: nil, displayID: displayID, text: "", compact: true,
                              accessibleFallback: ComposerOutlineFixture.accessibility(mock: mock, compact: true, placed: false),
                              coversTarget: false)
    }
}

public struct ComposerGeometryMeasurement: Equatable, Sendable {
    public static let medianBudget = 3.0
    public static let maxBudget = 6.0
    public static let radiusBudget = 4.0

    public var edgeDeviationsPt: [Double]
    public var medianEdgeDeviationPt: Double
    public var maxEdgeDeviationPt: Double
    public var cornerRadiusDifferencePt: Double
    public var passesBudget: Bool
    /// Nil when the sample is a labeled mock and the error was not measured.
    public var uncertaintyPt: Double?

    public static let failed = ComposerGeometryMeasurement(
        edgeDeviationsPt: [], medianEdgeDeviationPt: .infinity, maxEdgeDeviationPt: .infinity,
        cornerRadiusDifferencePt: .infinity, passesBudget: false, uncertaintyPt: nil)

    /// Centerline distance from each grounded edge to the outline, plus the radius difference.
    public static func measure(control: CGRect, outline: CGRect, controlRadius: Double, outlineRadius: Double,
                               uncertaintyPt: Double? = nil) -> ComposerGeometryMeasurement {
        let edges = [
            abs(outline.minX - control.minX), abs(outline.maxX - control.maxX),
            abs(outline.minY - control.minY), abs(outline.maxY - control.maxY),
        ].map(Double.init)
        let median = Self.median(edges)
        let maxEdge = edges.max() ?? .infinity
        let radiusDelta = abs(outlineRadius - controlRadius)
        let passes = median <= medianBudget && maxEdge <= maxBudget && radiusDelta <= radiusBudget
        return ComposerGeometryMeasurement(edgeDeviationsPt: edges, medianEdgeDeviationPt: median,
                                           maxEdgeDeviationPt: maxEdge, cornerRadiusDifferencePt: radiusDelta,
                                           passesBudget: passes, uncertaintyPt: uncertaintyPt)
    }

    public static func median(_ values: [Double]) -> Double {
        let sorted = values.sorted()
        guard !sorted.isEmpty else { return .infinity }
        let mid = sorted.count / 2
        if sorted.count % 2 == 1 { return sorted[mid] }
        return (sorted[mid - 1] + sorted[mid]) / 2
    }
}

public struct ComposerOutlinePlan: Equatable, Sendable {
    public var grounding: ComposerGrounding
    public var capture: GuidanceCaptureRecord
    public var layout: GuidanceDisplayLayout
    public var slices: [GuidanceDisplaySlice]
    public var measurement: ComposerGeometryMeasurement
    public var pill: GuidancePillPlacement
    public var policy: GuidanceOverlayPolicy
    public var store: GuidanceMarkStore
    public var sendsMessage: Bool
    public var reduceMotion: Bool
    public var draws: Bool
    public var cue: ComposerOutlineCue
    public var retention: ComposerOutlineRetention
    public var overlayTransform: GuidanceOverlayTransform?
    public var stroke: GuidanceColor

    public var clickThrough: Bool { policy.mode == .passive && policy.fullScreenIgnoresMouse && policy.hitTargets.isEmpty }

    /// The same frame and pill the overlay draws, in a form a scene cue can store.
    /// Nil when the plan does not draw. `speechSynced` on the mark is always false.
    public func sceneMark() -> ComposerOutlineSceneMark? {
        guard draws else { return nil }
        let displayID = pill.displayID
        var pillU: Double?
        var pillV: Double?
        var covers = false
        if let display = layout.display(id: displayID), display.frame.width > 0, display.frame.height > 0,
           let rect = pill.overlayRect {
            pillU = Double(rect.midX / display.frame.width)
            pillV = Double(rect.midY / display.frame.height)
            if let target = GuidanceCoordinates.convert(rect: grounding.desktopRect, from: .desktop, to: .overlay,
                                                        layout: layout, context: GuidanceMapContext(displayID: displayID)) {
                covers = target.contains(CGPoint(x: rect.midX, y: rect.midY))
            }
        }
        return ComposerOutlineSceneMark(
            frameIDs: store.frames.map(\.id), pillID: "composer-pill", pillText: pill.text,
            strokeHex: stroke.hexRGB, targetID: ComposerOutlineFixture.identifier,
            captureRevision: grounding.captureRevision, pillU: pillU, pillV: pillV,
            pillCoversControl: covers, sendsMessage: sendsMessage, clickThrough: clickThrough,
            timing: cue.source, reduceMotion: reduceMotion)
    }

    public var receipt: String {
        let source = grounding.labeledMock ? "mock" : grounding.source.rawValue
        let pillSide = pill.overlayRect == nil ? "unplaced" : (pill.compact ? "compact" : "placed")
        let mock = grounding.labeledMock ? " MOCK coordinates." : ""
        let uncertainty = measurement.uncertaintyPt.map { "uncertainty=\(Self.two($0))" } ?? "uncertainty=unmeasured"
        let timing = cue.source.rawValue
        return "composer-outline source=\(source) confident=\(grounding.confident) click-through=\(clickThrough) sendsMessage=\(sendsMessage) median=\(Self.two(measurement.medianEdgeDeviationPt)) max=\(Self.two(measurement.maxEdgeDeviationPt)) radiusDelta=\(Self.two(measurement.cornerRadiusDifferencePt)) \(uncertainty) timing=\(timing) pill=\(pillSide) draws=\(draws).\(mock)"
    }

    private static func two(_ value: Double) -> String {
        guard value.isFinite else { return "inf" }
        return String(format: "%.2f", value)
    }
}

public enum ComposerOutlineClearReason: String, Sendable, Equatable {
    case stale
    case displayRemoved
    case targetMissing
    case dismissed
    case sessionCanceled
    case appExit
    case covered
    case windowChanged
    case scrolled
    case followUp
}

/// Whether the next turn keeps the composer outline.
public enum ComposerOutlineRetention: String, Sendable, Equatable {
    /// The default. A follow-up removes the outline.
    case clearOnFollowUp
    /// Kept only when the caller sets this policy on purpose.
    case retainForFollowUp
}

/// What was true about the composer the last time it was measured.
public struct ComposerTargetCheck: Equatable, Sendable {
    public var windowID: Int?
    public var scrollOffset: CGPoint
    public var covered: Bool
    public var displayID: Int
    public var layoutRevision: UInt64

    public init(windowID: Int?, scrollOffset: CGPoint, covered: Bool, displayID: Int, layoutRevision: UInt64) {
        self.windowID = windowID
        self.scrollOffset = scrollOffset
        self.covered = covered
        self.displayID = displayID
        self.layoutRevision = layoutRevision
    }
}

/// When the outline stroke is allowed to start.
public struct ComposerOutlineCue: Equatable, Sendable {
    public var phraseID: String
    public var onsetSeconds: Double?
    public var source: ComposerOutlineTimingSource

    public init(phraseID: String, onsetSeconds: Double?, source: ComposerOutlineTimingSource) {
        self.phraseID = phraseID
        self.onsetSeconds = onsetSeconds
        self.source = source
    }

    /// No playback clock was supplied. The stroke is shown whole and is not claimed to match speech.
    public static let staticFallback = ComposerOutlineCue(phraseID: "message-zeus", onsetSeconds: nil, source: .staticFallback)
}

public enum ComposerOutlineTimingSource: String, Sendable, Equatable {
    case phraseOnset
    case staticFallback
}

public enum ComposerOutlineUpdate: Equatable, Sendable {
    case keep
    case reacquire(ComposerOutlinePlan)
    case clear(ComposerOutlineClearReason)
}

/// Path-length trim of a rounded rectangle, in the rectangle's own top-left, Y-down space.
/// The stroke starts at the top edge's midpoint and travels clockwise.
public enum ComposerOutlinePath {
    public static func perimeter(rect: CGRect, cornerRadius: Double) -> Double? {
        guard rect.width > 0, rect.height > 0, rect.minX.isFinite, rect.minY.isFinite, cornerRadius.isFinite else { return nil }
        let radius = clampedRadius(rect, cornerRadius)
        return Double(2 * (rect.width + rect.height)) - 8 * radius + 2 * .pi * radius
    }

    public static func point(rect: CGRect, cornerRadius: Double, distance: Double) -> CGPoint? {
        guard let length = perimeter(rect: rect, cornerRadius: cornerRadius), length > 0, distance.isFinite else { return nil }
        let radius = CGFloat(clampedRadius(rect, cornerRadius))
        var remaining = distance.truncatingRemainder(dividingBy: length)
        if remaining < 0 { remaining += length }
        let minX = rect.minX, minY = rect.minY, maxX = rect.maxX, maxY = rect.maxY
        let segments: [(CGFloat, (CGFloat) -> CGPoint)] = [
            (rect.width / 2 - radius, { t in CGPoint(x: rect.midX + t, y: minY) }),
            (arc(radius), { t in arcPoint(cx: maxX - radius, cy: minY + radius, radius: radius, t: t, kind: .topRight) }),
            (rect.height - 2 * radius, { t in CGPoint(x: maxX, y: minY + radius + t) }),
            (arc(radius), { t in arcPoint(cx: maxX - radius, cy: maxY - radius, radius: radius, t: t, kind: .bottomRight) }),
            (rect.width - 2 * radius, { t in CGPoint(x: maxX - radius - t, y: maxY) }),
            (arc(radius), { t in arcPoint(cx: minX + radius, cy: maxY - radius, radius: radius, t: t, kind: .bottomLeft) }),
            (rect.height - 2 * radius, { t in CGPoint(x: minX, y: maxY - radius - t) }),
            (arc(radius), { t in arcPoint(cx: minX + radius, cy: minY + radius, radius: radius, t: t, kind: .topLeft) }),
            (rect.width / 2 - radius, { t in CGPoint(x: minX + radius + t, y: minY) }),
        ]
        for (segment, pointAt) in segments where segment > 0 {
            if remaining <= Double(segment) + 0.000_001 {
                let local = CGFloat(min(max(0, remaining), Double(segment)))
                return pointAt(local)
            }
            remaining -= Double(segment)
        }
        return CGPoint(x: rect.midX, y: minY)
    }

    public static func samples(rect: CGRect, cornerRadius: Double, trim: Double, count: Int = 96) -> [CGPoint] {
        guard let length = perimeter(rect: rect, cornerRadius: cornerRadius), length > 0 else { return [] }
        let clamped = min(max(trim, 0), 1)
        guard clamped > 0 else { return [] }
        let steps = max(2, count)
        var points: [CGPoint] = []
        points.reserveCapacity(steps)
        for index in 0..<steps {
            let distance = length * clamped * Double(index) / Double(steps - 1)
            if let point = point(rect: rect, cornerRadius: cornerRadius, distance: distance) {
                points.append(point)
            }
        }
        return points
    }

    private static func clampedRadius(_ rect: CGRect, _ radius: Double) -> Double {
        min(max(0, radius), Double(min(rect.width, rect.height)) / 2)
    }

    private static func arc(_ radius: CGFloat) -> CGFloat { .pi * radius / 2 }

    private enum Corner { case topRight, bottomRight, bottomLeft, topLeft }

    private static func arcPoint(cx: CGFloat, cy: CGFloat, radius: CGFloat, t: CGFloat, kind: Corner) -> CGPoint {
        let span = arc(radius)
        let theta = span > 0 ? Double(t / span) * (.pi / 2) : 0
        let sine = CGFloat(sin(theta))
        let cosine = CGFloat(cos(theta))
        let x: CGFloat
        let y: CGFloat
        switch kind {
        case .topRight:
            x = cx + radius * sine
            y = cy - radius * cosine
        case .bottomRight:
            x = cx + radius * cosine
            y = cy + radius * sine
        case .bottomLeft:
            x = cx - radius * sine
            y = cy + radius * cosine
        case .topLeft:
            x = cx - radius * cosine
            y = cy - radius * sine
        }
        return CGPoint(x: x, y: y)
    }
}

public enum ComposerOutlineMotion {
    /// Smoothstep trim from a local zero. Reduced Motion shows the finished outline immediately.
    public static func trim(at time: Double, reduceMotion: Bool) -> Double {
        if reduceMotion { return time >= 0 ? 1 : 0 }
        guard time.isFinite else { return 0 }
        let progress = min(max(time / ComposerOutlineFixture.revealDuration, 0), 1)
        return progress * progress * (3 - 2 * progress)
    }

    /// Phrase onset is the zero of the stroke. A static fallback is already complete and is labeled as such.
    public static func trim(at time: Double, cue: ComposerOutlineCue, reduceMotion: Bool) -> Double {
        guard cue.source == .phraseOnset, let onset = cue.onsetSeconds, onset.isFinite else { return 1 }
        return trim(at: time - onset, reduceMotion: reduceMotion)
    }

    /// Opacity follows the trim until `clearAt`, then fades. Reduced Motion clears immediately.
    public static func opacity(at time: Double, clearAt: Double?, reduceMotion: Bool) -> Double {
        let shown = trim(at: time, reduceMotion: reduceMotion)
        guard let clearAt, time >= clearAt else { return shown }
        if reduceMotion || time >= clearAt + ComposerOutlineFixture.clearDuration { return 0 }
        let fade = min(max((time - clearAt) / ComposerOutlineFixture.clearDuration, 0), 1)
        return shown * (1 - fade)
    }
}

/// One frame of the composer stroke. The live panel applies this sample.
/// `time` is seconds since the panel appeared, not a speech sample clock.
public enum ComposerOutlinePlayback {
    public struct Sample: Equatable, Sendable {
        public var trim: Double
        public var opacity: Double
        /// Always false. Phrase onset is not a playback-sample clock.
        public var speechSynced: Bool { false }

        public init(trim: Double, opacity: Double) {
            self.trim = trim
            self.opacity = opacity
        }
    }

    public static func sample(at time: Double, cue: ComposerOutlineCue, reduceMotion: Bool) -> Sample {
        let trim = ComposerOutlineMotion.trim(at: time, cue: cue, reduceMotion: reduceMotion)
        return Sample(trim: trim, opacity: trim)
    }
}

/// Scene-facing description of the click-through outline. It uses the overlay's ids and stroke.
public struct ComposerOutlineSceneMark: Equatable, Sendable {
    public var frameIDs: [String]
    public var pillID: String
    public var pillText: String
    public var strokeHex: String
    public var targetID: String
    public var captureRevision: UInt64
    public var pillU: Double?
    public var pillV: Double?
    public var pillCoversControl: Bool
    public var sendsMessage: Bool
    public var clickThrough: Bool
    public var timing: ComposerOutlineTimingSource
    public var reduceMotion: Bool

    public init(
        frameIDs: [String], pillID: String, pillText: String, strokeHex: String, targetID: String,
        captureRevision: UInt64, pillU: Double?, pillV: Double?, pillCoversControl: Bool,
        sendsMessage: Bool, clickThrough: Bool, timing: ComposerOutlineTimingSource, reduceMotion: Bool
    ) {
        self.frameIDs = frameIDs
        self.pillID = pillID
        self.pillText = pillText
        self.strokeHex = strokeHex
        self.targetID = targetID
        self.captureRevision = captureRevision
        self.pillU = pillU
        self.pillV = pillV
        self.pillCoversControl = pillCoversControl
        self.sendsMessage = sendsMessage
        self.clickThrough = clickThrough
        self.timing = timing
        self.reduceMotion = reduceMotion
    }

    /// Always false. This mark does not claim the stroke matches spoken audio.
    public var speechSynced: Bool { false }
}
