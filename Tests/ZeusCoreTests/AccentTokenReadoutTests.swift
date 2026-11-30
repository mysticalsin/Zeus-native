import Testing
@testable import ZeusCore

@Suite("Accent token readout")
struct AccentTokenReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(AccentTokenReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(AccentTokenReadout.blankScalars.count == 5)
        #expect(AccentTokenReadout.blankScalars.contains(" "))
        #expect(AccentTokenReadout.blankScalars.contains("\t"))
        #expect(AccentTokenReadout.blankScalars.contains("\n"))
        #expect(AccentTokenReadout.blankScalars.contains("\r"))
        #expect(AccentTokenReadout.blankScalars.contains("\u{00A0}"))
        #expect(!AccentTokenReadout.blankScalars.contains("\u{200B}"))
        #expect(!AccentTokenReadout.blankScalars.contains("\u{000B}"))
        #expect(!AccentTokenReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(AccentTokenReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(AccentTokenReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(AccentTokenReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(AccentTokenReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(AccentTokenReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(AccentTokenReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(AccentTokenReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(AccentTokenReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(AccentTokenReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(AccentTokenReadout.trimmedNote("a\nb") == "a\nb")
        #expect(AccentTokenReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(AccentTokenReadout.trimmedNote("") == "")
        #expect(AccentTokenReadout.trimmedNote(" lane ") == "lane")
        #expect(AccentTokenReadout.trimmedNote("\u{00A0}lane\u{00A0}") == "lane")
    }

    @Test func goldStaysQuietAndTheHexIsNotRead() {
        #expect(AccentTokenReadout.title(token: ZeusThemeTokens.lightningGold, note: "F5BA32") == "")
        #expect(AccentTokenReadout.title(token: ZeusThemeTokens.cloudIvory, note: "\u{200B}") == "")
        #expect(AccentTokenReadout.title(token: ZeusThemeTokens.scarfCobalt, note: "lane") == "")
        #expect(AccentTokenReadout.title(token: 0, note: "8B5CF6") == "")
        let quiet = ZeusThemeTokens.accentReadout(token: ZeusThemeTokens.lightningGold, note: "F5BA32")
        #expect(quiet.isEmpty)
        #expect(!quiet.contains("F5BA32"))
        #expect(!quiet.contains("16103986"))
        #expect(!quiet.contains("245"))
        #expect(!quiet.contains("186"))
        #expect(!quiet.contains("50"))
    }

    @Test func purpleSpeaksPurpleAndDropsTheHex() {
        #expect(AccentTokenReadout.title(token: ZeusThemeTokens.zeusPurple, note: " \t\n\r\u{00A0}") == "Purple")
        #expect(AccentTokenReadout.title(token: ZeusThemeTokens.zeusPurple, note: " lane ") == "Purple lane")
        #expect(AccentTokenReadout.title(token: ZeusThemeTokens.zeusPurple, note: "\u{200B}") == "Purple \u{200B}")
        #expect(AccentTokenReadout.title(token: ZeusThemeTokens.zeusPurple, note: " \u{200B} ") == "Purple \u{200B}")
        #expect(ZeusThemeTokens.accentReadout(token: ZeusThemeTokens.zeusPurple, note: "\t\u{200B}\n") == "Purple \u{200B}")
        let spoken = ZeusThemeTokens.accentReadout(token: ZeusThemeTokens.zeusPurple, note: "")
        #expect(spoken == "Purple")
        #expect(!spoken.contains("8B5CF6"))
        #expect(!spoken.contains("9133302"))
        #expect(!spoken.contains("139"))
        #expect(!spoken.contains("92"))
        #expect(!spoken.contains("246"))
        #expect(ZeusThemeTokens.accentReadout(token: ZeusThemeTokens.zeusPurple, note: "") == "Purple")
    }

    @Test func glowAndDeepSpeakTheirAccents() {
        #expect(AccentTokenReadout.title(token: ZeusThemeTokens.zeusPurpleGlow, note: "") == "Glow")
        let glow = ZeusThemeTokens.accentReadout(token: ZeusThemeTokens.zeusPurpleGlow, note: "")
        #expect(glow == "Glow")
        #expect(!glow.contains("A78BFA"))
        #expect(!glow.contains("10980346"))
        let deep = ZeusThemeTokens.accentReadout(token: ZeusThemeTokens.zeusPurpleDeep, note: "")
        #expect(deep == "Deep")
        #expect(!deep.contains("5B21B6"))
        #expect(!deep.contains("5972406"))
        #expect(AccentTokenReadout.title(token: ZeusThemeTokens.zeusPurpleGlow, note: "\u{000B}") == "Glow \u{000B}")
        #expect(AccentTokenReadout.title(token: ZeusThemeTokens.zeusPurpleDeep, note: "\n\u{200B}\r") == "Deep \u{200B}")
        #expect(ZeusThemeTokens.accentReadout(token: ZeusThemeTokens.zeusPurpleGlow, note: "\u{000B}lane") == "Glow \u{000B}lane")
        #expect(AccentTokenReadout.title(token: ZeusThemeTokens.zeusPurpleDeep, note: "\u{3000}") == "Deep \u{3000}")
        #expect(AccentTokenReadout.title(token: ZeusThemeTokens.zeusPurpleDeep, note: "\u{00A0}\u{3000}\u{00A0}") == "Deep \u{3000}")
        #expect(ZeusThemeTokens.accentReadout(token: 0, note: "F5BA32") == "")
    }
}
