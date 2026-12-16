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

    @Test func wholeLabelMatchUsesItsFirstWordPosition() {
        // "chainring" is word index 6 -> 6 / 2.6 s when no audio duration is known.
        let result = offsets("Look at the big gear called Chainring", [("part_a", "Chainring")])
        #expect(abs(result[0] - 6.0 / 2.6) < 1e-9)
    }

    @Test func multiWordLabelMatchesAsAPhrase() {
        let result = offsets("First the fan, then the crank arm turns", [("crankArm", "Crank arm")])
        // Words: first the fan then the crank arm turns -> "crank arm" starts at index 5.
        #expect(abs(result[0] - 5.0 / 2.6) < 1e-9)
    }

    @Test func fallsBackToThePartIDWordsWhenTheLabelIsNotSpoken() {
        let result = offsets("The cold air meets the compressor stage first", [("compressor_stage", "Squeezer")])
        // "compressor stage" starts at word index 5.
        #expect(abs(result[0] - 5.0 / 2.6) < 1e-9)
    }

    @Test func fallsBackToTheLabelsLastWord() {
        let result = offsets("Then the blades spin faster", [("stageB", "Compressor blades")])
        // "blades" matches (plural-insensitive), index 2.
        #expect(abs(result[0] - 2.0 / 2.6) < 1e-9)
    }

    @Test func fallsBackToThePartIDsLastWordAfterTheLabelsLastWord() {
        let result = offsets("Hot gas spins the turbine quickly", [("rear_turbine", "Spinner")])
        #expect(abs(result[0] - 4.0 / 2.6) < 1e-9)
    }

    @Test func pluralSuffixIsIgnoredBothWays() {
        let result = offsets("The pedals push down", [("pedal", "Pedal")])
        #expect(abs(result[0] - 1.0 / 2.6) < 1e-9)
    }

    @Test func aLabelNeverMentionedIsRevealedAtTheStart() {
        #expect(offsets("Air goes in and out", [("fan", "Fan")]) == [0])
    }

    @Test func emptyNarrationRevealsEverythingAtTheStart() {
        #expect(offsets("", [("fan", "Fan"), ("shaft", "Shaft")]) == [0, 0])
    }

    @Test func realAudioDurationScalesByWordPosition() {
        // 8 words, "Shaft" at index 7, 4 s of audio -> 7 / 8 * 4.
        let result = offsets("The long metal rod is called the Shaft", [("spool", "Shaft")], duration: 4)
        #expect(abs(result[0] - 3.5) < 1e-9)
    }

    @Test func eachLabelGetsItsOwnOffsetInOrder() {
        let result = offsets("The fan pulls air, then the turbine spins", [("fan", "Fan"), ("turbineA", "Turbine")], duration: 4)
        #expect(result.count == 2)
        #expect(result[0] < result[1])
    }

    @Test func anchorTargetWordsAreUsedForMatching() {
        let result = offsets("Here is the sprocket", [("drive.sprocket", "Cog")])
        #expect(abs(result[0] - 3.0 / 2.6) < 1e-9)
    }

    @Test func mutedSpeechHasAFloorAndScalesWithWords() {
        #expect(VisualizeLessonTiming.mutedSpeechDuration(forText: "Short line.") == 2.5)
        let twentySixWords = Array(repeating: "word", count: 26).joined(separator: " ")
        #expect(abs(VisualizeLessonTiming.mutedSpeechDuration(forText: twentySixWords) - 10.0) < 1e-9)
    }
}
