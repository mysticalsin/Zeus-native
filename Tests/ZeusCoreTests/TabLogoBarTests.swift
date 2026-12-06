import Foundation
import Testing
@testable import ZeusCore

@Suite struct TabLogoBarTests {
    /// A hundred equal logos cannot share one packed edge. The first ones that stay apart
    /// run from the leading edge of the bar to the trailing edge.
    @Test func oneHundredLogosKeepTheFirstDistinctMarksAcrossTheFullBar() {
        let widths = Array(repeating: 16.0, count: 100)
        let bar = 400.0
        let gap = 8.0
        let slots = TabLogoBar.place(widths: widths, bar: bar, gap: gap)
        #expect(slots.count == 17)
        #expect(slots.map(\.index) == Array(0..<17))
        #expect(slots.first?.x == 0)
        let last = slots[slots.count - 1]
        #expect(abs((last.x + last.width) - bar) < 0.001)
        #expect(slots.allSatisfy { $0.width == 16 })
        for pair in zip(slots, slots.dropFirst()) {
            #expect(pair.1.x + 0.001 >= pair.0.x + pair.0.width + gap)
        }
    }

    /// Spare width is shared, so the first marks do not stay in a tight cluster that reads as one.
    @Test func extraRoomSpreadsTheFirstLogosFromEdgeToEdge() {
        let slots = TabLogoBar.place(widths: [16, 16, 16], bar: 400, gap: 8)
        #expect(slots.map(\.index) == [0, 1, 2])
        #expect(slots[0].x == 0)
        #expect(abs(slots[1].x - 192) < 0.001)
        #expect(abs(slots[2].x - 384) < 0.001)
        #expect(abs((slots[2].x + slots[2].width) - 400) < 0.001)
        let opened = slots[1].x - (slots[0].x + slots[0].width)
        #expect(abs(opened - 176) < 0.001)
        #expect(opened > 8)
        let trailing = slots[2].x - (slots[1].x + slots[1].width)
        #expect(abs(trailing - opened) < 0.001)
    }

    @Test func oneLogoSitsInTheMiddleOfTheBar() {
        let slots = TabLogoBar.place(widths: [18], bar: 200, gap: 8)
        #expect(slots.count == 1)
        #expect(abs(slots[0].x - 91) < 0.001)
        #expect(slots[0].width == 18)
        #expect(slots[0].index == 0)
    }

    @Test func aNarrowBarDropsTheTailAndStillSpans() {
        let slots = TabLogoBar.place(widths: [40, 40, 40], bar: 100, gap: 10)
        #expect(slots.map(\.index) == [0, 1])
        #expect(slots[0].x == 0)
        #expect(abs((slots[1].x + slots[1].width) - 100) < 0.001)
        #expect(slots[1].x + 0.001 >= slots[0].x + slots[0].width + 10)
    }

    /// A logo that does not fit ends the prefix. A narrower mark after it is not pulled into the hole.
    @Test func aLaterNarrowLogoIsNotPulledForward() {
        let slots = TabLogoBar.place(widths: [40, 90, 10], bar: 100, gap: 8)
        #expect(slots.map(\.index) == [0])
        #expect(abs(slots[0].x - 30) < 0.001)
        #expect(slots[0].width == 40)
    }

    @Test func aNonFiniteBarPlacesNothing() {
        #expect(TabLogoBar.place(widths: [10, 10], bar: .nan, gap: 8).isEmpty)
        #expect(TabLogoBar.place(widths: [10], bar: .infinity, gap: 8).isEmpty)
        #expect(TabLogoBar.place(widths: [], bar: 100, gap: 8).isEmpty)
        #expect(TabLogoBar.place(widths: [80], bar: 40, gap: 8).isEmpty)
        #expect(TabLogoBar.place(widths: [90, 10], bar: 50, gap: 4).isEmpty)
        let stopped = TabLogoBar.place(widths: [10, .nan, 10], bar: 100, gap: 8)
        #expect(stopped.count == 1)
        #expect(stopped[0].index == 0)
        #expect(abs(stopped[0].x - 45) < 0.001)
    }
}
