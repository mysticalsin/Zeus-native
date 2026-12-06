import CoreGraphics
import Foundation
import Testing
@testable import ZeusCore

@Suite struct AlertCardChromeTests {
    @Test func aFullAlertCardKeepsAcceptAndDismissInsideTheCard() {
        #expect(AlertCardChrome.pair == ["Accept", "Dismiss"])
        #expect(AlertCardChrome.decisionRowFits())
        #expect(AlertCardChrome.acceptButtonWidth >= 72)
        #expect(AlertCardChrome.dismissButtonWidth > AlertCardChrome.acceptButtonWidth)

        let shortPage = AlertCardChrome.pageHeight(title: "Mail", body: "One line")
        let longBody = String(repeating: "word ", count: 40)
        let fullPage = AlertCardChrome.pageHeight(title: "Mail", body: longBody)
        #expect(fullPage > shortPage)
        #expect(shortPage > AlertCardChrome.verticalPadding * 2 + AlertCardChrome.buttonHeight)
        #expect(AlertCardChrome.wrappedLines(longBody, limit: AlertCardChrome.maxBodyLines) == AlertCardChrome.maxBodyLines)

        let rest = AlertCardChrome.capsuleHeight(title: "Build failed", body: longBody, showsActions: false)
        let acted = AlertCardChrome.capsuleHeight(title: "Build failed", body: longBody, showsActions: true)
        let buttonRows = AlertCardChrome.buttonHeight * 2 + AlertCardChrome.contentGap * 2
        #expect(rest > 64)
        #expect(acted >= rest + buttonRows)
        #expect(acted > 104)

        let shown = AlertCardChrome.ellipsized("Failed", maxCharacters: 5)
        #expect(shown == "Fail…")
        #expect(shown != "Faile")
        #expect(shown != "Failed")
        #expect(AlertCardChrome.ellipsized("Hi", maxCharacters: 8) == "Hi")

        let cards = [
            AlertCardMeasure(title: "Front", body: longBody),
            AlertCardMeasure(title: "Second", body: "Short"),
            AlertCardMeasure(title: "Third", body: "Short"),
        ]
        let stack = AlertCardChrome.stackHeight(cards, showsActions: true)
        #expect(stack >= acted + AlertCardChrome.fanStep * 2)
        #expect(AlertCardChrome.stackHeight([], showsActions: true) == 0)
    }

    @Test func theStackHangsFromTheDrawnBodySoTheFullCardCanBeClicked() {
        let body = NotchFootprintRules.closedHeight(.pill, wings: .noWings)
        #expect(body == NotchClosedBodyLayout.slimPillSize.height)
        #expect(body < NotchFootprintRules.closedBarHeight(.pill))

        let screenMaxY: CGFloat = 900
        let height = AlertCardChrome.capsuleHeight(title: "Build failed", body: String(repeating: "w", count: 80), showsActions: true)
        let drawn = AlertCardChrome.hitRect(screenMaxY: screenMaxY, anchorMidX: 700, closedBodyHeight: body,
                                            topOffset: 0, height: height)
        let oldTop = screenMaxY - NotchFootprintRules.closedBarHeight(.pill) - AlertCardChrome.gapBelowBody
        #expect(drawn.maxY == screenMaxY - body - AlertCardChrome.gapBelowBody)
        #expect(drawn.width == AlertCardChrome.cardWidth)
        #expect(drawn.height == height)
        #expect(drawn.maxY - oldTop == NotchFootprintRules.closedBarHeight(.pill) - body)
        #expect(drawn.maxY - oldTop > 16)
    }
}
