import AppKit
import Foundation
import SwiftUI
import Testing
import ZeusCore
@testable import Zeus

/// Renders the Zeus Live surfaces (the same ones `SnapshotRenderer` writes for the QA run) and checks pixels.
/// Set `ZEUS_LIVE_SNAPSHOT_DIR` to also write each one as a PNG.
@MainActor @Suite("Live snapshots")
struct LiveSnapshotTests {
    private func render(_ surface: LiveSnapshotSurfaces.Surface) -> RenderedPixelProbe? {
        if let directory = ProcessInfo.processInfo.environment["ZEUS_LIVE_SNAPSHOT_DIR"] {
            let renderer = ImageRenderer(content: surface.view.frame(width: surface.size.width, height: surface.size.height))
            renderer.scale = 2
            if let image = renderer.nsImage, let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
               let png = bitmap.representation(using: .png, properties: [:]) {
                try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
                try? png.write(to: URL(fileURLWithPath: directory).appendingPathComponent("\(surface.name).png"))
            }
        }
        return RenderedPixelProbe(surface.view, width: surface.size.width)
    }

    private func surface(_ name: String) throws -> LiveSnapshotSurfaces.Surface {
        try #require(LiveSnapshotSurfaces.all().first { $0.name == name }, "no surface named \(name)")
    }

    // MARK: Strip

    @Test func theStripRendersInAllSevenStates() throws {
        let strips = LiveSnapshotSurfaces.strips()
        #expect(strips.count == 7)
        #expect(Set(strips.map(\.name)).count == 7)
        for strip in strips {
            let probe = try #require(render(strip), Comment(rawValue: strip.name))
            #expect(probe.brightPixels(rows: 0..<probe.height, inset: 0, minimum: 0.4) > 80, "\(strip.name) draws its text")
        }
    }

    @Test func eachStateSaysSomethingDifferent() {
        let words = LivePhase.allCases.map { LiveSnapshotSurfaces.stripModel($0).statusWord }
        #expect(Set(words).count == 7)
        #expect(LiveSnapshotSurfaces.stripModel(.asking).statusWord == "Needs you")
        #expect(LiveSnapshotSurfaces.stripModel(.paused).statusWord == "You have control")
    }

    @Test func theStateDotColoursDiffer() throws {
        // The dot sits at the left of the strip: render each state and read the pixel at its centre.
        var luminances: Set<Int> = []
        for phase in LivePhase.allCases {
            let probe = try #require(RenderedPixelProbe(LiveStateDot(phase: phase).frame(width: 8, height: 8), width: 8))
            luminances.insert(Int((probe.luminance(4, 4) * 100).rounded()))
        }
        #expect(luminances.count >= 5, "listening/done may share green and preparing/acting blue, the rest differ")
    }

    // MARK: Cursor

    private func arrowCentreLuminance(_ name: String) throws -> Double {
        let probe = try #require(render(try surface(name)), Comment(rawValue: name))
        // Position (40, 40) is where the glide starts; the arrow ends at the target (120, 80) AppKit, which is y 80 from the top.
        return probe.luminance(120 + 3, 80 + 9)
    }

    @Test func theRestingCursorIsFilledAndTheFrozenOneIsHollow() throws {
        let filled = try arrowCentreLuminance("live-cursor-rest")
        let hollow = try arrowCentreLuminance("live-cursor-hollow")
        #expect(filled > hollow + 0.1, "rest \(filled) vs hollow \(hollow)")
    }

    @Test func aClickShowsARippleAndReduceMotionShowsAStaticRingInstead() throws {
        let rest = try #require(render(try surface("live-cursor-rest")))
        let click = try #require(render(try surface("live-cursor-click")))
        let reduced = try #require(render(try surface("live-cursor-reduce-motion")))
        let region = 60..<100
        #expect(click.brightPixels(rows: region, inset: 90, minimum: 0.05) > rest.brightPixels(rows: region, inset: 90, minimum: 0.05))
        #expect(reduced.brightPixels(rows: region, inset: 90, minimum: 0.05) > rest.brightPixels(rows: region, inset: 90, minimum: 0.05),
                "the still ring is drawn")
    }

    @Test func typingShowsACaretAndASecureFieldShowsALock() throws {
        let rest = try #require(render(try surface("live-cursor-rest")))
        let typing = try #require(render(try surface("live-cursor-typing")))
        let secure = try #require(render(try surface("live-cursor-secure")))
        let region = 60..<110
        #expect(typing.brightPixels(rows: region, inset: 90, minimum: 0.05) > rest.brightPixels(rows: region, inset: 90, minimum: 0.05))
        #expect(secure.brightPixels(rows: region, inset: 90, minimum: 0.05) > rest.brightPixels(rows: region, inset: 90, minimum: 0.05))
    }

    @Test func scrollChevronsAppear() throws {
        let rest = try #require(render(try surface("live-cursor-rest")))
        let scroll = try #require(render(try surface("live-cursor-scroll")))
        #expect(scroll.brightPixels(rows: 60..<120, inset: 90, minimum: 0.05) > rest.brightPixels(rows: 60..<120, inset: 90, minimum: 0.05))
    }

    // MARK: Answer card

    @Test func theAnswerCardPresetsRenderOnTheirOwnBackground() throws {
        let dark = try #require(render(try surface("live-answer-card-dark")))
        let light = try #require(render(try surface("live-answer-card-light")))
        let high = try #require(render(try surface("live-answer-card-high-contrast")))
        let probeX = dark.width - 24
        #expect(dark.luminance(probeX, dark.height / 2) < 0.1)
        #expect(light.luminance(probeX, light.height / 2) > 0.7)
        #expect(high.luminance(probeX, high.height / 2) < 0.02)
    }

    @Test func theLowContrastCardKeepsTheOwnersColoursAndShowsTheHint() {
        var style = AnswerCardStyle.preset(.dark)
        style.textColor = LiveColor(red: 0.45, green: 0.45, blue: 0.5)
        #expect(style.isLowContrast)
        #expect(style.lowContrastHint == "Low contrast")
        #expect(style.clamped.textColor == style.textColor, "the guard never rewrites the colour")
        #expect(style.outerRimOpacity == 1 && style.innerRimOpacity == 1)
        #expect(AnswerCardStyle.preset(.highContrast).lowContrastHint == nil)
    }

    // MARK: HID rim

    @Test func theHIDRimDrawsAtTheEdgeAndLeavesTheMiddleClear() throws {
        let probe = try #require(render(LiveSnapshotSurfaces.hidRim()))
        let middleY = probe.height / 2
        #expect(probe.luminance(0, middleY) > 0.5, "the outer light line")
        #expect(probe.luminance(2, middleY) > 0.2, "the accent line")
        #expect(probe.luminance(probe.width / 2, middleY) < 0.01, "the middle stays clear")
    }
}
