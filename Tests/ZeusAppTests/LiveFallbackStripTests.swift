import AppKit
import Foundation
import Testing
@testable import Zeus

/// The fallback strip's own window behaviour: fronted once per show, and placed again when the displays change.
/// The panel is real but never takes focus and shows no real content.
@MainActor @Suite("Live fallback strip", .serialized)
struct LiveFallbackStripTests {
    @Test func theStripIsFrontedOncePerShowNotOncePerPoll() {
        let strip = LiveFallbackStrip(model: LiveStripModel(), actions: LiveStripActions())
        defer { strip.setVisible(false) }
        strip.setVisible(true)
        strip.setVisible(true)
        strip.setVisible(true)
        #expect(strip.frontCount == 1, "the hub polls every 120 ms; a poll must not raise the window over the open notch again")
        strip.setVisible(false)
        strip.setVisible(true)
        #expect(strip.frontCount == 2, "a new show fronts it again")
    }

    @Test func aDisplayChangePlacesAVisibleStripAgain() {
        let strip = LiveFallbackStrip(model: LiveStripModel(), actions: LiveStripActions())
        defer { strip.setVisible(false) }
        strip.setVisible(true)
        let placed = strip.placeCount
        NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
        #expect(strip.placeCount == placed + 1, "a moved or removed display must not leave the strip off screen")
        strip.setVisible(false)
        let hidden = strip.placeCount
        NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
        #expect(strip.placeCount == hidden, "a hidden strip is left alone")
    }

    /// The strip must clear the open panel's real content, not the whole screen-sized canvas the panel window spans.
    @Test func theOpenPanelDepthIsTheRealPanelHeightNotTheWholeCanvas() {
        // A given display height: the test never depends on the machine having a screen.
        let notch = NotchController()
        #expect(notch.openPanelDepth(screenHeight: 900) == 0, "closed: nothing to clear")
        notch.model.presentation = .panel
        let depth = notch.openPanelDepth(screenHeight: 900)
        #expect(depth > 0, "an open panel has a depth")
        #expect(depth < 400, "the panel window's whole canvas (470 pt) is not the panel: \(depth)")
    }
}
