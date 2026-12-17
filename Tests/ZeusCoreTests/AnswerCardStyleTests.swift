import Foundation
import Testing
@testable import ZeusCore

/// The answer card: style presets, the contrast guard, auto-hide and placement (docs/zeus-plan/ZEUS-LIVE-DESIGN.md section 4).
@Suite("Live answer card")
struct AnswerCardStyleTests {
    @Test func presetsAreDarkLightAndHighContrast() {
        #expect(AnswerCardPreset.allCases.filter { $0 != .custom }.map(\.rawValue) == ["dark", "light", "highContrast"])
    }

    @Test func everyPresetPassesFourPointFiveToOneAndHighContrastPassesSeven() {
        for preset in AnswerCardPreset.allCases where preset != .custom {
            let style = AnswerCardStyle.preset(preset)
            #expect(style.contrastRatio >= 4.5, "\(preset)")
            #expect(!style.isLowContrast)
        }
        #expect(AnswerCardStyle.preset(.highContrast).contrastRatio >= 7)
    }

    @Test func aLowContrastCustomStyleRaisesTheRimAndNeverChangesTheUsersColours() {
        var style = AnswerCardStyle.preset(.dark)
        style.preset = .custom
        style.textColor = LiveColor(red: 0.55, green: 0.55, blue: 0.55)
        style.backgroundColor = LiveColor(red: 0.5, green: 0.5, blue: 0.5)
        #expect(style.isLowContrast)
        #expect(style.rimStrength == 1.0)
        #expect(style.lowContrastHint == "Low contrast")
        #expect(style.textColor == LiveColor(red: 0.55, green: 0.55, blue: 0.55), "the user's choice is never overridden")
        #expect(style.backgroundColor == LiveColor(red: 0.5, green: 0.5, blue: 0.5))
    }

    @Test func aGoodStyleKeepsTheNormalRimAndShowsNoHint() {
        let style = AnswerCardStyle.preset(.light)
        #expect(style.rimStrength < 1.0)
        #expect(style.lowContrastHint == nil)
    }

    @Test func translucencyIsJudgedAgainstTheWorstBackdrop() {
        var style = AnswerCardStyle.preset(.dark)
        style.backgroundOpacity = 1.0
        let solid = style.contrastRatio
        style.backgroundOpacity = 0.4
        #expect(style.contrastRatio < solid, "a see-through dark card over a white page reads worse")
    }

    @Test func opacityIsClampedFortyToOneHundredPercent() {
        var style = AnswerCardStyle.preset(.dark)
        style.backgroundOpacity = 0.1
        #expect(style.clamped.backgroundOpacity == 0.4)
        style.backgroundOpacity = 3
        #expect(style.clamped.backgroundOpacity == 1.0)
    }

    @Test func fontsAndSizesFollowTheDesign() {
        #expect(AnswerCardFont.allCases.map(\.rawValue) == ["system", "rounded", "serif", "mono", "zeusDisplay"])
        #expect(AnswerCardSize.allCases.map(\.rawValue) == ["small", "medium", "large"])
        #expect(AnswerCardSize.small.points < AnswerCardSize.medium.points && AnswerCardSize.medium.points < AnswerCardSize.large.points)
    }

    @Test func theStyleSurvivesAJSONRoundTrip() throws {
        var style = AnswerCardStyle.preset(.light)
        style.preset = .custom
        style.font = .serif
        style.size = .large
        let data = try JSONEncoder().encode(style)
        #expect(try JSONDecoder().decode(AnswerCardStyle.self, from: data) == style)
    }

    // MARK: Auto-hide

    @Test func autoHideIsSixSecondsPlusSixtyMillisecondsPerCharacterCappedAtThirty() {
        #expect(AnswerCardTiming.autoHideSeconds(characterCount: 0) == 6)
        #expect(abs(AnswerCardTiming.autoHideSeconds(characterCount: 100) - 12) < 1e-9)
        #expect(AnswerCardTiming.autoHideSeconds(characterCount: 10_000) == 30)
    }

    @Test func hoveringPausesTheTimerAndPinDisablesIt() {
        var card = AnswerCardLifecycle(characterCount: 100, shownAtMs: 0)
        #expect(!card.isExpired(atMs: 11_000))
        #expect(card.isExpired(atMs: 12_000))
        card.hoverBegan(atMs: 5_000)
        #expect(!card.isExpired(atMs: 60_000), "paused while hovered")
        card.hoverEnded(atMs: 20_000)
        #expect(!card.isExpired(atMs: 26_000), "7 s were left when the hover began")
        #expect(card.isExpired(atMs: 27_000))
        card.togglePin()
        #expect(card.pinned)
        #expect(!card.isExpired(atMs: 1_000_000))
        card.togglePin()
        #expect(!card.pinned)
    }

    @Test func aNewAnswerReplacesUnpinnedCardsAndKeepsPinnedOnes() {
        var deck = AnswerCardDeck()
        let first = deck.present(text: "one", atMs: 0)
        let second = deck.present(text: "two", atMs: 10)
        #expect(deck.cards.map(\.id) == [second])
        #expect(!deck.cards.contains { $0.id == first })
        deck.togglePin(second)
        let third = deck.present(text: "three", atMs: 20)
        #expect(Set(deck.cards.map(\.id)) == [second, third])
        deck.close(second)
        #expect(deck.cards.map(\.id) == [third])
    }

    // MARK: Placement

    private let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
    private let cardSize = CGSize(width: 320, height: 140)

    @Test func theCardSitsBesideTheTargetAndNeverCoversIt() {
        let target = CGRect(x: 600, y: 400, width: 200, height: 60)
        let frame = AnswerCardPlacement.frame(size: cardSize, target: target, avoid: [], screen: screen)
        #expect(!frame.intersects(target))
        #expect(screen.contains(frame))
    }

    @Test func theCardAvoidsTheReviewCardToo() {
        let target = CGRect(x: 600, y: 400, width: 200, height: 60)
        let review = CGRect(x: 820, y: 380, width: 340, height: 200)
        let frame = AnswerCardPlacement.frame(size: cardSize, target: target, avoid: [review], screen: screen)
        #expect(!frame.intersects(target) && !frame.intersects(review))
    }

    @Test func withoutATargetTheCardGoesToTheLowerRight() {
        let frame = AnswerCardPlacement.frame(size: cardSize, target: nil, avoid: [], screen: screen)
        #expect(frame.maxX > screen.maxX - 60)
        #expect(frame.minY < screen.minY + 60)
        #expect(screen.contains(frame))
    }

    @Test func aTargetInTheLowerRightPushesTheCardClear() {
        let target = CGRect(x: 1200, y: 30, width: 200, height: 60)
        let frame = AnswerCardPlacement.frame(size: cardSize, target: target, avoid: [], screen: screen)
        #expect(!frame.intersects(target))
        #expect(screen.contains(frame))
    }

    @Test func thePositionIsRememberedPerDisplay() throws {
        var store = AnswerCardPositionStore()
        store.remember(CGPoint(x: 10, y: 20), displayID: 1)
        store.remember(CGPoint(x: 700, y: 80), displayID: 2)
        #expect(store.position(displayID: 1) == CGPoint(x: 10, y: 20))
        #expect(store.position(displayID: 2) == CGPoint(x: 700, y: 80))
        #expect(store.position(displayID: 3) == nil)
        let data = try JSONEncoder().encode(store)
        #expect(try JSONDecoder().decode(AnswerCardPositionStore.self, from: data) == store)
    }

    @Test func aRememberedPositionIsClampedBackOnScreen() {
        let clamped = AnswerCardPlacement.clamped(origin: CGPoint(x: 5_000, y: -400), size: cardSize, screen: screen)
        #expect(screen.contains(CGRect(origin: clamped, size: cardSize)))
    }

    // MARK: Review findings

    @Test func theCardsOwnChromeNeverTakesALowContrastColour() {
        var style = AnswerCardStyle.preset(.dark)
        style.textColor = style.backgroundColor
        #expect(style.isLowContrast)
        let chrome = style.chromeColor
        let overWhite = style.backgroundColor.composited(alpha: style.clamped.backgroundOpacity, over: .white)
        let overBlack = style.backgroundColor.composited(alpha: style.clamped.backgroundOpacity, over: .black)
        #expect(LiveColor.contrast(chrome, overWhite) >= AnswerCardStyle.minimumContrast)
        #expect(LiveColor.contrast(chrome, overBlack) >= AnswerCardStyle.minimumContrast)
        #expect(chrome != style.textColor)
        var light = AnswerCardStyle.preset(.light)
        light.textColor = light.backgroundColor
        #expect(light.chromeColor == .black, "dark chrome on a light card")
    }

    @Test func aRememberedPositionOnTheReviewCardFallsBackToTheAutomaticPlace() {
        let remembered = CGPoint(x: 600, y: 300)
        let free = AnswerCardPlacement.placed(remembered: remembered, size: cardSize, target: nil, avoid: [], screen: screen)
        #expect(free.origin == remembered, "nothing in the way: the person's place stands")
        let review = CGRect(x: 580, y: 280, width: 360, height: 200)
        let moved = AnswerCardPlacement.placed(remembered: remembered, size: cardSize, target: nil, avoid: [review], screen: screen)
        #expect(!moved.intersects(review))
        #expect(screen.contains(moved))
        let none = AnswerCardPlacement.placed(remembered: nil, size: cardSize, target: nil, avoid: [review], screen: screen)
        #expect(none == AnswerCardPlacement.frame(size: cardSize, target: nil, avoid: [review], screen: screen))
    }
}
