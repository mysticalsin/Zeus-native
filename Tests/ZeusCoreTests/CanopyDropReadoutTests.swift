import Testing
@testable import ZeusCore

@Suite("Canopy drop readout")
struct CanopyDropReadoutTests {
    private func show(_ kind: EarbudsCueShow.Kind, id: String = "bud-1", name: String = "Secret Buds") -> EarbudsCueShow {
        EarbudsCueShow(id: id, name: name, kind: kind)
    }

    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(CanopyDropReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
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

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(CanopyDropReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(CanopyDropReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(CanopyDropReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(CanopyDropReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(CanopyDropReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(CanopyDropReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(CanopyDropReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(CanopyDropReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(CanopyDropReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(CanopyDropReadout.trimmedNote("a\nb") == "a\nb")
        #expect(CanopyDropReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(CanopyDropReadout.trimmedNote("") == "")
        #expect(CanopyDropReadout.trimmedNote(" lid ") == "lid")
        #expect(CanopyDropReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func aShownOfferStaysQuietAndTheDeviceNameIsNotRead() {
        let connect = CanopyDropReadout.title(cue: show(.connected), over: .none, note: "Secret Buds")
        #expect(connect == "")
        #expect(!connect.contains("Secret"))
        let disconnect = CanopyDropReadout.title(
            cue: show(.disconnected), over: .other, note: "\u{200B}"
        )
        #expect(disconnect == "")
        let same = EarbudsCueOccupant.earbuds(id: " bud-1 ", name: "Secret Buds", connected: true)
        let levels = CanopyDropReadout.title(cue: show(.levels), over: same, note: "Secret Buds")
        #expect(levels == "")
        #expect(!levels.contains("Secret"))
        let kept = CanopyDropReadout.title(
            cue: show(.connected, id: "\u{200B}bud-1"), over: .none, note: ""
        )
        #expect(kept == "")
        #expect(EarbudsCuePolicy.canopyDropReadout(show(.connected), over: .none, note: "Secret Buds") == "")
    }

    @Test func aBlankIdSaysBlankEvenOverAProtectedCueAndANoteKeepsTheThreeScalars() {
        #expect(CanopyDropReadout.title(cue: show(.connected, id: " \n"), over: .none, note: "") == "Blank")
        #expect(CanopyDropReadout.title(cue: show(.levels, id: ""), over: .none, note: " \t\n\r\u{00A0}") == "Blank")
        #expect(CanopyDropReadout.title(cue: show(.disconnected, id: "\t"), over: .protected(.volume), note: " lid ") == "Blank lid")
        #expect(CanopyDropReadout.title(cue: show(.connected, id: " "), over: .protected(.hint), note: "\u{200B}") == "Blank \u{200B}")
        #expect(CanopyDropReadout.title(cue: show(.levels, id: "\n"), over: .earbuds(id: "\n", name: "Secret Buds", connected: true), note: " \u{200B} ") == "Blank \u{200B}")
        #expect(CanopyDropReadout.title(cue: show(.connected, id: "\u{00A0}"), over: .none, note: "\u{000B}") == "Blank \u{000B}")
        #expect(CanopyDropReadout.title(cue: show(.connected, id: "\u{3000}"), over: .none, note: "") == "Blank")
        let spoken = EarbudsCuePolicy.canopyDropReadout(show(.connected, id: " "), over: .protected(.permission), note: "\t\u{200B}\n")
        #expect(spoken == "Blank \u{200B}")
        #expect(!spoken.contains("Secret"))
        #expect(EarbudsCuePolicy.canopyDropReadout(show(.connected, id: " \n"), over: .none, note: "\u{3000}") == "Blank \u{3000}")
    }

    @Test func aProtectedHoldWithARealIdStaysQuietHere() {
        for cue in EarbudsProtectedCue.allCases {
            let words = CanopyDropReadout.title(cue: show(.connected), over: .protected(cue), note: "Secret Buds")
            #expect(words == "")
            #expect(!words.contains("Secret"))
            #expect(CanopyDropReadout.title(cue: show(.levels), over: .protected(cue), note: "lid") == "")
        }
        #expect(EarbudsProtectedCue.allCases.count == 9)
        #expect(EarbudsCuePolicy.canopyHoldReadout(over: .protected(.volume), note: "") == "Volume")
        #expect(EarbudsCuePolicy.canopyDropReadout(show(.connected), over: .protected(.focus)) == "")
    }

    @Test func aLevelsUpdateNamesTheSlotItCannotStayOn() {
        let empty = CanopyDropReadout.title(cue: show(.levels), over: .none, note: "")
        #expect(empty == "Empty")
        #expect(!empty.contains("Secret"))
        #expect(CanopyDropReadout.title(cue: show(.levels), over: .other, note: " lid ") == "Elsewhere lid")
        #expect(CanopyDropReadout.title(cue: show(.levels), over: .other, note: "\u{200B}") == "Elsewhere \u{200B}")
        let gone = EarbudsCueOccupant.earbuds(id: "bud-1", name: "Secret Buds", connected: false)
        #expect(CanopyDropReadout.title(cue: show(.levels), over: gone, note: "") == "Disconnected")
        #expect(CanopyDropReadout.title(cue: show(.levels, id: "bud-2"), over: gone, note: "\u{000B}") == "Disconnected \u{000B}")
        let other = EarbudsCueOccupant.earbuds(id: "bud-1", name: "Secret Buds", connected: true)
        let different = CanopyDropReadout.title(cue: show(.levels, id: "bud-2"), over: other, note: "")
        #expect(different == "Other device")
        #expect(!different.contains("Secret"))
        #expect(!different.contains("bud-2"))
        #expect(CanopyDropReadout.title(cue: show(.levels, id: "bud-2"), over: other, note: "\u{3000}") == "Other device \u{3000}")
        #expect(CanopyDropReadout.title(cue: show(.levels, id: "\u{200B}"), over: .none, note: "") == "Empty")
        let sameWidth = EarbudsCueOccupant.earbuds(id: "\u{200B}bud-1", name: "Secret Buds", connected: true)
        #expect(CanopyDropReadout.title(cue: show(.levels, id: "\u{200B}bud-1"), over: sameWidth, note: "Secret Buds") == "")
        let viaPolicy = EarbudsCuePolicy.canopyDropReadout(show(.levels, id: "bud-2"), over: other, note: "\n\u{200B}\r")
        #expect(viaPolicy == "Other device \u{200B}")
        #expect(EarbudsCuePolicy.canopyDropReadout(show(.levels), over: .none) == "Empty")
        #expect(EarbudsCuePolicy.canopyDropReadout(show(.levels), over: .other) == "Elsewhere")
        #expect(EarbudsCuePolicy.canopyDropReadout(show(.levels), over: gone) == "Disconnected")
        #expect(EarbudsCuePolicy.canopyDropReadout(show(.levels, id: "bud-2"), over: other) == "Other device")
    }
}
