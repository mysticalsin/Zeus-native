import Testing
@testable import ZeusCore

@Suite("Polyglot language readout")
struct PolyglotLanguageReadoutTests {
    private static let minimum = 0.55
    private static let strong = 0.85

    @Test func blankScalarsAreTheFiveTrimmedMarks() {
        #expect(PolyglotLanguageReadout.blankScalars == Set<Unicode.Scalar>([" ", "\t", "\n", "\r", "\u{00A0}"]))
        #expect(PolyglotLanguageReadout.blankScalars.count == 5)
        #expect(PolyglotLanguageReadout.blankScalars.contains(" "))
        #expect(PolyglotLanguageReadout.blankScalars.contains("\t"))
        #expect(PolyglotLanguageReadout.blankScalars.contains("\n"))
        #expect(PolyglotLanguageReadout.blankScalars.contains("\r"))
        #expect(PolyglotLanguageReadout.blankScalars.contains("\u{00A0}"))
        #expect(!PolyglotLanguageReadout.blankScalars.contains("\u{200B}"))
        #expect(!PolyglotLanguageReadout.blankScalars.contains("\u{000B}"))
        #expect(!PolyglotLanguageReadout.blankScalars.contains("\u{3000}"))
    }

    @Test func trimmedNoteKeepsZeroWidthVerticalTabAndIdeographicSpace() {
        #expect(PolyglotLanguageReadout.trimmedNote("\u{200B}") == "\u{200B}")
        #expect(PolyglotLanguageReadout.trimmedNote(" \u{200B} ") == "\u{200B}")
        #expect(PolyglotLanguageReadout.trimmedNote("\t\u{200B}\n") == "\u{200B}")
        #expect(PolyglotLanguageReadout.trimmedNote("\u{000B}") == "\u{000B}")
        #expect(PolyglotLanguageReadout.trimmedNote("\u{3000}") == "\u{3000}")
        #expect(PolyglotLanguageReadout.trimmedNote("\n\u{200B}\r") == "\u{200B}")
        #expect(PolyglotLanguageReadout.trimmedNote("\n\u{200B}\n") == "\u{200B}")
        #expect(PolyglotLanguageReadout.trimmedNote("\u{00A0}\u{200B}\u{00A0}") == "\u{200B}")
        #expect(PolyglotLanguageReadout.trimmedNote("a\u{200B}b") == "a\u{200B}b")
        #expect(PolyglotLanguageReadout.trimmedNote("a\nb") == "a\nb")
        #expect(PolyglotLanguageReadout.trimmedNote(" \t\n\r\u{00A0}") == "")
        #expect(PolyglotLanguageReadout.trimmedNote("") == "")
        #expect(PolyglotLanguageReadout.trimmedNote(" lid ") == "lid")
        #expect(PolyglotLanguageReadout.trimmedNote("\u{00A0}lid\u{00A0}") == "lid")
    }

    @Test func aBelievedGuessStaysQuietAndTheLanguageCodeIsNotRead() {
        let same = PolyglotLanguageReadout.title(
            current: "pt", detection: ("PT-BR", 0.1), wordCount: 8, expected: ["pt", "es"],
            minimumConfidence: Self.minimum, strongConfidence: Self.strong, note: "pt")
        #expect(same == "")
        #expect(!same.contains("pt"))
        #expect(!same.contains("PT"))
        let taken = PolyglotLanguageReadout.title(
            current: "pt", detection: ("es", 0.8), wordCount: 6, expected: ["pt", "es", "en"],
            minimumConfidence: Self.minimum, strongConfidence: Self.strong, note: "es")
        #expect(taken == "")
        #expect(!taken.contains("es"))
        let first = PolyglotLanguageReadout.title(
            current: nil, detection: ("fr", 0.9), wordCount: 2, expected: [],
            minimumConfidence: Self.minimum, strongConfidence: Self.strong, note: "fr")
        #expect(first == "")
        #expect(!first.contains("fr"))
        let aside = PolyglotLanguageReadout.title(
            current: "es", detection: ("it", 0.92), wordCount: 6, expected: ["pt", "es", "en"],
            minimumConfidence: Self.minimum, strongConfidence: Self.strong, note: "it")
        #expect(aside == "")
        #expect(!aside.contains("it"))
        let open = PolyglotLanguageReadout.title(
            current: nil, detection: ("de", Self.minimum), wordCount: 3, expected: [],
            minimumConfidence: Self.minimum, strongConfidence: Self.strong, note: "de")
        #expect(open == "")
        #expect(!open.contains("de"))
    }

    @Test func aShortLowOrUnexpectedGuessSaysWhy() {
        #expect(PolyglotLanguageReadout.title(
            current: "pt", detection: ("es", 0.7), wordCount: 2, expected: ["pt", "es", "en"],
            minimumConfidence: Self.minimum, strongConfidence: Self.strong, note: "") == "Short")
        #expect(PolyglotLanguageReadout.title(
            current: nil, detection: ("fr", 0.5), wordCount: 2, expected: [],
            minimumConfidence: Self.minimum, strongConfidence: Self.strong, note: " \u{200B} ") == "Short \u{200B}")
        #expect(PolyglotLanguageReadout.title(
            current: "pt", detection: ("es", 0.4), wordCount: 6, expected: ["pt", "es"],
            minimumConfidence: Self.minimum, strongConfidence: Self.strong, note: "\t\u{200B}\n") == "Low \u{200B}")
        #expect(PolyglotLanguageReadout.title(
            current: nil, detection: ("de", Self.minimum - 0.01), wordCount: 3, expected: [],
            minimumConfidence: Self.minimum, strongConfidence: Self.strong, note: "\u{000B}") == "Low \u{000B}")
        #expect(PolyglotLanguageReadout.title(
            current: "es", detection: ("it", 0.6), wordCount: 6, expected: ["pt", "es", "en"],
            minimumConfidence: Self.minimum, strongConfidence: Self.strong, note: "\u{3000}") == "Unexpected \u{3000}")
        #expect(PolyglotLanguageReadout.title(
            current: "PT", detection: ("pt", 0.1), wordCount: 8, expected: ["pt"],
            minimumConfidence: Self.minimum, strongConfidence: Self.strong, note: "") == "Low")
        let short = PolyglotLanguageReadout.title(
            current: "pt", detection: ("es", 0.7), wordCount: 2, expected: ["pt", "es", "en"],
            minimumConfidence: Self.minimum, strongConfidence: Self.strong, note: "es")
        #expect(short == "Short es")
        #expect(!short.contains("0"))
        var tracker = PolyglotLanguageTracker(expected: ["pt", "en"], current: "pt")
        tracker.minimumConfidence = 0.9
        #expect(tracker.languageReadout(detection: ("en", 0.8), wordCount: 6, note: "\u{00A0}lid\u{00A0}") == "Low lid")
        #expect(tracker.current == "pt")
    }

    @Test func aMissingDetectionHoldsOrStaysQuiet() {
        #expect(PolyglotLanguageReadout.title(
            current: nil, detection: nil, wordCount: 4, expected: ["pt"],
            minimumConfidence: Self.minimum, strongConfidence: Self.strong, note: "pt") == "")
        #expect(PolyglotLanguageReadout.title(
            current: "it", detection: nil, wordCount: 4, expected: ["pt", "es", "en"],
            minimumConfidence: Self.minimum, strongConfidence: Self.strong, note: "") == "Held")
        #expect(PolyglotLanguageReadout.title(
            current: "it", detection: nil, wordCount: 4, expected: [],
            minimumConfidence: Self.minimum, strongConfidence: Self.strong, note: "\n\u{200B}\r") == "Held \u{200B}")
        var tracker = PolyglotLanguageTracker(expected: ["pt", "es", "en"], current: "it")
        #expect(tracker.languageReadout(detection: nil, wordCount: 4, note: "\u{3000}") == "Held \u{3000}")
        #expect(tracker.current == "it")
        #expect(tracker.languageReadout(detection: ("es", 0.7), wordCount: 2) == "Short")
        #expect(tracker.current == "it")
    }
}
