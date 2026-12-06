import CoreGraphics
import Foundation
import Testing
@testable import ZeusCore

/// Layout math for the full-width icon row, the click-grow on every icon, and the Home drop.
/// These checks do not draw the notch and are not on-screen acceptance.
@Suite("Top bar icon row")
struct TopBarIconRowTests {
    @Test func iconsShareTheFullWidthAndTheLastOneIsPlaced() {
        let sizes = [CGFloat(30), 30, 30]
        let width: CGFloat = 300
        let edge = TopBarIconRow.edgeSlack(icon: 30)
        let origins = TopBarIconRow.origins(sizes: sizes, width: width, edge: edge)
        #expect(origins.count == 3)
        #expect(abs(Double(origins[0] - edge)) < 0.001)
        let gap = origins[1] - origins[0] - 30
        #expect(abs(Double(gap - (origins[2] - origins[1] - 30))) < 0.001)
        #expect(gap > 0)
        let lastTrailing = origins[2] + 30
        #expect(abs(Double(lastTrailing - (width - edge))) < 0.001)
    }

    @Test func oneIconIsCentred() {
        let origins = TopBarIconRow.origins(sizes: [40], width: 200, edge: 4)
        #expect(origins == [80])
    }

    @Test func aRowThatDoesNotFitStillPlacesTheLastIcon() {
        let origins = TopBarIconRow.origins(sizes: [100, 100, 100], width: 200, edge: 4)
        #expect(origins.count == 3)
        #expect(origins[0] == 4)
        #expect(origins[2] == 204)
    }

    @Test func anUnusableWidthStillReturnsOneOriginPerIcon() {
        #expect(TopBarIconRow.origins(sizes: [10, 10], width: 0, edge: 4) == [0, 0])
        #expect(TopBarIconRow.origins(sizes: [10], width: .nan, edge: 4) == [0])
        #expect(TopBarIconRow.origins(sizes: [], width: 200, edge: 4).isEmpty)
    }

    @Test func everyIconGrowsOnClickIncludingTheLast() {
        let count = 6
        let last = count - 1
        #expect(TopBarIconRow.growScale > 1)
        #expect(TopBarIconRow.growScale != CGFloat(MotionTokens.pressScale))
        #expect(TopBarIconRow.clickScale(index: 0, count: count, pressed: true, reduceMotion: false) == TopBarIconRow.growScale)
        #expect(TopBarIconRow.clickScale(index: last, count: count, pressed: true, reduceMotion: false) == TopBarIconRow.growScale)
        #expect(TopBarIconRow.clickScale(index: last, count: count, pressed: true, reduceMotion: true) == 1)
        #expect(TopBarIconRow.clickScale(index: last, count: count, pressed: false, reduceMotion: false) == 1)
        #expect(TopBarIconRow.clickScale(index: count, count: count, pressed: true, reduceMotion: false) == 1)
        #expect(TopBarIconRow.clickScale(index: -1, count: count, pressed: true, reduceMotion: false) == 1)
    }

    @Test func theEdgeSlackCoversHalfTheGrow() {
        let icon: CGFloat = 30
        let slack = TopBarIconRow.edgeSlack(icon: icon)
        #expect(abs(Double(slack - icon * (TopBarIconRow.growScale - 1) / 2)) < 0.001)
        #expect(TopBarIconRow.edgeSlack(icon: 0) == 0)
        #expect(TopBarIconRow.edgeSlack(icon: .nan) == 0)
    }

    @Test func homeDropsAboutTwoPercentOfTheScreenAndOtherHeightsStayPut() {
        #expect(TopBarIconRow.homeDropFraction == 0.02)
        let reference: CGFloat = 1117
        let drop = TopBarIconRow.homeDrop(screenHeight: reference)
        #expect(abs(Double(drop - 22.3)) < 0.001)
        #expect(abs(Double(drop / reference - 0.02)) < 0.001)
        #expect(TopBarIconRow.homeDrop(screenHeight: 900) == 18)
        #expect(TopBarIconRow.homeDrop(screenHeight: 0) == 0)
        #expect(TopBarIconRow.homeDrop(screenHeight: -20) == 0)
        #expect(TopBarIconRow.homeDrop(screenHeight: .nan) == 0)
        #expect(TopBarIconRow.homeDrop(screenHeight: .infinity) == 0)
    }
}
