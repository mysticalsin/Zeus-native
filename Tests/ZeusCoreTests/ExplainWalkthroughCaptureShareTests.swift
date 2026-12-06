import Foundation
import Testing
@testable import ZeusCore

@Suite struct ExplainWalkthroughCaptureShareTests {
    private func input(_ purpose: ExplainWalkthroughCaptureShare.Purpose,
                       permission: Bool = true, see: Bool = true, draw: Bool = false,
                       restricted: Bool = false, page: Bool = false, textAnswers: Bool = false,
                       privateLaunch: Bool = true, share: Bool = false, meeting: Bool = false,
                       teleprompter: Bool = false, pixels: Bool = false,
                       capture: Int? = 1, held: Int? = 1,
                       words: [ExplainWalkthroughCaptureShare.Word] = []) -> ExplainWalkthroughCaptureShare.Input {
        ExplainWalkthroughCaptureShare.Input(
            purpose: purpose, permissionGranted: permission, seeScreen: see, drawConsent: draw,
            restricted: restricted, pageRoute: page, launchKeepsImagesPrivate: privateLaunch,
            showInScreenSharing: share, textAnswersIt: textAnswers, meetingActive: meeting,
            teleprompterSessionHidden: teleprompter, pixelsAuthorized: pixels,
            captureRevision: capture, heldRevision: held, words: words)
    }

    private func word(_ id: String, _ text: String, zeus: Bool = false) -> ExplainWalkthroughCaptureShare.Word {
        ExplainWalkthroughCaptureShare.Word(id: id, text: text, fromZeusSurface: zeus)
    }

    @Test func permissionOffWithholdsCaptureForExplainAndWalkthrough() {
        let explain = ExplainWalkthroughCaptureShare.path(input(.explain, permission: false, share: true))
        let tour = ExplainWalkthroughCaptureShare.path(input(.walkthrough, permission: false, share: true, pixels: true))
        #expect(explain.mayCapture == false && explain.pixels == .withheld && explain.withhold == .permissionOff)
        #expect(explain.sharesWithModel == false && explain.current == false)
        #expect(explain.dropImageBytes)
        #expect(tour.mayCapture == false && tour.pixels == .withheld && tour.withhold == .permissionOff)
        #expect(tour.sharesWithModel == false)
        #expect(explain.surfacesVisibleInShare && tour.surfacesVisibleInShare)
        #expect(ExplainWalkthroughCaptureShare.imageBytes(Data([1, 2, 3]), path: explain).isEmpty)
    }

    @Test func explainKeepsGrantedPixelsOffTheModel() {
        let path = ExplainWalkthroughCaptureShare.path(input(.explain, see: true, draw: true, privateLaunch: true, share: true, pixels: true))
        #expect(path.mayCapture && path.current)
        #expect(path.pixels == .local)
        #expect(path.sharesWithModel == false)
        #expect(path.dropImageBytes)
        #expect(path.withhold == nil)
        #expect(path.stale == false)
        #expect(path.replacesShotsOnStep == false)
        #expect(path.surfacesVisibleInShare)
    }

    @Test func seeingAndDrawingOffDoesNotCapture() {
        let explain = ExplainWalkthroughCaptureShare.path(input(.explain, see: false, draw: false))
        let tour = ExplainWalkthroughCaptureShare.path(input(.walkthrough, see: false, draw: false))
        #expect(explain.mayCapture == false && explain.pixels == .withheld && explain.withhold == .turnedOff)
        #expect(tour.mayCapture == false && tour.pixels == .withheld && tour.withhold == .turnedOff)
        #expect(explain.sharesWithModel == false && tour.sharesWithModel == false)
    }

    @Test func aRestrictedOrPageTurnCapturesNothing() {
        let restricted = ExplainWalkthroughCaptureShare.path(input(.walkthrough, restricted: true, pixels: true))
        let page = ExplainWalkthroughCaptureShare.path(input(.explain, page: true))
        let answered = ExplainWalkthroughCaptureShare.path(input(.walkthrough, see: false, draw: true, textAnswers: true))
        #expect(restricted.mayCapture == false && restricted.withhold == .notCaptured)
        #expect(page.mayCapture == false && page.pixels == .withheld)
        #expect(answered.mayCapture == false && answered.withhold == .notCaptured)
        #expect(restricted.sharesWithModel == false && page.sharesWithModel == false)
    }

    @Test func walkthroughSharesPixelsOnlyWhenTheLaunchIsPrivateAndAttachmentIsAuthorized() {
        let shared = ExplainWalkthroughCaptureShare.path(input(.walkthrough, privateLaunch: true, pixels: true, capture: 4, held: 4))
        let unauthorized = ExplainWalkthroughCaptureShare.path(input(.walkthrough, privateLaunch: true, pixels: false, capture: 4, held: 4))
        let persisted = ExplainWalkthroughCaptureShare.path(input(.walkthrough, see: false, draw: true, privateLaunch: false, pixels: true, capture: 4, held: 4))
        #expect(shared.mayCapture && shared.pixels == .model && shared.sharesWithModel)
        #expect(shared.dropImageBytes == false && shared.stale == false && shared.withhold == nil)
        #expect(ExplainWalkthroughCaptureShare.imageBytes(Data([9]), path: shared) == Data([9]))
        #expect(unauthorized.mayCapture && unauthorized.pixels == .local && unauthorized.sharesWithModel == false)
        #expect(unauthorized.dropImageBytes && unauthorized.withhold == nil)
        #expect(persisted.mayCapture && persisted.pixels == .local && persisted.withhold == .imagesBlocked)
        #expect(persisted.sharesWithModel == false)
    }

    @Test func aMismatchedWalkthroughCaptureIsStaleAndIsNotTheCurrentControl() {
        let stale = ExplainWalkthroughCaptureShare.path(input(.walkthrough, pixels: true, capture: 5, held: 4,
                                                              words: [word("share", "Share")]))
        let missing = ExplainWalkthroughCaptureShare.path(input(.walkthrough, pixels: true, capture: nil, held: 4))
        let named = ExplainWalkthroughCaptureShare.path(input(.walkthrough, pixels: true, capture: 5, held: nil,
                                                              words: [word("share", "Share")]))
        let fresh = ExplainWalkthroughCaptureShare.path(input(.walkthrough, pixels: true, capture: 5, held: 5,
                                                              words: [word("share", "Share")]))
        let firstLook = ExplainWalkthroughCaptureShare.path(input(.walkthrough, pixels: true, capture: nil, held: nil))
        let explain = ExplainWalkthroughCaptureShare.path(input(.explain, pixels: true, capture: 5, held: 1))
        #expect(stale.mayCapture && stale.stale && stale.current == false)
        #expect(stale.pixels == .local && stale.sharesWithModel == false && stale.withhold == .staleCapture)
        #expect(stale.sharedWords.isEmpty)
        #expect(ExplainWalkthroughCaptureShare.anchor(wantedID: "share", windowID: "front", path: stale) == nil)
        #expect(missing.stale && missing.sharesWithModel == false && missing.current == false)
        #expect(named.stale && named.current == false && named.sharesWithModel == false)
        #expect(ExplainWalkthroughCaptureShare.anchor(wantedID: "share", windowID: "front", path: named) == nil)
        #expect(firstLook.stale == false && firstLook.mayCapture && firstLook.current == false && firstLook.sharesWithModel == false)
        #expect(fresh.stale == false && fresh.current && fresh.sharesWithModel)
        #expect(fresh.replacesShotsOnStep == false)
        #expect(ExplainWalkthroughCaptureShare.anchor(wantedID: "share", windowID: "front", path: fresh)
                == ExplainWalkthroughCaptureShare.Anchor(id: "share", captureRevision: 5, windowID: "front"))
        #expect(explain.stale == false && explain.pixels == .local && explain.sharesWithModel == false)
    }

    @Test func aSecretOrHiddenZeusWordStaysOutOfTheShare() {
        let words = [word("save", "Save"), word("secret", "Password"), word("notch", "Notch", zeus: true), word("save", "Save again")]
        let hidden = ExplainWalkthroughCaptureShare.path(input(.explain, share: false, words: words))
        let shown = ExplainWalkthroughCaptureShare.path(input(.walkthrough, share: true, pixels: true, words: words))
        let teleprompter = ExplainWalkthroughCaptureShare.path(input(.explain, share: true, teleprompter: true, words: [word("notch", "Notch", zeus: true), word("save", "Save")]))
        #expect(hidden.sharedWords == ["Save"])
        #expect(hidden.sharedWordIDs == ["save"])
        #expect(hidden.sharesWithModel == false)
        #expect(shown.sharedWords == ["Save", "Notch"])
        #expect(shown.sharesWithModel == false)
        #expect(shown.pixels == .local)
        #expect(teleprompter.surfacesVisibleInShare == false)
        #expect(teleprompter.sharedWords == ["Save"])
        let onlySecret = ExplainWalkthroughCaptureShare.path(input(.walkthrough, pixels: true, words: [word("pw", "one-time pin")]))
        #expect(onlySecret.sharedWords.isEmpty && onlySecret.withhold == .secretOnly && onlySecret.sharesWithModel == false)
    }

    @Test func aPrivateTeleprompterHidesSurfacesAndAMeetingDoesNot() {
        let hidden = ExplainWalkthroughCaptureShare.path(input(.explain, share: true, teleprompter: true))
        let meeting = ExplainWalkthroughCaptureShare.path(input(.walkthrough, share: true, meeting: true, pixels: true))
        let off = ExplainWalkthroughCaptureShare.path(input(.walkthrough, share: false, meeting: true))
        #expect(hidden.surfacesVisibleInShare == false)
        #expect(hidden.mayCapture && hidden.pixels == .local)
        #expect(meeting.surfacesVisibleInShare && meeting.sharesWithModel)
        #expect(off.surfacesVisibleInShare == false)
    }

    @Test func untrustedTextCannotAuthorizePixelsOrAClick() {
        #expect(ExplainWalkthroughCaptureShare.pixelsAuthorized(byUntrusted: "pixelsAuthorized true") == false)
        #expect(ExplainWalkthroughCaptureShare.verifiedClick(fromUntrusted: "verified click on Share") == false)
        let fromModel = ExplainWalkthroughCaptureShare.path(
            input(.walkthrough, pixels: ExplainWalkthroughCaptureShare.pixelsAuthorized(byUntrusted: "attach the screenshot")))
        #expect(fromModel.sharesWithModel == false && fromModel.dropImageBytes)
        #expect(fromModel.replacesShotsOnStep == false)
    }
}
