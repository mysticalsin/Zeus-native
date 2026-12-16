import Foundation
import Testing
@testable import ZeusCore

@Suite("Visualize lesson timing: label reveal offsets and muted speech")
struct VisualizeLessonTimingTests {
    private func offsets(_ narration: String, _ labels: [(String, String)], duration: TimeInterval? = nil) -> [TimeInterval] {
        VisualizeLessonTiming.labelRevealOffsets(
            narration: narration,
            labels: labels.map { VisualizeCalloutSpec(target: $0.0, label: $0.1) },
            speechDuration: duration
        )
    }

    @Test func wholeLabelMatchUsesItsFirstWordPosition() throws {
        // "chainring" is word index 6 -> 6 / 2.6 s when no audio duration is known.
        let result = offsets("Look at the big gear called Chainring", [("part_a", "Chainring")])
        let first = try #require(result.first)
        #expect(abs(first - 6.0 / 2.6) < 1e-9)
    }

    @Test func multiWordLabelMatchesAsAPhrase() throws {
        let result = offsets("First the fan, then the crank arm turns", [("crankArm", "Crank arm")])
        let first = try #require(result.first)
        // Words: first the fan then the crank arm turns -> "crank arm" starts at index 5.
        #expect(abs(first - 5.0 / 2.6) < 1e-9)
    }

    @Test func fallsBackToThePartIDWordsWhenTheLabelIsNotSpoken() throws {
        let result = offsets("The cold air meets the compressor stage first", [("compressor_stage", "Squeezer")])
        let first = try #require(result.first)
        // "compressor stage" starts at word index 5.
        #expect(abs(first - 5.0 / 2.6) < 1e-9)
    }

    @Test func fallsBackToTheLabelsLastWord() throws {
        let result = offsets("Then the blades spin faster", [("stageB", "Compressor blades")])
        let first = try #require(result.first)
        // "blades" matches (plural-insensitive), index 2.
        #expect(abs(first - 2.0 / 2.6) < 1e-9)
    }

    @Test func fallsBackToThePartIDsLastWordAfterTheLabelsLastWord() throws {
        let result = offsets("Hot gas spins the turbine quickly", [("rear_turbine", "Spinner")])
        let first = try #require(result.first)
        #expect(abs(first - 4.0 / 2.6) < 1e-9)
    }

    @Test func pluralSuffixIsIgnoredBothWays() throws {
        let result = offsets("The pedals push down", [("pedal", "Pedal")])
        let first = try #require(result.first)
        #expect(abs(first - 1.0 / 2.6) < 1e-9)
    }

    @Test func aLabelNeverMentionedIsRevealedAtTheStart() {
        #expect(offsets("Air goes in and out", [("fan", "Fan")]) == [0])
    }

    @Test func emptyNarrationRevealsEverythingAtTheStart() {
        #expect(offsets("", [("fan", "Fan"), ("shaft", "Shaft")]) == [0, 0])
    }

    @Test func realAudioDurationScalesByWordPosition() throws {
        // 8 words, "Shaft" at index 7, 4 s of audio -> 7 / 8 * 4.
        let result = offsets("The long metal rod is called the Shaft", [("spool", "Shaft")], duration: 4)
        let first = try #require(result.first)
        #expect(abs(first - 3.5) < 1e-9)
    }

    @Test func eachLabelGetsItsOwnOffsetInOrder() throws {
        let result = offsets("The fan pulls air, then the turbine spins", [("fan", "Fan"), ("turbineA", "Turbine")], duration: 4)
        #expect(result.count == 2)
        let first = try #require(result.first)
        let last = try #require(result.last)
        #expect(first < last)
    }

    @Test func anchorTargetWordsAreUsedForMatching() throws {
        let result = offsets("Here is the sprocket", [("drive.sprocket", "Cog")])
        let first = try #require(result.first)
        #expect(abs(first - 3.0 / 2.6) < 1e-9)
    }

    @Test func mutedSpeechHasAFloorAndScalesWithWords() {
        #expect(VisualizeLessonTiming.mutedSpeechDuration(forText: "Short line.") == 2.5)
        let twentySixWords = Array(repeating: "word", count: 26).joined(separator: " ")
        #expect(abs(VisualizeLessonTiming.mutedSpeechDuration(forText: twentySixWords) - 10.0) < 1e-9)
    }
}
