import CoreGraphics
import Testing
@testable import ZeusCore

struct AlertCardFitTests {
    private let screenMaxY: CGFloat = 900
    private let midX: CGFloat = 720

    private func hit(body: CGFloat, hovered: Bool, card: CGFloat) -> CGRect {
        AlertCardFit.capsuleHit(
            screenMaxY: screenMaxY, anchorMidX: midX, topOffset: 0, bodyHeight: body,
            hovered: hovered, cardHeight: card, width: AlertCardFit.capsuleWidth)
    }

    @Test func acceptAndDismissStayOnTheFullCardAndTheIdlePillHitCoversTheGlass() {
        let quiet = AlertCardFit.notchActions(width: 360, reply: true, hovered: false)
        #expect(quiet.decision == ["Accept", "Dismiss"])
        #expect(quiet.extra.isEmpty)
        #expect(quiet.cardHeight == AlertCardFit.oneRowHeight)

        let pointed = AlertCardFit.notchActions(width: 360, reply: true, hovered: true)
        #expect(pointed.decision == ["Accept", "Dismiss"])
        #expect(pointed.extra == ["Reply", "Snooze"])
        #expect(pointed.cardHeight == AlertCardFit.twoRowHeight)
        #expect(AlertCardFit.decisionFits(contentWidth: 360 - 2 * AlertCardFit.horizontalInset))

        let narrow = AlertCardFit.notchActions(width: 200, reply: false, hovered: true)
        #expect(narrow.decision == ["Accept", "Dismiss"])
        #expect(narrow.extra == ["Snooze"])

        let band = AlertCardFit.titleBand(rowWidth: 280)
        #expect(band.summed == 280)
        #expect(band.inset == AlertCardFit.iconInset)
        #expect(band.icon == AlertCardFit.iconSize)
        #expect(AlertCardFit.titleX == 40)
        #expect(band.title > 0)

        let phrase = AlertCardFit.ellipsized("Build the capsule before lunch", width: 80, characterWidth: 8)
        #expect(phrase == "Build…")
        #expect(!phrase.contains("the"))
        let word = AlertCardFit.ellipsized("Supercalifragilistic", width: 40, characterWidth: 8)
        #expect(word == "Supe…")
        #expect(word.hasSuffix("…"))

        // Idle pill: the drawn body is 9 pt. The old target used a 30 pt bar, so it started below the title.
        let resting = hit(body: 9, hovered: false, card: AlertCardFit.oneRowHeight)
        let legacyTop = screenMaxY - 30 - AlertCardFit.gapUnderBody
        let title = CGPoint(x: midX, y: resting.maxY - 8)
        #expect(resting.contains(title))
        #expect(title.y > legacyTop)

        let lifted = hit(body: 9, hovered: true, card: AlertCardFit.twoRowHeight)
        let inTheLift = CGPoint(x: midX, y: resting.maxY + 1)
        #expect(!resting.contains(inTheLift))
        #expect(lifted.contains(inTheLift))
        let bodyBottom = screenMaxY - 9
        #expect(lifted.maxY < bodyBottom)
        #expect(lifted.maxY == resting.maxY + AlertCardFit.hoverLift)

        // A hardware notch whose body is already at least 30 pt keeps the top it had.
        let hardwareBody = 32 + NotchClosedBodyLayout.belowNotch
        let hardwareBar = max(32, 30) + NotchClosedBodyLayout.belowNotch
        let hardware = hit(body: hardwareBody, hovered: false, card: AlertCardFit.oneRowHeight)
        #expect(hardware.maxY == screenMaxY - hardwareBar - AlertCardFit.gapUnderBody)

        // A winged pill is already 30 pt, so the drawn body and the old bar agree.
        let winged = hit(body: 30, hovered: false, card: AlertCardFit.oneRowHeight)
        #expect(winged.maxY == screenMaxY - 30 - AlertCardFit.gapUnderBody)
    }
}
