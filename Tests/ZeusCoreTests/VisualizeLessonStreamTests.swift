import Foundation
import Testing
@testable import ZeusCore

@Suite("Visualize lesson stream: mode, beat-held reveal, samples, prompt and routing")
struct VisualizeLessonStreamTests {

    /// The lesson subjects ship as built-in samples (string literals), so these tests run in the
    /// portable package, which has no resource bundle. `VisualizeLessonFixtureFileTests` checks
    /// that the NDJSON files under Fixtures/visualize-lessons stay identical to the samples.
    static func fixtureText(_ name: String) throws -> String {
        guard let sample = VisualizeLessonSamples.sample(forSlug: name) else {
            Issue.record("missing lesson sample \(name)")
            return ""
        }
        return sample.ndjson
    }

    private func parse(_ ndjson: String) -> (scene: VisualizeScene?, parser: VisualizeStreamParser) {
        var parser = VisualizeStreamParser()
        _ = parser.feed(ndjson)
        let scene = parser.finish()
        return (scene, parser)
    }

    private let lessonHeader = #"{"op":"header","engine":"A","mode":"lesson","title":"T"}"#

    private func partLine(_ id: String, extra: String = "") -> String {
        #"{"op":"part","id":"\#(id)","kind":"boxPlate"\#(extra)}"#
    }

    private func stepLine(_ id: String) -> String {
        #"{"op":"step","id":"\#(id)","label":"\#(id)","narration":"Say \#(id)."}"#
    }

    // MARK: - Header

    @Test func lessonHeaderDefaultsToHologramAndStudioHeaderToStudio() {
        let lesson = parse(lessonHeader + "\n" + partLine("a"))
        #expect(lesson.scene?.header.mode == .lesson)
        #expect(lesson.scene?.header.presentation == .hologram)

        let studio = parse(#"{"op":"header","engine":"A","title":"T"}"# + "\n" + partLine("a"))
        #expect(studio.scene?.header.mode == .studio)
        #expect(studio.scene?.header.presentation == .studio)
    }

    @Test func explicitPresentationWinsAndUnknownValuesAreIgnored() {
        let studioLesson = parse(#"{"op":"header","engine":"A","mode":"lesson","presentation":"studio","title":"T"}"# + "\n" + partLine("a"))
        #expect(studioLesson.scene?.header.presentation == .studio)
        let odd = parse(#"{"op":"header","engine":"A","mode":"lesson","presentation":"vr","title":"T"}"# + "\n" + partLine("a"))
        #expect(odd.scene?.header.presentation == .hologram)
    }

    // MARK: - Beat-held reveal

    @Test func partsAfterStepNGetRevealStepN() {
        let text = [lessonHeader, stepLine("s1"), partLine("a"), partLine("b"), stepLine("s2"), partLine("c"), stepLine("s3"), partLine("d")]
            .joined(separator: "\n")
        let scene = parse(text).scene
        #expect(scene?.revealStepByPart == ["a": 0, "b": 0, "c": 1, "d": 2])
    }

    @Test func partsBeforeTheFirstStepBelongToStepZero() {
        let text = [lessonHeader, partLine("early"), stepLine("s1"), partLine("a"), stepLine("s2"), partLine("b")].joined(separator: "\n")
        #expect(parse(text).scene?.revealStepByPart == ["early": 0, "a": 0, "b": 1])
    }

    @Test func explicitBeatOverridesTheirPosition() {
        let text = [lessonHeader, stepLine("s1"), partLine("a"), stepLine("s2"), partLine("late", extra: #","beat":"s1""#), partLine("b")]
            .joined(separator: "\n")
        #expect(parse(text).scene?.revealStepByPart == ["a": 0, "late": 0, "b": 1])
    }

    @Test func aBeatNamingAnUnknownStepFallsBackToItsPosition() {
        let text = [lessonHeader, stepLine("s1"), stepLine("s2"), partLine("a", extra: #","beat":"s9""#)].joined(separator: "\n")
        #expect(parse(text).scene?.revealStepByPart == ["a": 1])
    }

    @Test func duplicateStepIDsStillCountPositionally() {
        let text = [lessonHeader, stepLine("s1"), partLine("a"), stepLine("s1"), partLine("b")].joined(separator: "\n")
        let scene = parse(text).scene
        #expect(scene?.steps.map(\.id) == ["s1", "s1_2"])
        #expect(scene?.revealStepByPart == ["a": 0, "b": 1])
    }

    @Test func aBeatNamingAStepThatArrivesLaterIsResolvedWhenItArrives() {
        let text = [lessonHeader, stepLine("s1"), partLine("a", extra: #","beat":"s3""#), stepLine("s2"), partLine("b"), stepLine("s3")]
            .joined(separator: "\n")
        #expect(parse(text).scene?.revealStepByPart == ["a": 2, "b": 1])
    }

    @Test func aBeatNamingAStepThatNeverArrivesKeepsItsPosition() {
        let text = [lessonHeader, stepLine("s1"), stepLine("s2"), partLine("a", extra: #","beat":"s9""#), stepLine("s3")].joined(separator: "\n")
        #expect(parse(text).scene?.revealStepByPart == ["a": 1])
    }

    @Test func revealStepsSurviveAnEncodeDecodeRoundTrip() throws {
        let text = [lessonHeader, stepLine("s1"), partLine("a"), stepLine("s2"), partLine("b")].joined(separator: "\n")
        let scene = try #require(parse(text).scene)
        let decoded = try JSONDecoder().decode(VisualizeScene.self, from: JSONEncoder().encode(scene))
        #expect(decoded == scene)
        #expect(decoded.revealStepByPart == ["a": 0, "b": 1])
    }

    @Test func aMonolithicSceneWithoutRevealStepsStillDecodes() throws {
        let json = #"{"header":{"engine":"A","mode":"lesson","title":"T"},"parts":[{"id":"a","kind":"sphere"}],"elements":[],"rig":{"sim":[],"bindings":[]},"steps":[]}"#
        let scene = try JSONDecoder().decode(VisualizeScene.self, from: Data(json.utf8))
        #expect(scene.revealStepByPart.isEmpty)
        #expect(scene.header.mode == .lesson)
    }

    @Test func aMonolithicLessonFallbackKeepsItsRevealSteps() throws {
        // No NDJSON lines: the parser falls back to the whole-JSON reading.
        let json = #"{"header":{"engine":"A","mode":"lesson","title":"T"},"parts":[{"id":"a","kind":"sphere"}],"elements":[],"rig":{"sim":[],"bindings":[]},"steps":[{"id":"s1","label":"1","narration":"One."}],"revealStepByPart":{"a":0}}"#
        var parser = VisualizeStreamParser()
        _ = parser.feed("Here is the scene: " + json)
        #expect(parser.finish()?.revealStepByPart == ["a": 0])
    }

    @Test func studioStreamsParseExactlyAsBefore() {
        let text = [#"{"op":"header","engine":"A","title":"T"}"#, partLine("a"), stepLine("s1"), partLine("b")].joined(separator: "\n")
        let result = parse(text)
        #expect(result.scene?.revealStepByPart.isEmpty == true)
        #expect(result.scene?.parts.map(\.id) == ["a", "b"])
        #expect(result.scene?.steps.count == 1)
        #expect(result.parser.revealStepByPart.isEmpty)
    }

    @Test func studioKeepsSixtyFourPartsAndLessonsAllowNinetySix() {
        let partLines = (0..<100).map { partLine("p\($0)") }
        let studio = parse(([#"{"op":"header","engine":"A","title":"T"}"#] + partLines).joined(separator: "\n"))
        #expect(studio.scene?.parts.count == 64)
        let lesson = parse(([lessonHeader] + partLines).joined(separator: "\n"))
        #expect(lesson.scene?.parts.count == 96)
    }

    @Test func linesTheParserDropsAreCounted() {
        let text = [lessonHeader, partLine("a"), partLine("a"), #"{"op":"part","kind":"gear"}"#, #"{"op":"mystery"}"#].joined(separator: "\n")
        // Duplicate id, missing id (decoded with a random id, so kept), unknown op.
        let result = parse(text)
        #expect(result.parser.skippedObjectCount == 2)
    }

    @Test func revealStepsSurviveChunkedDelivery() throws {
        let text = try Self.fixtureText("bicycle")
        var oneShot = VisualizeStreamParser()
        _ = oneShot.feed(text)
        let whole = oneShot.finish()

        var chunked = VisualizeStreamParser()
        for chunk in VisualizeFixtureStream(ndjson: text, charactersPerChunk: 7).chunks {
            _ = chunked.feed(chunk.text)
        }
        #expect(chunked.finish() == whole)
        #expect(whole?.revealStepByPart.count == whole?.parts.count)
    }

    // MARK: - Samples and fixtures

    @Test func samplesAreFoundBySlug() {
        #expect(!VisualizeLessonSamples.all.isEmpty)
        #expect(VisualizeLessonSamples.all.map(\.slug) == ["bicycle", "jetengine"])
        #expect(VisualizeLessonSamples.sample(forSlug: " JetEngine ")?.slug == "jetengine")
        #expect(VisualizeLessonSamples.sample(forSlug: "nope") == nil)
    }

    @Test func samplesParseToLessonScenesWithOneBeatPerStepGroup() throws {
        for sample in VisualizeLessonSamples.all {
            var parser = VisualizeStreamParser()
            let stream = VisualizeFixtureStream(sample: sample)
            _ = stream.replay(into: &parser)
            let finishedScene = parser.finish()
            let scene = try #require(finishedScene)
            #expect(scene.header.mode == .lesson)
            #expect(scene.steps.count >= 5)
            #expect(Set(scene.revealStepByPart.values) == Set(0..<scene.steps.count))
            #expect(parser.skippedObjectCount == 0)
        }
    }

    @Test func bicycleRevealStepsFollowTheNarration() throws {
        let scene = try #require(parse(try Self.fixtureText("bicycle")).scene)
        #expect(scene.revealStepByPart["chainring"] == 0)
        #expect(scene.revealStepByPart["crankArm"] == 1)
        #expect(scene.revealStepByPart["chainTop"] == 2)
        #expect(scene.revealStepByPart["rearWheel"] == 3)
        #expect(scene.revealStepByPart["derailleurSpring"] == 4)
    }

    @Test func fixtureStreamChunksCoverTheWholeTextInOrder() {
        let stream = VisualizeFixtureStream(ndjson: "abcdefghij", charactersPerChunk: 4, secondsPerChunk: 0.5)
        #expect(stream.chunks.map(\.text) == ["abcd", "efgh", "ij"])
        #expect(stream.chunks.allSatisfy { $0.delaySeconds == 0.5 })
    }

    // MARK: - Prompt

    @Test func lessonPromptListsEveryPartKind() {
        let prompt = VisualizePrompt.lessonSystemPrompt
        for kind in VisualizePartKind.allCases {
            #expect(prompt.contains(kind.rawValue), "prompt is missing kind \(kind.rawValue)")
        }
        #expect(prompt.contains("step line"))
        #expect(!prompt.contains("\u{2014}"))
    }

    @Test func lessonPromptWorkedExamplesParseThroughTheRealParser() {
        let blocks = VisualizePrompt.lessonSystemPrompt.components(separatedBy: "Worked example ").dropFirst()
        #expect(blocks.count == 2)
        for block in blocks {
            let jsonLines = block.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { $0.hasPrefix("{") }
            var parser = VisualizeStreamParser()
            _ = parser.feed(jsonLines.joined(separator: "\n"))
            let scene = parser.finish()
            #expect(scene?.header.mode == .lesson)
            #expect((scene?.steps.count ?? 0) >= 2)
            #expect(parser.skippedObjectCount == 0)
        }
    }

    @Test func systemPromptPicksTheLessonPromptOnlyForLessonModeOnEngineA() {
        let engineA = VisualizeRouter.route("how does a jet engine work")
        #expect(VisualizePrompt.systemPrompt(for: engineA, mode: .lesson) == VisualizePrompt.lessonSystemPrompt)
        #expect(VisualizePrompt.systemPrompt(for: engineA) != VisualizePrompt.lessonSystemPrompt)
        let engineC = VisualizeRouter.route("how does an LRU cache work")
        #expect(VisualizePrompt.systemPrompt(for: engineC, mode: .lesson) != VisualizePrompt.lessonSystemPrompt)
    }

    // MARK: - Router

    @Test func lessonAsksAreMechanismAsksAndExplicitLessonLeads() {
        let lessons = [
            "how does a jet engine work",
            "explain how a bicycle drivetrain works",
            "teach me how a refrigerator works",
            "give me a lesson on the human heart",
            "how is a Tesla car able to fly",
        ]
        for transcript in lessons {
            #expect(VisualizeRouter.isLessonAsk(transcript), "expected a lesson ask: \(transcript)")
        }
        let notLessons = [
            "visualize a jet engine",
            "3d cutaway of a turbofan",
            "how does an LRU cache work",
            "whiteboard how a jet engine works",
            "what is the weather",
            "how do I install a bicycle chain",
            "walk me through how to export a PDF",
            "teach me how an LRU cache works",
            "teach me this diagram on my screen",
            "teach me how to ride a bicycle",
            "",
        ]
        for transcript in notLessons {
            #expect(!VisualizeRouter.isLessonAsk(transcript), "expected no lesson: \(transcript)")
        }
    }

    @Test func lessonPresentationDefaultsToHologram() {
        #expect(VisualizeRouter.lessonPresentation(for: "how does a jet engine work") == .hologram)
        #expect(VisualizeRouter.lessonPresentation(for: "how does a jet engine work", preferred: .studio) == .studio)
        #expect(VisualizeRouter.lessonPresentation(for: "show me how a jet engine works in the studio", preferred: .hologram) == .studio)
        #expect(VisualizeRouter.lessonPresentation(for: "show it as a hologram", preferred: .studio) == .hologram)
        // A topic that merely contains the word does not choose the presentation.
        #expect(VisualizeRouter.lessonPresentation(for: "how does a hologram work", preferred: .studio) == .studio)
        #expect(VisualizeRouter.lessonPresentation(for: "how does a recording studio work", preferred: .hologram) == .hologram)
    }
}
