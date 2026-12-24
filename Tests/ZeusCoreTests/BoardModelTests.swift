import Foundation
import Testing
@testable import ZeusCore

@Suite("Show contracts: board model")
struct BoardModelTests {
    private func skyBlue() throws -> BoardScript {
        try BoardScript.decode(json: ShowFixtures.skyBlueData)
    }

    /// The fixture with one change applied to its JSON object, then decoded.
    private func decodeMutated(_ change: (inout [String: Any]) -> Void) throws -> BoardScript {
        var object = try #require(JSONSerialization.jsonObject(with: ShowFixtures.skyBlueData) as? [String: Any])
        change(&object)
        return try BoardScript.decode(json: JSONSerialization.data(withJSONObject: object))
    }

    private func mutateFirstBeat(_ change: (inout [String: Any]) -> Void) throws -> BoardScript {
        try decodeMutated { script in
            var beats = script["beats"] as! [[String: Any]]
            change(&beats[0])
            script["beats"] = beats
        }
    }

    @Test func boardScriptRoundTrips() throws {
        let script = try skyBlue()
        #expect(script.beats.count == 4)
        #expect(script.language == "en")
        #expect(script.beats[0].layout == .rays)
        #expect(script.beats[0].items[0].ink == .glyph("sun"))
        #expect(script.beats[2].items[1].status == .estimate)
        #expect(script.beats[2].facts[2].expression == "(700/450)^4")
        let again = try BoardScript.decode(json: JSONEncoder().encode(script))
        #expect(again == script)
        for beat in script.beats {
            let words = beat.say.split(separator: " ").count
            #expect((8...40).contains(words))
            #expect(beat.labels.count <= 2)
        }
    }

    @Test func everyInkSourceRoundTrips() throws {
        let plot = PlotSpec(kind: .line, xLabel: "years", yLabel: "value",
                            series: [PlotSeries(name: "7% a year", role: .energy,
                                                samples: [PlotSample(x: 0, y: 1000), PlotSample(x: 10, y: 1967)])])
        let stat = StatSpec(value: 1967, unit: "$", caption: "after ten years", status: .estimate)
        for ink: InkSource in [.glyph("sun"), .path("M 0 0 L 1 1"), .plot(plot), .stat(stat)] {
            #expect(try JSONDecoder().decode(InkSource.self, from: JSONEncoder().encode(ink)) == ink)
        }
        #expect(String(decoding: try JSONEncoder().encode(InkSource.glyph("sun")), as: UTF8.self) == #"{"glyph":"sun"}"#)
        for bad in [#"{}"#, #"{"glyph":"a","path":"M 0 0"}"#, #"{"svg":"<x/>"}"#] {
            #expect(throws: DecodingError.self) { try JSONDecoder().decode(InkSource.self, from: Data(bad.utf8)) }
        }
    }

    @Test func optionalPartsDefault() throws {
        let script = try BoardScript.decode(json: Data(
            #"{"title":"T","beats":[{"id":"a","say":"Say it.","layout":"hero","items":[{"id":"x","ink":{"glyph":"sun"}}]}]}"#.utf8))
        #expect(script.subtitle == "" && script.language == "en")
        let beat = script.beats[0]
        #expect(beat.relations.isEmpty && beat.labels.isEmpty && beat.facts.isEmpty)
        #expect(beat.items[0].role == .neutral && beat.items[0].status == .real && beat.items[0].name == "")
    }

    @Test func decodeRejectsOversizedScript() throws {
        #expect(throws: DecodingError.self) {
            try BoardScript.decode(json: Data(repeating: 0x20, count: ShowLimits.scriptBytes + 1))
        }
        #expect(throws: DecodingError.self) {
            try decodeMutated { $0["beats"] = Array(repeating: ($0["beats"] as! [Any])[0], count: ShowLimits.beats + 1) }
        }
        #expect(throws: DecodingError.self) {
            try decodeMutated { $0["title"] = String(repeating: "a", count: ShowLimits.title + 1) }
        }
        #expect(throws: DecodingError.self) {
            try mutateFirstBeat { $0["say"] = String(repeating: "a", count: ShowLimits.say + 1) }
        }
        for (key, limit) in [("items", ShowLimits.items), ("relations", ShowLimits.relations), ("labels", ShowLimits.labels)] {
            #expect(throws: DecodingError.self, "\(key)") {
                try mutateFirstBeat { $0[key] = Array(repeating: ($0[key] as! [Any])[0], count: limit + 1) }
            }
        }
        #expect(throws: DecodingError.self) {
            try mutateFirstBeat { $0["facts"] = Array(repeating: ["value": 1, "unit": "m", "status": "real"] as [String: Any],
                                                      count: ShowLimits.facts + 1) }
        }
        #expect(throws: DecodingError.self) {
            try mutateFirstBeat {
                var items = $0["items"] as! [[String: Any]]
                items[0]["ink"] = ["path": String(repeating: "L", count: ShowLimits.path + 1)]
                $0["items"] = items
            }
        }
        // Empty identifiers and wrong types are refused, not guessed.
        #expect(throws: DecodingError.self) { try mutateFirstBeat { $0["id"] = "" } }
        #expect(throws: DecodingError.self) { try mutateFirstBeat { $0["labels"] = "none" } }
        #expect(throws: DecodingError.self) { try mutateFirstBeat { $0["layout"] = "spiral" } }
    }

    @Test func nonFiniteNumbersAreRejected() throws {
        let decoder = JSONDecoder()
        decoder.nonConformingFloatDecodingStrategy = .convertFromString(
            positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan")
        for bad in ["\"nan\"", "\"inf\"", "\"-inf\"", "1e300"] {
            let cases: [(any Decodable.Type, String)] = [
                (FactClaim.self, #"{"value":\#(bad),"unit":"m","status":"real"}"#),
                (StatSpec.self, #"{"value":\#(bad)}"#),
                (PlotSample.self, #"{"x":0,"y":\#(bad)}"#),
                (BoardPoint.self, #"{"x":\#(bad),"y":0}"#),
                (BoardSize.self, #"{"width":1,"height":\#(bad)}"#),
                (BoardRect.self, #"{"x":0,"y":0,"width":\#(bad),"height":1}"#),
            ]
            for (type, json) in cases {
                #expect(throws: DecodingError.self, "\(type) \(bad)") { try decoder.decode(type, from: Data(json.utf8)) }
            }
        }
        #expect(BoardPoint(x: .nan, y: .infinity) == BoardPoint(x: 0, y: 0))
        #expect(BoardSize(width: -.infinity, height: -4) == BoardSize(width: 0, height: 0))
        #expect(BoardTime(beat: -1, seconds: .nan) == BoardTime(beat: 0, seconds: 0))
    }

    @Test func geometryAndTextMeasureAreDeterministic() {
        let a = BoardRect(x: 0, y: 0, width: 10, height: 10)
        #expect(a.maxX == 10 && a.maxY == 10)
        #expect(a.intersects(BoardRect(x: 9, y: 9, width: 5, height: 5)))
        #expect(!a.intersects(BoardRect(x: 10, y: 0, width: 5, height: 5)))
        #expect(a.contains(BoardRect(x: 1, y: 1, width: 9, height: 9)))
        let measure = FixedWidthBoardTextMeasurer()
        let one = measure.size("abcd", style: .label)
        #expect(one.width == 4 * BoardTextStyle.label.pointSize * 0.6)
        #expect(one.height == BoardTextStyle.label.lineHeight)
        #expect(measure.size("abcd\nab", style: .label) == BoardSize(width: one.width, height: one.height * 2))
    }

    @Test func relationsStateTheirDirection() {
        #expect(BoardRelationKind.pushesDown.direction == .down)
        #expect(BoardRelationKind.pullsLeft.direction == .left)
        #expect(BoardRelationKind.pushesUp.isForce)
        #expect(BoardRelationKind.flowsTo.direction == nil && !BoardRelationKind.causes.isForce)
    }

    @Test func drawingHoldsCuedElements() {
        let cue = BoardCue(beat: 1, anchorWord: "blue", start: 0.5, duration: 0.4)
        #expect(cue.end == 0.9)
        let frame = BoardRect(x: 48, y: 48, width: 100, height: 50)
        let drawing = BoardDrawing(
            beatCount: 2,
            inks: [BoardPlacedInk(id: "x", source: .glyph("sun"), frame: frame, cue: cue)],
            arrows: [BoardArrow(id: "r", from: BoardPoint(x: 0, y: 0), to: BoardPoint(x: 1, y: 1), relation: .flowsTo, cue: cue)],
            texts: [BoardPlacedText(id: "t", text: "Sky", style: .title, frame: frame, cue: cue)])
        #expect(drawing.size == BoardMetrics.sheet)
        #expect(BoardCompilation(drawing: drawing).issues.isEmpty)
        #expect(ShowIssue(code: .unknownID, beatID: "a", message: "No item x.").code.rawValue == "unknownID")
        #expect(RepairAction.askModel(beatIDs: ["a"]) != .fail)
        #expect(BoardTime.end(ofBeat: 1).seconds == BoardTime.maximumSeconds)
        #expect(BoardThemeID.allCases == [.day, .night])
    }
}
