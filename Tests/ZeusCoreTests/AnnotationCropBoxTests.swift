import CoreGraphics
import Foundation
import Testing
@testable import ZeusCore

@Suite("Annotation crop box")
struct AnnotationCropBoxTests {
    private func clip(
        _ x: Double, _ y: Double, _ width: Double, _ height: Double,
        imageWidth: Int = 100, imageHeight: Int = 100
    ) -> AnnotationCropBox.Rect? {
        AnnotationCropBox.clip(
            x: x, y: y, width: width, height: height,
            imageWidth: imageWidth, imageHeight: imageHeight
        )
    }

    @Test func insideMarkIsUnchanged() {
        #expect(clip(10, 20, 30, 40, imageWidth: 200, imageHeight: 100) == AnnotationCropBox.Rect(x: 10, y: 20, width: 30, height: 40))
    }

    @Test func negativeOriginClipsToTheImage() {
        #expect(clip(-2, -3, 5, 4, imageWidth: 10, imageHeight: 10) == AnnotationCropBox.Rect(x: 0, y: 0, width: 3, height: 1))
    }

    @Test func farEdgesClipToTheImage() {
        #expect(clip(1.5, 2.25, 10.5, 4, imageWidth: 8, imageHeight: 100) == AnnotationCropBox.Rect(x: 1.5, y: 2.25, width: 6.5, height: 4))
        #expect(clip(-10, -10, 1000, 1000, imageWidth: 8, imageHeight: 6) == AnnotationCropBox.Rect(x: 0, y: 0, width: 8, height: 6))
    }

    @Test func widthUnderOneIsRefused() {
        #expect(clip(0, 0, 0.999, 20) == nil)
        #expect(!AnnotationCropBox.acceptsMark(width: 0.999, height: 20))
    }

    @Test func heightUnderOneIsRefused() {
        #expect(clip(0, 0, 20, 0) == nil)
        #expect(!AnnotationCropBox.acceptsMark(width: 20, height: 0))
    }

    @Test func negativeStoredSizeStillClips() {
        #expect(AnnotationCropBox.acceptsMark(width: -8, height: -3))
        #expect(clip(10, 4, -8, -3) == AnnotationCropBox.Rect(x: 2, y: 1, width: 8, height: 3))
    }

    @Test func aGapIsRefused() {
        #expect(clip(100, 0, 10, 10, imageWidth: 50, imageHeight: 50) == nil)
        #expect(clip(0, 40, 10, 10, imageWidth: 50, imageHeight: 20) == nil)
    }

    @Test func aSharedEdgeIsRefused() {
        #expect(clip(10, 0, 5, 5, imageWidth: 10, imageHeight: 10) == nil)
        #expect(clip(0, 10, 5, 5, imageWidth: 10, imageHeight: 10) == nil)
    }

    @Test func onePixelIsKept() {
        #expect(clip(0, 0, 1, 1, imageWidth: 10, imageHeight: 10) == AnnotationCropBox.Rect(x: 0, y: 0, width: 1, height: 1))
        #expect(clip(9, 8, 1, 1, imageWidth: 10, imageHeight: 9) == AnnotationCropBox.Rect(x: 9, y: 8, width: 1, height: 1))
    }

    @Test func aSliverUnderOnePixelIsRefused() {
        #expect(clip(9.2, 0, 5, 2, imageWidth: 10, imageHeight: 10) == nil)
        #expect(clip(0, 9.2, 4, 5, imageWidth: 10, imageHeight: 10) == nil)
    }

    @Test func anEmptyImageIsRefused() {
        #expect(clip(0, 0, 10, 10, imageWidth: 0, imageHeight: 10) == nil)
        #expect(clip(0, 0, 10, 10, imageWidth: 10, imageHeight: 0) == nil)
    }

    @Test func markedLabelAddsTheCropSuffix() {
        #expect(AnnotationCropBox.markedLabel("screen 1") == "screen 1 (marked crop)")
        #expect(AnnotationCropBox.markedLabel("") == " (marked crop)")
        #expect(AnnotationCropBox.croppedShotLabel(pixelWidth: 400, pixelHeight: 300) == "screen 1 of 1 (marked crop, image dimensions: 400x300 pixels)")
    }

    @Test func jpegQualityStaysAtTheCurrentCompression() {
        #expect(AnnotationCropBox.jpegQuality == 0.85)
    }

    @Test func acceptsMarkUsesTheAbsoluteSize() {
        #expect(AnnotationCropBox.acceptsMark(width: 1, height: 1))
        #expect(AnnotationCropBox.acceptsMark(width: -1, height: 4))
        #expect(!AnnotationCropBox.acceptsMark(width: 0.5, height: 4))
        #expect(!AnnotationCropBox.acceptsMark(width: 4, height: -0.5))
    }

    @Test func bothAxesMustClearOnePixel() {
        #expect(clip(0, 0, 4, 0.2) == nil)
        #expect(clip(0, 0, 0.2, 4) == nil)
        #expect(clip(0, 0, -0.2, -4) == nil)
    }

    @Test func croppedDisplayFrameMapsCropPixelsBackToGlobalAppKitCoordinates() throws {
        // Negative-X secondary monitor (1920x1080 points), full screenshot captured at 1920x1080 pixels.
        let fullFrame = CGRect(x: -1920, y: 100, width: 1920, height: 1080)
        // Top-left pixel crop starting at (480, 270) of size 960x540 (exact center quarter of the display).
        let cropRect = AnnotationCropBox.Rect(x: 480, y: 270, width: 960, height: 540)
        let croppedFrame = AnnotationCropBox.croppedDisplayFrame(
            clip: cropRect,
            displayFrame: fullFrame,
            imageWidth: 1920,
            imageHeight: 1080
        )
        #expect(croppedFrame == CGRect(x: -1440, y: 370, width: 960, height: 540))

        // Center pixel of the crop (480, 270) maps to the exact center of the secondary monitor (-960, 640).
        let croppedShot = ScreenShot(
            jpegData: Data([1]),
            label: AnnotationCropBox.croppedShotLabel(pixelWidth: 960, pixelHeight: 540),
            pixelWidth: 960,
            pixelHeight: 540,
            displayFrame: croppedFrame
        )
        let mapped = try #require(PresentPointMapping.screenPoint(x: 480, y: 270, screen: 1, in: [croppedShot]))
        #expect(abs(mapped.x - (-960)) < 0.01)
        #expect(abs(mapped.y - 640) < 0.01)

        // TalkDrawScene.geometry with the host display frame must produce the exact same global AppKit point.
        let drawGeo = try TalkDrawScene.geometry(
            shot: croppedShot,
            displayID: 2,
            backingScale: 2,
            captureID: UUID(),
            displayFrame: fullFrame
        )
        let drawPoint = try #require(drawGeo.globalPoint(fromImage: ExplanationVector3(x: 480, y: 270), current: drawGeo.display))
        #expect(abs(drawPoint.x - (-960)) < 0.01)
        #expect(abs(drawPoint.y - 640) < 0.01)
    }

    @Test func screenCaptureSizingCapsRetinaAt1920WithoutUpscalingSmallDisplays() throws {
        let retina5K = try #require(ScreenCaptureSizing.pixelSize(displayWidth: 2560, displayHeight: 1440, backingScale: 2))
        #expect(retina5K.width == 1920)
        #expect(retina5K.height == 1080)

        let small1X = try #require(ScreenCaptureSizing.pixelSize(displayWidth: 1280, displayHeight: 720, backingScale: 1))
        #expect(small1X.width == 1280)
        #expect(small1X.height == 720)

        #expect(ScreenCaptureSizing.pixelSize(displayWidth: 0, displayHeight: 0, backingScale: 2) == nil)

        // Menu-bar top edge and far-right edge stay inclusively inside the display frame.
        let frame = CGRect(x: 0, y: 0, width: 1440, height: 900)
        #expect(ScreenCaptureSizing.containsCursor(CGPoint(x: 720, y: 900), in: frame))
        #expect(ScreenCaptureSizing.containsCursor(CGPoint(x: 1440, y: 0), in: frame))
        #expect(!ScreenCaptureSizing.containsCursor(CGPoint(x: 1441, y: 500), in: frame))

        // ScreenCaptureKit -3801 denial detection.
        #expect(ScreenCaptureSizing.isPermissionDenied(domain: "com.apple.ScreenCaptureKit.SCStreamErrorDomain", code: -3801))
        #expect(!ScreenCaptureSizing.isPermissionDenied(domain: "com.apple.ScreenCaptureKit.SCStreamErrorDomain", code: -3808))
        #expect(!ScreenCaptureSizing.isPermissionDenied(domain: "NSCocoaErrorDomain", code: -3801))
    }
}
