import Foundation
import Testing
@testable import ZeusCore

@Suite("Drawing manifest: what a page says about itself")
struct DrawingManifestTests {
    static func beat(_ say: String = "The key lifts each pin.", seconds: String = "3", from: String = "{\"a\":0}",
                     to: String = "{\"a\":90}", focus: String = "key") -> String {
        "{\"say\":\"\(say)\",\"seconds\":\(seconds),\"from\":\(from),\"to\":\(to),\"focus\":\"\(focus)\"}"
    }

    static func json(_ beats: [String]? = nil, duration: String = "15") -> String {
        "{\"duration\":\(duration),\"beats\":[\((beats ?? Array(repeating: beat(), count: 5)).joined(separator: ","))]}"
    }

    @Test func aGoodManifestIsReadWithItsTimes() throws {
        let manifest = try DrawingManifest.decode(json: Self.json())
        #expect(manifest.beats.count == 5)
        #expect(manifest.duration == 15)
        #expect(manifest.start(ofBeat: 0) == 0)
        #expect(manifest.start(ofBeat: 4) == 12)
        #expect(manifest.beats[0].say == "The key lifts each pin.")
        #expect(manifest.beats[0].focus == "key")
    }

    @Test func aBeatMovesOnlyWhenItsDrivingValuesChange() throws {
        let still = Self.beat(from: "{\"a\":1,\"b\":[2]}", to: "{\"b\":[2.0],\"a\":1}")
        let manifest = try DrawingManifest.decode(json: Self.json([still, Self.beat(from: "0", to: "1"), Self.beat(from: "[0]", to: "[0]"), Self.beat(), Self.beat()]))
        #expect(manifest.beats.map(\.moves) == [false, true, false, true, true])
    }

    @Test(arguments: ["", "[]", "null", "{}", "{\"duration\":15}", "not json"])
    func somethingElseIsRefused(_ json: String) {
        #expect(throws: (any Error).self) { try DrawingManifest.decode(json: json) }
    }

    @Test func everyBoundIsHeld() {
        let b = Self.beat()
        let bad: [(String, String)] = [
            ("too few beats", Self.json(Array(repeating: b, count: 4), duration: "12")),
            ("too many beats", Self.json(Array(repeating: b, count: 8), duration: "24")),
            ("empty sentence", Self.json([Self.beat(""), b, b, b, b])),
            ("blank sentence", Self.json([Self.beat("  "), b, b, b, b])),
            ("long sentence", Self.json([Self.beat(Array(repeating: "word", count: 31).joined(separator: " ")), b, b, b, b])),
            ("one endless word", Self.json([Self.beat(String(repeating: "a", count: 301)), b, b, b, b])),
            ("letters buried in accents", Self.json([Self.beat("a" + String(repeating: "\u{301}", count: 2500)), b, b, b, b])),
            ("a beat nobody could follow", Self.json([Self.beat(seconds: "0.1"), b, b, b, b], duration: "12.1")),
            ("no time", Self.json([Self.beat(seconds: "0"), b, b, b, b], duration: "12")),
            ("negative time", Self.json([Self.beat(seconds: "-3"), b, b, b, b], duration: "9")),
            ("endless beat", Self.json([Self.beat(seconds: "21"), b, b, b, b], duration: "33")),
            ("time that is not a number", Self.json([Self.beat(seconds: "\"3\""), b, b, b, b])),
            ("duration that does not add up", Self.json(duration: "14")),
            ("focus with markup", Self.json([Self.beat(focus: "a b"), b, b, b, b])),
            ("empty focus", Self.json([Self.beat(focus: ""), b, b, b, b])),
            ("focus with a quote", Self.json([Self.beat(focus: "a');x('"), b, b, b, b])),
        ]
        for (name, json) in bad {
            #expect(throws: (any Error).self, "\(name)") { try DrawingManifest.decode(json: json) }
        }
    }

    @Test func anOversizedAnswerIsRefusedBeforeItIsParsed() {
        let huge = Self.json() + String(repeating: " ", count: DrawingManifest.maxBytes)
        #expect(throws: DrawingManifest.Problem.tooLarge) { try DrawingManifest.decode(json: huge) }
    }

    @Test func aProblemNamesTheBeatSoTheModelCanFixIt() throws {
        let b = Self.beat()
        do {
            _ = try DrawingManifest.decode(json: Self.json([b, b, Self.beat(seconds: "40"), b, b], duration: "52"))
            Issue.record("a 40 second beat was accepted")
        } catch let problem as DrawingManifest.Problem {
            #expect(problem.repairLine.contains("beat 3"))
        }
    }
}
