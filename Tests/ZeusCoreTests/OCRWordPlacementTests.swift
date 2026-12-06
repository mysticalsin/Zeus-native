import Foundation
import Testing
@testable import ZeusCore

@Suite struct OCRWordPlacementTests {
    private let display = OCRRect(x: 0, y: 0, width: 1440, height: 900)
    /// "Share" in the menu bar: Vision's lower-left origin puts it near y = 1.
    private let share = OCRWordBox(text: "Share", normalizedX: 0.50, normalizedY: 0.94,
                                   normalizedWidth: 0.04, normalizedHeight: 0.02, granted: true)
    private let file = OCRWordBox(text: "File", normalizedX: 0.02, normalizedY: 0.94,
                                  normalizedWidth: 0.03, normalizedHeight: 0.02, granted: true)

    @Test func aGrantedWordLandsTheOverlayAndASecretOrUngrantedWordDoesNot() {
        let app = OCRWordPlacement.appKit(share, display: display)
        #expect(app?.y == 0.94 * 900)
        #expect((app?.y ?? 0) > 800)
        let canvas = OCRWordPlacement.explainLanding(query: "share button", words: [share, file],
                                                     canvasWidth: 1280, canvasHeight: 720)
        let landing = canvas
        #expect(landing?.word == "Share")
        let centerY = (1 - (0.94 + 0.01)) * 720
        #expect(landing?.highlight.y ?? 999 < 80)
        #expect(contains(landing?.highlight, x: (0.50 + 0.02) * 1280, y: centerY))
        #expect(landing.map { OCRWordPlacement.intersects($0.highlight, $0.card) } == false)

        let unit = OCRWordPlacement.topLeftCenter(for: "explain share", words: [share])
        #expect(abs((unit?.v ?? 1) - 0.05) < 0.0001)
        #expect(abs((unit?.u ?? 0) - 0.52) < 0.0001)

        let hit = OCRWordPlacement.walkthroughHit(label: "Share", words: [share, file], display: display)
        #expect(hit?.label == "Share")
        #expect((hit?.centerY ?? 0) > 800)
        #expect(hit.map { $0.centerX >= $0.x && $0.centerX <= $0.x + $0.width } == true)

        let refused = shareUngranted()
        #expect(OCRWordPlacement.match(query: "Share", words: [refused]) == nil)
        #expect(OCRWordPlacement.explainLanding(query: "Share", words: [refused], canvasWidth: 1280, canvasHeight: 720) == nil)
        #expect(OCRWordPlacement.walkthroughHit(label: "Share", words: [refused], display: display) == nil)
        let secret = OCRWordBox(text: "Password", normalizedX: 0.2, normalizedY: 0.4,
                                normalizedWidth: 0.1, normalizedHeight: 0.04, granted: true)
        #expect(OCRWordPlacement.match(query: "password", words: [secret]) == nil)
        #expect(OCRWordPlacement.walkthroughHit(label: "Password", words: [secret], display: display) == nil)
        #expect(OCRWordPlacement.match(query: "share", words: [secret, share])?.text == "Share")
        let outside = OCRWordBox(text: "Share", normalizedX: 0.9, normalizedY: 0.9,
                                 normalizedWidth: 0.2, normalizedHeight: 0.2, granted: true)
        #expect(OCRWordPlacement.appKit(outside, display: display) == nil)

        #expect(ScreenCapturePlan.pixels(width: 1920, height: 1080) == ScreenCapturePlan.Pixels(width: 1280, height: 720))
        #expect(ScreenCapturePlan.pixels(width: 800, height: 600) == ScreenCapturePlan.Pixels(width: 1280, height: 960))
        #expect(ScreenCapturePlan.pixels(width: 0, height: 1080) == nil)
        #expect(ScreenCapturePlan.pixels(width: .nan, height: 1080) == nil)
        #expect(ScreenCapturePlan.pixels(width: -20, height: 800) == nil)
    }

    @Test func aShareStepPrefersTheMenuWordOverALowerFileWord() {
        let lower = OCRWordBox(text: "Share", normalizedX: 0.4, normalizedY: 0.2,
                               normalizedWidth: 0.05, normalizedHeight: 0.03, granted: true)
        let hit = OCRWordPlacement.walkthroughHit(label: "Share", words: [lower, share], display: display)
        #expect(hit?.centerY == OCRWordPlacement.appKit(share, display: display)?.midY)
        #expect(OCRWordPlacement.match(query: "share button", words: [
            OCRWordBox(text: "Share Button", normalizedX: 0.1, normalizedY: 0.2, normalizedWidth: 0.2, normalizedHeight: 0.04, granted: true),
            share,
        ])?.text == "Share Button")
        #expect(OCRWordPlacement.match(query: "share", words: [
            OCRWordBox(text: "Shared folder", normalizedX: 0.1, normalizedY: 0.5, normalizedWidth: 0.2, normalizedHeight: 0.04, granted: true),
        ]) == nil)
    }

    private func shareUngranted() -> OCRWordBox {
        OCRWordBox(text: share.text, normalizedX: share.normalizedX, normalizedY: share.normalizedY,
                   normalizedWidth: share.normalizedWidth, normalizedHeight: share.normalizedHeight, granted: false)
    }

    private func contains(_ rect: OCRRect?, x: Double, y: Double) -> Bool {
        guard let rect else { return false }
        return x >= rect.x && x <= rect.maxX && y >= rect.y && y <= rect.maxY
    }
}
