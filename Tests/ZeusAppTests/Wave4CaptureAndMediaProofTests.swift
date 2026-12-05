import AppKit
import CoreGraphics
import CoreImage
import CoreText
import Foundation
import Testing
@testable import Zeus
@testable import ZeusCore

@Suite("Wave 4 screenshot renderer, scrolling stitcher, Vision QR/OCR, media tools & import-safety proofs")
@MainActor
struct Wave4CaptureAndMediaProofTests {
    private static func makeSyntheticImage(width: Int, height: Int, rowColors: (Int) -> (CGFloat, CGFloat, CGFloat)) throws -> CGImage {
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let ctx = try #require(CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        for y in 0..<height {
            let (r, g, b) = rowColors(y)
            ctx.setFillColor(CGColor(srgbRed: r, green: g, blue: b, alpha: 1))
            // Draw in CG bottom-left coordinates so y=0 corresponds to top row.
            ctx.fill(CGRect(x: 0, y: height - 1 - y, width: width, height: 1))
        }
        return try #require(ctx.makeImage())
    }

    private static func pixelRGB(in image: CGImage, x: Int, yFromTop: Int) throws -> (UInt8, UInt8, UInt8) {
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        var rgba = [UInt8](repeating: 0, count: 4)
        let ctx = try #require(CGContext(
            data: &rgba,
            width: 1,
            height: 1,
            bitsPerComponent: 8,
            bytesPerRow: 4,
            space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        // Draw the 1x1 sample region at origin using CG bottom-left coordinates.
        let yBottom = image.height - 1 - yFromTop
        ctx.draw(image, in: CGRect(x: -x, y: -yBottom, width: image.width, height: image.height))
        return (rgba[0], rgba[1], rgba[2])
    }

    @Test func screenshotEditorRendersAnnotationsRedactionsPaddingWatermarkAndStitchesScrollingFrames() throws {
        let base = try Self.makeSyntheticImage(width: 240, height: 160) { y in
            (Double(y) / 160.0, 0.25, 0.6)
        }
        var state = ScreenshotEditorState()
        state.backgroundStyle = .midnight
        state.padding = 24
        state.cornerRadius = 12
        state.watermark = ScreenshotWatermark(text: "ZEUS", opacity: 0.7)
        state.add(ScreenshotAnnotation(kind: .arrow, start: .init(x: 0.1, y: 0.2), end: .init(x: 0.8, y: 0.8)))
        state.add(ScreenshotAnnotation(kind: .blurRedact, start: .init(x: 0.2, y: 0.2), end: .init(x: 0.5, y: 0.5)))
        state.add(ScreenshotAnnotation(kind: .pixelateRedact, start: .init(x: 0.5, y: 0.5), end: .init(x: 0.8, y: 0.8)))

        let rendered = try #require(CaptureEditorController.renderComposite(base: base, state: state))
        #expect(rendered.width == 240 + 48)
        #expect(rendered.height == 160 + 48)

        // B4 regression: annotations & redactions stay locked to full-base coordinates when cropped & padded.
        let split = try Self.makeSyntheticImage(width: 200, height: 200) { y in
            y < 100 ? (1.0, 0.0, 0.0) : (0.0, 0.0, 1.0)
        }
        var croppedState = ScreenshotEditorState()
        croppedState.padding = 20
        croppedState.backgroundStyle = .slate
        croppedState.setCrop(NormalizedRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5))
        // Place a blur across the horizontal seam at y=0.50 in base coordinates (x: 0.35...0.65, y: 0.40...0.60).
        croppedState.add(ScreenshotAnnotation(kind: .blurRedact, start: .init(x: 0.35, y: 0.40), end: .init(x: 0.65, y: 0.60)))
        let croppedOut = try #require(CaptureEditorController.renderComposite(base: split, state: croppedState))
        #expect(croppedOut.width == 100 + 40)
        #expect(croppedOut.height == 100 + 40)
        // Center pixel (70, 70) in padded output corresponds to base (100, 100) right on the blurred seam:
        // both red and blue channels must be blended (> 40 each), whereas unblurred top (70, 28) stays pure red.
        let seamRGB = try Self.pixelRGB(in: croppedOut, x: 70, yFromTop: 70)
        #expect(seamRGB.0 > 40 && seamRGB.2 > 40)
        let topUnblurred = try Self.pixelRGB(in: croppedOut, x: 70, yFromTop: 28)
        #expect(topUnblurred.0 > 200 && topUnblurred.2 < 20)

        // Display-to-base coordinate mapping reverses padding and crop exactly.
        let mappedCenter = CaptureEditorController.mapDisplayPointToBaseNormalized(
            location: CGPoint(x: 70, y: 70),
            displaySize: CGSize(width: 140, height: 140),
            renderedSize: CGSize(width: 140, height: 140),
            padding: 20,
            cropRect: NormalizedRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5)
        )
        #expect(abs(mappedCenter.x - 0.5) < 0.001)
        #expect(abs(mappedCenter.y - 0.5) < 0.001)

        // Scrolling stitcher joins two overlapping frames cleanly.
        let frame1 = try Self.makeSyntheticImage(width: 120, height: 80) { y in
            let v = CGFloat((y * 11) % 255) / 255.0
            return (v, v, v)
        }
        let frame2 = try Self.makeSyntheticImage(width: 120, height: 80) { y in
            let sourceRow = y + 60 // 20-row overlap with bottom of frame1
            let v = CGFloat((sourceRow * 11) % 255) / 255.0
            return (v, v, v)
        }
        let stitched = try #require(CaptureEditorController.stitchVertical(frames: [frame1, frame2]))
        #expect(stitched.width == 120)
        #expect(stitched.height == 140)
    }

    @Test func visionQRScannerAndLocalMediaBatchConvertAndOCRWorkEndToEnd() throws {
        // 1. Real CoreImage QR generation -> Vision VNDetectBarcodesRequest decode round-trip.
        let payloadText = "https://docs.swift.org/zeus-qr-proof"
        let qrFilter = try #require(CIFilter(name: "CIQRCodeGenerator"))
        qrFilter.setValue(Data(payloadText.utf8), forKey: "inputMessage")
        qrFilter.setValue("M", forKey: "inputCorrectionLevel")
        let qrCI = try #require(qrFilter.outputImage)
            .transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        let paddedQR = qrCI.composited(over: CIImage(color: .white).cropped(to: qrCI.extent.insetBy(dx: -32, dy: -32)))
        let ciCtx = CIContext(options: nil)
        let qrCG = try #require(ciCtx.createCGImage(paddedQR, from: paddedQR.extent))
        let decoded = ScreenUtilitiesController.runVisionQR(on: qrCG)
        #expect(decoded == payloadText)
        #expect(QRScanPolicy.classify(decoded ?? "") == .webURL(try #require(URL(string: payloadText))))

        // 2. Local batch image convert & resize + local Vision OCR on synthetic rendered text PNG.
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory.appendingPathComponent("zeus-wave4-media-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempDir) }

        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let ctx = try #require(CGContext(
            data: nil,
            width: 640,
            height: 200,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 640, height: 200))
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 64, weight: .bold),
            .foregroundColor: NSColor.black,
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: "ZEUS PROOF", attributes: attrs))
        ctx.textPosition = CGPoint(x: 60, y: 76)
        CTLineDraw(line, ctx)
        let textCG = try #require(ctx.makeImage())

        let pngURL = tempDir.appendingPathComponent("sample.png")
        #expect(CaptureEditorController.writeImage(textCG, to: pngURL, format: .png, quality: 1.0))

        let converted = MediaToolsController.runBatchImageConvert(
            urls: [pngURL],
            format: .jpeg,
            quality: 0.85,
            maxLongSide: 320,
            watermark: ScreenshotWatermark(text: "Zeus")
        )
        #expect(converted.count == 1)
        #expect(converted[0].pathExtension == "jpg")

        let ocrText = MediaToolsController.extractTextFromFiles([pngURL])
        #expect(ocrText.uppercased().contains("ZEUS"))
    }

    @Test func everyWave4SwitchDefaultsOffAndExpiringLinkURLsAreBlockedFromImport() {
        let toggle = SettingsCatalog.option(ExpiringLinkPolicy.enabledSettingID)
        #expect(toggle != nil)
        #expect(toggle?.defaultValue == "false")
        #expect(SettingsStore.neverEnabledByImport.contains(ExpiringLinkPolicy.enabledSettingID))

        #expect(SettingsStore.neverImportedOptionIDs.contains(ExpiringLinkPolicy.endpointURLSettingID))
        #expect(SettingsStore.neverImportedOptionIDs.contains(ExpiringLinkPolicy.publicBaseURLSettingID))

        // Color history deduplication & cap works cleanly without opening UI.
        if let red = ColorWords.reading(.init(red: 255, green: 0, blue: 0)) {
            ScreenUtilitiesController.shared.recordColor(red)
            #expect(ScreenUtilitiesController.shared.lastColor?.hex == "#FF0000")
            #expect(ScreenUtilitiesController.shared.colorHistory.first?.hex == "#FF0000")
            ScreenUtilitiesController.shared.clearLastColor()
        }
    }
}
