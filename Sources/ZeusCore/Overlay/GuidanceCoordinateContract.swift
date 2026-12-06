import CoreGraphics
import Foundation

/// Coordinate contract for screen guidance (product spec §§8–9).
///
/// These are Zeus spaces. They describe how this app converts a capture, an
/// accessibility frame, or a window into overlay points. They are not a claim
/// about another product's private coordinate system.
///
/// Origins, written so callers do not mix them:
///
/// - `imagePixel`: stored capture bitmap. Origin is the top-left pixel. Y grows downward.
///   Units are pixels of that bitmap, not points times backing scale.
/// - `normalized`: `u = x / contentWidth`, `v = y / contentHeight` inside the crop the
///   model actually sees (letterbox bars excluded). Origin is that crop's top-left. Y grows downward.
/// - `displayLogical`: one display, origin at its bottom-left, Y grows upward, points.
/// - `desktop`: AppKit global points. Origin is the main display's bottom-left. Y grows upward.
///   Displays left of or below the main display have negative origins. Quartz/accessibility
///   frames are not this space; they are `accessibility`.
/// - `windowLocal`: one window, origin at its bottom-left, Y grows upward, points.
/// - `overlay`: one display's overlay surface. Origin is that display's top-left. Y grows downward, points.
///   This is what a click-through panel draws.
/// - `scene`: orthographic 3D units. Y grows upward, Z toward the viewer is ignored by the
///   2D overlay. A scene point becomes overlay points only through `GuidanceSceneProjection`.
///   It does not convert to image pixels.
///
/// `accessibility` is Quartz global points: origin at the top-left of the main display, Y downward.
/// That is the space `AX` element frames use. It converts through the desktop, same as `ScreenCoordinateMapper`.
public enum GuidanceSpace: String, Sendable, Equatable, CaseIterable {
    case imagePixel
    case normalized
    case displayLogical
    case desktop
    case windowLocal
    case overlay
    case scene
    case accessibility
}

/// One connected display. `frame` is desktop points (bottom-left origin, Y upward).
public struct GuidanceDisplay: Equatable, Sendable {
    public var id: Int
    public var frame: CGRect
    /// Backing pixels per point. Recorded so a capture can refuse to assume `points * scale`.
    public var backingScale: Double
    /// Nil when the refresh rate was not measured. Geometry never reads this.
    public var refreshHz: Double?
    /// True when another attached display has the same desktop frame (mirroring).
    public var mirrored: Bool

    public init(id: Int, frame: CGRect, backingScale: Double, refreshHz: Double? = nil, mirrored: Bool = false) {
        self.id = id
        self.frame = frame
        self.backingScale = backingScale
        self.refreshHz = refreshHz
        self.mirrored = mirrored
    }
}

/// Display arrangement. `revision` changes when frames, scales, refresh, or mirroring change.
public struct GuidanceDisplayLayout: Equatable, Sendable {
    public var displays: [GuidanceDisplay]
    /// Changes when ids, frames, scales, refresh rates, or mirroring change.
    public var revision: UInt64 { Self.revision(of: displays) }

    /// False when two rows share an id. Conversions then fail instead of picking the first row.
    public var hasDistinctIDs: Bool {
        var seen = Set<Int>()
        return displays.allSatisfy { seen.insert($0.id).inserted }
    }

    public init(displays: [GuidanceDisplay]) {
        self.displays = displays
    }

    public static func revision(of displays: [GuidanceDisplay]) -> UInt64 {
        var hash: UInt64 = 0xcbf29ce484222325
        func mix(_ value: UInt64) {
            hash ^= value
            hash = hash &* 0x100000001b3
        }
        func mix(_ value: Double) { mix(value.bitPattern) }
        let ordered = displays.sorted { lhs, rhs in
            if lhs.id != rhs.id { return lhs.id < rhs.id }
            if lhs.frame.minX != rhs.frame.minX { return lhs.frame.minX < rhs.frame.minX }
            return lhs.frame.minY < rhs.frame.minY
        }
        mix(UInt64(ordered.count))
        for display in ordered {
            mix(UInt64(bitPattern: Int64(display.id)))
            mix(Double(display.frame.minX))
            mix(Double(display.frame.minY))
            mix(Double(display.frame.width))
            mix(Double(display.frame.height))
            mix(display.backingScale)
            mix(display.refreshHz ?? -1)
            mix(display.mirrored ? UInt64(1) : 0)
        }
        return hash
    }

    public func display(id: Int) -> GuidanceDisplay? {
        displays.first { $0.id == id }
    }
}

/// How a stored bitmap is rotated into display-upright pixels before it maps onto the desktop.
/// ScreenCaptureKit frames that are already upright use `.up`.
public enum GuidanceImageOrientation: String, Sendable, Equatable {
    case up
    case down
    case left
    case right
}

public enum GuidanceCaptureSourceKind: String, Sendable, Equatable {
    case display
    case window
    case region
    /// No bitmap. The rect came from accessibility or the control's own bounds.
    case boundsOnly
}

/// Metadata for one captured frame, or for a bounds-only sample when no image was taken.
///
/// Pixel mapping uses `fullPixelSize`, `crop`, `deliveredPixelSize`, and `contentRect`.
/// `backingScale` is recorded and is not the pixel map. A 1280-pixel-wide shot of a
/// 1920-point display stays 1280 pixels wide at both 1x and 2x.
public struct GuidanceCaptureRecord: Equatable, Sendable {
    public var revision: UInt64
    public var timestamp: TimeInterval
    public var sourceKind: GuidanceCaptureSourceKind
    public var sourceID: String
    public var displayID: Int
    public var windowID: Int?
    /// Desktop points covered by the full upright image (or by the bounds sample).
    public var sourceBounds: CGRect
    /// Upright pixels of the full source image. Zero when `imageBacked` is false.
    public var fullPixelSize: CGSize
    /// Upright pixels kept from `fullPixelSize`. Zero when there is no image.
    public var crop: CGRect
    /// Stored bitmap size, before orientation. Equals the upright size when orientation is `.up` or `.down`.
    public var deliveredPixelSize: CGSize
    /// Where the resized crop sits inside the oriented delivered image. Letterbox bars are outside this rect.
    public var contentRect: CGRect
    public var orientation: GuidanceImageOrientation
    /// A name such as "sRGB", or "unspecified". This contract does not convert colors.
    public var colorSpace: String
    public var layoutRevision: UInt64
    public var backingScale: Double
    /// The overlay should be left out of the capture when the API allows it.
    public var excludesOverlay: Bool
    public var imageBacked: Bool

    public var orientedDeliveredSize: CGSize {
        switch orientation {
        case .up, .down: return deliveredPixelSize
        case .left, .right: return CGSize(width: deliveredPixelSize.height, height: deliveredPixelSize.width)
        }
    }

    public static func image(
        revision: UInt64,
        timestamp: TimeInterval,
        sourceKind: GuidanceCaptureSourceKind,
        sourceID: String,
        displayID: Int,
        windowID: Int? = nil,
        sourceBounds: CGRect,
        fullPixelSize: CGSize,
        crop: CGRect,
        deliveredPixelSize: CGSize,
        contentRect: CGRect,
        orientation: GuidanceImageOrientation = .up,
        colorSpace: String = "sRGB",
        layoutRevision: UInt64,
        backingScale: Double,
        excludesOverlay: Bool = true
    ) -> GuidanceCaptureRecord? {
        let record = GuidanceCaptureRecord(
            revision: revision, timestamp: timestamp, sourceKind: sourceKind, sourceID: sourceID,
            displayID: displayID, windowID: windowID, sourceBounds: sourceBounds,
            fullPixelSize: fullPixelSize, crop: crop, deliveredPixelSize: deliveredPixelSize,
            contentRect: contentRect, orientation: orientation, colorSpace: colorSpace,
            layoutRevision: layoutRevision, backingScale: backingScale,
            excludesOverlay: excludesOverlay, imageBacked: true)
        guard record.imageIsValid else { return nil }
        return record
    }

    public static func boundsOnly(
        revision: UInt64,
        timestamp: TimeInterval,
        sourceID: String,
        displayID: Int,
        windowID: Int? = nil,
        sourceBounds: CGRect,
        layoutRevision: UInt64,
        backingScale: Double,
        excludesOverlay: Bool = true
    ) -> GuidanceCaptureRecord? {
        guard GuidanceGeometry.rect(sourceBounds), backingScale.isFinite, backingScale > 0 else { return nil }
        return GuidanceCaptureRecord(
            revision: revision, timestamp: timestamp, sourceKind: .boundsOnly, sourceID: sourceID,
            displayID: displayID, windowID: windowID, sourceBounds: sourceBounds,
            fullPixelSize: .zero, crop: .zero, deliveredPixelSize: .zero, contentRect: .zero,
            orientation: .up, colorSpace: "unspecified", layoutRevision: layoutRevision,
            backingScale: backingScale, excludesOverlay: excludesOverlay, imageBacked: false)
    }

    private var imageIsValid: Bool {
        guard imageBacked, GuidanceGeometry.rect(sourceBounds) else { return false }
        guard GuidanceGeometry.size(fullPixelSize), GuidanceGeometry.size(deliveredPixelSize) else { return false }
        guard backingScale.isFinite, backingScale > 0, timestamp.isFinite, !sourceID.isEmpty else { return false }
        guard sourceKind != .boundsOnly else { return false }
        let upright = orientedDeliveredSize
        guard GuidanceGeometry.size(upright) else { return false }
        guard crop.width > 0, crop.height > 0, contentRect.width > 0, contentRect.height > 0 else { return false }
        guard crop.minX >= 0, crop.minY >= 0 else { return false }
        guard crop.maxX <= fullPixelSize.width + 0.001, crop.maxY <= fullPixelSize.height + 0.001 else { return false }
        guard contentRect.minX >= -0.001, contentRect.minY >= -0.001 else { return false }
        guard contentRect.maxX <= upright.width + 0.001, contentRect.maxY <= upright.height + 0.001 else { return false }
        return true
    }
}

/// Orthographic map from scene units onto one display's overlay. Y is flipped.
/// Z is accepted by callers and does not move the 2D point.
public struct GuidanceSceneProjection: Equatable, Sendable {
    public var overlayOrigin: CGPoint
    public var pointsPerUnit: Double

    public init?(overlayOrigin: CGPoint, pointsPerUnit: Double) {
        guard overlayOrigin.x.isFinite, overlayOrigin.y.isFinite, pointsPerUnit.isFinite, pointsPerUnit > 0 else { return nil }
        self.overlayOrigin = overlayOrigin
        self.pointsPerUnit = pointsPerUnit
    }

    public func overlayPoint(x: Double, y: Double) -> CGPoint? {
        guard x.isFinite, y.isFinite else { return nil }
        return CGPoint(x: overlayOrigin.x + x * pointsPerUnit, y: overlayOrigin.y - y * pointsPerUnit)
    }
}

/// A point that names its space. Conversions fail instead of treating a pixel as a point.
public struct GuidancePoint: Equatable, Sendable {
    public var space: GuidanceSpace
    public var x: Double
    public var y: Double
    public var z: Double

    public init(_ space: GuidanceSpace, x: Double, y: Double, z: Double = 0) {
        self.space = space
        self.x = x
        self.y = y
        self.z = z
    }

    public var cgPoint: CGPoint { CGPoint(x: x, y: y) }
    public var isFinite: Bool { x.isFinite && y.isFinite && z.isFinite }
}

/// What a conversion is allowed to see. A missing window, capture, or projection returns nil.
public struct GuidanceMapContext: Equatable, Sendable {
    public var displayID: Int?
    public var windowFrame: CGRect?
    public var windowDisplayID: Int?
    public var capture: GuidanceCaptureRecord?
    public var scene: GuidanceSceneProjection?

    public init(displayID: Int? = nil, windowFrame: CGRect? = nil, windowDisplayID: Int? = nil,
                capture: GuidanceCaptureRecord? = nil, scene: GuidanceSceneProjection? = nil) {
        self.displayID = displayID
        self.windowFrame = windowFrame
        self.windowDisplayID = windowDisplayID
        self.capture = capture
        self.scene = scene
    }
}

/// One piece of a mark after it has been split on display edges.
/// Each slice uses that display's frame. A 2x display does not scale a sibling 1x slice.
public struct GuidanceDisplaySlice: Equatable, Sendable {
    public var displayID: Int
    public var desktopRect: CGRect
    public var overlayRect: CGRect
    public var backingScale: Double
    public var mirrored: Bool
    /// Width of this slice in backing pixels. This is not a capture-image width.
    public var physicalPixelWidth: Double
    public var physicalPixelHeight: Double
}

/// Desktop points to one display's overlay points.
/// `x' = ax * x + tx`, `y' = ay * y + ty`. For AppKit this is `ax = 1`, `ay = -1`,
/// `tx = -frame.minX`, `ty = frame.maxY`. The capture record keeps this transform
/// so a later frame can be checked against the display it was measured on.
public struct GuidanceOverlayTransform: Equatable, Sendable {
    public var displayID: Int
    public var ax: Double
    public var ay: Double
    public var tx: Double
    public var ty: Double

    public init(displayID: Int, ax: Double, ay: Double, tx: Double, ty: Double) {
        self.displayID = displayID
        self.ax = ax
        self.ay = ay
        self.tx = tx
        self.ty = ty
    }

    public static func overlay(of display: GuidanceDisplay) -> GuidanceOverlayTransform {
        GuidanceOverlayTransform(displayID: display.id, ax: 1, ay: -1, tx: -display.frame.minX, ty: display.frame.maxY)
    }

    public func overlayPoint(fromDesktop point: CGPoint) -> CGPoint? {
        guard point.x.isFinite, point.y.isFinite, ax.isFinite, ay.isFinite, tx.isFinite, ty.isFinite else { return nil }
        return CGPoint(x: ax * point.x + tx, y: ay * point.y + ty)
    }
}

/// Cursor location at one instant. It is a hint. `isProof` is always false.
public struct GuidanceCursorHint: Equatable, Sendable {
    public var desktopPoint: CGPoint
    public var isProof: Bool { false }

    public init(desktopPoint: CGPoint) {
        self.desktopPoint = desktopPoint
    }
}

public enum GuidanceCoordinates {
    public static func convert(_ point: GuidancePoint, to destination: GuidanceSpace,
                               layout: GuidanceDisplayLayout, context: GuidanceMapContext) -> GuidancePoint? {
        guard point.isFinite, layout.hasDistinctIDs else { return nil }
        // Scene units and image pixels meet only at the desktop, and only when the caller
        // asked for a desktop-family space. A scene point is not an image pixel.
        if point.space == .scene, destination == .imagePixel || destination == .normalized { return nil }
        if destination == .scene, point.space == .imagePixel || point.space == .normalized { return nil }
        if point.space == destination, destination != .scene, destination != .imagePixel, destination != .normalized {
            return point
        }
        guard let desktop = toDesktop(point, layout: layout, context: context) else { return nil }
        if destination == .desktop {
            return GuidancePoint(.desktop, x: desktop.x, y: desktop.y, z: 0)
        }
        guard let converted = fromDesktop(desktop, to: destination, layout: layout, context: context) else { return nil }
        return converted
    }

    public static func convert(rect: CGRect, from source: GuidanceSpace, to destination: GuidanceSpace,
                               layout: GuidanceDisplayLayout, context: GuidanceMapContext) -> CGRect? {
        guard layout.hasDistinctIDs, GuidanceGeometry.rect(rect) else { return nil }
        guard source != .scene, destination != .scene else { return nil }
        let origin = GuidancePoint(source, x: rect.minX, y: rect.minY)
        let far = GuidancePoint(source, x: rect.maxX, y: rect.maxY)
        guard let start = convert(origin, to: destination, layout: layout, context: context),
              let end = convert(far, to: destination, layout: layout, context: context) else { return nil }
        return CGRect(x: min(start.x, end.x), y: min(start.y, end.y),
                      width: abs(end.x - start.x), height: abs(end.y - start.y))
    }

    /// Splits a desktop rect across displays. A mark that crosses a boundary becomes one slice per display.
    /// Mirrored displays that share a frame each receive a slice. An unknown display contributes nothing.
    /// The overlay transform for one display. Nil when that display is not in the layout.
    public static func overlayTransform(displayID: Int, layout: GuidanceDisplayLayout) -> GuidanceOverlayTransform? {
        layout.display(id: displayID).map(GuidanceOverlayTransform.overlay(of:))
    }

    public static func clip(desktopRect: CGRect, layout: GuidanceDisplayLayout) -> [GuidanceDisplaySlice] {
        guard layout.hasDistinctIDs, GuidanceGeometry.rect(desktopRect) else { return [] }
        let mapper = mapper(layout)
        return layout.displays.sorted { $0.id < $1.id }.compactMap { display in
            guard display.backingScale > 0, display.frame.width > 0, display.frame.height > 0 else { return nil }
            let hit = desktopRect.intersection(display.frame)
            guard !hit.isNull, !hit.isEmpty, hit.width > 0, hit.height > 0 else { return nil }
            guard let overlay = mapper.convert(hit, from: .screen, to: .overlay, context: MapContext(displayID: display.id)) else { return nil }
            return GuidanceDisplaySlice(
                displayID: display.id, desktopRect: hit, overlayRect: overlay,
                backingScale: display.backingScale, mirrored: display.mirrored,
                physicalPixelWidth: hit.width * display.backingScale,
                physicalPixelHeight: hit.height * display.backingScale)
        }
    }

    /// Raw stored pixel to display-upright pixel. `.up` is the identity.
    public static func orient(raw: CGPoint, rawSize: CGSize, orientation: GuidanceImageOrientation) -> CGPoint? {
        guard raw.x.isFinite, raw.y.isFinite, GuidanceGeometry.size(rawSize) else { return nil }
        switch orientation {
        case .up:
            return raw
        case .down:
            return CGPoint(x: rawSize.width - raw.x, y: rawSize.height - raw.y)
        case .right:
            return CGPoint(x: rawSize.height - raw.y, y: raw.x)
        case .left:
            return CGPoint(x: raw.y, y: rawSize.width - raw.x)
        }
    }

    /// Inverse of `orient`. A 180° turn is its own inverse.
    public static func rawPoint(fromOriented oriented: CGPoint, rawSize: CGSize, orientation: GuidanceImageOrientation) -> CGPoint? {
        guard oriented.x.isFinite, oriented.y.isFinite, GuidanceGeometry.size(rawSize) else { return nil }
        switch orientation {
        case .up:
            return oriented
        case .down:
            return CGPoint(x: rawSize.width - oriented.x, y: rawSize.height - oriented.y)
        case .right:
            return CGPoint(x: oriented.y, y: rawSize.height - oriented.x)
        case .left:
            return CGPoint(x: rawSize.width - oriented.y, y: oriented.x)
        }
    }

    // MARK: - Axes

    private static func toDesktop(_ point: GuidancePoint, layout: GuidanceDisplayLayout, context: GuidanceMapContext) -> CGPoint? {
        switch point.space {
        case .desktop:
            return point.cgPoint
        case .scene:
            guard let overlay = context.scene?.overlayPoint(x: point.x, y: point.y) else { return nil }
            let displayID = context.displayID
            return mapper(layout).convert(overlay, from: .overlay, to: .screen, context: MapContext(displayID: displayID))
        case .imagePixel, .normalized:
            return desktop(fromImage: point, context: context)
        case .displayLogical, .windowLocal, .overlay, .accessibility:
            if point.space == .accessibility, quartzOrigin(in: layout) == nil { return nil }
            let mapped = GuidancePoint(point.space, x: point.x, y: point.y)
            return mapper(layout).convert(mapped.cgPoint, from: mapperSpace(point.space), to: .screen, context: mapperContext(context, screen: nil))
        }
    }

    private static func fromDesktop(_ desktop: CGPoint, to destination: GuidanceSpace,
                                    layout: GuidanceDisplayLayout, context: GuidanceMapContext) -> GuidancePoint? {
        switch destination {
        case .desktop:
            return GuidancePoint(.desktop, x: desktop.x, y: desktop.y)
        case .scene:
            return nil
        case .imagePixel, .normalized:
            return imagePoint(fromDesktop: desktop, destination: destination, context: context)
        case .displayLogical, .windowLocal, .overlay, .accessibility:
            if destination == .accessibility, quartzOrigin(in: layout) == nil { return nil }
            guard let point = mapper(layout).convert(desktop, from: .screen, to: mapperSpace(destination), context: mapperContext(context, screen: desktop)) else { return nil }
            return GuidancePoint(destination, x: point.x, y: point.y)
        }
    }

    /// The display whose desktop origin is the Quartz origin. Accessibility frames are not
    /// measured from some other display when this one is missing.
    private static func quartzOrigin(in layout: GuidanceDisplayLayout) -> GuidanceDisplay? {
        layout.displays.first { display in
            display.frame.minX == 0 && display.frame.minY == 0 && GuidanceGeometry.rect(display.frame)
        }
    }

    private static func desktop(fromImage point: GuidancePoint, context: GuidanceMapContext) -> CGPoint? {
        guard let capture = context.capture, capture.imageBacked else { return nil }
        let oriented: CGPoint
        switch point.space {
        case .imagePixel:
            guard let upright = orient(raw: point.cgPoint, rawSize: capture.deliveredPixelSize, orientation: capture.orientation) else { return nil }
            oriented = upright
        case .normalized:
            let content = capture.contentRect
            guard content.width > 0, content.height > 0 else { return nil }
            guard point.x >= 0, point.y >= 0, point.x <= 1, point.y <= 1 else { return nil }
            oriented = CGPoint(x: content.minX + point.x * content.width, y: content.minY + point.y * content.height)
        default:
            return nil
        }
        return desktop(fromOriented: oriented, capture: capture)
    }

    private static func desktop(fromOriented pixel: CGPoint, capture: GuidanceCaptureRecord) -> CGPoint? {
        let content = capture.contentRect
        guard pixel.x >= content.minX - 0.001, pixel.y >= content.minY - 0.001,
              pixel.x <= content.maxX + 0.001, pixel.y <= content.maxY + 0.001 else { return nil }
        guard content.width > 0, content.height > 0, capture.crop.width > 0, capture.crop.height > 0 else { return nil }
        guard capture.fullPixelSize.width > 0, capture.fullPixelSize.height > 0 else { return nil }
        guard capture.sourceBounds.width > 0, capture.sourceBounds.height > 0 else { return nil }
        let nx = (pixel.x - content.minX) / content.width
        let ny = (pixel.y - content.minY) / content.height
        let fullX = capture.crop.minX + nx * capture.crop.width
        let fullY = capture.crop.minY + ny * capture.crop.height
        let fx = fullX / capture.fullPixelSize.width
        let fy = fullY / capture.fullPixelSize.height
        return CGPoint(x: capture.sourceBounds.minX + fx * capture.sourceBounds.width,
                       y: capture.sourceBounds.maxY - fy * capture.sourceBounds.height)
    }

    private static func imagePoint(fromDesktop desktop: CGPoint, destination: GuidanceSpace, context: GuidanceMapContext) -> GuidancePoint? {
        guard let capture = context.capture, capture.imageBacked else { return nil }
        guard capture.sourceBounds.width > 0, capture.sourceBounds.height > 0 else { return nil }
        guard capture.fullPixelSize.width > 0, capture.fullPixelSize.height > 0 else { return nil }
        guard capture.crop.width > 0, capture.crop.height > 0, capture.contentRect.width > 0, capture.contentRect.height > 0 else { return nil }
        let fx = (desktop.x - capture.sourceBounds.minX) / capture.sourceBounds.width
        let fy = (capture.sourceBounds.maxY - desktop.y) / capture.sourceBounds.height
        guard fx.isFinite, fy.isFinite else { return nil }
        let fullX = fx * capture.fullPixelSize.width
        let fullY = fy * capture.fullPixelSize.height
        let nx = (fullX - capture.crop.minX) / capture.crop.width
        let ny = (fullY - capture.crop.minY) / capture.crop.height
        guard nx >= -0.001, ny >= -0.001, nx <= 1.001, ny <= 1.001 else { return nil }
        let oriented = CGPoint(x: capture.contentRect.minX + nx * capture.contentRect.width,
                               y: capture.contentRect.minY + ny * capture.contentRect.height)
        switch destination {
        case .normalized:
            guard nx >= 0, ny >= 0, nx <= 1, ny <= 1 else { return nil }
            return GuidancePoint(.normalized, x: nx, y: ny)
        case .imagePixel:
            guard let raw = rawPoint(fromOriented: oriented, rawSize: capture.deliveredPixelSize, orientation: capture.orientation) else { return nil }
            return GuidancePoint(.imagePixel, x: raw.x, y: raw.y)
        default:
            return nil
        }
    }

    private static func mapper(_ layout: GuidanceDisplayLayout) -> ScreenCoordinateMapper {
        let displays = layout.displays.map { DisplayMap(id: $0.id, frame: $0.frame, scale: $0.backingScale > 0 ? $0.backingScale : 1) }
        return ScreenCoordinateMapper(displays: displays)
    }

    private static func mapperSpace(_ space: GuidanceSpace) -> CoordinateSpace {
        switch space {
        case .displayLogical: return .display
        case .desktop: return .screen
        case .windowLocal: return .window
        case .overlay: return .overlay
        case .accessibility: return .ax
        case .imagePixel, .normalized, .scene: return .screen
        }
    }

    private static func mapperContext(_ context: GuidanceMapContext, screen: CGPoint?) -> MapContext {
        var window: WindowMap?
        if let frame = context.windowFrame, let displayID = context.windowDisplayID {
            window = WindowMap(frame: frame, displayID: displayID)
        }
        let displayID = context.displayID ?? (screen == nil ? context.windowDisplayID : nil)
        return MapContext(displayID: displayID, window: window, capture: nil)
    }
}

public enum GuidanceGeometry {
    public static func rect(_ rect: CGRect) -> Bool {
        rect.origin.x.isFinite && rect.origin.y.isFinite && rect.width.isFinite && rect.height.isFinite
            && rect.width > 0 && rect.height > 0
            && abs(rect.minX) < 100_000 && abs(rect.minY) < 100_000
            && rect.width < 100_000 && rect.height < 100_000
    }

    public static func size(_ size: CGSize) -> Bool {
        size.width.isFinite && size.height.isFinite && size.width >= 1 && size.height >= 1
            && size.width <= 131_072 && size.height <= 131_072
    }

    /// Positive-area overlap. A shared edge does not cover the other rectangle.
    /// `CGRect.intersects` treats that edge as a hit on some Foundation builds and not on others.
    public static func overlaps(_ a: CGRect, _ b: CGRect) -> Bool {
        guard a.width > 0, a.height > 0, b.width > 0, b.height > 0 else { return false }
        let left = max(a.minX, b.minX)
        let right = min(a.maxX, b.maxX)
        let lower = max(a.minY, b.minY)
        let upper = min(a.maxY, b.maxY)
        return right - left > 0 && upper - lower > 0
    }
}
