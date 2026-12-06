import CoreGraphics
import Foundation
import Testing
@testable import ZeusCore

@Suite struct AlertSurfaceFitTests {
    @Test func anIdlePillAlertCoversTheLiftedGlassAndTheRowKeepsItsWords() {
        let body = NotchFootprintRules.closedHeight(.pill, wings: .noWings)
        #expect(body == NotchClosedBodyLayout.slimPillSize.height)
        #expect(body < NotchFootprintRules.closedBarHeight(.pill))

        let screenMaxY: CGFloat = 900
        let drawn = AlertSurfaceFit.hitRect(screenMaxY: screenMaxY, anchorMidX: 700, closedBodyHeight: body, topOffset: 0)
        let glassTop = screenMaxY - AlertSurfaceFit.topInset(closedBodyHeight: body, topOffset: 0)
        let oldTop = screenMaxY - NotchFootprintRules.closedBarHeight(.pill) - AlertSurfaceFit.gapBelowBody
        let bodyBottom = screenMaxY - body
        #expect(drawn.maxY == glassTop + AlertSurfaceFit.hoverLift)
        #expect(drawn.width == AlertSurfaceFit.capsuleWidth)
        #expect(bodyBottom - drawn.maxY == AlertSurfaceFit.gapBelowBody - AlertSurfaceFit.hoverLift)
        #expect(drawn.maxY < bodyBottom)
        // The old target starts 21 pt below the unlifted glass, so the title band is outside it.
        let missed = glassTop - oldTop
        #expect(missed > 16)
        #expect(missed < AlertSurfaceFit.capsuleRestHeight)
        let titleBand = glassTop - 12
        #expect(titleBand > oldTop)
        #expect(drawn.contains(CGPoint(x: drawn.midX, y: titleBand)))
        #expect(!CGRect(x: drawn.minX, y: oldTop - drawn.height, width: drawn.width, height: drawn.height).contains(CGPoint(x: drawn.midX, y: titleBand)))

        #expect(AlertSurfaceFit.rowIcon == 22)
        #expect(AlertSurfaceFit.rowTitleOrigin == 40)
        #expect(AlertSurfaceFit.rowTitleOrigin == AlertSurfaceFit.rowInset + AlertSurfaceFit.rowIcon + AlertSurfaceFit.rowGap)
        #expect(AlertSurfaceFit.tapOpens(depth: 0))
        #expect(!AlertSurfaceFit.tapOpens(depth: 1))
        #expect(AlertSurfaceFit.pageActions == ["Open", "Clear"])
        #expect(AlertSurfaceFit.replyAction == "Reply")

        for actions in [false, true] {
            let row: CGFloat = 360
            let title = AlertSurfaceFit.rowTitleWidth(rowWidth: row, actionsVisible: actions)
            let sum = title + AlertSurfaceFit.rowInset * 2 + AlertSurfaceFit.rowIcon + AlertSurfaceFit.timeColumn
                + AlertSurfaceFit.rowGap * CGFloat(AlertSurfaceFit.rowTitleGaps(actionsVisible: actions))
                + AlertSurfaceFit.rowActionWidth(actionsVisible: actions)
            #expect(sum == row)
            #expect(title > 48)
        }
        #expect(AlertSurfaceFit.rowTitleGaps(actionsVisible: false) == 2)
        #expect(AlertSurfaceFit.rowTitleGaps(actionsVisible: true) == 4)
        #expect(AlertSurfaceFit.rowTitleWidth(rowWidth: 360, actionsVisible: false) > AlertSurfaceFit.rowTitleWidth(rowWidth: 360, actionsVisible: true))
    }

    @Test func aHardwareNotchAndAWingedPillKeepTheBarAndTheLiftStaysBelowTheBody() {
        let hardware = NotchFootprint.hardware(CGSize(width: 200, height: 37))
        let body = NotchFootprintRules.closedHeight(hardware, wings: .noWings)
        #expect(body == NotchFootprintRules.closedBarHeight(hardware))
        let rect = AlertSurfaceFit.hitRect(screenMaxY: 1000, anchorMidX: 500, closedBodyHeight: body, topOffset: 12)
        let bodyBottom = 1000 - 12 - body
        #expect(rect.maxY < bodyBottom)
        #expect(bodyBottom - rect.maxY == AlertSurfaceFit.gapBelowBody - AlertSurfaceFit.hoverLift)
        #expect(AlertSurfaceFit.topInset(closedBodyHeight: body, topOffset: 12) == body + AlertSurfaceFit.gapBelowBody + 12)

        let winged = ClosedWingsFacts(kindIsNone: false, hasLights: true, hasLiveActivity: false, extraWidth: 0)
        #expect(NotchFootprintRules.closedHeight(.pill, wings: winged) == NotchFootprintRules.closedBarHeight(.pill))
    }

    @Test func aLongAlertEndsOnAWordAndTheActionWordsStillFit() {
        #expect(AlertSurfaceFit.actionRowFits(showsReply: true))
        #expect(AlertSurfaceFit.actionRowFits(showsReply: false))
        let width = AlertSurfaceFit.capsuleTextWidth(badgeWidth: 48)
        #expect(width > 120)
        let original = "Failed to compile the notification title without an ending"
        let shown = AlertSurfaceFit.ellipsized(original, width: width)
        #expect(shown.hasSuffix("…"))
        let stem = String(shown.dropLast())
        #expect(original.hasPrefix(stem))
        #expect(original.dropFirst(stem.count).first == " ")
        #expect(!stem.hasSuffix(" "))
        let tight = AlertSurfaceFit.ellipsized("Failed", width: 30)
        #expect(tight == "Fai…")
        #expect(tight != "Faile")
        #expect(tight != "Failed")
        #expect(AlertSurfaceFit.ellipsized("Hi", width: 80) == "Hi")
        #expect(AlertSurfaceFit.ellipsized(original, width: 0) == original)
    }
}
