import Testing
@testable import ZeusCore

@Suite("Canopy hold readout")
struct CanopyHoldReadoutTests {
    @Test func fiveScalarsAreTheOnlyBlanks() {
        #expect(CanopyHoldReadout.blankScalars.count == 5)
        #expect(CanopyHoldReadout.blankScalars.contains(" "))
        #expect(CanopyHoldReadout.blankScalars.contains("\t"))
        #expect(CanopyHoldReadout.blankScalars.contains("\n"))
        #expect(CanopyHoldReadout.blankScalars.contains("\r"))
        #expect(CanopyHoldReadout.blankScalars.contains("\u{00A0}"))
        #expect(!CanopyHoldReadout.blankScalars.contains("\u{200B}"))
        #expect(!CanopyHoldReadout.blankScalars.contains("\u{000B}"))
        #expect(!CanopyHoldReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func markedScalarsStayAndTheFiveBlanksDrop() {
        #expect(CanopyHoldReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(CanopyHoldReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(CanopyHoldReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(CanopyHoldReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(CanopyHoldReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(CanopyHoldReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(CanopyHoldReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(CanopyHoldReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(CanopyHoldReadout.trimmedNote("   ") == "")
        #expect(CanopyHoldReadout.trimmedNote("\u{00A0}") == "")
        #expect(CanopyHoldReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(CanopyHoldReadout.trimmedNote("a\nb") == "a\nb")
    }

    @Test func aProtectedHoldSpeaksTheCueAndKeepsAMarkedNote() {
        #expect(CanopyHoldReadout.title(over: .protected(.hint)) == "Hint")
        #expect(CanopyHoldReadout.title(over: .protected(.usage), note: " \n") == "Usage")
        #expect(CanopyHoldReadout.title(over: .protected(.focus), note: "\u{200B}") == "Focus \u{200B}")
        #expect(CanopyHoldReadout.title(over: .protected(.keepAwake), note: "\u{000B}lid") == "Keep awake \u{000B}lid")
        #expect(CanopyHoldReadout.title(over: .protected(.dictation), note: "live\u{3000}") == "Dictation live\u{3000}")
        #expect(CanopyHoldReadout.title(over: .protected(.volume)) == "Volume")
        #expect(CanopyHoldReadout.title(over: .protected(.brightness)) == "Brightness")
        #expect(CanopyHoldReadout.title(over: .protected(.keyboardLight)) == "Keyboard")
        #expect(CanopyHoldReadout.title(over: .protected(.permission)) == "Permission")
        #expect(CanopyHoldReadout.title(over: .protected(.hint), note: " \u{200B}") == "Hint \u{200B}")
        #expect(CanopyHoldReadout.title(over: .protected(.focus), note: "\u{3000}") == "Focus \u{3000}")
        #expect(CanopyHoldReadout.title(over: .protected(.volume), note: "\u{000B}") == "Volume \u{000B}")
    }

    @Test func aFreeSlotStaysQuietAndTheDeviceNameIsNotRead() {
        #expect(CanopyHoldReadout.title(over: .none) == nil)
        #expect(CanopyHoldReadout.title(over: .other, note: "Quiet Bud") == nil)
        #expect(CanopyHoldReadout.title(over: .earbuds(id: "bud-1", name: "Quiet Bud", connected: true), note: "Quiet Bud") == nil)
        #expect(CanopyHoldReadout.title(over: .earbuds(id: "bud-1", name: "Quiet Bud", connected: false)) == nil)
        let words = EarbudsCuePolicy.canopyHoldReadout(over: .protected(.focus), note: "open")
        #expect(words == "Focus open")
        #expect(words?.contains("Quiet") != true)
        #expect(words?.contains("bud") != true)
        #expect(EarbudsCuePolicy.canopyHoldReadout(over: .none, note: "Quiet Bud") == nil)
        #expect(EarbudsCuePolicy.canopyHoldReadout(over: .protected(.permission), note: " \t\n\r\u{00A0}") == "Permission")
    }
}
