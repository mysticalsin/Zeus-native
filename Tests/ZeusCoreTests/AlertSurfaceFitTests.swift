import CoreGraphics
import Foundation
import Testing
@testable import ZeusCore

@Suite struct AlertSurfaceFitTests {
    @Test func anIdlePillAlertSitsOnTheDrawnBodyAndARowIconFillsTheGap() {
        let body = NotchFootprintRules.closedHeight(.pill, wings: .noWings)
        #expect(body == NotchClosedBodyLayout.slimPillSize.height)
        #expect(body < NotchFootprintRules.closedBarHeight(.pill))

        let screenMaxY: CGFloat = 900
        let drawn = AlertSurfaceFit.hitRect(screenMaxY: screenMaxY, anchorMidX: 700, closedBodyHeight: body, topOffset: 0)
        let oldTop = screenMaxY - NotchFootprintRules.closedBarHeight(.pill) - AlertSurfaceFit.gapBelowBody
        #expect(drawn.maxY == screenMaxY - body - AlertSurfaceFit.gapBelowBody)
        #expect(drawn.width == AlertSurfaceFit.capsuleWidth)
        #expect(drawn.maxY - oldTop == NotchFootprintRules.closedBarHeight(.pill) - body)
        // The old target starts 21 pt below the drawn top, so the title band is outside it,
        // while the lower part of the 64 pt card still overlaps that target.
        let missed = drawn.maxY - oldTop
        #expect(missed > 16)
        #expect(missed < AlertSurfaceFit.capsuleRestHeight)
        #expect(oldTop > drawn.maxY - AlertSurfaceFit.capsuleRestHeight)

        #expect(AlertSurfaceFit.rowIcon == 22)
        #expect(AlertSurfaceFit.rowTitleOrigin == 40)
        #expect(AlertSurfaceFit.rowTitleOrigin == AlertSurfaceFit.rowInset + AlertSurfaceFit.rowIcon + AlertSurfaceFit.rowGap)
        #expect(AlertSurfaceFit.tapOpens(depth: 0))
        #expect(!AlertSurfaceFit.tapOpens(depth: 1))
        #expect(AlertSurfaceFit.pageActions == ["Open", "Clear"])
    }

    @Test func aHardwareNotchAlertKeepsTheSameTopAsTheBar() {
        let hardware = NotchFootprint.hardware(CGSize(width: 200, height: 37))
        let body = NotchFootprintRules.closedHeight(hardware, wings: .noWings)
        #expect(body == NotchFootprintRules.closedBarHeight(hardware))
        #expect(AlertSurfaceFit.topInset(closedBodyHeight: body, topOffset: 12) == body + AlertSurfaceFit.gapBelowBody + 12)
    }

    @Test func aLongAlertEllipsizesAndTheActionWordsStillFit() {
        #expect(AlertSurfaceFit.actionRowFits(showsReply: true))
        #expect(AlertSurfaceFit.actionRowFits(showsReply: false))
        let width = AlertSurfaceFit.capsuleTextWidth(badgeWidth: 48)
        #expect(width > 120)
        let shown = AlertSurfaceFit.ellipsized("Failed to compile the notification title without an ending", width: width)
        #expect(shown.hasSuffix("…"))
        #expect(shown.count < "Failed to compile the notification title without an ending".count)
        let tight = AlertSurfaceFit.ellipsized("Failed", width: AlertSurfaceFit.characterWidth * 4)
        #expect(tight.hasSuffix("…"))
        #expect(tight != "Faile")
        #expect(tight != "Failed")
        #expect(AlertSurfaceFit.ellipsized("Hi", width: 80) == "Hi")
        #expect(AlertSurfaceFit.rowTitleGaps(actionsVisible: false) == 2)
        #expect(AlertSurfaceFit.rowTitleGaps(actionsVisible: true) == 4)
        #expect(AlertSurfaceFit.rowTitleWidth(rowWidth: 320, actionsVisible: true) > 48)
        #expect(AlertSurfaceFit.rowTitleWidth(rowWidth: 320, actionsVisible: false) > AlertSurfaceFit.rowTitleWidth(rowWidth: 320, actionsVisible: true))
    }
}
