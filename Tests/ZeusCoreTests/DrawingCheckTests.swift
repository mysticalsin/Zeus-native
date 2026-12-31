import Foundation
import Testing
@testable import ZeusCore

@Suite("Drawing check rules")
struct DrawingCheckTests {
    private func manifest(moving: Bool = true) throws -> DrawingManifest {
        let beat = DrawingManifestTests.beat(to: moving ? "{\"a\":90}" : "{\"a\":0}")
        return try DrawingManifest.decode(json: DrawingManifestTests.json(Array(repeating: beat, count: 5)))
    }

    /// Measurements of a drawing with nothing wrong with it, two looks at every moment.
    private func good(_ manifest: DrawingManifest) -> [DrawingSample] {
        (DrawingCheck.moments(of: manifest) + DrawingCheck.moments(of: manifest)).map { moment in
            DrawingSample(moment: moment, texts: [
                .init(content: "How a lock works", box: .init(x: 40, y: 30, width: 400, height: 40)),
                .init(content: "The key lifts each pin.", box: .init(x: 300, y: 830, width: 900, height: 40)),
            ], focus: .init(box: .init(x: 500, y: 300, width: 200, height: 100), opacity: 1), picture: "p\(moment.time)")
        }
    }

    private func faults(_ manifest: DrawingManifest, _ change: (inout [DrawingSample]) -> Void = { _ in }) -> [DrawingFault] {
        var samples = good(manifest)
        change(&samples)
        return DrawingCheck.faults(manifest: manifest, samples: samples)
    }

    /// The same change in both looks at one moment: the drawing itself is like that.
    private func faults(_ manifest: DrawingManifest, atMoment index: Int, _ change: (inout DrawingSample) -> Void) -> [DrawingFault] {
        faults(manifest) { samples in
            change(&samples[index])
            change(&samples[index + samples.count / 2])
        }
    }

    @Test func everyBeatIsLookedAtAtItsStartMiddleAndEnd() throws {
        let moments = DrawingCheck.moments(of: try manifest())
        #expect(moments.count == 15)
        #expect(moments.map(\.beat) == (0..<5).flatMap { [$0, $0, $0] })
        #expect(moments.map(\.time) == moments.map(\.time).sorted())
        for moment in moments {
            #expect(moment.time > Double(moment.beat) * 3 && moment.time < Double(moment.beat + 1) * 3, "never on a boundary two beats share")
        }
    }

    @Test func aGoodDrawingHasNoFaults() throws {
        #expect(faults(try manifest()) == [])
    }

    @Test func overlappingTextIsCaughtAndTouchingTextIsNot() throws {
        let m = try manifest()
        #expect(faults(m, atMoment: 4) { $0.texts[1].box = .init(x: 100, y: 40, width: 300, height: 40) }
                == [.textOverlap(beat: 1, first: "How a lock works", second: "The key lifts each pin.")])
        #expect(faults(m, atMoment: 4) { $0.texts[1].box = .init(x: 40, y: 69, width: 400, height: 40) } == [])
    }

    @Test func aSmallLabelInsideABigOneIsCaught() throws {
        #expect(faults(try manifest(), atMoment: 0) { $0.texts.append(.init(content: "pin", box: .init(x: 60, y: 40, width: 20, height: 12))) }
                == [.textOverlap(beat: 0, first: "How a lock works", second: "pin")])
    }

    @Test func textOutsideTheFrameIsCaught() throws {
        let m = try manifest()
        #expect(faults(m, atMoment: 0) { $0.texts[0].box.x = -30 } == [.textOutside(beat: 0, text: "How a lock works")])
        #expect(faults(m, atMoment: 0) { $0.texts[1].box.y = 880 } == [.textOutside(beat: 0, text: "The key lifts each pin.")])
    }

    @Test func theFocusedPartMustExistAndBeSeen() throws {
        let m = try manifest()
        #expect(faults(m) { $0[3].focus = nil } == [.focusMissing(beat: 1, id: "key")])
        #expect(faults(m) { $0[3].focus?.opacity = 0.05 } == [.focusHidden(beat: 1, id: "key")])
        #expect(faults(m) { $0[3].focus?.box.x = 1700 } == [.focusHidden(beat: 1, id: "key")])
        #expect(faults(m) { $0[3].focus?.box = .init(x: 500, y: 300, width: 0, height: 0) } == [.focusHidden(beat: 1, id: "key")])
        #expect(faults(m) { $0[3].focus?.box = .init(x: 500, y: 300, width: 200, height: 0) } == [], "a level line has no height")
    }

    @Test func aPartAtOrJustOverTheEdgeIsNotSeen() throws {
        let m = try manifest()
        #expect(faults(m) { $0[3].focus?.box.x = 1600 } == [.focusHidden(beat: 1, id: "key")])
        #expect(faults(m) { $0[3].focus?.box.x = -199.5 } == [.focusHidden(beat: 1, id: "key")])
        #expect(faults(m) { $0[3].focus?.box = .init(x: 800, y: 100, width: 0, height: 300) } == [], "an upright line has no width")
    }

    @Test func aPictureFullOfCollidingLabelsGivesAShortListAtOnce() throws {
        let m = try manifest()
        var list: [DrawingFault] = []
        let time = ContinuousClock().measure {
            list = faults(m) { samples in
                for i in samples.indices {
                    samples[i].texts = (0..<200).map { .init(content: "label \($0)", box: .init(x: 10, y: 10, width: 50, height: 20)) }
                }
            }
        }
        #expect(list.count == DrawingCheck.maxFaults)
        #expect(time < .seconds(2), "took \(time)")
    }

    @Test func aBeatThatSaysSomethingMovesMustMove() throws {
        let freeze: (inout [DrawingSample]) -> Void = { samples in
            for i in samples.indices where samples[i].moment.beat == 2 { samples[i].picture = "same" }
        }
        #expect(faults(try manifest(), freeze) == [.nothingMoves(beat: 2)])
        #expect(faults(try manifest(moving: false), freeze) == [])
    }

    @Test func theSameMomentMustGiveTheSamePicture() throws {
        #expect(faults(try manifest()) { $0[20].picture = "different" } == [.notRepeatable(beat: 1)])
    }

    @Test func theSameMomentMustGiveTheSameWordsInTheSamePlaces() throws {
        let m = try manifest()
        #expect(faults(m) { $0[4].texts[1].content = "Something else." } == [.notRepeatable(beat: 1)])
        #expect(faults(m) { $0[4].texts[1].box.x += 40 } == [.notRepeatable(beat: 1)])
        #expect(faults(m) { $0[4].texts.removeLast() } == [.notRepeatable(beat: 1)])
        #expect(faults(m) { $0[4].texts.swapAt(0, 1) } == [], "the order they are listed in is not part of the picture")
        #expect(faults(m) { $0[4].texts[1].box.x += 0.25 } == [], "less than a pixel is rounding")
    }

    @Test func aMomentThatWasNotMeasuredTwiceIsAFaultAndNotAPass() throws {
        let m = try manifest()
        #expect(DrawingCheck.faults(manifest: m, samples: []) == (0..<5).map { .notMeasured(beat: $0) })
        #expect(faults(m) { $0.removeLast() } == [.notMeasured(beat: 4)])
    }

    @Test func numbersThatAreNotNumbersAreAFault() throws {
        #expect(faults(try manifest()) { $0[0].texts[0].box.width = .nan } == [.notMeasured(beat: 0)])
        #expect(faults(try manifest()) { $0[0].focus?.opacity = .infinity } == [.notMeasured(beat: 0)])
        #expect(faults(try manifest()) { $0[0].texts[0].box.width = -5 } == [.notMeasured(beat: 0)])
    }

    @Test func theRepairListNamesEachProblemOnceInTheWordsOfTheBeat() throws {
        let list = faults(try manifest()) { samples in
            for i in samples.indices { samples[i].texts[0].content = String(repeating: "long ", count: 60); samples[i].texts[0].box.x = -30 }
        }
        #expect(list.count == 5)
        #expect(list.map(\.repairLine).allSatisfy { $0.contains("beat") && $0.count < 220 })
        #expect(list.first?.repairLine.contains("beat 1") == true)
    }
}
