import Testing
@testable import ZeusCore

@Suite("Engine place readout")
struct EnginePlaceReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(EnginePlaceReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(EnginePlaceReadout.blankScalars.count == 5)
        #expect(EnginePlaceReadout.blankScalars.contains(" "))
        #expect(EnginePlaceReadout.blankScalars.contains("\t"))
        #expect(EnginePlaceReadout.blankScalars.contains("\n"))
        #expect(EnginePlaceReadout.blankScalars.contains("\r"))
        #expect(EnginePlaceReadout.blankScalars.contains("\u{00A0}"))
        #expect(!EnginePlaceReadout.blankScalars.contains("\u{200B}"))
        #expect(!EnginePlaceReadout.blankScalars.contains("\u{000B}"))
        #expect(!EnginePlaceReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(EnginePlaceReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(EnginePlaceReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(EnginePlaceReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(EnginePlaceReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(EnginePlaceReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(EnginePlaceReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(EnginePlaceReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(EnginePlaceReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(EnginePlaceReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(EnginePlaceReadout.trimmedNote("a\nb") == "a\nb")
        #expect(EnginePlaceReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(EnginePlaceReadout.trimmedNote("") == "")
        #expect(EnginePlaceReadout.trimmedNote(" lid ") == "lid")
        #expect(EnginePlaceReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func aMissingKeyStaysQuietAndTheAccountIsNotRead() {
        #expect(EnginePlaceReadout.title(kind: .elevenLabs, availability: .needsKey, note: "elevenlabs.api-key") == "")
        #expect(EnginePlaceReadout.title(kind: .openAI, availability: .needsKey, note: "\u{200B}") == "")
        #expect(EnginePlaceReadout.title(kind: .elevenLabs, availability: .needsKey, note: "sk-live") == "")
        #expect(EngineSelection.placeReadout(kind: .elevenLabs, availability: .needsKey, note: "elevenlabs.api-key") == "")
        let here = EnginePlaceReadout.title(kind: .apple, availability: .ready, note: "")
        #expect(here == "On this Mac")
        #expect(!here.contains("elevenlabs"))
        #expect(!here.contains("api-key"))
        #expect(!here.contains("sk-live"))
    }

    @Test func anEngineOnThisMacSpeaksOnThisMac() {
        #expect(EnginePlaceReadout.title(kind: .apple, availability: .ready, note: " \t\n\r\u{00A0}") == "On this Mac")
        #expect(EnginePlaceReadout.title(kind: .parakeet, availability: .ready, note: " lid ") == "On this Mac lid")
        #expect(EnginePlaceReadout.title(kind: .apple, availability: .ready, note: "\u{200B}") == "On this Mac \u{200B}")
        #expect(EnginePlaceReadout.title(kind: .whisper, availability: .notDownloaded, note: " \u{200B} ") == "On this Mac \u{200B}")
        #expect(EngineSelection.placeReadout(kind: .parakeet, availability: .ready, note: "\t\u{200B}\n") == "On this Mac \u{200B}")
        #expect(EnginePlaceReadout.title(kind: .whisper, availability: .notDownloaded, note: "") == "On this Mac")
        let spoken = EnginePlaceReadout.title(kind: .appleAnalyzer, availability: .downloading(0.4), note: "lid")
        #expect(spoken == "On this Mac lid")
        #expect(!spoken.contains("0.4"))
    }

    @Test func aCloudEngineSpeaksLeavesAndKeepsTheThreeScalars() {
        #expect(EnginePlaceReadout.title(kind: .elevenLabs, availability: .ready, note: "") == "Leaves this Mac")
        #expect(EnginePlaceReadout.title(kind: .openAI, availability: .ready, note: "lid") == "Leaves this Mac lid")
        #expect(EnginePlaceReadout.title(kind: .elevenLabs, availability: .ready, note: "\u{000B}") == "Leaves this Mac \u{000B}")
        let leaves = EnginePlaceReadout.title(kind: .openAI, availability: .unavailable("disk full"), note: "\n\u{200B}\r")
        #expect(leaves == "Leaves this Mac \u{200B}")
        #expect(!leaves.contains("disk"))
        #expect(!leaves.contains("api-key"))
        #expect(EngineSelection.placeReadout(kind: .openAI, availability: .ready, note: "\u{000B}lid") == "Leaves this Mac \u{000B}lid")
        #expect(EnginePlaceReadout.title(kind: .apple, availability: .needsNewerMacOS, note: "\u{3000}") == "On this Mac \u{3000}")
        let unready = EnginePlaceReadout.title(kind: .whisperKit, availability: .unavailable("missing model"), note: "\u{00A0}\u{3000}\u{00A0}")
        #expect(unready == "On this Mac \u{3000}")
        #expect(!unready.contains("missing model"))
        #expect(EngineSelection.placeReadout(kind: .fasterWhisper, availability: .notDownloaded, note: "\u{3000}lid") == "On this Mac \u{3000}lid")
    }
}
