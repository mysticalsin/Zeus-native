import Foundation
import Testing
@testable import ZeusCore

private let measurer = FixedWidthBoardTextMeasurer()

private struct Sample: Sendable {
    var name: String
    var script: BoardScript
    var card: FactCard?
}

/// The curated boards in both languages and the four model-style scripts.
private func samples() throws -> [Sample] {
    var all: [Sample] = []
    for language in ["en", "fr"] {
        all += BuiltinBoards.all(language: language).map { Sample(name: "\($0.id) \(language)", script: $0.script, card: $0.card) }
    }
    for fixture in ShowDesignFixtures.all {
        all.append(Sample(name: fixture.name, script: try BoardScript.decode(json: Data(fixture.json.utf8)), card: nil))
    }
    return all
}

private func compiled(_ script: BoardScript) -> BoardCompilation { BoardCompiler.compile(script, measure: measurer) }

private func car(_ extra: [BoardItem], relations: [BoardRelation] = [], moves: [BoardMove] = [],
                 labels: [BoardLabel] = []) -> BoardScript {
    let items = [BoardItem(id: "car", ink: .glyph("car"), status: .prototype)] + extra
    return BoardScript(title: "Air pushes the car up", beats: [
        BoardBeat(id: "a", say: "The car carries air and blows it down to rise.", layout: .hero, items: items,
                  relations: relations, labels: labels, moves: moves),
    ])
}

@Suite("Show design: the picture shows the mechanism")
struct BoardDesignTests {
    @Test func curatedAndModelScriptsCompileWithNoIssues() throws {
        for sample in try samples() {
            let result = compiled(sample.script)
            #expect(result.issues.isEmpty, "\(sample.name): \(result.issues.map { "\($0.code.rawValue) \($0.beatID ?? "") \($0.itemID ?? "")" })")
            if sample.card != nil {
                let lint = ShowLint.check(sample.script, card: sample.card)
                #expect(lint.isEmpty, "\(sample.name): \(lint.map { "\($0.code.rawValue) \($0.beatID ?? "")" })")
            }
        }
    }

    @Test func attachedItemsSitOnTheNamedPart() throws {
        let tank = BoardItem(id: "tank", ink: .glyph("airTank"), at: BoardAttachment(item: "car", part: "cabin", place: .inside))
        let jet = BoardItem(id: "jet", ink: .glyph("nozzle"), at: BoardAttachment(item: "car", part: "underFront", place: .under))
        let d = compiled(car([tank, jet])).drawing
        let host = try #require(d.inks.first { $0.id == "car" })
        let inside = try #require(d.inks.first { $0.id == "tank" })
        let under = try #require(d.inks.first { $0.id == "jet" })
        let glyph = try #require(InkGlyphs.glyph(named: "car"))
        let cabin = try #require(glyph.location(of: "cabin"))
        let underside = try #require(glyph.location(of: "underFront"))
        #expect(inside.attachedTo == "car" && under.attachedTo == "car")
        #expect(host.frame.contains(inside.frame), "the tank is inside the car's outline")
        #expect(abs(inside.frame.midX - glyph.point(cabin, in: host.frame).x) < 1)
        #expect(abs(under.frame.minY - glyph.point(underside, in: host.frame).y) < 1, "the nozzle hangs from the underside")
    }

    @Test func weightAndLiftAreBigArrowsOnTheCarThatLeavesTheRoad() throws {
        let jet = BoardItem(id: "jet", ink: .glyph("nozzle"), at: BoardAttachment(item: "car", part: "underFront", place: .under))
        let d = compiled(car([jet], relations: [BoardRelation(kind: .pullsDown, from: "gravity", to: "car"),
                                                BoardRelation(kind: .pushesUp, from: "jet", to: "car")],
                             moves: [BoardMove(target: "car", kind: .rise), BoardMove(target: "jet", kind: .stream)])).drawing
        let host = try #require(d.inks.first { $0.id == "car" })
        let lift = d.lift(of: "car", atBeat: 0)
        #expect(lift >= 40 && d.lift(of: "jet", atBeat: 0) == lift, "the car and its nozzle rise together")
        let weight = try #require(d.arrows.first { $0.relation == .pullsDown })
        let up = try #require(d.arrows.first { $0.relation == .pushesUp })
        #expect(weight.to.y - weight.from.y >= 90 && up.from.y - up.to.y >= 90, "forces are seen first")
        #expect(abs(weight.from.y - (host.frame.midY - lift)) < 1, "weight pulls from the middle")
        #expect(up.to.y < up.from.y && up.to.y < host.frame.maxY - lift && up.from.y <= host.frame.maxY,
                "lift pushes the underside up from the road")
        let stream = try #require(d.motions.first { $0.kind == .stream })
        #expect(stream.toward == .down && stream.length > 20)
    }

    @Test func theSubjectStaysForTheWholeShow() throws {
        for sample in try samples() {
            let d = compiled(sample.script).drawing
            let id = try #require(d.subjectID, "\(sample.name)")
            let ink = try #require(d.inks.first { $0.id == id })
            #expect(ink.cue.beat == 0 && ink.cue.lastBeat == nil, "\(sample.name) lost its subject")
            #expect(d.recapBeat == d.beatCount - 1)
        }
        // Even when later beats ask for more than the sheet holds.
        let beats = (0..<6).map { b in
            BoardBeat(id: "b\(b)", say: "More and more things keep arriving on the sheet now.", layout: .hero,
                      items: (0..<3).map { BoardItem(id: "i\(b)-\($0)", ink: .glyph("sun")) })
        }
        let d = compiled(BoardScript(title: "Many things arrive", beats: beats)).drawing
        #expect(d.inks.first { $0.id == d.subjectID }?.cue.lastBeat == nil)
    }

    @Test func theSubjectIsLargeAndInTheMiddle() throws {
        for sample in try samples() {
            let d = compiled(sample.script).drawing
            let ink = try #require(d.inks.first { $0.id == d.subjectID })
            #expect(ink.frame.width >= 380 || ink.frame.height >= 330, "\(sample.name) \(ink.frame)")
            #expect(abs(ink.frame.midX - 600) < 80, "\(sample.name)")
        }
    }

    @Test func inputsStandLeftAndResultsRight() throws {
        let board = try #require(BuiltinBoards.match(topic: "photosynthesis", language: "en"))
        let d = compiled(board.script).drawing
        for id in ["sun", "water", "co2"] { #expect((d.inks.first { $0.id == id }?.frame.midX ?? 999) < 600, "\(id)") }
        for id in ["o2", "sugar", "tree"] { #expect((d.inks.first { $0.id == id }?.frame.midX ?? 0) > 600, "\(id)") }
    }

    /// At the narrowest panel a sheet point covers 760/1200 screen points.
    @Test func wordsAreNeverDrawnUnderTheTextFloor() throws {
        let narrow = BoardCompiler.minimumRenderedWidth / BoardMetrics.sheet.width
        for sample in try samples() {
            let d = compiled(sample.script).drawing
            for text in d.texts {
                let size = text.style.drawnPointSize(viewScale: narrow)
                #expect(size * narrow >= BoardCompiler.minimumRenderedText - 0.01, "\(sample.name) \(text.id)")
                // The bigger letters still fit the frame reserved for them.
                let lines = Double(text.text.split(separator: "\n", omittingEmptySubsequences: false).count)
                let needed = lines * text.style.lineHeight * size / text.style.pointSize
                #expect(needed <= text.frame.height + 2, "\(sample.name) \(text.id)")
            }
        }
        #expect(BoardTextStyle.label.drawnPointSize(viewScale: 1) == 24)
        #expect(BoardTextStyle.label.drawnPointSize(viewScale: .nan) == 24)
        #expect(BoardTextStyle.tag.drawnPointSize(viewScale: 0.001) < 30)
    }

    @Test func theSubjectFillsMostOfTheSheetUnderTheTitle() throws {
        for sample in try samples() {
            let d = compiled(sample.script).drawing
            let subject = try #require(d.inks.first { $0.id == d.subjectID }, "\(sample.name)")
            #expect(subject.frame.width >= 0.3 * d.size.width || subject.frame.height >= 0.6 * 498, "\(sample.name)")
        }
    }

    @Test func leadersCrossNoArrowAndNoOtherLeader() throws {
        for sample in try samples() {
            let d = compiled(sample.script).drawing
            for beat in 0..<d.beatCount {
                let shown = d.arrows.filter { $0.cue.beat <= beat && ($0.cue.lastBeat ?? d.beatCount) >= beat }
                for leader in shown where leader.relation == nil {
                    for other in shown where other.id != leader.id {
                        for (a, b) in zip(other.path, other.path.dropFirst()) {
                            #expect(!BoardGeometry.intersect(leader.from, leader.to, a, b),
                                    "\(sample.name) beat \(beat): \(leader.id) crosses \(other.id)")
                        }
                    }
                }
            }
        }
    }

    @Test func aForceIsNamedRightBesideItsArrow() throws {
        let script = car([], relations: [BoardRelation(kind: .pullsDown, from: "gravity", to: "car")],
                         labels: [BoardLabel(target: "gravity", text: "weight pulls it down")])
        let d = compiled(script).drawing
        let label = try #require(d.texts.first { $0.id.hasPrefix("label.") })
        let arrow = try #require(d.arrows.first { $0.relation == .pullsDown })
        #expect(!d.arrows.contains { $0.id == "leader." + label.id })
        let gap = max(0, max(arrow.from.x - label.frame.maxX, label.frame.minX - arrow.from.x))
        #expect(gap <= 45, "beside the shaft, not across the sheet")
    }

    private func board(_ id: String, _ language: String = "en") throws -> BoardDrawing {
        compiled(try #require(BuiltinBoards.all(language: language).first { $0.id == id }).script).drawing
    }

    private func fixture(_ name: String, _ language: String = "en") throws -> BoardDrawing {
        let scripts = language == "fr" ? ShowDesignFixtures.french : ShowDesignFixtures.all
        let found = try #require(scripts.first { $0.name == name })
        return compiled(try BoardScript.decode(json: Data(found.json.utf8))).drawing
    }

    private func live(_ cue: BoardCue, _ beat: Int) -> Bool { cue.beat <= beat && (cue.lastBeat ?? .max) >= beat }

    @Test func onlyALoopsWayBackHasACorner() throws {
        for sample in try samples() {
            let d = compiled(sample.script).drawing
            for arrow in d.arrows where !arrow.via.isEmpty {
                // Flows lead from where it ends to where it starts.
                var seen: Set<String> = []
                var queue = [arrow.toItemID].compactMap { $0 }
                while let id = queue.popLast() {
                    for next in d.arrows where next.id != arrow.id && next.relation != nil && next.fromItemID == id {
                        if let to = next.toItemID, seen.insert(to).inserted { queue.append(to) }
                    }
                }
                #expect(arrow.fromItemID.map(seen.contains) == true, "\(sample.name): \(arrow.id) bends")
            }
        }
    }

    @Test func sunlightStopsAtTheSideOfTheEarthItFalls() throws {
        let glyph = try #require(InkGlyphs.glyph(named: "tiltedEarth"))
        for language in ["en", "fr"] {
            let d = try fixture("seasons", language)
            let earth = try #require(d.inks.first { $0.id == "earth" })
            let centre = glyph.point(BoardPoint(x: 60, y: 68), in: earth.frame)
            let radius = 46 * glyph.fitted(in: earth.frame).width / glyph.box.width
            let rays = d.arrows.filter { $0.toItemID == "earth" && $0.relation == .flowsTo }
            #expect(rays.count == 3)
            for ray in rays {
                for step in 0...50 {
                    let t = Double(step) / 50
                    let x = ray.from.x + (ray.to.x - ray.from.x) * t, y = ray.from.y + (ray.to.y - ray.from.y) * t
                    #expect(hypot(x - centre.x, y - centre.y) >= radius - 2, "\(language) \(ray.id) is inside the globe")
                }
                #expect(abs(hypot(ray.to.x - centre.x, ray.to.y - centre.y) - radius) <= 2, "\(language) \(ray.id)")
                let facing = (ray.to.x - centre.x) * (ray.from.x - centre.x) + (ray.to.y - centre.y) * (ray.from.y - centre.y)
                #expect(facing > 0, "\(language) \(ray.id) ends on the night side")
            }
            // January's light lands south of the equator, which leans 23 degrees.
            let january = try #require(rays.first { $0.fromItemID == "sunJan" })
            #expect((january.to.x - centre.x) * 0.39 - (january.to.y - centre.y) * 0.92 < 0)
        }
    }

    @Test func theChartSaysItsNumbersAreAnExample() throws {
        for (language, word) in [("en", "example"), ("fr", "exemple")] {
            let d = try fixture("llm-next-word", language)
            let last = d.beatCount - 1
            #expect(d.texts.contains { live($0.cue, last) && $0.itemID == "scores" && $0.text.lowercased().contains(word) },
                    "\(language): \(d.texts.filter { $0.itemID == "scores" }.map(\.text))")
        }
    }

    @Test func theSkyStoryNeverSpeaksOfTheMoon() throws {
        for language in ["en", "fr"] {
            let board = try #require(BuiltinBoards.all(language: language).first { $0.id == "sky-blue" })
            for beat in board.script.beats {
                #expect(!beat.say.contains("Moon") && !beat.say.contains("Lune"), "\(beat.say)")
            }
        }
    }

    @Test func noWordsSitOnTheGroundLine() throws {
        let glyph = try #require(InkGlyphs.glyph(named: ShowGlyphs.sportsCar))
        for language in ["en", "fr"] {
            let d = try board("tesla-fly", language)
            let car = try #require(d.inks.first { $0.id == "car" })
            let line = glyph.point(BoardPoint(x: 0, y: try #require(glyph.groundLine)), in: car.frame).y
            for text in d.texts where text.frame.maxX > car.frame.minX && text.frame.minX < car.frame.maxX {
                #expect(text.frame.maxY < line - 2 || text.frame.minY > line + 2, "\(language): \(text.text) \(text.frame)")
            }
            // Keeping off the road must not send a force's words away on a leader.
            let fans = d.texts.filter { $0.id.hasPrefix("label.") && ($0.text.contains("BAS") || $0.text.contains("DOWN")) }
            #expect(!fans.isEmpty)
            for text in fans { #expect(!d.arrows.contains { $0.id == "leader." + text.id }, "\(language): \(text.text)") }
        }
    }

    @Test func bothJuneRaysAreOnTheSheetTogether() throws {
        let d = try fixture("seasons")
        let rays = d.arrows.filter { $0.fromItemID == "sun" && $0.toItemID == "earth" && live($0.cue, 2) }
        #expect(rays.count == 2 && rays.allSatisfy { $0.via.isEmpty }, "\(rays.map(\.id))")
    }

    @Test func eveningLightIsOneLevelStraightRayFromALowSun() throws {
        for language in ["en", "fr"] {
            let d = try board("sky-blue", language)
            let rays = d.arrows.filter { $0.role == .force && $0.relation == .flowsTo }
            let ray = try #require(rays.first)
            #expect(rays.count == 1 && ray.via.isEmpty && abs(ray.from.y - ray.to.y) < 1, "\(ray.from) \(ray.to)")
            let sun = try #require(d.inks.first { $0.id == "lowSun" })
            let air = try #require(d.inks.first { $0.id == "air" })
            #expect(sun.frame.maxX <= air.frame.minX && sun.frame.midY > air.frame.midY)
            #expect(ray.from.x < air.frame.minX && ray.to.x > air.frame.maxX)
            #expect(!d.texts.contains { $0.text.contains("Moon") || $0.text.contains("Lune") })
        }
    }

    @Test func teslaForcesAreNamedBesideTheirArrowsAndTheEndKeepsOneLift() throws {
        for language in ["en", "fr"] {
            let d = try board("tesla-fly", language)
            let words = d.texts.filter { live($0.cue, 3) && $0.id.hasPrefix("label.") }
            #expect(words.count == 2, "\(words.map(\.text))")
            #expect(!d.inks.contains { $0.id == "balloon" && live($0.cue, 3) })
            for label in words {
                #expect(!d.arrows.contains { $0.id == "leader." + label.id }, "\(label.text)")
                let near = d.arrows.contains { arrow in
                    arrow.relation?.isForce == true && live(arrow.cue, 3)
                        && max(arrow.from.x - label.frame.maxX, label.frame.minX - arrow.from.x) <= 45
                }
                #expect(near, "\(label.text)")
            }
            let last = d.beatCount - 1
            let forces = d.arrows.filter { $0.relation?.isForce == true && live($0.cue, last) }
            #expect(forces.map(\.relation) == [.pushesUp])
            #expect(!d.inks.contains { ($0.id == "fan" || $0.id == "tank") && live($0.cue, last) })
            #expect(!d.texts.contains { $0.id == "tag.fan" && live($0.cue, last) })
        }
    }

    @Test func fuelComesInFromAboveTheCombustionChamber() throws {
        let d = try fixture("jet-engine")
        let engine = try #require(d.inks.first { $0.id == "engine" })
        let fuel = try #require(d.inks.first { $0.id == "fuel" })
        let arrow = try #require(d.arrows.first { $0.fromItemID == "fuel" })
        #expect(fuel.frame.maxY <= engine.frame.minY)
        #expect(arrow.via.isEmpty && arrow.from.y < arrow.to.y && abs(arrow.from.x - arrow.to.x) < 12)
    }

    @Test func theLastBeatKeepsTheSubjectAndOneTakeaway() throws {
        for sample in try samples() where sample.script.beats.count >= 3 {
            let d = compiled(sample.script).drawing
            let last = d.beatCount - 1
            let subject = try #require(d.inks.first { $0.id == d.subjectID })
            #expect(subject.cue.lastBeat == nil, "\(sample.name)")
            let stale = d.texts.filter {
                $0.id.hasPrefix("label.") && !$0.id.hasSuffix(".value") && $0.cue.beat < last && ($0.cue.lastBeat ?? last) >= last
            }
            #expect(stale.isEmpty, "\(sample.name): \(stale.map(\.text))")
        }
    }

    @Test func theWhatIfTagSaysWhatItSupposesAndCoversNothing() throws {
        let board = try #require(BuiltinBoards.all(language: "en").first { $0.id == "compound-interest" })
        let d = compiled(board.script).drawing
        let tag = try #require(d.texts.first { $0.id.hasPrefix("tag.") })
        #expect(tag.text.hasSuffix("7%?"), "\(tag.text)")
        for other in d.texts where other.id != tag.id && other.cue.beat == 0 {
            #expect(!other.frame.intersects(tag.frame), "\(other.id)")
        }
    }

    @Test func anInsetStaysInsideTheOutlineItSitsIn() {
        let factory = BoardItem(id: "r", ink: .glyph("ribosome"), at: BoardAttachment(item: "cell", part: "mitochondrion2", place: .inside))
        let d = compiled(BoardScript(title: "A cell builds the spike", beats: [
            BoardBeat(id: "a", say: "A ribosome sits inside the cell.", layout: .hero,
                      items: [BoardItem(id: "cell", ink: .glyph("cell")), factory]),
        ])).drawing
        let host = d.inks.first { $0.id == "cell" }
        let inset = d.inks.first { $0.id == "r" }
        #expect(host != nil && inset != nil)
        if let host, let inset { #expect(BoardGeometry.isWithinOutline(inset.frame, of: host.frame)) }
    }

    @Test func aChartIsDrawnAsFarAsTheStoryHasGot() throws {
        let board = try #require(BuiltinBoards.all(language: "en").first { $0.id == "compound-interest" })
        let d = compiled(board.script).drawing
        let reveals = d.motions.filter { $0.kind == .reveal }.map(\.length)
        #expect(reveals == reveals.sorted() && reveals.last == 30 && (reveals.first ?? 30) == 10)
        let values = d.texts.filter { $0.id.hasSuffix(".value") }
        #expect(values.count == 4, "the sums are written on their lines: \(values.map(\.text))")
    }

    @Test func whatTheStorySaysIsGoneLeavesTheSheet() throws {
        let fixture = try #require(ShowDesignFixtures.all.first { $0.name == "mrna-vaccine" })
        let d = compiled(try BoardScript.decode(json: Data(fixture.json.utf8))).drawing
        let recipe = try #require(d.inks.first { $0.id == "recipe" })
        #expect(recipe.cue.lastBeat == d.beatCount - 2)
    }

    @Test func wordTilesCarryTheScriptsWords() throws {
        let d = try fixture("llm-next-word")
        let words = try #require(d.inks.first { $0.id == "words" })
        #expect(words.words == ["THE", "CAT", "SAT", "ON", "THE"] && words.moreWords == ["MAT"])
        #expect(d.motions.contains { $0.kind == .link })
        let back = try #require(d.arrows.first { $0.fromItemID == "scores" && $0.toItemID == "words" })
        let tile = try #require(BoardPlacedInk.tiles(6, in: words.frame).last)
        #expect(!back.via.isEmpty && abs(back.to.x - tile.midX) < 2, "the loop ends at the new word")
        #expect(!d.texts.contains { $0.id.hasPrefix("tag.") })
    }

    @Test func wordsAreNeverCutShort() throws {
        for sample in try samples() {
            #expect(!compiled(sample.script).drawing.texts.contains { $0.text.contains("…") }, "\(sample.name)")
        }
        let long = "an unreasonably long label that goes on and on well past any place it could be written on this sheet"
        let script = car([], labels: [BoardLabel(target: "car", text: String(long.prefix(60)))])
        let result = compiled(script)
        for text in result.drawing.texts where text.id.hasPrefix("label.") {
            #expect(text.text.replacingOccurrences(of: "\n", with: " ") == String(long.prefix(60)))
        }
        #expect(ShowLint.check(script, card: nil).contains { $0.code == .clipped }, "lint catches it first")
        let fixed = ShowRepair.fixLocally(script, card: nil)
        #expect(fixed.beats[0].labels.isEmpty)
    }

    @Test func noTwoLabelsOnABuiltInBoardComeCloserThanASmallGap() {
        for language in ["en", "fr"] {
            for board in BuiltinBoards.all(language: language) {
                let d = compiled(board.script).drawing
                for beat in 0..<d.beatCount {
                    let labels = d.texts.filter { $0.id.hasPrefix("label.") && live($0.cue, beat) }
                    for (i, a) in labels.enumerated() {
                        for b in labels.dropFirst(i + 1) {
                            #expect(BoardGeometry.gap(a.frame, b.frame) >= BoardCompiler.labelGap,
                                    "\(board.id) \(language) beat \(beat): \(a.text) / \(b.text)")
                        }
                    }
                }
            }
        }
    }

    @Test func eachTextHasOneOwnerAndStatusIsSaidOnce() throws {
        for sample in try samples() {
            let d = compiled(sample.script).drawing
            for beat in 0..<d.beatCount {
                let visible = d.texts.filter { $0.cue.beat <= beat && ($0.cue.lastBeat.map { beat <= $0 } ?? true) }
                for (i, a) in visible.enumerated() {
                    #expect(!visible.dropFirst(i + 1).contains { $0.frame.intersects(a.frame) }, "\(sample.name) \(a.id)")
                }
                let tags = visible.filter { $0.id.hasPrefix("tag.") }.map(\.text)
                #expect(Set(tags).count == tags.count, "\(sample.name) \(tags)")
            }
        }
    }

    @Test func newScriptFieldsDecodeAndSurviveRepair() throws {
        let script = try BoardScript.decode(json: Data(ShowDesignFixtures.mrnaVaccine.utf8))
        #expect(script.beats[1].items[0].at == BoardAttachment(item: "cell", part: "cytoplasm", place: .inside))
        let again = try BoardScript.decode(json: JSONEncoder().encode(script))
        #expect(again == script)
        #expect(ShowRepair.fixLocally(script, card: nil) == script)
        var bad = script
        bad.beats[1].items[0].at = BoardAttachment(item: "ghost")
        bad.beats[1].moves = [BoardMove(target: "ghost", kind: .pulse)]
        let fixed = ShowRepair.fixLocally(bad, card: nil)
        #expect(fixed.beats[1].items[0].at == nil && fixed.beats[1].moves.isEmpty)
    }
}
