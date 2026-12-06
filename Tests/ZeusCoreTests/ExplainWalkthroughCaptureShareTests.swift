import Testing
@testable import ZeusCore

@Suite struct ExplainWalkthroughCaptureShareTests {
    private func input(_ purpose: ExplainWalkthroughCaptureShare.Purpose,
                       permission: Bool = true, see: Bool = true, draw: Bool = false,
                       restricted: Bool = false, page: Bool = false, textAnswers: Bool = false,
                       privateLaunch: Bool = true, share: Bool = false, meeting: Bool = false,
                       teleprompter: Bool = false, step: Int? = nil, held: Int? = nil) -> ExplainWalkthroughCaptureShare.Input {
        ExplainWalkthroughCaptureShare.Input(
            purpose: purpose, permissionGranted: permission, seeScreen: see, drawConsent: draw,
            restricted: restricted, pageRoute: page, launchKeepsImagesPrivate: privateLaunch,
            showInScreenSharing: share, textAnswersIt: textAnswers, meetingActive: meeting,
            teleprompterSessionHidden: teleprompter, stepRevision: step, heldRevision: held)
    }

    @Test func permissionOffWithholdsCaptureForExplainAndWalkthrough() {
        let explain = ExplainWalkthroughCaptureShare.path(input(.explain, permission: false, share: true))
        let tour = ExplainWalkthroughCaptureShare.path(input(.walkthrough, permission: false, share: true))
        #expect(explain.capture == false && explain.pixels == .withheld && explain.withhold == .permissionOff)
        #expect(explain.sharesWithModel == false)
        #expect(tour.capture == false && tour.pixels == .withheld && tour.withhold == .permissionOff)
        #expect(tour.sharesWithModel == false)
        #expect(explain.surfacesVisibleInShare && tour.surfacesVisibleInShare)
    }

    @Test func explainKeepsGrantedPixelsOffTheModel() {
        let path = ExplainWalkthroughCaptureShare.path(input(.explain, see: true, draw: true, privateLaunch: true, share: true))
        #expect(path.capture)
        #expect(path.pixels == .local)
        #expect(path.sharesWithModel == false)
        #expect(path.withhold == nil)
        #expect(path.stale == false)
        #expect(path.surfacesVisibleInShare)
    }

    @Test func seeingAndDrawingOffDoesNotCapture() {
        let explain = ExplainWalkthroughCaptureShare.path(input(.explain, see: false, draw: false))
        let tour = ExplainWalkthroughCaptureShare.path(input(.walkthrough, see: false, draw: false))
        #expect(explain.capture == false && explain.pixels == .withheld && explain.withhold == .turnedOff)
        #expect(tour.capture == false && tour.pixels == .withheld && tour.withhold == .turnedOff)
        #expect(explain.sharesWithModel == false && tour.sharesWithModel == false)
    }

    @Test func aRestrictedOrPageTurnCapturesNothing() {
        let restricted = ExplainWalkthroughCaptureShare.path(input(.walkthrough, restricted: true))
        let page = ExplainWalkthroughCaptureShare.path(input(.explain, page: true))
        let answered = ExplainWalkthroughCaptureShare.path(input(.walkthrough, see: false, draw: true, textAnswers: true))
        #expect(restricted.capture == false && restricted.withhold == .notCaptured)
        #expect(page.capture == false && page.pixels == .withheld)
        #expect(answered.capture == false && answered.withhold == .notCaptured)
        #expect(restricted.sharesWithModel == false && page.sharesWithModel == false)
    }

    @Test func walkthroughSharesOnlyWhenTheLaunchKeepsImagesPrivate() {
        let shared = ExplainWalkthroughCaptureShare.path(input(.walkthrough, privateLaunch: true, step: 4, held: 4))
        let blocked = ExplainWalkthroughCaptureShare.path(input(.walkthrough, see: false, draw: true, privateLaunch: false, step: 4, held: 4))
        #expect(shared.capture && shared.pixels == .model && shared.sharesWithModel)
        #expect(shared.stale == false && shared.withhold == nil)
        #expect(blocked.capture && blocked.pixels == .local && blocked.withhold == .imagesBlocked)
        #expect(blocked.sharesWithModel == false)
    }

    @Test func aMismatchedWalkthroughCaptureIsStale() {
        let stale = ExplainWalkthroughCaptureShare.path(input(.walkthrough, step: 5, held: 4))
        let missing = ExplainWalkthroughCaptureShare.path(input(.walkthrough, step: 5, held: nil))
        let fresh = ExplainWalkthroughCaptureShare.path(input(.walkthrough, step: 5, held: 5))
        let explain = ExplainWalkthroughCaptureShare.path(input(.explain, step: 5, held: 1))
        #expect(stale.capture && stale.stale && stale.pixels == .model && stale.sharesWithModel == false)
        #expect(missing.stale && missing.sharesWithModel == false)
        #expect(fresh.stale == false && fresh.sharesWithModel)
        #expect(explain.stale == false && explain.pixels == .local && explain.sharesWithModel == false)
    }

    @Test func aPrivateTeleprompterHidesExplainAndWalkthroughSurfaces() {
        let hidden = ExplainWalkthroughCaptureShare.path(input(.explain, share: true, teleprompter: true))
        let meeting = ExplainWalkthroughCaptureShare.path(input(.walkthrough, share: true, meeting: true))
        let off = ExplainWalkthroughCaptureShare.path(input(.walkthrough, share: false, meeting: true))
        #expect(hidden.surfacesVisibleInShare == false)
        #expect(hidden.capture && hidden.pixels == .local)
        #expect(meeting.surfacesVisibleInShare)
        #expect(off.surfacesVisibleInShare == false)
    }
}
