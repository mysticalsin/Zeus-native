import Foundation
import Testing
import ZeusCore

@Suite("TopBarEarbudsStatus")
struct TopBarEarbudsStatusTests {
    @Test func connectedEarbudsWithPartsFormatCompactLevelsAndNotchCue() {
        let facts = EarbudsCueFacts(
            name: "AirPods Pro",
            connected: true,
            parts: [
                EarbudsPartReading(part: .right, level: .fresh(80)),
                EarbudsPartReading(part: .left, level: .fresh(85)),
                EarbudsPartReading(part: .case, level: .fresh(60)),
            ]
        )
        let status = TopBarEarbudsStatus(facts: facts)
        #expect(status != nil)
        #expect(status?.displayName == "AirPods Pro")
        #expect(status?.compactLevels == "L 85% · R 80% · Case 60%")
        #expect(status?.accessibilityLabel == "AirPods Pro, L 85% · R 80% · Case 60%")
        #expect(status?.panelParts.count == 3)

        let cue = NotchCue.earbuds(facts)
        #expect(cue == .earbuds(text: "L 85% · R 80% · Case 60%", connected: true))
    }

    @Test func disconnectedEarbudsProduceNilStatusAndDisconnectedCue() {
        let facts = EarbudsCueFacts(name: "AirPods Pro", connected: false)
        #expect(TopBarEarbudsStatus(facts: facts) == nil)
        #expect(NotchCue.earbuds(facts) == .earbuds(text: "Disconnected", connected: false))
    }

    @Test func hideDetailsMasksNameAndBatteryLevels() {
        let facts = EarbudsCueFacts(
            name: "Tony's AirPods",
            connected: true,
            parts: [EarbudsPartReading(part: .single, level: .fresh(72))]
        )
        let status = TopBarEarbudsStatus(facts: facts, hideDetails: true)
        #expect(status?.displayName == "Earbuds")
        #expect(status?.compactLevels == nil)
        #expect(status?.panelParts.isEmpty == true)
        #expect(status?.accessibilityLabel == "Earbuds, connected")
        #expect(NotchCue.earbuds(facts, hideDetails: true) == .earbuds(text: "Connected", connected: true))
    }
}
