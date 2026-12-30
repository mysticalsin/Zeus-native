import Foundation
import Testing
@testable import ZeusCore

/// macOS app package only: the portable packages have no resource bundle.
@Suite("Show fixture files")
struct ShowFixtureFileTests {
    @Test func skyBlueFixtureFileMatchesTheSource() throws {
        let url = try #require(Bundle.module.url(forResource: "why-is-the-sky-blue.board", withExtension: "json",
                                                 subdirectory: "Fixtures/show"))
        #expect(try String(contentsOf: url, encoding: .utf8) == ShowFixtures.skyBlueJSON)
    }
}
