import Testing
@testable import ZeusCore

struct VolumeMarkDrawTests {
    private func cards(_ plan: VolumeMarkDraw) -> [String] {
        plan.draw.marks.compactMap { mark in
            if case .card(_, let text) = mark.shape { return text }
            return nil
        }
    }

    @Test func whetherTheVolumeMarkIsOnTheBar() {
        let loud = VolumeMarkDraw.plan(see: "On", level: "40", mute: "Loud")
        #expect(cards(loud) == ["Mark", "See: On", "Level: 40", "Mute: Loud"])
        #expect(VolumeMarkAsk.line(see: "Off", level: "Hidden", mute: "Hidden") == "There is no volume mark on the bar.")
        #expect(VolumeMarkAsk.line(see: "On", level: "0", mute: "Quiet") == "The volume mark is muted.")
        #expect(VolumeMarkAsk.line(see: "On", level: "12", mute: "Quiet") == "The volume mark is muted, at 12 percent.")
        #expect(VolumeMarkAsk.line(see: "On", level: "1", mute: "Loud") == "The volume mark is at 1 percent.")
        #expect(VolumeMarkAsk.line(see: "On", level: "40", mute: "Loud") == "The volume mark is at 40 percent.")
        #expect(loud.boltCaption(at: 0) == "Mark")
        #expect(loud.boltCaption(at: ExplainBeatSchedule.gap * 3 + 0.001) == "Mute: Loud")
        #expect(loud.guideBolt(at: ExplainBeatSchedule.gap * 3 + 0.001) == TalkDraw.Point(x: 920, y: 320))
        #expect(cards(VolumeMarkDraw.plan(see: "On", level: "0", mute: "Loud")) == ["Mark", "Can't"])
        #expect(cards(VolumeMarkDraw.plan(see: "Off", level: "40", mute: "Hidden")) == ["Mark", "Can't"])
        #expect(VolumeMarkAsk.line(see: "On", level: "101", mute: "Loud") == "I can't read the volume mark.")
    }

    @Test func theMacVolumeAndTheEverydayLightsStayOffThisAsk() {
        #expect(VolumeMarkAsk.matches("is the volume mark on the bar"))
        #expect(VolumeMarkAsk.matches("Hey Zeus, is the volume mark muted?"))
        #expect(VolumeMarkAsk.matches("how's the volume mark set"))
        #expect(VolumeMarkAsk.matches("how loud is the volume mark"))
        #expect(!VolumeMarkAsk.matches("what is the volume"))
        #expect(!VolumeMarkAsk.matches("how loud"))
        #expect(!VolumeMarkAsk.matches("volume"))
        #expect(!VolumeMarkAsk.matches("which everyday lights are on"))
        #expect(!VolumeMarkAsk.matches("is the clipboard page holding clips"))
        #expect(!VolumeMarkAsk.matches("how many zoom regions are on the saved clip"))
    }
}
