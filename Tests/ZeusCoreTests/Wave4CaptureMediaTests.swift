import Foundation
import Testing
@testable import ZeusCore

@Suite("Wave 4 capture selector, screenshot editor, QR, color history, expiring links & media tools")
struct Wave4CaptureMediaTests {
    @Test func screenshotEditorUndoRedoCropWatermarkAndFilenameWork() {
        var state = ScreenshotEditorState()
        #expect(!state.canUndo)
        #expect(!state.canRedo)
        #expect(state.nextStepNumber == 1)

        let arrow = ScreenshotAnnotation(
            kind: .arrow,
            start: NormalizedPoint(x: 0.1, y: 0.2),
            end: NormalizedPoint(x: 0.7, y: 0.6)
        )
        let badge = ScreenshotAnnotation(
            kind: .stepBadge,
            start: NormalizedPoint(x: 0.3, y: 0.4),
            end: NormalizedPoint(x: 0.3, y: 0.4),
            stepNumber: state.nextStepNumber
        )
        state.add(arrow)
        state.add(badge)
        #expect(state.annotations.count == 2)
        #expect(state.nextStepNumber == 2)
        #expect(state.canUndo)

        state.undo()
        #expect(state.annotations.count == 1)
        #expect(state.canRedo)

        state.redo()
        #expect(state.annotations.count == 2)

        state.setCrop(NormalizedRect(x: 0.1, y: 0.1, width: 0.8, height: 0.7))
        let pb = state.cropRect?.pixelBounds(imageWidth: 1000, imageHeight: 500)
        #expect(pb == NormalizedRect.PixelBounds(x: 100, y: 50, width: 800, height: 350))

        state.watermark = ScreenshotWatermark(text: "Zeus Draft", opacity: 0.6)
        #expect(state.watermark.isActive)

        let name = ScreenshotEditorState.exportFilename(date: Date(timeIntervalSince1970: 1_700_000_000), fileExtension: "PNG")
        #expect(name.hasPrefix("Zeus-Screenshot-"))
        #expect(name.hasSuffix(".png"))
    }

    @Test func scrollingStitchPolicyFindsOverlapAndCalculatesStitchedHeight() {
        var topRows: [[UInt8]] = []
        for i in 0..<40 {
            topRows.append([UInt8](repeating: UInt8((i * 7) % 250), count: 16))
        }
        // Bottom frame starts with the last 12 rows of topRows followed by 28 new rows.
        var bottomRows = Array(topRows.suffix(12))
        for i in 40..<68 {
            bottomRows.append([UInt8](repeating: UInt8((i * 7) % 250), count: 16))
        }
        let overlap = ScrollingStitchPolicy.bestOverlapRows(topRows: topRows, bottomRows: bottomRows, minOverlap: 6)
        #expect(overlap == 12)
        #expect(ScrollingStitchPolicy.stitchedHeight(heights: [40, 40], overlaps: [overlap]) == 68)
    }

    @Test func qrClassifierColorHistoryAndExpiringLinkValidationEnforceSafety() {
        if case .webURL(let url) = QRScanPolicy.classify("https://docs.swift.org/guide") {
            #expect(url.host == "docs.swift.org")
        } else {
            Issue.record("Expected HTTPS URL classification")
        }
        // Unsafe non-HTTP schemes stay plainText and are never classified as openable URLs.
        #expect(QRScanPolicy.classify("javascript:alert(1)") == .plainText("javascript:alert(1)"))
        #expect(QRScanPolicy.classify("file:///etc/passwd") == .plainText("file:///etc/passwd"))
        #expect(QRScanPolicy.classify("WIFI:T:WPA;S:StudioNet;P:secret;;") == .wifi(ssid: "StudioNet", security: "WPA"))

        var history: [ColorWords.Reading] = []
        for i in 0..<20 {
            if let r = ColorWords.reading(ColorWords.Channels(red: i * 10, green: 80, blue: 160)) {
                ColorHistoryPolicy.record(r, into: &history)
            }
        }
        #expect(history.count == ColorHistoryPolicy.maxEntries)
        #expect(ColorHistoryPolicy.cssRGBA(for: .init(red: 12, green: 34, blue: 56)) == "rgba(12, 34, 56, 1)")

        // Expiring link stays disabled by default and blocks HTTP or link-local metadata endpoints.
        #expect(ExpiringLinkPolicy.validate(enabled: false, endpointURL: "https://s3.example.com/obj", methodChoice: "PUT") == .disabled)
        if case .invalid = ExpiringLinkPolicy.validate(enabled: true, endpointURL: "http://insecure.example.com/up", methodChoice: "PUT") {
            // expected
        } else {
            Issue.record("HTTP upload endpoint must be rejected")
        }
        if case .invalid = ExpiringLinkPolicy.validate(enabled: true, endpointURL: "https://169.254.169.254/latest", methodChoice: "PUT") {
            // expected
        } else {
            Issue.record("Metadata host must be rejected")
        }

        let ready = ExpiringLinkPolicy.validate(
            enabled: true,
            endpointURL: "https://r2.example.com/bucket/shot.png?X-Amz-Signature=abc",
            methodChoice: "PUT (Presigned S3/R2)",
            publicBaseURL: "https://files.example.com/s"
        )
        guard case .ready(let target) = ready else {
            Issue.record("Expected valid HTTPS upload target")
            return
        }
        #expect(target.httpMethod == "PUT")
        let fromJSON = ExpiringLinkPolicy.resolveShareableURL(
            responseBody: Data("{\"url\":\"https://files.example.com/exp/123\"}".utf8),
            filename: "shot.png",
            target: target
        )
        #expect(fromJSON == "https://files.example.com/exp/123")
        let fromBase = ExpiringLinkPolicy.resolveShareableURL(responseBody: Data(), filename: "shot.png", target: target)
        #expect(fromBase == "https://files.example.com/s/shot.png")
    }

    @Test func mediaToolsPoliciesValidateTrimScalingGIFScheduleAndOCRExtensions() {
        let trim = MediaToolsPolicy.validateTrim(start: 1.5, end: 6.0, totalDuration: 10.0)
        #expect(trim == MediaToolsPolicy.TrimSpec(start: 1.5, end: 6.0))
        #expect(MediaToolsPolicy.validateTrim(start: 5.0, end: 5.05, totalDuration: 10.0) == nil)

        let scaled = MediaToolsPolicy.scaledDimensions(width: 3840, height: 2160, maxLongSide: 1920)
        #expect(scaled?.width == 1920 && scaled?.height == 1080)
        // Never upscales smaller images.
        let kept = MediaToolsPolicy.scaledDimensions(width: 800, height: 600, maxLongSide: 1920)
        #expect(kept?.width == 800 && kept?.height == 600)

        let gif = MediaToolsPolicy.gifPlan(start: 0, end: 45, totalDuration: 60, fps: 10, maxLongSide: 640)
        #expect(gif != nil)
        #expect(gif?.truncated == true)
        #expect(gif?.times.count == 300)

        #expect(MediaToolsPolicy.isSupportedOCRFile(extension: "PDF"))
        #expect(MediaToolsPolicy.isSupportedOCRFile(extension: "heic"))
        #expect(!MediaToolsPolicy.isSupportedOCRFile(extension: "dmg"))
        #expect(MediaToolsPolicy.outputFilename(stem: "My Clip 1!", suffix: "compressed", fileExtension: "MP4") == "My-Clip-1-compressed.mp4")
    }

    @Test func whiteboardToolsFloatOnAClearOverlayWithAContrastingSelection() {
        #expect(WhiteboardToolOverlay.placement == .clearOverlay)
        #expect(WhiteboardToolOverlay.minimumHit >= 28)
        #expect(WhiteboardToolOverlay.fillOpacity(reduceTransparency: false) < 1)
        #expect(WhiteboardToolOverlay.fillOpacity(reduceTransparency: false) > 0)
        #expect(WhiteboardToolOverlay.fillOpacity(reduceTransparency: true) == 1)

        let chips = WhiteboardToolOverlay.palette.chips
        #expect(chips.map(\.tool) == ScreenshotTool.allCases)
        #expect(Set(chips.map(\.key)).count == chips.count)
        #expect(WhiteboardToolOverlay.chips(in: .mark).map(\.tool) == [
            .arrow, .rect, .ellipse, .highlight, .freehand, .text, .stepBadge,
        ])
        #expect(WhiteboardToolOverlay.chips(in: .cover).map(\.tool) == [
            .blurRedact, .pixelateRedact, .crop,
        ])
        #expect(WhiteboardToolOverlay.chip(forKey: "5")?.tool == .freehand)
        #expect(WhiteboardToolOverlay.chip(forKey: "0")?.tool == .crop)
        #expect(WhiteboardToolOverlay.chip(forKey: "a") == nil)
        #expect(WhiteboardToolOverlay.chip(forKey: "10") == nil)

        for chip in chips {
            #expect(!chip.title.isEmpty)
            #expect(!chip.gesture.isEmpty)
            #expect(chip.symbol == chip.tool.symbol)
            let spoken = WhiteboardToolOverlay.announces(chip.tool)
            #expect(spoken.hasPrefix(chip.title + ". "))
            #expect(spoken.contains(chip.gesture))
            #expect(!spoken.contains("#"))
        }

        let swatches = WhiteboardToolOverlay.palette.swatches
        #expect(swatches.contains { $0.hex == "#FFFFFF" && $0.ring == .dark })
        #expect(swatches.contains { $0.hex == "#111827" && $0.ring == .light })
        for swatch in swatches {
            #expect(swatch.ring == WhiteboardToolOverlay.ring(forHex: swatch.hex))
            #expect(swatch.ring.hex.caseInsensitiveCompare(swatch.hex) != .orderedSame)
        }

        let strokes = WhiteboardToolOverlay.palette.strokes
        #expect(strokes.map(\.points) == [2, 3, 5])
        #expect(strokes.map(\.title) == ["Fine", "Medium", "Bold"])
        #expect(WhiteboardToolOverlay.announces(.freehand) == "Pen. Draw the stroke.")
    }
}
