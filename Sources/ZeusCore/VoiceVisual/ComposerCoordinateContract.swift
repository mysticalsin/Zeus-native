import Foundation

/// Fixture B coordinate contract for the Message Zeus composer outline.
///
/// Each number names its space. A screenshot pixel, an AppKit point, and a display-local
/// point are different values and do not convert by being dropped into the same field.
/// Letterbox, a non-finite number, and a point outside the named range return nil.
/// Nothing here clamps onto the control. The outline is click-through: it does not take
/// the mouse and it does not send the draft. This type does not open a window, and a
/// measured gap on these rects is not a live device edge error.
public enum ComposerSpace: String, Equatable, Sendable {
    /// Top-left global points, y down. A display to the left has a negative origin.
    case globalDown
    /// AppKit global points, bottom-left, y up. A display to the left has a negative origin.
    case desktopUp
    /// One display, top-left, y down, in points.
    case display
    /// Pixels of one captured image, top-left, y down. Not a screen point.
    case image
    /// Unit square of the upright content crop. A letterbox bar is outside this space.
    case normalizedCrop
    /// The click-through overlay that covers one display. Same axes as `display`.
    case overlay
}

public struct ComposerPoint: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var space: ComposerSpace
    public var isFinite: Bool { x.isFinite && y.isFinite }
    public init(x: Double, y: Double, space: ComposerSpace) {
        self.x = x
        self.y = y
        self.space = space
    }
}

public struct ComposerRect: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double
    public var space: ComposerSpace
    public var isFinite: Bool { [x, y, width, height].allSatisfy(\.isFinite) && width > 0 && height > 0 }
    public init(x: Double, y: Double, width: Double, height: Double, space: ComposerSpace) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
        self.space = space
    }
}

/// One display, with the origin measured in each space the caller actually has.
/// The two origins are independent. This type does not invent one from the other.
public struct ComposerDisplayRecord: Equatable, Sendable {
    public var id: String
    public var width: Double
    public var height: Double
    public var backingScale: Double
    public var globalDownOriginX: Double
    public var globalDownOriginY: Double
    public var desktopUpOriginX: Double
    public var desktopUpOriginY: Double
    public init(id: String, width: Double, height: Double, backingScale: Double,
                globalDownOriginX: Double, globalDownOriginY: Double,
                desktopUpOriginX: Double, desktopUpOriginY: Double) {
        self.id = id
        self.width = width
        self.height = height
        self.backingScale = backingScale
        self.globalDownOriginX = globalDownOriginX
        self.globalDownOriginY = globalDownOriginY
        self.desktopUpOriginX = desktopUpOriginX
        self.desktopUpOriginY = desktopUpOriginY
    }

    public var isValid: Bool {
        width.isFinite && height.isFinite && width > 0 && height > 0
            && backingScale.isFinite && (0.5...8).contains(backingScale)
            && [globalDownOriginX, globalDownOriginY, desktopUpOriginX, desktopUpOriginY].allSatisfy(\.isFinite)
            && !id.isEmpty
    }
}

public struct ComposerMarkSlice: Equatable, Sendable {
    public var displayId: String
    public var rect: ComposerRect
    public var backingScale: Double
    public init(displayId: String, rect: ComposerRect, backingScale: Double) {
        self.displayId = displayId
        self.rect = rect
        self.backingScale = backingScale
    }
}

/// Axis-aligned content inside one image. `rotationDegrees` is how the upright content
/// was turned clockwise into that crop. The crop is not the whole image: the remainder is letterbox.
public struct ComposerCaptureRecord: Equatable, Sendable {
    public var imageWidth: Double
    public var imageHeight: Double
    public var contentX: Double
    public var contentY: Double
    public var contentWidth: Double
    public var contentHeight: Double
    public var rotationDegrees: Int
    public init(imageWidth: Double, imageHeight: Double, contentX: Double, contentY: Double,
                contentWidth: Double, contentHeight: Double, rotationDegrees: Int) {
        self.imageWidth = imageWidth
        self.imageHeight = imageHeight
        self.contentX = contentX
        self.contentY = contentY
        self.contentWidth = contentWidth
        self.contentHeight = contentHeight
        self.rotationDegrees = rotationDegrees
    }

    public var isValid: Bool {
        let numbers = [imageWidth, imageHeight, contentX, contentY, contentWidth, contentHeight]
        guard numbers.allSatisfy(\.isFinite), imageWidth > 0, imageHeight > 0, contentWidth > 0, contentHeight > 0 else { return false }
        guard contentX >= 0, contentY >= 0, contentX + contentWidth <= imageWidth, contentY + contentHeight <= imageHeight else { return false }
        return [0, 90, 180, 270].contains(rotationDegrees)
    }
}

public struct ComposerOverlayTransform: Equatable, Sendable {
    public var displayId: String
    public var revision: Int
    public var width: Double
    public var height: Double
    public var backingScale: Double
    public init(displayId: String, revision: Int, width: Double, height: Double, backingScale: Double) {
        self.displayId = displayId
        self.revision = revision
        self.width = width
        self.height = height
        self.backingScale = backingScale
    }
}

/// A cursor position may be shown. It is not a measurement of the control.
public struct ComposerCursorHint: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var isProof: Bool { false }
    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

public struct ComposerVisionSample: Equatable, Sendable {
    public var rect: ComposerRect
    public var confidence: Double
    public var captureRevision: Int
    public init(rect: ComposerRect, confidence: Double, captureRevision: Int) {
        self.rect = rect
        self.confidence = confidence
        self.captureRevision = captureRevision
    }
}

public struct ComposerGroundingSnapshot: Equatable, Sendable {
    public var windowId: String
    public var captureRevision: Int
    public var scrollY: Double
    public var field: ComposerRect
    public init(windowId: String, captureRevision: Int, scrollY: Double, field: ComposerRect) {
        self.windowId = windowId
        self.captureRevision = captureRevision
        self.scrollY = scrollY
        self.field = field
    }
}

public enum ComposerRetention: String, Equatable, Sendable {
    case clearOnFollowUp
    case retainForFollowUp
}

public enum ComposerTiming: String, Equatable, Sendable {
    case phraseOnset
    case staticFallback
}

public enum ComposerHitRegion: String, Equatable, Sendable {
    case field
    case stroke
    case pill
    case outside
}

public struct ComposerEdgeDeviation: Equatable, Sendable {
    public var median: Double
    public var max: Double
    public var gaps: [Double]
    public init(median: Double, max: Double, gaps: [Double]) {
        self.median = median
        self.max = max
        self.gaps = gaps
    }
}

public struct ComposerOutlineGeometry: Equatable, Sendable {
    public var field: ComposerRect
    public var stroke: ComposerRect
    public var strokeOuter: ComposerRect
    public var cornerRadiusPt: Double
    public var pillText: String
    public var pill: ComposerRect
    public var edge: ComposerEdgeDeviation
    public var timing: ComposerTiming
    public var revealDurationMs: Int
    public var strokeColor: String
    public var corners: [ComposerPoint]
    public init(field: ComposerRect, stroke: ComposerRect, strokeOuter: ComposerRect, cornerRadiusPt: Double,
                pillText: String, pill: ComposerRect, edge: ComposerEdgeDeviation, timing: ComposerTiming,
                revealDurationMs: Int, strokeColor: String, corners: [ComposerPoint]) {
        self.field = field
        self.stroke = stroke
        self.strokeOuter = strokeOuter
        self.cornerRadiusPt = cornerRadiusPt
        self.pillText = pillText
        self.pill = pill
        self.edge = edge
        self.timing = timing
        self.revealDurationMs = revealDurationMs
        self.strokeColor = strokeColor
        self.corners = corners
    }
}

public struct ComposerClickReceipt: Equatable, Sendable {
    public var region: ComposerHitRegion
    public var passesThrough: Bool
    public var sendsMessage: Bool
    public var draft: String
    public var authorizeClick: Bool
    public init(region: ComposerHitRegion, passesThrough: Bool, sendsMessage: Bool, draft: String, authorizeClick: Bool) {
        self.region = region
        self.passesThrough = passesThrough
        self.sendsMessage = sendsMessage
        self.draft = draft
        self.authorizeClick = authorizeClick
    }
}

public enum ComposerPlacementError: Error, Equatable, Sendable {
    case outOfRange(String)
}

public enum ComposerWindowRole: String, Equatable, Sendable {
    case composer
    case overlay
    case other
}

/// The only overlay policy for this fixture. There is no capturing mode.
public struct ComposerOverlayPolicy: Equatable, Sendable {
    public let ignoresMouseEvents: Bool
    public let canBecomeKey: Bool
    public let canBecomeMain: Bool
    public let isOpaque: Bool
    public let backgroundClear: Bool
    public let hostAcceptsHits: Bool
    public let excludedFromCapture: Bool
    public let authorizeClick: Bool
    public static let passive = ComposerOverlayPolicy()
    public init() {
        ignoresMouseEvents = true
        canBecomeKey = false
        canBecomeMain = false
        isOpaque = false
        backgroundClear = true
        hostAcceptsHits = false
        excludedFromCapture = true
        authorizeClick = false
    }
}

public enum ComposerCaptureFilter {
    /// The composer window stays in the image. The overlay is not excepted back into it.
    public static func included(_ role: ComposerWindowRole) -> Bool { role != .overlay }
    public static func allowedExceptions(_ requested: [ComposerWindowRole]) -> [ComposerWindowRole] {
        requested.filter { $0 != .overlay }
    }
}

public enum ComposerOutlineLayout {
    public static let offsetPt = 2.0
    public static let strokeWidthPt = 2.0
    public static let defaultStroke = "#E34242"
    public static let medianBudgetPt = 3.0
    public static let maxBudgetPt = 6.0
    public static let radiusBudgetPt = 4.0
    public static let fullPill = "Message Zeus"
    public static let shortPill = "Message"
    public static let fullPillWidthPt = 118.0
    public static let shortPillWidthPt = 70.0
    public static let pillHeightPt = 22.0
    public static let pillGapPt = 8.0
    public static let visionMinimumConfidence = 0.75
    public static let boundsTolerancePt = 6.0
    public static let scrollTolerancePt = 6.0

    public static func displayPoint(fromGlobalDown point: ComposerPoint, display: ComposerDisplayRecord) -> ComposerPoint? {
        guard point.space == .globalDown, point.isFinite, display.isValid else { return nil }
        let x = point.x - display.globalDownOriginX
        let y = point.y - display.globalDownOriginY
        guard x >= 0, y >= 0, x <= display.width, y <= display.height else { return nil }
        return ComposerPoint(x: x, y: y, space: .display)
    }

    public static func displayPoint(fromDesktopUp point: ComposerPoint, display: ComposerDisplayRecord) -> ComposerPoint? {
        guard point.space == .desktopUp, point.isFinite, display.isValid else { return nil }
        let x = point.x - display.desktopUpOriginX
        let yFromBottom = point.y - display.desktopUpOriginY
        guard x >= 0, yFromBottom >= 0, x <= display.width, yFromBottom <= display.height else { return nil }
        return ComposerPoint(x: x, y: display.height - yFromBottom, space: .display)
    }

    public static func pixels(points: Double, backingScale: Double) -> Double? {
        guard points.isFinite, points >= 0, backingScale.isFinite, (0.5...8).contains(backingScale) else { return nil }
        return points * backingScale
    }

    /// A desktop-up rect that crosses displays becomes one slice per display, in that display's scale.
    /// The slice list follows `displays`. A display with no overlap is omitted. Nothing is clamped.
    public static func split(desktop: ComposerRect, displays: [ComposerDisplayRecord]) -> [ComposerMarkSlice] {
        guard desktop.space == .desktopUp, desktop.isFinite else { return [] }
        var slices: [ComposerMarkSlice] = []
        for display in displays where display.isValid {
            let left = max(desktop.x, display.desktopUpOriginX)
            let bottom = max(desktop.y, display.desktopUpOriginY)
            let right = min(desktop.x + desktop.width, display.desktopUpOriginX + display.width)
            let top = min(desktop.y + desktop.height, display.desktopUpOriginY + display.height)
            let width = right - left
            let height = top - bottom
            guard width > 0, height > 0 else { continue }
            let localX = left - display.desktopUpOriginX
            let localY = display.height - (bottom + height - display.desktopUpOriginY)
            slices.append(ComposerMarkSlice(
                displayId: display.id,
                rect: ComposerRect(x: localX, y: localY, width: width, height: height, space: .display),
                backingScale: display.backingScale))
        }
        return slices
    }

    public static func normalized(imageX: Double, imageY: Double, capture: ComposerCaptureRecord) -> ComposerPoint? {
        guard capture.isValid, imageX.isFinite, imageY.isFinite else { return nil }
        let localX = imageX - capture.contentX
        let localY = imageY - capture.contentY
        guard localX >= 0, localY >= 0, localX <= capture.contentWidth, localY <= capture.contentHeight else { return nil }
        guard let upright = uprightLocal(cropX: localX, cropY: localY, capture: capture) else { return nil }
        let size = uprightSize(capture)
        return ComposerPoint(x: upright.x / size.width, y: upright.y / size.height, space: .normalizedCrop)
    }

    public static func imagePoint(normalized point: ComposerPoint, capture: ComposerCaptureRecord) -> ComposerPoint? {
        guard point.space == .normalizedCrop, point.isFinite, capture.isValid, point.x >= 0, point.x <= 1, point.y >= 0, point.y <= 1 else { return nil }
        let size = uprightSize(capture)
        guard let crop = cropLocal(uprightX: point.x * size.width, uprightY: point.y * size.height, capture: capture) else { return nil }
        return ComposerPoint(x: capture.contentX + crop.x, y: capture.contentY + crop.y, space: .image)
    }

    public static func overlayPoint(fromDisplay point: ComposerPoint, transform: ComposerOverlayTransform, expectedRevision: Int) -> ComposerPoint? {
        guard point.space == .display, point.isFinite, transform.revision == expectedRevision,
              transform.width > 0, transform.height > 0 else { return nil }
        guard point.x >= 0, point.y >= 0, point.x <= transform.width, point.y <= transform.height else { return nil }
        return ComposerPoint(x: point.x, y: point.y, space: .overlay)
    }

    public static func field(proposed: ComposerRect, hint: ComposerCursorHint) -> ComposerRect { proposed }

    /// Accessibility is the outer control when it agrees. A disagreement does not draw.
    /// Vision draws only at confidence >= 0.75 on the same capture revision. With neither sample, the caller rect stands.
    public static func groundedField(caller: ComposerRect, captureRevision: Int, accessibility: ComposerRect?, vision: ComposerVisionSample?) -> ComposerRect? {
        guard caller.space == .display, caller.isFinite, captureRevision >= 0 else { return nil }
        if let accessibility {
            guard accessibility.space == .display, accessibility.isFinite, agrees(caller, accessibility) else { return nil }
            return accessibility
        }
        if let vision {
            guard vision.rect.space == .display, vision.rect.isFinite, vision.confidence >= visionMinimumConfidence,
                  vision.captureRevision == captureRevision else { return nil }
            return vision.rect
        }
        return caller
    }

    public static func revalidate(previous: ComposerGroundingSnapshot, next: ComposerGroundingSnapshot) -> Bool {
        guard previous.windowId == next.windowId, !previous.windowId.isEmpty,
              previous.captureRevision == next.captureRevision,
              previous.scrollY.isFinite, next.scrollY.isFinite,
              abs(next.scrollY - previous.scrollY) <= scrollTolerancePt,
              previous.field.space == next.field.space, previous.field.isFinite, next.field.isFinite,
              previous.field == next.field else { return false }
        return true
    }

    public static func keepsMark(onFollowUp retention: ComposerRetention) -> Bool {
        retention == .retainForFollowUp
    }

    public static func strokeColor(pointerFill: String?) -> String {
        guard let pointerFill, pointerFill.range(of: #"^#[0-9A-Fa-f]{6}$"#, options: .regularExpression) != nil else {
            return defaultStroke
        }
        return pointerFill
    }

    public static func edgeDeviation(field: ComposerRect, stroke: ComposerRect) -> ComposerEdgeDeviation? {
        guard field.space == stroke.space, field.isFinite, stroke.isFinite else { return nil }
        let gaps = [
            field.x - stroke.x,
            (stroke.x + stroke.width) - (field.x + field.width),
            field.y - stroke.y,
            (stroke.y + stroke.height) - (field.y + field.height),
        ]
        guard gaps.allSatisfy(\.isFinite) else { return nil }
        let sorted = gaps.sorted()
        let middle = sorted.count / 2
        let median = sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
        return ComposerEdgeDeviation(median: median, max: sorted[sorted.count - 1], gaps: gaps)
    }

    public static func meetsEdgeBudget(_ edge: ComposerEdgeDeviation) -> Bool {
        edge.gaps.allSatisfy { $0.isFinite && $0 >= 0 } && edge.median >= 0 && edge.max >= 0
            && edge.median <= medianBudgetPt && edge.max <= maxBudgetPt
    }

    public static func meetsRadiusBudget(field: Double, outline: Double) -> Bool {
        field.isFinite && outline.isFinite && abs(outline - field) <= radiusBudgetPt
    }

    public static func covers(_ a: ComposerRect, _ b: ComposerRect) -> Bool {
        guard a.space == b.space, a.isFinite, b.isFinite else { return true }
        return a.x < b.x + b.width && a.x + a.width > b.x && a.y < b.y + b.height && a.y + a.height > b.y
    }

    public static func contains(_ rect: ComposerRect, _ point: ComposerPoint) -> Bool {
        guard rect.space == point.space, rect.isFinite, point.isFinite else { return false }
        return point.x >= rect.x && point.y >= rect.y && point.x <= rect.x + rect.width && point.y <= rect.y + rect.height
    }

    /// `field` is globalDown. The stroke centerline sits `offsetPt` outside every edge.
    /// The ink (centerline plus half the stroke width) must stay on the display. A pill that would cover the field is refused.
    public static func place(field: ComposerRect, display: ComposerDisplayRecord, cornerRadiusPt: Double,
                              reduceMotion: Bool, hasPhraseClock: Bool, pointerFill: String?) throws -> ComposerOutlineGeometry {
        guard field.space == .globalDown, field.isFinite, display.isValid, cornerRadiusPt.isFinite, cornerRadiusPt >= 0 else {
            throw ComposerPlacementError.outOfRange("field")
        }
        let local = ComposerRect(x: field.x - display.globalDownOriginX, y: field.y - display.globalDownOriginY,
                                  width: field.width, height: field.height, space: .display)
        guard inside(local, display) else { throw ComposerPlacementError.outOfRange("field") }
        let stroke = outset(local, by: offsetPt)
        let outer = outset(stroke, by: strokeWidthPt / 2)
        guard inside(stroke, display), inside(outer, display) else { throw ComposerPlacementError.outOfRange("outline") }
        guard let placedPill = placePill(field: local, display: display) else { throw ComposerPlacementError.outOfRange("pill") }
        let cap = min(stroke.width, stroke.height) / 2
        let radius = min(cornerRadiusPt + offsetPt, cap)
        guard meetsRadiusBudget(field: cornerRadiusPt, outline: radius) else { throw ComposerPlacementError.outOfRange("corner") }
        guard let edge = edgeDeviation(field: local, stroke: stroke), meetsEdgeBudget(edge) else {
            throw ComposerPlacementError.outOfRange("edge")
        }
        let timing: ComposerTiming = hasPhraseClock ? .phraseOnset : .staticFallback
        let reveal = (reduceMotion || timing == .staticFallback) ? 0 : 400
        let corners = [
            ComposerPoint(x: stroke.x, y: stroke.y, space: .display),
            ComposerPoint(x: stroke.x + stroke.width, y: stroke.y, space: .display),
            ComposerPoint(x: stroke.x + stroke.width, y: stroke.y + stroke.height, space: .display),
            ComposerPoint(x: stroke.x, y: stroke.y + stroke.height, space: .display),
        ]
        return ComposerOutlineGeometry(field: local, stroke: stroke, strokeOuter: outer, cornerRadiusPt: radius,
                                        pillText: placedPill.text, pill: placedPill.rect, edge: edge, timing: timing,
                                        revealDurationMs: reveal, strokeColor: strokeColor(pointerFill: pointerFill), corners: corners)
    }

    public static func classify(_ point: ComposerPoint, geometry: ComposerOutlineGeometry) -> ComposerHitRegion {
        if contains(geometry.pill, point) { return .pill }
        if contains(geometry.field, point) { return .field }
        if contains(geometry.strokeOuter, point) { return .stroke }
        return .outside
    }

    /// Every region passes through. The draft is returned unchanged and the click is not authorized.
    public static func click(at point: ComposerPoint, geometry: ComposerOutlineGeometry, draft: String) -> ComposerClickReceipt {
        let policy = ComposerOverlayPolicy.passive
        return ComposerClickReceipt(region: classify(point, geometry: geometry),
                                     passesThrough: policy.ignoresMouseEvents && !policy.hostAcceptsHits,
                                     sendsMessage: false, draft: draft, authorizeClick: policy.authorizeClick)
    }

    private static func placePill(field: ComposerRect, display: ComposerDisplayRecord) -> (text: String, rect: ComposerRect)? {
        let candidates = [(fullPill, fullPillWidthPt), (shortPill, shortPillWidthPt)]
        for (text, width) in candidates {
            guard let x = pillX(field: field, width: width, displayWidth: display.width) else { continue }
            let above = ComposerRect(x: x, y: field.y - pillGapPt - pillHeightPt, width: width, height: pillHeightPt, space: .display)
            if inside(above, display), !covers(above, field) { return (text, above) }
            let below = ComposerRect(x: x, y: field.y + field.height + pillGapPt, width: width, height: pillHeightPt, space: .display)
            if inside(below, display), !covers(below, field) { return (text, below) }
        }
        return nil
    }

    private static func pillX(field: ComposerRect, width: Double, displayWidth: Double) -> Double? {
        guard width <= displayWidth else { return nil }
        var x = field.x + field.width / 2 - width / 2
        if x < 0 { x = 0 }
        if x + width > displayWidth { x = displayWidth - width }
        return x
    }

    private static func inside(_ rect: ComposerRect, _ display: ComposerDisplayRecord) -> Bool {
        rect.space == .display && rect.isFinite && rect.x >= 0 && rect.y >= 0
            && rect.x + rect.width <= display.width && rect.y + rect.height <= display.height
    }

    private static func outset(_ rect: ComposerRect, by amount: Double) -> ComposerRect {
        ComposerRect(x: rect.x - amount, y: rect.y - amount, width: rect.width + amount * 2, height: rect.height + amount * 2, space: rect.space)
    }

    private static func agrees(_ caller: ComposerRect, _ other: ComposerRect) -> Bool {
        abs(caller.x - other.x) <= boundsTolerancePt && abs(caller.y - other.y) <= boundsTolerancePt
            && abs(caller.width - other.width) <= boundsTolerancePt && abs(caller.height - other.height) <= boundsTolerancePt
    }

    private static func uprightSize(_ capture: ComposerCaptureRecord) -> (width: Double, height: Double) {
        switch capture.rotationDegrees {
        case 90, 270: return (capture.contentHeight, capture.contentWidth)
        default: return (capture.contentWidth, capture.contentHeight)
        }
    }

    /// Clockwise from upright pixels into the stored crop. Y is down.
    private static func cropLocal(uprightX: Double, uprightY: Double, capture: ComposerCaptureRecord) -> (x: Double, y: Double)? {
        let size = uprightSize(capture)
        switch capture.rotationDegrees {
        case 0: return (uprightX, uprightY)
        case 90: return (size.height - uprightY, uprightX)
        case 180: return (size.width - uprightX, size.height - uprightY)
        case 270: return (uprightY, size.width - uprightX)
        default: return nil
        }
    }

    private static func uprightLocal(cropX: Double, cropY: Double, capture: ComposerCaptureRecord) -> (x: Double, y: Double)? {
        let size = uprightSize(capture)
        switch capture.rotationDegrees {
        case 0: return (cropX, cropY)
        case 90: return (cropY, size.height - cropX)
        case 180: return (size.width - cropX, size.height - cropY)
        case 270: return (size.width - cropY, cropX)
        default: return nil
        }
    }
}
