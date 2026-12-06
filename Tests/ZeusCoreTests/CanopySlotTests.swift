import Foundation
import Testing
@testable import ZeusCore

@Suite("Canopy notch slot")
struct CanopySlotTests {
    private func show(_ kind: EarbudsCueShow.Kind, id: String = "bud-1", name: String = "Quiet") -> EarbudsCueShow {
        EarbudsCueShow(id: id, name: name, kind: kind)
    }

    @Test func aProtectedCueIsDroppedAndNothingIsQueued() {
        let connect = show(.connected)
        for cue in EarbudsProtectedCue.allCases {
            let decision = CanopySlot.offer(connect, over: .protected(cue))
            #expect(decision.shown == false)
            #expect(decision.queued == 0)
            #expect(decision.duration == 0)
            #expect(decision.occupant == .protected(cue))
        }
        #expect(EarbudsProtectedCue.allCases.count == 9)
    }

    @Test func aClearNotchShowsAConnectForFourSeconds() {
        let decision = CanopySlot.offer(show(.connected), over: .none)
        #expect(decision.shown == true)
        #expect(decision.duration == 4)
        #expect(decision.queued == 0)
        #expect(decision.occupant == .earbuds(id: "bud-1", name: "Quiet", connected: true))
    }

    @Test func levelsStayOnTheConnectedDeviceAndADisconnectBlocksTheNextLevels() {
        let connected = CanopySlot.offer(show(.connected), over: .none)
        let levels = CanopySlot.offer(show(.levels), over: connected.occupant)
        #expect(levels.shown == true)
        #expect(levels.duration == 4)
        let gone = CanopySlot.offer(show(.disconnected), over: levels.occupant)
        #expect(gone.shown == true)
        #expect(gone.duration == 3)
        #expect(gone.occupant == .earbuds(id: "bud-1", name: "Quiet", connected: false))
        let after = CanopySlot.offer(show(.levels), over: gone.occupant)
        #expect(after.shown == false)
        #expect(after.queued == 0)
        #expect(after.occupant == gone.occupant)
    }

    @Test func levelsDoNotJumpToAnotherDeviceId() {
        let other = EarbudsCueOccupant.earbuds(id: "bud-1", name: "Quiet", connected: true)
        let decision = CanopySlot.offer(show(.levels, id: "bud-2"), over: other)
        #expect(decision.shown == false)
        #expect(decision.occupant == other)
    }

    @Test func theSlotDropReadoutMatchesThePolicyAndOmitsTheName() {
        let blank = show(.connected, id: " \n", name: "Secret Buds")
        #expect(CanopySlot.dropReadout(blank, over: .protected(.volume), note: "\u{200B}") == "Blank \u{200B}")
        #expect(CanopySlot.dropReadout(show(.connected), over: .none) == "")
        #expect(CanopySlot.dropReadout(show(.connected), over: .protected(.hint)) == "")
        let other = EarbudsCueOccupant.earbuds(id: "bud-1", name: "Secret Buds", connected: true)
        let different = CanopySlot.dropReadout(show(.levels, id: "bud-2", name: "Secret Buds"), over: other)
        #expect(different == "Other device")
        #expect(!different.contains("Secret"))
        #expect(CanopySlot.dropReadout(show(.levels), over: .none) == "Empty")
        let gone = EarbudsCueOccupant.earbuds(id: "bud-1", name: "Quiet", connected: false)
        #expect(CanopySlot.dropReadout(show(.levels), over: gone) == "Disconnected")
        #expect(CanopySlot.dropReadout(show(.levels), over: .other, note: "\u{3000}") == "Elsewhere \u{3000}")
    }

    @Test func aBlankIdIsDroppedAndAZeroWidthIdIsKept() {
        let blank = CanopySlot.offer(show(.connected, id: " \n"), over: .none)
        #expect(blank.shown == false)
        #expect(blank.occupant == .none)
        let kept = CanopySlot.offer(show(.connected, id: "\u{200B}bud-1"), over: .none)
        #expect(kept.shown == true)
        #expect(kept.occupant == .earbuds(id: "\u{200B}bud-1", name: "Quiet", connected: true))
    }

    @Test func aPresenceCueWithLevelsBecomesALevelsUpdate() {
        let cue = EarbudsCue(
            id: EarbudsID("bud-1"), name: "Quiet", event: .connected,
            levels: [.left: .fresh(80)]
        )
        let show = CanopySlot.show(from: cue)
        #expect(show.kind == .levels)
        #expect(show.id == "bud-1")
        let decision = CanopySlot.offer(show, over: .earbuds(id: "bud-1", name: "Quiet", connected: true))
        #expect(decision.shown == true)
        #expect(decision.queued == 0)
    }
}
