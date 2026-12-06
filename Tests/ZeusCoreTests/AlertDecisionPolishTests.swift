import Testing
@testable import ZeusCore

struct AlertDecisionPolishTests {
    @Test func acceptIsTheFilledPrimaryAndDismissStaysQuiet() {
        #expect(AlertDecisionPolish.order == ["Accept", "Dismiss"])
        #expect(AlertDecisionPolish.role(of: "Accept") == .primary)
        #expect(AlertDecisionPolish.role(of: "Dismiss") == .secondary)
        #expect(AlertDecisionPolish.role(of: "Open") == nil)
        #expect(AlertDecisionPolish.role(of: "Clear") == nil)
        #expect(AlertDecisionPolish.primaryFill == "accentDeep")
        #expect(AlertDecisionPolish.primaryText == "cloudPrimary")
        #expect(AlertDecisionPolish.secondaryFill == "quiet")
        #expect(AlertDecisionPolish.secondaryText == "cloudSecondary")
        #expect(AlertDecisionPolish.hint(for: "Accept") == "Opens this alert's app.")
        #expect(AlertDecisionPolish.hint(for: "Dismiss") == "Hides this card here. Notification Center stays as it is.")
        #expect(AlertDecisionPolish.hint(for: "Open") == nil)
        #expect(AlertDecisionPolish.showsWhole("Accept"))
        #expect(AlertDecisionPolish.showsWhole("Dismiss"))
        #expect(!AlertDecisionPolish.showsWhole("Open"))
        #expect(AlertDecisionPolish.dismissWidth > AlertDecisionPolish.acceptWidth)
        #expect(AlertDecisionPolish.buttonHeight >= 28)
        #expect(AlertDecisionPolish.focusRing >= 2)
        #expect(AlertDecisionPolish.pairFits())
        #expect(!AlertDecisionPolish.pairFits(width: 200))
        #expect(AlertDecisionPolish.capsuleActionHeight > AlertDecisionPolish.capsuleRestHeight)
        #expect(AlertDecisionPolish.capsuleActionHeight >= AlertDecisionPolish.buttonHeight * 2 + AlertDecisionPolish.capsuleRestHeight)
        #expect(AlertDecisionPolish.pageRowHeight >= AlertDecisionPolish.buttonHeight + AlertDecisionPolish.pageIcon)
        #expect(AlertDecisionPolish.pressScale(reducedMotion: true) == 1)
        #expect(AlertDecisionPolish.pressScale(reducedMotion: false) == MotionTokens.pressScale)
        #expect(AlertDecisionPolish.pressScale(reducedMotion: false) < 1)
        #expect(AlertDecisionPolish.pressedOpacity < 1)
    }
}
