import CoreGraphics
import Foundation

/// Where a composer rectangle came from.
/// `mock` is used only when accessibility and the control's own bounds are both missing.
/// A mock result is labeled and is not a confident measurement.
public enum ComposerGroundingSource: String, Sendable, Equatable {
    case accessibility
    case appProvided
    /// A fresh screenshot or OCR sample. Used only when the control and accessibility did not report bounds.
    case vision
    case mock
}

/// One vision or OCR sample. `confidence` is 0...1. A sample from another capture revision is stale.
public struct ComposerVisionSample: Equatable, Sendable {
    public var desktopRect: CGRect
    public var confidence: Double
    public var captureRevision: UInt64
    public var text: String

    public init(desktopRect: CGRect, confidence: Double, captureRevision: UInt64, text: String) {
        self.desktopRect = desktopRect
        self.confidence = confidence
        self.captureRevision = captureRevision
        self.text = text
    }
}

/// Which rectangle the outline hugs.
public enum ComposerGeometryBasis: String, Sendable, Equatable {
    /// The rounded control's outer bounds. Used when the accessibility frame sits on that control.
    case outerControl
    /// The accessibility frame itself, when the control did not report its own bounds.
    case accessibilityFrame
    case vision
    case labeledMock
}

/// Inputs already resolved by the app. This type does not call Accessibility or read the screen.
public struct ComposerGroundingInput: Equatable, Sendable {
    public var appProvidedRect: CGRect?
    public var accessibilityRect: CGRect?
    /// False when Accessibility permission is missing. The field's own bounds can still be used.
    public var accessibilityTrusted: Bool
    public var cornerRadiusPt: Double
    public var cursorDesktop: CGPoint?
    public var displayID: Int
    public var windowID: Int?
    public var layoutRevision: UInt64
    public var captureRevision: UInt64
    public var timestamp: TimeInterval
    public var placeholder: String
    public var vision: ComposerVisionSample?
    /// Visible origin of the enclosing scroll view, in its own points. Zero when the field does not scroll.
    public var scrollOffset: CGPoint
    /// True when the window is occluded. A covered composer is not outlined.
    public var covered: Bool

    public init(appProvidedRect: CGRect?, accessibilityRect: CGRect?, accessibilityTrusted: Bool,
                cornerRadiusPt: Double, cursorDesktop: CGPoint?, displayID: Int, windowID: Int?,
                layoutRevision: UInt64, captureRevision: UInt64, timestamp: TimeInterval, placeholder: String,
                vision: ComposerVisionSample? = nil, scrollOffset: CGPoint = .zero, covered: Bool = false) {
        self.appProvidedRect = appProvidedRect
        self.accessibilityRect = accessibilityRect
        self.accessibilityTrusted = accessibilityTrusted
        self.cornerRadiusPt = cornerRadiusPt
        self.cursorDesktop = cursorDesktop
        self.displayID = displayID
        self.windowID = windowID
        self.layoutRevision = layoutRevision
        self.captureRevision = captureRevision
        self.timestamp = timestamp
        self.placeholder = placeholder
        self.vision = vision
        self.scrollOffset = scrollOffset
        self.covered = covered
    }
}

/// A grounded Message Zeus composer. `actionableClick` is always false: a mark is not permission to click or send.
public struct ComposerGrounding: Equatable, Sendable {
    public static let confidenceThreshold = 0.7
    /// Vision or OCR below this confidence is not drawn. The caller asks which control was meant.
    public static let visionAmbiguityThreshold = 0.75
    public static let lowConfidencePrompt = "Point at the Message Zeus field so it can be outlined."
    /// An accessibility frame whose center lies in the outer control, or whose edges are within this many points, agrees.
    public static let agreementTolerancePt = 12.0

    public var source: ComposerGroundingSource
    public var labeledMock: Bool
    public var confidence: Double
    public var ambiguous: Bool
    public var actionableClick: Bool
    public var desktopRect: CGRect
    public var cornerRadiusPt: Double
    public var geometryBasis: ComposerGeometryBasis
    public var cursor: GuidanceCursorHint?
    public var displayID: Int
    public var windowID: Int?
    public var layoutRevision: UInt64
    public var captureRevision: UInt64
    public var timestamp: TimeInterval
    public var placeholder: String
    public var note: String
    /// Proposed estimate of placement error, in logical points. Nil when the sample is a labeled mock.
    public var uncertaintyPt: Double?
    public var clarification: String?
    public var scrollOffset: CGPoint
    public var covered: Bool
    /// A mock or a low-confidence sample may be described, and it does not authorize a click.
    public var nonActionable: Bool

    public var confident: Bool {
        !labeledMock && !ambiguous && !covered && confidence >= Self.confidenceThreshold
    }

    /// Mock coordinates may still be drawn, with the mock label. An ambiguous or covered target is not drawn.
    public var drawsOutline: Bool {
        !covered && !ambiguous && GuidanceGeometry.rect(desktopRect) && confidence.isFinite
    }

    public static func resolve(_ input: ComposerGroundingInput, mockRect: CGRect?) -> ComposerGrounding? {
        let cursor = input.cursorDesktop.flatMap { point -> GuidanceCursorHint? in
            guard point.x.isFinite, point.y.isFinite else { return nil }
            return GuidanceCursorHint(desktopPoint: point)
        }
        let radius = usableRadius(input.cornerRadiusPt)
        let app = input.appProvidedRect.flatMap { GuidanceGeometry.rect($0) ? $0 : nil }
        let ax = input.accessibilityRect.flatMap { GuidanceGeometry.rect($0) ? $0 : nil }

        if let app, let ax {
            if agrees(outer: app, accessibility: ax) {
                return make(input, cursor: cursor, radius: radius, source: .accessibility, rect: app,
                            basis: .outerControl, confidence: 0.95, ambiguous: false, labeledMock: false,
                            uncertaintyPt: Self.edgeDelta(app, ax), clarification: nil,
                            note: "Accessibility frame lies on the composer. The outline uses the outer control bounds.")
            }
            return make(input, cursor: cursor, radius: radius, source: .accessibility, rect: app,
                        basis: .outerControl, confidence: 0.35, ambiguous: true, labeledMock: false,
                        uncertaintyPt: Self.edgeDelta(app, ax), clarification: Self.lowConfidencePrompt,
                        note: "Accessibility frame and the composer bounds disagree. No outline is drawn.")
        }
        if let app {
            let note = input.accessibilityTrusted
                ? "Accessibility did not return the composer. Using the field's own bounds."
                : "Accessibility permission is unavailable. Using the field's own bounds."
            return make(input, cursor: cursor, radius: radius, source: .appProvided, rect: app,
                        basis: .outerControl, confidence: 0.86, ambiguous: false, labeledMock: false,
                        uncertaintyPt: 1, clarification: nil, note: note)
        }
        if let ax {
            return make(input, cursor: cursor, radius: radius, source: .accessibility, rect: ax,
                        basis: .accessibilityFrame, confidence: 0.8, ambiguous: false, labeledMock: false,
                        uncertaintyPt: 4, clarification: nil,
                        note: "Using the accessibility frame. The field did not report its own bounds.")
        }
        if let vision = input.vision, GuidanceGeometry.rect(vision.desktopRect) {
            let fresh = vision.captureRevision == input.captureRevision
            let clear = fresh && vision.confidence >= Self.visionAmbiguityThreshold
            let uncertainty = min(12, max(2, (1 - min(max(vision.confidence, 0), 1)) * 20))
            if clear {
                return make(input, cursor: cursor, radius: radius, source: .vision, rect: vision.desktopRect,
                            basis: .vision, confidence: vision.confidence, ambiguous: false, labeledMock: false,
                            uncertaintyPt: uncertainty, clarification: nil,
                            note: "Using a fresh vision sample. Accessibility and the field's own bounds were unavailable.")
            }
            return make(input, cursor: cursor, radius: radius, source: .vision, rect: vision.desktopRect,
                        basis: .vision, confidence: vision.confidence, ambiguous: true, labeledMock: false,
                        uncertaintyPt: uncertainty, clarification: Self.lowConfidencePrompt,
                        note: fresh
                            ? "Vision confidence is below \(Self.visionAmbiguityThreshold). No outline is drawn."
                            : "The vision sample is from another capture revision. No outline is drawn.")
        }
        guard let mock = mockRect, GuidanceGeometry.rect(mock) else { return nil }
        return make(input, cursor: cursor, radius: radius, source: .mock, rect: mock,
                    basis: .labeledMock, confidence: 0.15, ambiguous: false, labeledMock: true,
                    uncertaintyPt: nil, clarification: Self.lowConfidencePrompt,
                    note: "MOCK coordinates. Accessibility, the field, and vision were unavailable.")
    }

    /// True when the cursor hint is not allowed to move `rect`. Always true: the hint is not a target.
    public static func cursorDoesNotMove(_ grounding: ComposerGrounding, rect: CGRect) -> Bool {
        grounding.desktopRect == rect && grounding.cursor?.isProof == false
    }

    private static func agrees(outer: CGRect, accessibility: CGRect) -> Bool {
        let center = CGPoint(x: accessibility.midX, y: accessibility.midY)
        if outer.contains(center) { return true }
        let deltas = [
            abs(outer.minX - accessibility.minX), abs(outer.minY - accessibility.minY),
            abs(outer.maxX - accessibility.maxX), abs(outer.maxY - accessibility.maxY),
        ]
        return deltas.allSatisfy { Double($0) <= agreementTolerancePt }
    }

    private static func edgeDelta(_ outer: CGRect, _ other: CGRect) -> Double {
        let deltas = [
            abs(outer.minX - other.minX), abs(outer.minY - other.minY),
            abs(outer.maxX - other.maxX), abs(outer.maxY - other.maxY),
        ]
        return Double(deltas.max() ?? 0)
    }

    private static func usableRadius(_ radius: Double) -> Double {
        guard radius.isFinite, radius >= 0, radius <= 64 else { return 12 }
        return radius
    }

    private static func make(_ input: ComposerGroundingInput, cursor: GuidanceCursorHint?, radius: Double,
                             source: ComposerGroundingSource, rect: CGRect, basis: ComposerGeometryBasis,
                             confidence: Double, ambiguous: Bool, labeledMock: Bool,
                             uncertaintyPt: Double?, clarification: String?, note: String) -> ComposerGrounding {
        let covered = input.covered
        let nonActionable = labeledMock || ambiguous || covered || confidence < confidenceThreshold
        return ComposerGrounding(
            source: source, labeledMock: labeledMock, confidence: confidence, ambiguous: ambiguous,
            actionableClick: false, desktopRect: rect, cornerRadiusPt: radius, geometryBasis: basis,
            cursor: cursor, displayID: input.displayID, windowID: input.windowID,
            layoutRevision: input.layoutRevision, captureRevision: input.captureRevision,
            timestamp: input.timestamp, placeholder: input.placeholder, note: note,
            uncertaintyPt: uncertaintyPt, clarification: covered ? lowConfidencePrompt : clarification,
            scrollOffset: input.scrollOffset, covered: covered, nonActionable: nonActionable)
    }
}
