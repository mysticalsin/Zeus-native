#if canImport(CoreGraphics)
import CoreGraphics
#else
import Foundation
#endif

/// Overlap, mark size, label, and JPEG quality for a marked crop.
/// `AnnotationCrop` keeps ImageIO. This type takes the stored origin and size.
/// Linux Foundation provides the rectangle type, so the overlap is the same intersection the parent used.
public enum AnnotationCropBox {
    public struct Rect: Equatable, Sendable {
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

    /// The compression `AnnotationCrop` already passes to ImageIO.
    public static let jpegQuality = 0.85

    /// True when both stored sides are at least one pixel, using the absolute size.
    /// A negative stored size is the same mark flipped around its origin.
    public static func acceptsMark(width: Double, height: Double) -> Bool {
        let mark = CGRect(x: 0, y: 0, width: width, height: height)
        return mark.width >= 1 && mark.height >= 1
    }

    /// The pixel rectangle to crop, or nil when the mark is under one pixel or the overlap is.
    /// `width` and `height` are the stored size. Intersection standardizes a negative size,
    /// then keeps only an overlap of at least one pixel inside the image.
    public static func clip(
        x: Double, y: Double, width: Double, height: Double, imageWidth: Int, imageHeight: Int
    ) -> Rect? {
        let mark = CGRect(x: x, y: y, width: width, height: height)
        guard mark.width >= 1, mark.height >= 1 else { return nil }
        let bounds = CGRect(x: 0, y: 0, width: imageWidth, height: imageHeight)
        let hit = mark.intersection(bounds)
        guard !hit.isNull, hit.width >= 1, hit.height >= 1 else { return nil }
        return Rect(x: Double(hit.origin.x), y: Double(hit.origin.y), width: Double(hit.width), height: Double(hit.height))
    }

    public static func markedLabel(_ label: String) -> String {
        label + " (marked crop)"
    }

    /// AppKit global display sub-rectangle (bottom-left origin) covered by a top-left pixel crop
    /// inside a display image of `imageWidth` x `imageHeight`. Keeps `[POINT]`/`[HIGHLIGHT]`/`[DRAW]`
    /// aligned to the exact marked pixels on any monitor.
    public static func croppedDisplayFrame(
        clip: Rect,
        displayFrame: CGRect,
        imageWidth: Int,
        imageHeight: Int
    ) -> CGRect {
        guard imageWidth > 0, imageHeight > 0, displayFrame.width > 0, displayFrame.height > 0 else {
            return displayFrame
        }
        let scaleX = Double(displayFrame.width) / Double(imageWidth)
        let scaleY = Double(displayFrame.height) / Double(imageHeight)
        let minX = Double(displayFrame.minX) + clip.x * scaleX
        let width = clip.width * scaleX
        let height = clip.height * scaleY
        let minY = Double(displayFrame.maxY) - (clip.y + clip.height) * scaleY
        return CGRect(x: minX, y: minY, width: width, height: height)
    }

    /// Label for a standalone cropped screenshot sent as screen 1 of 1, matching its actual pixel grid.
    public static func croppedShotLabel(pixelWidth: Int, pixelHeight: Int) -> String {
        "screen 1 of 1 (marked crop, image dimensions: \(pixelWidth)x\(pixelHeight) pixels)"
    }
}

/// Pure sizing, cursor-hit, and error classification helpers for screen capture.
public enum ScreenCaptureSizing {
    /// Crisp long-side target for Retina and ultrawide displays while keeping image tokens bounded.
    public static let defaultMaxLongSide = 1920

    /// Target capture pixel dimensions for a display. Never upscales past native backing pixels and
    /// rejects zero/negative frames so ScreenCaptureKit never receives invalid dimensions.
    public static func pixelSize(
        displayWidth: Double,
        displayHeight: Double,
        backingScale: Double,
        maxLongSide: Int = defaultMaxLongSide
    ) -> (width: Int, height: Int)? {
        guard displayWidth.isFinite, displayHeight.isFinite, displayWidth > 0, displayHeight > 0 else {
            return nil
        }
        let safeScale = backingScale.isFinite && backingScale > 0 ? backingScale : 1
        let nativeWidth = displayWidth * safeScale
        let nativeHeight = displayHeight * safeScale
        let longest = max(nativeWidth, nativeHeight)
        guard longest > 0 else { return nil }
        let limit = max(1, Double(maxLongSide))
        let ratio = min(1.0, limit / longest)
        let width = max(1, Int((nativeWidth * ratio).rounded()))
        let height = max(1, Int((nativeHeight * ratio).rounded()))
        return (width, height)
    }

    /// Inclusive display hit-test so a cursor resting on the top menu bar, notch edge, or far edge
    /// still resolves to that display.
    public static func containsCursor(_ point: CGPoint, in frame: CGRect) -> Bool {
        guard point.x.isFinite, point.y.isFinite, frame.width > 0, frame.height > 0 else { return false }
        return point.x >= frame.minX && point.x <= frame.maxX
            && point.y >= frame.minY && point.y <= frame.maxY
    }

    /// True when a ScreenCaptureKit NSError reports that Screen Recording was declined (`SCStreamError.userDeclined`, -3801),
    /// which macOS 15+ can throw even when `CGPreflightScreenCaptureAccess()` returned a stale `true`.
    public static func isPermissionDenied(domain: String, code: Int) -> Bool {
        code == -3801 && domain.contains("SCStreamError")
    }
}
