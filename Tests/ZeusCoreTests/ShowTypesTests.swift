import Foundation
import Testing
@testable import ZeusCore

@Suite("Show contracts: intent, outcome, control")
struct ShowTypesTests {
    private func roundTrip<T: Codable & Equatable>(_ value: T) throws -> T {
        try JSONDecoder().decode(T.self, from: JSONEncoder().encode(value))
    }

    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try JSONDecoder().decode(type, from: Data(json.utf8))
    }

    @Test func showIntentRoundTrips() throws {
        let intent = ShowIntent(verb: .control, stage: .board, topic: "slower", language: "en",
                                needsFreshFacts: false, confidence: 0.9, control: .slower)
        #expect(try roundTrip(intent) == intent)
        #expect(ShowControl.allCases.count == 9)
        #expect(ShowVerb.allCases.map(\.rawValue) == ["explain", "showcase", "build", "refine", "control"])
        #expect(ShowStageKind.allCases.map(\.rawValue) == ["board", "hologram", "page"])
    }

    @Test func showOutcomeRoundTrips() throws {
        for outcome: ShowOutcome in [.played, .spokenOnly, .failed(reason: "No model is set up."), .cancelled] {
            #expect(try roundTrip(outcome) == outcome)
        }
    }

    @Test func hostileIntentAndOutcomeAreRejected() {
        let long = String(repeating: "a", count: ShowLimits.topic + 1)
        #expect(throws: DecodingError.self) {
            try decode(ShowIntent.self, #"{"verb":"explain","stage":"board","topic":"\#(long)","language":"en","confidence":1}"#)
        }
        #expect(throws: DecodingError.self) {
            try decode(ShowIntent.self, #"{"verb":"explain","stage":"board","topic":"sky","language":"en","confidence":2}"#)
        }
        #expect(throws: DecodingError.self) {
            try decode(ShowOutcome.self, #"{"kind":"failed","reason":"\#(String(repeating: "a", count: ShowLimits.reason + 1))"}"#)
        }
        #expect(throws: DecodingError.self) { try decode(ShowOutcome.self, #"{"kind":"failed"}"#) }
    }
}
