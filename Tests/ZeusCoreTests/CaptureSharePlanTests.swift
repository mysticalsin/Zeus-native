import Foundation
import Testing
@testable import ZeusCore

@Suite("Explain and walkthrough capture and share")
struct CaptureSharePlanTests {
    private func input(lane: CaptureSharePlan.Lane, granted: Bool = true, show: Bool = false,
                       meeting: Bool = false, prompter: Bool = false, seeScreen: Bool = false,
                       aimed: Int? = nil, held: Int? = nil, refreshFailed: Bool = false) -> CaptureSharePlan.Input {
        CaptureSharePlan.Input(
            lane: lane, screenRecordingGranted: granted, showInScreenSharing: show, meetingActive: meeting,
            teleprompterSessionHidden: prompter, seeScreen: seeScreen, aimedCapture: aimed, heldCapture: held,
            refreshFailed: refreshFailed)
    }

    @Test func explainWithoutScreenRecordingDoesNotCaptureOrAttach() {
        let decision = CaptureSharePlan.decide(input(lane: .explain, granted: false, seeScreen: true))
        #expect(!decision.mayCapture)
        #expect(!decision.needsFreshCapture)
        #expect(!decision.attachPixels)
        #expect(decision.excludeZeusFromModelImage)
    }

    @Test func explainNeedsACaptureBeforePixelsAreAttached() {
        let waiting = CaptureSharePlan.decide(input(lane: .explain, seeScreen: true))
        #expect(waiting.mayCapture)
        #expect(waiting.needsFreshCapture)
        #expect(!waiting.attachPixels)
        let held = CaptureSharePlan.decide(input(lane: .explain, seeScreen: true, held: 1))
        #expect(!held.needsFreshCapture)
        #expect(held.attachPixels)
        let aimedElsewhere = CaptureSharePlan.decide(input(lane: .explain, seeScreen: true, aimed: 2, held: 1))
        #expect(aimedElsewhere.needsFreshCapture)
        #expect(!aimedElsewhere.attachPixels)
    }

    @Test func explainKeepsPixelsOffWhenSeeingTheScreenIsOff() {
        let decision = CaptureSharePlan.decide(input(lane: .explain, seeScreen: false, held: 4))
        #expect(!decision.needsFreshCapture)
        #expect(!decision.attachPixels)
        #expect(decision.excludeZeusFromModelImage)
    }

    @Test func walkthroughWaitsForAMatchingCapture() {
        let stale = CaptureSharePlan.decide(input(lane: .walkthrough, aimed: 2, held: 1))
        #expect(stale.mayCapture)
        #expect(stale.needsFreshCapture)
        #expect(!stale.attachPixels)
        let current = CaptureSharePlan.decide(input(lane: .walkthrough, aimed: 2, held: 2))
        #expect(!current.needsFreshCapture)
        #expect(current.attachPixels)
        let empty = CaptureSharePlan.decide(input(lane: .walkthrough, aimed: 1, held: nil))
        #expect(empty.needsFreshCapture)
        #expect(!empty.attachPixels)
    }

    @Test func aFailedWalkthroughRefreshDoesNotAskAgainOrAttachTheOldPixels() {
        let decision = CaptureSharePlan.decide(input(lane: .walkthrough, aimed: 2, held: 1, refreshFailed: true))
        #expect(decision.mayCapture)
        #expect(!decision.needsFreshCapture)
        #expect(!decision.attachPixels)
    }

    @Test func walkthroughWithoutScreenRecordingDoesNotCapture() {
        let decision = CaptureSharePlan.decide(input(lane: .walkthrough, granted: false, aimed: 2, held: 1))
        #expect(!decision.mayCapture)
        #expect(!decision.needsFreshCapture)
        #expect(!decision.attachPixels)
    }

    @Test func sharingOffHidesGuidanceDuringAMeeting() {
        for lane in [CaptureSharePlan.Lane.explain, .walkthrough] {
            let decision = CaptureSharePlan.decide(input(lane: lane, show: false, meeting: true))
            #expect(!decision.guidanceVisibleInShare)
        }
    }

    @Test func sharingOnShowsGuidanceDuringAMeeting() {
        for lane in [CaptureSharePlan.Lane.explain, .walkthrough] {
            let hidden = CaptureSharePlan.decide(input(lane: lane, show: false, meeting: true))
            let shown = CaptureSharePlan.decide(input(lane: lane, show: true, meeting: true))
            #expect(!hidden.guidanceVisibleInShare)
            #expect(shown.guidanceVisibleInShare)
        }
    }

    @Test func aPrivateTeleprompterHidesGuidance() {
        for lane in [CaptureSharePlan.Lane.explain, .walkthrough] {
            let decision = CaptureSharePlan.decide(input(lane: lane, show: true, meeting: true, prompter: true))
            #expect(!decision.guidanceVisibleInShare)
            #expect(decision.excludeZeusFromModelImage)
        }
    }
}
