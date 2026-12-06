import Foundation
import Testing
@testable import ZeusCore

/// Click-through is a decision over the overlay's role. The type does not read a window or a pointer.
@Suite("Overlay click-through")
struct OverlayClickThroughTests {
    @Test func aPassiveOverlayNeverTakesThePointer() {
        let decision = OverlayClickThrough.decision(.passive)
        #expect(decision.ignoresMouseEvents)
        #expect(decision.canBecomeKey == false)
        #expect(decision.canBecomeMain == false)
        #expect(OverlayClickThrough.claimsPointer(.passive) == false)
    }

    @Test func inkTakesThePointerOnlyWhileAStrokeIsCaptured() {
        let idle = OverlayClickThrough.decision(.ink(capturing: false))
        let drawing = OverlayClickThrough.decision(.ink(capturing: true))
        #expect(idle.ignoresMouseEvents && idle.canBecomeKey == false && idle.canBecomeMain == false)
        #expect(drawing.ignoresMouseEvents == false && drawing.canBecomeKey == false && drawing.canBecomeMain == false)
        #expect(OverlayClickThrough.claimsPointer(.ink(capturing: false)) == false)
        #expect(OverlayClickThrough.claimsPointer(.ink(capturing: true)))
        let closed = OverlayClickThrough.decision(.notch(takesMouse: false))
        let open = OverlayClickThrough.decision(.notch(takesMouse: true))
        #expect(closed.ignoresMouseEvents && closed.canBecomeKey == false)
        #expect(open.ignoresMouseEvents == false && open.canBecomeMain == false)
    }

    @Test func restoringAPassiveOverlayStaysClickThrough() {
        #expect(OverlayClickThrough.restoredIgnoresMouseEvents(kind: .passive, remembered: false))
        #expect(OverlayClickThrough.restoredIgnoresMouseEvents(kind: .ink(capturing: false), remembered: false))
        #expect(OverlayClickThrough.restoredIgnoresMouseEvents(kind: .ink(capturing: true), remembered: true) == false)
        #expect(OverlayClickThrough.restoredIgnoresMouseEvents(kind: .notch(takesMouse: true), remembered: true) == false)
    }
}
