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
            #expect(decision.reason == "")
            #expect(decision.occupant == .protected(cue))
        }
        #expect(EarbudsProtectedCue.allCases.count == 9)
    }

    @Test func aClearNotchShowsAConnectForFourSeconds() {
        let decision = CanopySlot.offer(show(.connected), over: .none)
        #expect(decision.shown == true)
        #expect(decision.duration == 4)
        #expect(decision.queued == 0)
        #expect(decision.reason == "")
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
        #expect(after.reason == "Disconnected")
        #expect(after.occupant == gone.occupant)
    }

    @Test func levelsDoNotJumpToAnotherDeviceId() {
        let other = EarbudsCueOccupant.earbuds(id: "bud-1", name: "Quiet", connected: true)
        let decision = CanopySlot.offer(show(.levels, id: "bud-2"), over: other)
        #expect(decision.shown == false)
        #expect(decision.reason == "Different")
        #expect(decision.occupant == other)
    }

    @Test func aBlankIdLevelsUpdateLeavesTheConnectedCue() {
        let connected = CanopySlot.offer(show(.connected), over: .none)
        let blanks = ["", " ", "\n", "\t", "\u{00A0}", "\u{3000}", "\u{000B}", " \n\t\u{3000}"]
        for id in blanks {
            let decision = CanopySlot.offer(show(.levels, id: id), over: connected.occupant)
            #expect(decision.shown == false)
            #expect(decision.queued == 0)
            #expect(decision.duration == 0)
            #expect(decision.reason == "Blank")
            #expect(decision.occupant == connected.occupant)
        }
        let zero = EarbudsCueOccupant.earbuds(id: "\u{200B}bud-1", name: "Quiet", connected: true)
        let kept = CanopySlot.offer(show(.levels, id: " \u{200B}bud-1 "), over: zero)
        #expect(kept.shown == true)
        #expect(kept.duration == 4)
        #expect(kept.queued == 0)
        #expect(kept.reason == "")
        #expect(kept.occupant == .earbuds(id: "\u{200B}bud-1", name: "Quiet", connected: true))
        let other = CanopySlot.offer(show(.levels, id: "\u{200B}bud-1"), over: connected.occupant)
        #expect(other.shown == false)
        #expect(other.reason == "Different")
        #expect(other.occupant == connected.occupant)
    }

    @Test func aBlankIdIsDroppedAndAZeroWidthIdIsKept() {
        let blank = CanopySlot.offer(show(.connected, id: " \n"), over: .none)
        #expect(blank.shown == false)
        #expect(blank.reason == "Blank")
        #expect(blank.occupant == .none)
        let kept = CanopySlot.offer(show(.connected, id: "\u{200B}bud-1"), over: .none)
        #expect(kept.shown == true)
        #expect(kept.reason == "")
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
        #expect(decision.reason == "")
        #expect(decision.queued == 0)
    }

    @Test func aBlankIdOrLevelsUpdateSaysWhyItWasDropped() {
        let blank = CanopySlot.offer(show(.levels, id: " \t\n", name: "Quiet Bud"), over: .protected(.focus))
        #expect(blank.shown == false)
        #expect(blank.reason == "Blank")
        #expect(blank.reason.contains("Quiet") == false)
        #expect(blank.occupant == .protected(.focus))

        let clear = CanopySlot.offer(show(.levels, name: "Quiet Bud"), over: .none)
        #expect(clear.reason == "Disconnected")
        #expect(clear.shown == false)
        let otherCue = CanopySlot.offer(show(.levels, name: "Quiet Bud"), over: .other)
        #expect(otherCue.reason == "Disconnected")
        let gone = CanopySlot.offer(
            show(.levels, name: "Quiet Bud"),
            over: .earbuds(id: "bud-1", name: "Quiet Bud", connected: false)
        )
        #expect(gone.reason == "Disconnected")
        #expect(gone.reason.contains("Quiet") == false)

        let different = CanopySlot.offer(
            show(.levels, id: "bud-2", name: "Quiet Bud"),
            over: .earbuds(id: "bud-1", name: "Quiet Bud", connected: true)
        )
        #expect(different.reason == "Different")
        #expect(different.reason.contains("bud") == false)
        #expect(different.reason.contains("Quiet") == false)

        let padded = CanopySlot.offer(
            show(.levels, id: " bud-1 ", name: "Quiet Bud"),
            over: .earbuds(id: "bud-1", name: "Quiet Bud", connected: true)
        )
        #expect(padded.shown == true)
        #expect(padded.reason == "")

        for cue in EarbudsProtectedCue.allCases {
            let held = CanopySlot.offer(show(.levels, name: "Quiet Bud"), over: .protected(cue))
            #expect(held.shown == false)
            #expect(held.reason == CanopyHoldReadout.title(over: .protected(cue)))
            #expect(held.reason.contains("Quiet") == false)
            let connect = CanopySlot.offer(show(.connected, name: "Quiet Bud"), over: .protected(cue))
            #expect(connect.reason == "")
            let disconnect = CanopySlot.offer(show(.disconnected, name: "Quiet Bud"), over: .protected(cue))
            #expect(disconnect.reason == "")
        }

        let marked = CanopySlot.offer(show(.connected, id: "\u{200B}", name: "Quiet Bud"), over: .none)
        #expect(marked.shown == true)
        #expect(marked.reason == "")
        let vertical = CanopySlot.offer(show(.connected, id: "\u{000B}", name: "Quiet Bud"), over: .none)
        #expect(vertical.reason == "Blank")
        let ideographic = CanopySlot.offer(show(.levels, id: "\u{3000}", name: "Quiet Bud"), over: .none)
        #expect(ideographic.reason == "Blank")
    }
}
