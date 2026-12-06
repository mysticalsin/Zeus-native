import CoreGraphics
import Testing
@testable import ZeusCore

@Suite struct GuidanceCoordinateContractTests {
    private let main = GuidanceDisplay(id: 1, frame: CGRect(x: 0, y: 0, width: 1920, height: 1080), backingScale: 1, refreshHz: 60)
    private let left = GuidanceDisplay(id: 2, frame: CGRect(x: -1920, y: 0, width: 1920, height: 1080), backingScale: 2, refreshHz: 120)
    private let below = GuidanceDisplay(id: 3, frame: CGRect(x: 0, y: -1080, width: 1920, height: 1080), backingScale: 1)
    private let above = GuidanceDisplay(id: 5, frame: CGRect(x: 0, y: 1080, width: 1920, height: 1080), backingScale: 1, refreshHz: 60)
    private let right = GuidanceDisplay(id: 4, frame: CGRect(x: 1920, y: 0, width: 1920, height: 1080), backingScale: 1)

    private var desk: GuidanceDisplayLayout { GuidanceDisplayLayout(displays: [main, left, below, right, above]) }

    @Test func layoutRevisionIgnoresOrderAndTracksScaleRefreshAndMirroring() {
        let reversed = GuidanceDisplayLayout(displays: [above, right, below, left, main])
        #expect(reversed.revision == desk.revision)
        var scaled = main
        scaled.backingScale = 2
        #expect(GuidanceDisplayLayout(displays: [scaled]).revision != GuidanceDisplayLayout(displays: [main]).revision)
        var refreshed = main
        refreshed.refreshHz = 144
        #expect(GuidanceDisplayLayout(displays: [refreshed]).revision != GuidanceDisplayLayout(displays: [main]).revision)
        let mirror = GuidanceDisplay(id: 9, frame: main.frame, backingScale: 1, mirrored: true)
        let plain = GuidanceDisplay(id: 9, frame: main.frame, backingScale: 1, mirrored: false)
        #expect(GuidanceDisplayLayout(displays: [mirror]).revision != GuidanceDisplayLayout(displays: [plain]).revision)
    }

    @Test func deliveredPixelsDoNotUseBackingScale() throws {
        let capture = try fullShot(display: left, delivered: CGSize(width: 1280, height: 720))
        var retina = capture
        retina.backingScale = 2
        var panel = capture
        panel.backingScale = 1
        let pixel = GuidancePoint(.imagePixel, x: 128, y: 72)
        let context = GuidanceMapContext(displayID: 2, capture: capture)
        let fromRetina = GuidanceCoordinates.convert(pixel, to: .overlay, layout: desk, context: GuidanceMapContext(displayID: 2, capture: retina))
        let fromPanel = GuidanceCoordinates.convert(pixel, to: .overlay, layout: desk, context: GuidanceMapContext(displayID: 2, capture: panel))
        expect(fromRetina, 192, 108)
        expect(fromPanel, 192, 108)
        let desktop = GuidanceCoordinates.convert(pixel, to: .desktop, layout: desk, context: context)
        expect(desktop, -1728, 972)
        let mapper = ScreenCoordinateMapper(displays: [DisplayMap(id: 2, frame: left.frame, scale: 2)])
        let mapped = mapper.convert(CGPoint(x: 128, y: 72), from: .pixel, to: .overlay, context: MapContext(displayID: 2, capture: CaptureMap(displayID: 2, pixelWidth: 1280, pixelHeight: 720)))
        #expect(abs((fromRetina?.x ?? 0) - (mapped?.x ?? -1)) < 0.001)
        #expect(abs((fromRetina?.y ?? 0) - (mapped?.y ?? -1)) < 0.001)
    }

    @Test func normalizedCoordinatesFollowTheCropTheModelSees() throws {
        let capture = try #require(GuidanceCaptureRecord.image(
            revision: 7, timestamp: 10, sourceKind: .display, sourceID: "display-1", displayID: 1,
            sourceBounds: main.frame, fullPixelSize: CGSize(width: 1920, height: 1080),
            crop: CGRect(x: 100, y: 50, width: 200, height: 100),
            deliveredPixelSize: CGSize(width: 200, height: 100),
            contentRect: CGRect(x: 0, y: 0, width: 200, height: 100),
            layoutRevision: 1, backingScale: 2))
        let context = GuidanceMapContext(displayID: 1, capture: capture)
        let center = GuidanceCoordinates.convert(GuidancePoint(.normalized, x: 0.5, y: 0.5), to: .desktop, layout: desk, context: context)
        // Crop center is full pixel (200, 100). Desktop Y is up, so that is 100 pt down from the top.
        expect(center, 200, 980)
        #expect(GuidanceCoordinates.convert(GuidancePoint(.normalized, x: 1.1, y: 0.2), to: .desktop, layout: desk, context: context) == nil)
        let back = GuidanceCoordinates.convert(try #require(center), to: .normalized, layout: desk, context: context)
        #expect(abs((back?.x ?? 0) - 0.5) < 0.001)
        #expect(abs((back?.y ?? 0) - 0.5) < 0.001)
    }

    @Test func letterboxBarsAreOutsideTheModelCrop() throws {
        let capture = try #require(GuidanceCaptureRecord.image(
            revision: 1, timestamp: 1, sourceKind: .display, sourceID: "display-1", displayID: 1,
            sourceBounds: main.frame, fullPixelSize: CGSize(width: 1920, height: 1080),
            crop: CGRect(x: 0, y: 0, width: 1920, height: 1080),
            deliveredPixelSize: CGSize(width: 1280, height: 800),
            contentRect: CGRect(x: 0, y: 40, width: 1280, height: 720),
            layoutRevision: 1, backingScale: 1))
        let context = GuidanceMapContext(displayID: 1, capture: capture)
        let center = GuidanceCoordinates.convert(GuidancePoint(.normalized, x: 0.5, y: 0.5), to: .desktop, layout: desk, context: context)
        expect(center, 960, 540)
        #expect(GuidanceCoordinates.convert(GuidancePoint(.imagePixel, x: 100, y: 10), to: .desktop, layout: desk, context: context) == nil)
        let topOfContent = GuidanceCoordinates.convert(GuidancePoint(.imagePixel, x: 0, y: 40), to: .overlay, layout: desk, context: context)
        expect(topOfContent, 0, 0)
    }

    @Test func orientationDownFlipsTheStoredBitmapAndRoundTrips() throws {
        let capture = try fullShot(display: main, delivered: CGSize(width: 100, height: 50), orientation: .down)
        let context = GuidanceMapContext(displayID: 1, capture: capture)
        // A 100x50 image stretched over 1920x1080. Raw top-left becomes upright bottom-right.
        let corner = GuidanceCoordinates.convert(GuidancePoint(.imagePixel, x: 0, y: 0), to: .desktop, layout: desk, context: context)
        expect(corner, 1920, 0)
        let back = GuidanceCoordinates.convert(try #require(corner), to: .imagePixel, layout: desk, context: context)
        expect(back, 0, 0)
        let upright = try #require(GuidanceCoordinates.orient(raw: CGPoint(x: 0, y: 0), rawSize: CGSize(width: 100, height: 50), orientation: .right))
        #expect(abs(upright.x - 50) < 0.001)
        #expect(abs(upright.y - 0) < 0.001)
    }

    @Test func negativeOriginWindowAndDisplayAboveRoundTrip() {
        let window = CGRect(x: -1800, y: 100, width: 600, height: 400)
        let context = GuidanceMapContext(displayID: 2, windowFrame: window, windowDisplayID: 2)
        let overlay = GuidanceCoordinates.convert(GuidancePoint(.windowLocal, x: 10, y: 20), to: .overlay, layout: desk, context: context)
        expect(overlay, 130, 960)
        let back = overlay.flatMap { GuidanceCoordinates.convert($0, to: .windowLocal, layout: desk, context: context) }
        expect(back, 10, 20)
        let aboveContext = GuidanceMapContext(displayID: 5)
        let top = GuidanceCoordinates.convert(GuidancePoint(.desktop, x: 10, y: 2160), to: .overlay, layout: desk, context: aboveContext)
        expect(top, 10, 0)
    }

    @Test func aMarkThatCrossesDisplaysIsSplitByEachScale() {
        let crossing = CGRect(x: 1800, y: 100, width: 400, height: 80)
        let slices = GuidanceCoordinates.clip(desktopRect: crossing, layout: desk)
        #expect(slices.map(\.displayID) == [1, 4])
        let mainSlice = slices[0]
        let rightSlice = slices[1]
        #expect(abs(mainSlice.desktopRect.width - 120) < 0.001)
        #expect(abs(rightSlice.desktopRect.width - 280) < 0.001)
        #expect(abs(mainSlice.overlayRect.minX - 1800) < 0.001)
        #expect(abs(rightSlice.overlayRect.minX - 0) < 0.001)
        #expect(abs(mainSlice.physicalPixelWidth - 120) < 0.001)
        var mixed = desk
        mixed.displays[mixed.displays.firstIndex { $0.id == 4 }!].backingScale = 2
        let scaled = GuidanceCoordinates.clip(desktopRect: crossing, layout: mixed)
        #expect(abs(scaled.first { $0.displayID == 1 }!.physicalPixelWidth - 120) < 0.001)
        #expect(abs(scaled.first { $0.displayID == 4 }!.physicalPixelWidth - 560) < 0.001)
    }

    @Test func mirroredDisplaysEachReceiveTheSameLogicalSlice() {
        let twin = GuidanceDisplay(id: 8, frame: main.frame, backingScale: 2, mirrored: true)
        var primary = main
        primary.mirrored = true
        let layout = GuidanceDisplayLayout(displays: [primary, twin])
        let slices = GuidanceCoordinates.clip(desktopRect: CGRect(x: 10, y: 10, width: 40, height: 20), layout: layout)
        #expect(slices.map(\.displayID) == [1, 8])
        #expect(slices.allSatisfy { $0.mirrored })
        #expect(abs(slices[0].overlayRect.width - slices[1].overlayRect.width) < 0.001)
        #expect(abs(slices[0].physicalPixelWidth * 2 - slices[1].physicalPixelWidth) < 0.001)
    }

    @Test func refreshRateDoesNotMoveAPoint() {
        var fast = desk
        fast.displays[0].refreshHz = 144
        let context = GuidanceMapContext(displayID: 1)
        let slow = GuidanceCoordinates.convert(GuidancePoint(.overlay, x: 40, y: 50), to: .desktop, layout: desk, context: context)
        let quicker = GuidanceCoordinates.convert(GuidancePoint(.overlay, x: 40, y: 50), to: .desktop, layout: fast, context: context)
        #expect(slow == quicker)
    }

    @Test func scenePointsFlipYAndDoNotBecomeImagePixels() throws {
        let projection = try #require(GuidanceSceneProjection(overlayOrigin: CGPoint(x: 100, y: 80), pointsPerUnit: 2))
        let context = GuidanceMapContext(displayID: 1, scene: projection)
        let overlay = GuidanceCoordinates.convert(GuidancePoint(.scene, x: 4, y: 3, z: 9), to: .overlay, layout: desk, context: context)
        expect(overlay, 108, 74)
        let shifted = GuidanceCoordinates.convert(GuidancePoint(.scene, x: 4, y: 3, z: -4), to: .overlay, layout: desk, context: context)
        #expect(overlay == shifted)
        let capture = try fullShot(display: main, delivered: CGSize(width: 320, height: 180))
        let imageContext = GuidanceMapContext(displayID: 1, capture: capture, scene: projection)
        #expect(GuidanceCoordinates.convert(GuidancePoint(.scene, x: 1, y: 1), to: .imagePixel, layout: desk, context: imageContext) == nil)
        #expect(GuidanceCoordinates.convert(GuidancePoint(.imagePixel, x: 10, y: 10), to: .scene, layout: desk, context: imageContext) == nil)
    }

    @Test func cursorHintIsNotProofAndNonfiniteValuesFail() throws {
        let hint = GuidanceCursorHint(desktopPoint: CGPoint(x: -20, y: 40))
        #expect(!hint.isProof)
        #expect(GuidanceCoordinates.convert(GuidancePoint(.desktop, x: .nan, y: 1), to: .overlay, layout: desk, context: GuidanceMapContext(displayID: 1)) == nil)
        #expect(GuidanceCoordinates.convert(GuidancePoint(.overlay, x: 1, y: 1), to: .windowLocal, layout: desk, context: GuidanceMapContext(displayID: 1)) == nil)
        let bounds = try #require(GuidanceCaptureRecord.boundsOnly(
            revision: 1, timestamp: 1, sourceID: "composer", displayID: 1, sourceBounds: CGRect(x: 10, y: 10, width: 40, height: 20),
            layoutRevision: 1, backingScale: 2))
        #expect(!bounds.imageBacked)
        #expect(bounds.excludesOverlay)
        #expect(GuidanceCoordinates.convert(GuidancePoint(.imagePixel, x: 1, y: 1), to: .desktop, layout: desk, context: GuidanceMapContext(capture: bounds)) == nil)
        #expect(GuidanceCaptureRecord.image(
            revision: 1, timestamp: 1, sourceKind: .display, sourceID: "bad", displayID: 1,
            sourceBounds: main.frame, fullPixelSize: CGSize(width: 10, height: 10),
            crop: CGRect(x: 0, y: 0, width: 20, height: 10),
            deliveredPixelSize: CGSize(width: 10, height: 10),
            contentRect: CGRect(x: 0, y: 0, width: 10, height: 10),
            layoutRevision: 1, backingScale: 1) == nil)
    }

    @Test func theStoredOverlayTransformMatchesTheDesktopConversion() throws {
        let transform = try #require(GuidanceCoordinates.overlayTransform(displayID: 2, layout: desk))
        let desktop = CGPoint(x: -1700, y: 400)
        let direct = try #require(transform.overlayPoint(fromDesktop: desktop))
        let converted = try #require(GuidanceCoordinates.convert(GuidancePoint(.desktop, x: desktop.x, y: desktop.y), to: .overlay, layout: desk, context: GuidanceMapContext(displayID: 2)))
        #expect(abs(direct.x - converted.x) < 0.001)
        #expect(abs(direct.y - converted.y) < 0.001)
        #expect(transform.ax == 1 && transform.ay == -1)
    }

    @Test func accessibilityConversionFailsWithoutAQuartzOrigin() {
        let shifted = GuidanceDisplay(id: 7, frame: CGRect(x: 100, y: 0, width: 800, height: 600), backingScale: 1)
        let layout = GuidanceDisplayLayout(displays: [shifted])
        let context = GuidanceMapContext(displayID: 7)
        #expect(GuidanceCoordinates.convert(GuidancePoint(.desktop, x: 150, y: 40), to: .accessibility, layout: layout, context: context) == nil)
        #expect(GuidanceCoordinates.convert(GuidancePoint(.accessibility, x: 50, y: 10), to: .desktop, layout: layout, context: context) == nil)
        let overlay = GuidanceCoordinates.convert(GuidancePoint(.desktop, x: 150, y: 40), to: .overlay, layout: layout, context: context)
        expect(overlay, 50, 560)
        let twin = GuidanceDisplay(id: 1, frame: CGRect(x: 0, y: 0, width: 400, height: 300), backingScale: 1)
        let copy = GuidanceDisplay(id: 1, frame: CGRect(x: 400, y: 0, width: 400, height: 300), backingScale: 2)
        let duplicated = GuidanceDisplayLayout(displays: [twin, copy])
        #expect(!duplicated.hasDistinctIDs)
        #expect(GuidanceCoordinates.clip(desktopRect: CGRect(x: 10, y: 10, width: 20, height: 20), layout: duplicated).isEmpty)
        #expect(GuidanceCoordinates.convert(GuidancePoint(.desktop, x: 20, y: 20), to: .overlay, layout: duplicated, context: GuidanceMapContext(displayID: 1)) == nil)
    }

    @Test func orientationRightRoundTripsThroughDesktop() throws {
        let display = GuidanceDisplay(id: 1, frame: CGRect(x: 0, y: 0, width: 200, height: 100), backingScale: 1)
        let capture = try #require(GuidanceCaptureRecord.image(
            revision: 1, timestamp: 1, sourceKind: .display, sourceID: "display-1", displayID: 1,
            sourceBounds: display.frame, fullPixelSize: CGSize(width: 200, height: 100),
            crop: CGRect(x: 0, y: 0, width: 200, height: 100),
            deliveredPixelSize: CGSize(width: 100, height: 40),
            contentRect: CGRect(x: 0, y: 0, width: 40, height: 100),
            orientation: .right, layoutRevision: 1, backingScale: 1))
        let layout = GuidanceDisplayLayout(displays: [display])
        let context = GuidanceMapContext(displayID: 1, capture: capture)
        let corner = GuidanceCoordinates.convert(GuidancePoint(.imagePixel, x: 0, y: 0), to: .desktop, layout: layout, context: context)
        expect(corner, 200, 100)
        let back = GuidanceCoordinates.convert(try #require(corner), to: .imagePixel, layout: layout, context: context)
        expect(back, 0, 0)
        let interior = GuidanceCoordinates.convert(GuidancePoint(.imagePixel, x: 10, y: 5), to: .desktop, layout: layout, context: context)
        expect(interior, 175, 90)
        let returned = GuidanceCoordinates.convert(try #require(interior), to: .imagePixel, layout: layout, context: context)
        expect(returned, 10, 5)
    }

    @Test func accessibilityFramesUseTheQuartzFlip() {
        let ax = GuidanceCoordinates.convert(GuidancePoint(.desktop, x: 40, y: 80), to: .accessibility, layout: desk, context: GuidanceMapContext())
        let quartz = CursorAnchor.flipToQuartz(CGRect(x: 40, y: 80, width: 0, height: 0), mainScreenHeight: 1080)
        #expect(abs((ax?.x ?? 0) - quartz.minX) < 0.001)
        #expect(abs((ax?.y ?? 0) - quartz.minY) < 0.001)
    }

    private func fullShot(display: GuidanceDisplay, delivered: CGSize, orientation: GuidanceImageOrientation = .up) throws -> GuidanceCaptureRecord {
        try #require(GuidanceCaptureRecord.image(
            revision: 3, timestamp: 4, sourceKind: .display, sourceID: "display-\(display.id)", displayID: display.id,
            sourceBounds: display.frame, fullPixelSize: CGSize(width: display.frame.width, height: display.frame.height),
            crop: CGRect(x: 0, y: 0, width: display.frame.width, height: display.frame.height),
            deliveredPixelSize: delivered, contentRect: CGRect(origin: .zero, size: delivered),
            orientation: orientation, layoutRevision: 1, backingScale: display.backingScale))
    }

    private func expect(_ point: GuidancePoint?, _ x: Double, _ y: Double) {
        #expect(point != nil)
        guard let point else { return }
        #expect(abs(point.x - x) < 0.02)
        #expect(abs(point.y - y) < 0.02)
    }
}
