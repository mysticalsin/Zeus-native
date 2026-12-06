import Testing
@testable import ZeusCore

@Suite struct TabLogoSpacingTests {
    /// A hundred equal logos do not pack onto the leading edge. The first sixteen that stay
    /// apart run across the bar, and the first pair keeps a wider gap than the logos after it.
    @Test func theFirstTwoLogosStayFurtherApartThanTheRest() {
        let widths = Array(repeating: 16.0, count: 100)
        let bar = 400.0
        let slots = TabLogoSpacing.place(widths: widths, bar: bar)
        #expect(TabLogoSpacing.firstPairGap > TabLogoSpacing.minimumGap)
        #expect(TabLogoSpacing.firstPairGap == 14)
        #expect(TabLogoSpacing.minimumGap == 8)
        #expect(slots.count == 16)
        #expect(slots.map(\.index) == Array(0..<16))
        #expect(slots.first?.x == 0)
        let last = slots[slots.count - 1]
        #expect(abs((last.x + last.width) - bar) < 0.001)
        #expect(slots.allSatisfy { $0.width == 16 })
        let gaps = zip(slots, slots.dropFirst()).map { pair in
            pair.1.x - (pair.0.x + pair.0.width)
        }
        #expect(gaps[0] + 0.001 >= TabLogoSpacing.firstPairGap)
        #expect(gaps.dropFirst().allSatisfy { $0 + 0.001 >= TabLogoSpacing.minimumGap })
        let later = gaps.dropFirst().min() ?? 0
        #expect(gaps[0] + 0.001 >= later + (TabLogoSpacing.firstPairGap - TabLogoSpacing.minimumGap))
    }

    @Test func homeGridAndTilingWindowStayDistinctMarks() {
        #expect(FirstTabMarks.distinct(FirstTabMarks.homeSymbol, FirstTabMarks.tilingSymbol))
        #expect(FirstTabMarks.homeSymbol == "square.grid.2x2.fill")
        #expect(FirstTabMarks.tilingSymbol == "macwindow.on.rectangle")
        #expect(!FirstTabMarks.distinct(FirstTabMarks.homeSymbol, "square.grid.2x2"))
        #expect(!FirstTabMarks.distinct(FirstTabMarks.homeSymbol, FirstTabMarks.homeSymbol))
        #expect(FirstTabMarks.ink(symbol: FirstTabMarks.homeSymbol, position: 0) == .heavy)
        #expect(FirstTabMarks.ink(symbol: FirstTabMarks.tilingSymbol, position: 1) == .linear)
        #expect(FirstTabMarks.ink(symbol: FirstTabMarks.tilingSymbol, position: 0) == .heavy)
        #expect(FirstTabMarks.ink(symbol: FirstTabMarks.homeSymbol, position: 1) == .heavy)
        #expect(FirstTabMarks.ink(symbol: "music.note", position: 1) == .heavy)
    }

    @Test func theSelectedPageStaysOnTheBar() {
        let slots = TabLogoSpacing.place(widths: Array(repeating: 40, count: 8), bar: 200, selected: 6)
        #expect(slots.map(\.index) == [0, 1, 2, 6])
        #expect(slots.first?.x == 0)
        let last = slots[slots.count - 1]
        #expect(abs((last.x + last.width) - 200) < 0.001)
        let firstGap = slots[1].x - (slots[0].x + slots[0].width)
        #expect(firstGap + 0.001 >= TabLogoSpacing.firstPairGap)
    }

    @Test func aBarThatCannotHoldHomePlacesNothing() {
        #expect(TabLogoSpacing.place(widths: [80, 10], bar: 40, selected: 1).isEmpty)
        #expect(TabLogoSpacing.place(widths: [80], bar: 40).isEmpty)
        #expect(TabLogoSpacing.place(widths: [], bar: 100).isEmpty)
        #expect(TabLogoSpacing.place(widths: [10, 10], bar: .nan).isEmpty)
        #expect(TabLogoSpacing.place(widths: [10], bar: .infinity).isEmpty)
        let alone = TabLogoSpacing.place(widths: [18], bar: 200)
        #expect(alone.count == 1)
        #expect(abs(alone[0].x - 91) < 0.001)
    }

    @Test func aBrokenWidthDoesNotPullALaterLogoForward() {
        let stopped = TabLogoSpacing.place(widths: [30, .nan, 30], bar: 200, selected: 2)
        #expect(stopped.count == 1)
        #expect(stopped[0].index == 0)
        let besideHome = TabLogoSpacing.place(widths: [40, 40, 40], bar: 50, selected: 2)
        #expect(besideHome.map(\.index) == [0])
    }
}
