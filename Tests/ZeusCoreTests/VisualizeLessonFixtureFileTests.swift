import Foundation
import Testing
@testable import ZeusCore

/// Native-package only (needs the test resource bundle): the NDJSON fixture files are the readable
/// copies of the built-in samples and must not drift from them.
@Suite("Visualize lesson fixture files match the built-in samples")
struct VisualizeLessonFixtureFileTests {
    @Test(arguments: ["bicycle", "jetengine"])
    func fixtureFileEqualsItsSample(slug: String) throws {
        let url = try #require(
            Bundle.module.url(forResource: slug, withExtension: "ndjson", subdirectory: "Fixtures/visualize-lessons")
        )
        let fileText = try String(contentsOf: url, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
        let sample = try #require(VisualizeLessonSamples.sample(forSlug: slug))
        #expect(fileText == sample.ndjson)
    }
}
