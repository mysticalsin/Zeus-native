import Testing
@testable import ZeusCore

@Suite("Canopy drop readout")
struct CanopyDropReadoutTests {
    @Test func fiveScalarsAreTheOnlyBlanks() {
        #expect(CanopyDropReadout.blankScalars.count == 5)
        #expect(CanopyDropReadout.blankScalars.contains(" "))
        #expect(CanopyDropReadout.blankScalars.contains("\t"))
        #expect(CanopyDropReadout.blankScalars.contains("\n"))
        #expect(CanopyDropReadout.blankScalars.contains("\r"))
        #expect(CanopyDropReadout.blankScalars.contains("\u{00A0}"))
        #expect(!CanopyDropReadout.blankScalars.contains("\u{200B}"))
        #expect(!CanopyDropReadout.blankScalars.contains("\u{000B}"))
        #expect(!CanopyDropReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func markedScalarsStayAndTheFiveBlanksDrop() {
        #expect(CanopyDropReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(CanopyDropReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(CanopyDropReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(CanopyDropReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(CanopyDropReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(CanopyDropReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(CanopyDropReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(CanopyDropReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(CanopyDropReadout.trimmedNote("   ") == "")
        #expect(CanopyDropReadout.trimmedNote("\u{00A0}") == "")
        #expect(CanopyDropReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(CanopyDropReadout.trimmedNote("a\nb") == "a\nb")
    }

    @Test func aBlankIdSaysBlankBeforeTheSlotAndKeepsAMarkedNote() {
        #expect(CanopyDropReadout.title(id: " ", kind: .connected, over: .none) == "Blank")
        #expect(CanopyDropReadout.title(id: "\n", kind: .disconnected, over: .other) == "Blank")
        #expect(CanopyDropReadout.title(id: "\t", kind: .levels, over: .protected(.focus)) == "Blank")
        #expect(CanopyDropReadout.title(id: "\u{000B}", kind: .connected, over: .none) == "Blank")
        #expect(CanopyDropReadout.title(id: "\u{3000}", kind: .levels, over: .none) == "Blank")
        #expect(CanopyDropReadout.title(id: " \t\n\r\u{00A0}", kind: .levels, over: .earbuds(id: "bud-1", name: "Quiet Bud", connected: true), note: " \t\n\r\u{00A0}") == "Blank")
        #expect(CanopyDropReadout.title(id: " ", kind: .connected, over: .protected(.hint), note: "\u{200B}") == "Blank \u{200B}")
        #expect(CanopyDropReadout.title(id: "\n", kind: .levels, over: .none, note: " \u{200B} ") == "Blank \u{200B}")
        #expect(CanopyDropReadout.title(id: "", kind: .disconnected, over: .none, note: "\u{000B}lid") == "Blank \u{000B}lid")
        #expect(CanopyDropReadout.title(id: "\u{00A0}", kind: .levels, over: .other, note: "\u{3000}") == "Blank \u{3000}")
        let words = CanopyDropReadout.title(id: " \n", kind: .connected, over: .none, note: "lid")
        #expect(words == "Blank lid")
        #expect(words.contains("Quiet") == false)
    }

    @Test func aShownCueStaysQuietAndTheDeviceNameIsNotRead() {
        let connected = EarbudsCueOccupant.earbuds(id: "bud-1", name: "Quiet Bud", connected: true)
        #expect(CanopyDropReadout.title(id: "bud-1", kind: .connected, over: .none, note: "Quiet Bud") == "")
        #expect(CanopyDropReadout.title(id: "\u{200B}bud-1", kind: .connected, over: .none, note: "Quiet Bud") == "")
        #expect(CanopyDropReadout.title(id: "\u{200B}", kind: .disconnected, over: .other, note: "Secret Buds") == "")
        #expect(CanopyDropReadout.title(id: " bud-1 ", kind: .levels, over: connected, note: "Quiet Bud") == "")
        #expect(CanopyDropReadout.title(id: "bud-1", kind: .levels, over: connected, note: "\u{200B}") == "")
        #expect(CanopyDropReadout.title(id: "bud-1", kind: .connected, over: .protected(.volume), note: "Quiet Bud") == "")
        #expect(CanopyDropReadout.title(id: "bud-1", kind: .disconnected, over: .protected(.permission), note: "Secret Buds") == "")
        let cue = EarbudsCueShow(id: "AA:BB:CC:DD:EE:FF", name: "Quiet Bud", kind: .connected)
        #expect(CanopySlot.dropReadout(cue, over: .none, note: "Quiet Bud") == "")
        #expect(CanopySlot.offer(cue, over: .none).reason == "")
    }

    @Test func aDroppedLevelsUpdateNamesTheSlotAndKeepsAMarkedNote() {
        let connected = EarbudsCueOccupant.earbuds(id: "bud-1", name: "Quiet Bud", connected: true)
        let disconnected = EarbudsCueOccupant.earbuds(id: "bud-1", name: "Quiet Bud", connected: false)
        #expect(CanopyDropReadout.title(id: "bud-1", kind: .levels, over: .none) == "Disconnected")
        #expect(CanopyDropReadout.title(id: "bud-1", kind: .levels, over: .other) == "Disconnected")
        #expect(CanopyDropReadout.title(id: "bud-1", kind: .levels, over: disconnected) == "Disconnected")
        #expect(CanopyDropReadout.title(id: "bud-1", kind: .levels, over: .none, note: " \t\n\r\u{00A0}") == "Disconnected")
        #expect(CanopyDropReadout.title(id: "bud-1", kind: .levels, over: .other, note: "lid") == "Disconnected lid")
        #expect(CanopyDropReadout.title(id: "bud-1", kind: .levels, over: disconnected, note: "\u{200B}") == "Disconnected \u{200B}")
        #expect(CanopyDropReadout.title(id: "bud-1", kind: .levels, over: .none, note: " \u{200B} ") == "Disconnected \u{200B}")
        #expect(CanopyDropReadout.title(id: "bud-1", kind: .levels, over: .other, note: "\u{000B}") == "Disconnected \u{000B}")
        #expect(CanopyDropReadout.title(id: "bud-2", kind: .levels, over: connected) == "Different")
        #expect(CanopyDropReadout.title(id: "\u{200B}bud-1", kind: .levels, over: connected, note: "\u{3000}") == "Different \u{3000}")
        #expect(CanopyDropReadout.title(id: "bud-2", kind: .levels, over: connected, note: "\u{00A0}\u{3000}\u{00A0}") == "Different \u{3000}")
        let different = CanopyDropReadout.title(id: "AA:BB:CC:DD:EE:FF", kind: .levels, over: connected, note: "lid")
        #expect(different == "Different lid")
        #expect(different.contains("AA:BB") == false)
        #expect(different.contains("Quiet") == false)
        #expect(CanopyDropReadout.title(id: "bud-1", kind: .levels, over: .protected(.focus)) == "Focus")
        #expect(CanopyDropReadout.title(id: "bud-1", kind: .levels, over: .protected(.keepAwake), note: "\u{200B}") == "Keep awake \u{200B}")
        #expect(CanopyDropReadout.title(id: "bud-1", kind: .levels, over: .protected(.keyboardLight), note: "\u{000B}lid") == "Keyboard \u{000B}lid")
        for cue in EarbudsProtectedCue.allCases {
            let words = CanopySlot.dropReadout(
                EarbudsCueShow(id: "bud-1", name: "Quiet Bud", kind: .levels),
                over: .protected(cue)
            )
            #expect(words == CanopyHoldReadout.title(over: .protected(cue)))
            #expect(words.contains("Quiet") == false)
            #expect(words.contains("bud") == false)
        }
        let offer = CanopySlot.offer(
            EarbudsCueShow(id: "bud-2", name: "Quiet Bud", kind: .levels),
            over: connected
        )
        #expect(offer.reason == "Different")
        #expect(offer.shown == false)
        #expect(CanopySlot.dropReadout(EarbudsCueShow(id: "bud-2", name: "Quiet Bud", kind: .levels), over: connected, note: "\u{3000}lid") == "Different \u{3000}lid")
    }
}
