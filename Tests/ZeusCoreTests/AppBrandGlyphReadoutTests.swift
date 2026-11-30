import Testing
@testable import ZeusCore

@Suite("App brand glyph readout")
struct AppBrandGlyphReadoutTests {
    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(AppBrandGlyphReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(AppBrandGlyphReadout.blankScalars.count == 5)
        #expect(AppBrandGlyphReadout.blankScalars.contains(" "))
        #expect(AppBrandGlyphReadout.blankScalars.contains("\t"))
        #expect(AppBrandGlyphReadout.blankScalars.contains("\n"))
        #expect(AppBrandGlyphReadout.blankScalars.contains("\r"))
        #expect(AppBrandGlyphReadout.blankScalars.contains("\u{00A0}"))
        #expect(!AppBrandGlyphReadout.blankScalars.contains("\u{200B}"))
        #expect(!AppBrandGlyphReadout.blankScalars.contains("\u{000B}"))
        #expect(!AppBrandGlyphReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(AppBrandGlyphReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(AppBrandGlyphReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(AppBrandGlyphReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(AppBrandGlyphReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(AppBrandGlyphReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(AppBrandGlyphReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(AppBrandGlyphReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(AppBrandGlyphReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(AppBrandGlyphReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(AppBrandGlyphReadout.trimmedNote("a\nb") == "a\nb")
        #expect(AppBrandGlyphReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(AppBrandGlyphReadout.trimmedNote("") == "")
        #expect(AppBrandGlyphReadout.trimmedNote(" lid ") == "lid")
        #expect(AppBrandGlyphReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func aKnownBundleStaysQuietAndTheNameIsNotRead() {
        #expect(AppBrandCatalog.glyph(for: "com.spotify.client") == "music.note")
        let quiet = AppBrandGlyphReadout.title(bundleID: "com.spotify.client", note: "Secret Buds")
        #expect(quiet == "")
        #expect(!quiet.contains("Spotify"))
        #expect(!quiet.contains("Secret"))
        #expect(AppBrandGlyphReadout.title(bundleID: " COM.SPOTIFY.CLIENT ", note: "\u{200B}") == "")
        #expect(AppBrandGlyphReadout.title(bundleID: "\u{00A0}com.spotify.client\u{00A0}", note: "lid") == "")
        #expect(AppBrandGlyphReadout.title(bundleID: "\ncom.google.Chrome\r", note: "Secret Buds") == "")
        #expect(AppBrandCatalog.glyphReadout(bundleID: "com.spotify.client", note: "Secret Buds") == "")
    }

    @Test func aBlankBundleSpeaksNoAppAndKeepsTheThreeScalars() {
        #expect(AppBrandGlyphReadout.title(bundleID: "", note: "") == "No app")
        #expect(AppBrandGlyphReadout.title(bundleID: " \t\n\r\u{00A0}", note: " \t\n\r\u{00A0}") == "No app")
        #expect(AppBrandGlyphReadout.title(bundleID: " ", note: "\u{200B}") == "No app \u{200B}")
        #expect(AppBrandGlyphReadout.title(bundleID: "\t", note: " \u{200B} ") == "No app \u{200B}")
        #expect(AppBrandGlyphReadout.title(bundleID: "\n", note: "\t\u{200B}\n") == "No app \u{200B}")
        #expect(AppBrandCatalog.glyphReadout(bundleID: "\u{00A0}", note: "\n\u{200B}\r") == "No app \u{200B}")
        #expect(AppBrandGlyphReadout.title(bundleID: "\r", note: "\u{000B}") == "No app \u{000B}")
        #expect(AppBrandGlyphReadout.title(bundleID: " \n ", note: "\n\u{200B}\n") == "No app \u{200B}")
        #expect(AppBrandGlyphReadout.title(bundleID: "\u{00A0}", note: "\u{00A0}\u{200B}\u{00A0}") == "No app \u{200B}")
    }

    @Test func anUnknownBundleSpeaksMissing() {
        let missing = AppBrandGlyphReadout.title(bundleID: "com.example.missing", note: "")
        #expect(missing == "Missing")
        #expect(!missing.contains("com.example"))
        #expect(AppBrandGlyphReadout.title(bundleID: "com.example.missing", note: " lid ") == "Missing lid")
        #expect(AppBrandGlyphReadout.title(bundleID: "\u{200B}", note: "") == "Missing")
        #expect(AppBrandGlyphReadout.title(bundleID: " \u{200B} ", note: "") == "Missing")
        #expect(AppBrandGlyphReadout.title(bundleID: "\t\u{200B}\n", note: "") == "Missing")
        #expect(AppBrandGlyphReadout.title(bundleID: "\u{200B}com.spotify.client", note: "") == "Missing")
        #expect(AppBrandCatalog.glyphReadout(bundleID: "com.example.missing", note: "\t\u{200B}\n") == "Missing \u{200B}")
    }

    @Test func aKeptScalarIsNotABlankBundle() {
        #expect(AppBrandGlyphReadout.title(bundleID: "\u{000B}", note: "") == "Missing")
        #expect(AppBrandGlyphReadout.title(bundleID: "\u{3000}", note: "") == "Missing")
        #expect(AppBrandGlyphReadout.title(bundleID: "\n\u{200B}\r", note: "") == "Missing")
        #expect(AppBrandGlyphReadout.title(bundleID: "com.example.missing", note: "\u{000B}") == "Missing \u{000B}")
        #expect(AppBrandGlyphReadout.title(bundleID: "com.example.missing", note: "\n\u{200B}\r") == "Missing \u{200B}")
        #expect(AppBrandGlyphReadout.title(bundleID: "com.example.missing", note: "\u{3000}") == "Missing \u{3000}")
        #expect(AppBrandGlyphReadout.title(bundleID: "com.example.missing", note: "\u{00A0}\u{3000}\u{00A0}") == "Missing \u{3000}")
        #expect(AppBrandCatalog.glyphReadout(bundleID: "\u{3000}", note: "lid") == "Missing lid")
        #expect(AppBrandCatalog.glyphReadout(bundleID: "\u{000B}", note: "\u{3000}lid") == "Missing \u{3000}lid")
    }
}
