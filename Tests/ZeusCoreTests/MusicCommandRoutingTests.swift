import Testing
@testable import ZeusCore

@Suite struct MusicCommandRoutingTests {
    @Test func aRunningScriptablePlayerIsFlipped() {
        let route = MusicCommandRouting.route(
            requested: .music, requestedRunning: true, requestedScriptable: true,
            followPinned: false, otherScriptable: .spotify)
        #expect(route == .script(.music, reportsToRequester: true))
    }

    @Test func aRunningPlayerWithoutAutomationUsesTheMediaKeyAndStillFlips() {
        let route = MusicCommandRouting.route(
            requested: .music, requestedRunning: true, requestedScriptable: false,
            followPinned: false, otherScriptable: .spotify)
        #expect(route == .mediaKey(reportsToRequester: true))
    }

    @Test func anIdleFollowUsesAnotherRunningPlayerWithoutFlippingTheRequest() {
        let route = MusicCommandRouting.route(
            requested: .music, requestedRunning: false, requestedScriptable: false,
            followPinned: false, otherScriptable: .spotify)
        #expect(route == .script(.spotify, reportsToRequester: false))
    }

    @Test func aPinDoesNotStealTheOtherPlayer() {
        let route = MusicCommandRouting.route(
            requested: .music, requestedRunning: false, requestedScriptable: false,
            followPinned: true, otherScriptable: .spotify)
        #expect(route == .mediaKey(reportsToRequester: false))
    }

    @Test func nothingRunningPostsAMediaKeyAndDoesNotFlip() {
        let route = MusicCommandRouting.route(
            requested: .music, requestedRunning: false, requestedScriptable: false,
            followPinned: false, otherScriptable: nil)
        #expect(route == .mediaKey(reportsToRequester: false))
    }
}
