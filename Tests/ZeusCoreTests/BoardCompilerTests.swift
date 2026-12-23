import Foundation
import Testing
@testable import ZeusCore

/// SplitMix64, so a failing seed replays exactly.
private struct Seeded: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

private let words = ["air", "molecule", "lift", "pressure", "the", "battery", "heat", "of", "light", "engine",
                     "électromagnétique", "réfrigérant", "échangeur", "thermodynamique", "la", "puissance",
                     "anticonstitutionnellement", "scattering", "orbit", "rotor"]

private func randomText(_ rng: inout Seeded, max: Int) -> String {
    var text = ""
    let count = Int.random(in: 1...8, using: &rng)
    for _ in 0..<count {
        let next = words.randomElement(using: &rng) ?? "air"
        if !text.isEmpty, text.count + next.count + 1 > max { break }
        text += text.isEmpty ? next : " " + next
    }
    return String(text.prefix(max))
}

private func randomInk(_ rng: inout Seeded) -> InkSource {
    switch Int.random(in: 0..<12, using: &rng) {
    case 0:
        return .stat(StatSpec(value: Double.random(in: -5_000_000...5_000_000, using: &rng), unit: "kilowatts",
                              caption: randomText(&rng, max: 80), decimals: Int.random(in: 0...4, using: &rng)))
    case 1:
        let samples = (0..<Int.random(in: 1...8, using: &rng)).map { index in
            PlotSample(x: Double(index) * 3, y: Double.random(in: -200...90_000, using: &rng))
        }
        return .plot(PlotSpec(kind: Bool.random(using: &rng) ? .line : .bar, xLabel: "years", yLabel: "valeur",
                              series: [PlotSeries(name: "savings", samples: samples)]))
    case 2:
        return .path("M 0 0 L 100 100")
    default:
        return .glyph("sun")
    }
}

private func randomScript(_ seed: UInt64) -> BoardScript {
    var rng = Seeded(state: seed)
    var known: [String] = []
    let main = BoardLayout.allCases[Int(seed % UInt64(BoardLayout.allCases.count))]
    var beats: [BoardBeat] = []
    for b in 0..<Int.random(in: 1...7, using: &rng) {
        var items: [BoardItem] = []
        for i in 0..<Int.random(in: b == 0 ? 1...4 : 0...3, using: &rng) {
            let id = "i\(b)-\(i)"
            let status = Int.random(in: 0..<6, using: &rng) == 0 ? FactStatus.estimate : .real
            items.append(BoardItem(id: id, ink: randomInk(&rng), name: id, status: status, anchorWord: "light"))
            known.append(id)
        }
        var relations: [BoardRelation] = []
        var labels: [BoardLabel] = []
        if !known.isEmpty {
            for _ in 0..<Int.random(in: 0...3, using: &rng) {
                let kind = BoardRelationKind.allCases.randomElement(using: &rng) ?? .flowsTo
                relations.append(BoardRelation(kind: kind, from: known.randomElement(using: &rng) ?? "",
                                               to: known.randomElement(using: &rng) ?? ""))
            }
            for i in 0..<Int.random(in: 0...2, using: &rng) {
                let target = i < items.count ? items[i].id : (known.randomElement(using: &rng) ?? "")
                labels.append(BoardLabel(target: target, text: randomText(&rng, max: 60), anchorWord: "light"))
            }
        }
        let layout = seed % 3 == 0 ? (BoardLayout.allCases.randomElement(using: &rng) ?? main) : main
        beats.append(BoardBeat(id: "b\(b)", say: "The light goes through the air and then it reaches you.",
                               layout: layout, items: items, relations: relations, labels: labels))
    }
    return BoardScript(title: randomText(&rng, max: 120), subtitle: randomText(&rng, max: 200), beats: beats)
}

private func isVisible(_ cue: BoardCue, _ beat: Int) -> Bool {
    cue.beat <= beat && (cue.lastBeat.map { beat <= $0 } ?? true)
}

/// Liang-Barsky: does the segment enter the rect's interior?
private func crosses(_ a: BoardPoint, _ b: BoardPoint, _ r: BoardRect) -> Bool {
    var low = 0.0, high = 1.0
    let dx = b.x - a.x, dy = b.y - a.y
    for (p, q) in [(-dx, a.x - r.minX), (dx, r.maxX - a.x), (-dy, a.y - r.minY), (dy, r.maxY - a.y)] {
        if p == 0 {
            if q <= 0 { return false }
        } else if p < 0 {
            low = max(low, q / p)
        } else {
            high = min(high, q / p)
        }
    }
    return high - low > 1e-9
}

private func shrunk(_ r: BoardRect) -> BoardRect {
    BoardRect(x: r.minX + 0.5, y: r.minY + 0.5, width: r.width - 1, height: r.height - 1)
}

private let measurer = FixedWidthBoardTextMeasurer()

private func root(_ ink: BoardPlacedInk) -> String { ink.attachedTo ?? ink.id }

/// Every broken rule in a drawing, as words.
private func faults(_ d: BoardDrawing) -> [String] {
    var found: [String] = []
    let m = BoardMetrics.margin
    let inside = BoardRect(x: m, y: m, width: d.size.width - 2 * m, height: d.size.height - 2 * m)
    for text in d.texts {
        if !inside.contains(text.frame) { found.append("text outside margins: \(text.id)") }
        for width in [760.0, 1180.0] {
            let scale = width / d.size.width
            let font = max(text.style.pointSize * scale, 15)
            let natural = measurer.size(text.text, style: text.style)
            let factor = font / text.style.pointSize
            if natural.width * factor > text.frame.width * scale + 0.01 { found.append("clipped width at \(width): \(text.id)") }
            if natural.height * factor > text.frame.height * scale + 0.01 { found.append("clipped height at \(width): \(text.id)") }
        }
    }
    for ink in d.inks where !inside.contains(ink.frame) { found.append("ink outside margins: \(ink.id)") }
    for arrow in d.arrows {
        for p in [arrow.from, arrow.to] where p.x < m || p.x > d.size.width - m || p.y < m || p.y > d.size.height - m {
            found.append("arrow outside margins: \(arrow.id)")
        }
    }
    for beat in 0..<max(1, d.beatCount) {
        let inks = d.inks.filter { isVisible($0.cue, beat) }
        let texts = d.texts.filter { isVisible($0.cue, beat) }
        let arrows = d.arrows.filter { isVisible($0.cue, beat) }
        for (i, a) in inks.enumerated() {
            for b in inks.dropFirst(i + 1) where a.frame.intersects(b.frame) && root(a) != root(b) {
                found.append("inks \(a.id) \(b.id)")
            }
        }
        for (i, a) in texts.enumerated() {
            for b in texts.dropFirst(i + 1) where a.frame.intersects(b.frame) { found.append("texts \(a.id) \(b.id)") }
            for ink in inks where ink.frame.intersects(a.frame) {
                let ownStat = a.itemID == ink.id && a.id.hasPrefix("stat.") && ink.frame.contains(a.frame)
                if !ownStat { found.append("text \(a.id) on ink \(ink.id)") }
            }
            for arrow in arrows where legs(arrow).contains(where: { crosses($0.0, $0.1, shrunk(a.frame)) }) {
                found.append("arrow \(arrow.id) over text \(a.id)")
            }
        }
        for arrow in arrows {
            // An arrow may cross what it acts on, and whatever is attached to that.
            let ends = Set([arrow.fromItemID, arrow.toItemID].compactMap { id in inks.first { $0.id == id }.map(root) })
            for ink in inks where legs(arrow).contains(where: { crosses($0.0, $0.1, shrunk(ink.frame)) })
                && !ends.contains(root(ink)) {
                found.append("arrow \(arrow.id) over ink \(ink.id)")
            }
        }
        let labels = texts.filter { $0.id.hasPrefix("label.") }
        if labels.count > 7 { found.append("more than seven labels at beat \(beat)") }
        if labels.filter({ $0.cue.beat == beat }).count > 2 { found.append("more than two new labels at beat \(beat)") }
    }
    return found
}

private func legs(_ arrow: BoardArrow) -> [(BoardPoint, BoardPoint)] { Array(zip(arrow.path, arrow.path.dropFirst())) }

private func edgeDistance(_ p: BoardPoint, _ r: BoardRect) -> Double {
    let dx = max(r.minX - p.x, 0, p.x - r.maxX)
    let dy = max(r.minY - p.y, 0, p.y - r.maxY)
    if dx > 0 || dy > 0 { return (dx * dx + dy * dy).squareRoot() }
    return min(p.x - r.minX, r.maxX - p.x, p.y - r.minY, r.maxY - p.y)
}

private func item(_ id: String, _ anchor: String? = nil) -> BoardItem {
    BoardItem(id: id, ink: .glyph("sun"), name: id, anchorWord: anchor)
}

private func one(_ layout: BoardLayout, items: [BoardItem], relations: [BoardRelation] = [],
                 labels: [BoardLabel] = [], language: String = "en") -> BoardScript {
    BoardScript(title: "A title that says something", language: language,
                beats: [BoardBeat(id: "a", say: "The sun sends light to the air above you.", layout: layout,
                                  items: items, relations: relations, labels: labels)])
}

@Suite("Show layout: board compiler")
struct BoardCompilerTests {
    @Test func labelsNeverOverlapAcrossSeeds() {
        var askedItems = 0, placedItems = 0, askedLabels = 0, placedLabels = 0, arrows = 0, asked = 0
        for seed in UInt64(0)..<500 {
            let script = randomScript(seed)
            let result = BoardCompiler.compile(script, measure: measurer)
            let found = faults(result.drawing)
            #expect(found.isEmpty, "seed \(seed): \(found.prefix(4))")
            if !found.isEmpty { return }
            askedItems += script.beats.reduce(0) { $0 + $1.items.count }
            placedItems += result.drawing.inks.count
            askedLabels += script.beats.reduce(0) { $0 + min(2, $1.labels.count) }
            placedLabels += result.drawing.texts.filter { $0.id.hasPrefix("label.") }.count
            // The board draws each relation once, however many beats repeat it.
            asked += Set(script.beats.flatMap(\.relations).filter { $0.from != $0.to }
                .map { "\($0.kind.rawValue) \($0.from) \($0.to)" }).count
            arrows += result.drawing.arrows.filter { $0.relation != nil }.count
        }
        // A compiler that drops everything would pass the rules above.
        #expect(Double(placedItems) >= Double(askedItems) * 0.97, "items \(placedItems)/\(askedItems)")
        #expect(Double(placedLabels) >= Double(askedLabels) * 0.9, "labels \(placedLabels)/\(askedLabels)")
        #expect(Double(arrows) >= Double(asked) * 0.7, "arrows \(arrows)/\(asked)")
    }

    @Test func sameInputGivesIdenticalOutput() {
        for seed in UInt64(0)..<60 {
            let script = randomScript(seed)
            #expect(BoardCompiler.compile(script, measure: measurer) == BoardCompiler.compile(script, measure: measurer))
        }
    }

    @Test func compileStaysFast() {
        let clock = ContinuousClock()
        var worst = Duration.zero
        for seed in UInt64(0)..<100 {
            let script = randomScript(seed)
            let took = clock.measure { _ = BoardCompiler.compile(script, measure: measurer) }
            worst = max(worst, took)
        }
        // The target is 20 ms in release. This is a debug build on a busy shared machine (worst seen about 0.25 s).
        #expect(worst < .seconds(2), "worst \(worst)")
    }

    @Test func itemsKeepTheirPlaceAsBeatsArrive() {
        for seed in UInt64(0)..<80 {
            let script = randomScript(seed)
            let whole = BoardCompiler.compile(script, measure: measurer).drawing
            var prefix = script
            prefix.beats = Array(script.beats.prefix(max(1, script.beats.count / 2)))
            let part = BoardCompiler.compile(prefix, measure: measurer).drawing
            for ink in part.inks {
                #expect(whole.inks.first { $0.id == ink.id }?.frame == ink.frame, "seed \(seed) \(ink.id)")
            }
        }
    }

    @Test func everyLayoutHasAFocalItemAndItsOwnComposition() {
        var shapes: [[BoardRect]] = []
        for layout in BoardLayout.allCases {
            let d = BoardCompiler.compile(one(layout, items: ["a", "b", "c", "d"].map { item($0) }),
                                          measure: measurer).drawing
            #expect(d.inks.count == 4, "\(layout)")
            #expect(faults(d).isEmpty, "\(layout)")
            shapes.append(d.inks.map(\.frame))
            guard let first = d.inks.first else { continue }
            let area = first.frame.width * first.frame.height
            #expect(d.inks.allSatisfy { $0.frame.width * $0.frame.height <= area + 1 }, "focal \(layout)")
        }
        for (i, a) in shapes.enumerated() {
            #expect(!shapes.dropFirst(i + 1).contains(a), "two layouts look the same")
        }
    }

    @Test func forceArrowsPointAsStated() {
        let forces: [BoardRelationKind] = BoardRelationKind.allCases.filter(\.isForce)
        for kind in forces {
            for layout in BoardLayout.allCases {
                let script = one(layout, items: [item("car"), item("gas")],
                                 relations: [BoardRelation(kind: kind, from: "gas", to: "car")])
                let d = BoardCompiler.compile(script, measure: measurer).drawing
                let arrows = d.arrows.filter { $0.relation == kind }
                #expect(arrows.count == 1, "\(kind) \(layout)")
                guard let arrow = arrows.first, let car = d.inks.first(where: { $0.id == "car" }) else { continue }
                let dx = arrow.to.x - arrow.from.x, dy = arrow.to.y - arrow.from.y
                switch kind.direction {
                case .up: #expect(dy < -8 && abs(dx) < 0.01)
                case .down: #expect(dy > 8 && abs(dx) < 0.01)
                case .left: #expect(dx < -8 && abs(dy) < 0.01)
                case .right: #expect(dx > 8 && abs(dy) < 0.01)
                case nil: Issue.record("not a force")
                }
                // A push arrives at the thing it acts on; a pull leaves it.
                let touching = [.pushesUp, .pushesDown, .pushesLeft, .pushesRight].contains(kind) ? arrow.to : arrow.from
                #expect(edgeDistance(touching, car.frame) < 8, "\(kind) \(layout)")
            }
        }
    }

    @Test func forceArrowLengthFollowsTheStatedValue() {
        let items = [item("car"),
                     BoardItem(id: "weight", ink: .stat(StatSpec(value: 900, unit: "N"))),
                     BoardItem(id: "lift", ink: .stat(StatSpec(value: 300, unit: "N")))]
        let script = one(.forces, items: items, relations: [
            BoardRelation(kind: .pullsDown, from: "weight", to: "car"),
            BoardRelation(kind: .pushesUp, from: "lift", to: "car"),
        ])
        let arrows = BoardCompiler.compile(script, measure: measurer).drawing.arrows.filter { $0.relation != nil }
        #expect(arrows.count == 2)
        guard arrows.count == 2 else { return }
        let lengths = arrows.map { abs($0.to.y - $0.from.y) }
        #expect(abs(lengths[0] / lengths[1] - 3) < 0.001, "\(lengths)")
    }

    @Test func flowArrowsRunFromEdgeToEdge() {
        for layout in BoardLayout.allCases {
            let script = one(layout, items: [item("a"), item("b")],
                             relations: [BoardRelation(kind: .flowsTo, from: "a", to: "b")])
            let d = BoardCompiler.compile(script, measure: measurer).drawing
            guard let arrow = d.arrows.first(where: { $0.relation == .flowsTo }), d.inks.count == 2 else {
                Issue.record("no arrow in \(layout)")
                continue
            }
            #expect(edgeDistance(arrow.from, d.inks[0].frame) < 8)
            #expect(edgeDistance(arrow.to, d.inks[1].frame) < 8)
        }
    }

    @Test func longFrenchLabelsFit() {
        let first = "Échangeur thermique à très haute efficacité énergétique"
        let second = "Le réfrigérant s'évapore et absorbe la chaleur extérieure"
        for layout in BoardLayout.allCases {
            let script = one(layout, items: [item("a"), item("b"), item("c"), item("d")],
                             relations: [BoardRelation(kind: .flowsTo, from: "a", to: "b")],
                             labels: [BoardLabel(target: "a", text: first), BoardLabel(target: "b", text: second)],
                             language: "fr")
            let d = BoardCompiler.compile(script, measure: measurer).drawing
            let labels = d.texts.filter { $0.id.hasPrefix("label.") }
            #expect(labels.map { $0.text.replacingOccurrences(of: "\n", with: " ") } == [first, second], "\(layout)")
            #expect(faults(d).isEmpty, "\(layout): \(faults(d))")
        }
    }

    @Test func labelsAwayFromTheirItemGetALeader() {
        for seed in UInt64(0)..<200 {
            let d = BoardCompiler.compile(randomScript(seed), measure: measurer).drawing
            // Words that point at a part or an arrow are placed by that spot, not by the item's frame.
            for label in d.texts where label.id.hasPrefix("label.") && !label.id.hasSuffix(".part") {
                guard let ink = d.inks.first(where: { $0.id == label.itemID }) else { continue }
                let f = label.frame, i = ink.frame
                let gapX = max(i.minX - f.maxX, f.minX - i.maxX, 0)
                let gapY = max(i.minY - f.maxY, f.minY - i.maxY, 0)
                if max(gapX, gapY) > 16 {
                    #expect(d.arrows.contains { $0.id == "leader." + label.id }, "seed \(seed) \(label.id)")
                }
            }
        }
    }

    @Test func statusTagsAreWrittenInTheScriptLanguage() {
        let claimed = BoardItem(id: "a", ink: .glyph("car"), status: .claimed)
        let en = BoardCompiler.compile(one(.hero, items: [claimed]), measure: measurer).drawing
        let fr = BoardCompiler.compile(one(.hero, items: [claimed], language: "fr"), measure: measurer).drawing
        #expect(en.texts.contains { $0.style == .tag && $0.text == "Claimed" })
        #expect(fr.texts.contains { $0.style == .tag && $0.text == "Annoncé" })
    }

    @Test func cuesFollowTheAnchorWords() {
        let script = one(.flow, items: [item("a", "sun"), item("b", "air")],
                         relations: [BoardRelation(kind: .flowsTo, from: "a", to: "b")],
                         labels: [BoardLabel(target: "b", text: "air", anchorWord: "air")])
        let d = BoardCompiler.compile(script, measure: measurer).drawing
        guard d.inks.count == 2, let arrow = d.arrows.first(where: { $0.relation != nil }),
              let label = d.texts.first(where: { $0.id.hasPrefix("label.") }) else {
            Issue.record("missing elements")
            return
        }
        #expect(d.inks[0].cue.start < d.inks[1].cue.start)
        #expect(d.inks.allSatisfy { $0.cue.duration >= 0.18 && $0.cue.duration <= 0.9 })
        #expect(label.cue.start >= d.inks[1].cue.end - 0.0001)
        #expect(arrow.cue.start >= d.inks[1].cue.start)
        #expect(label.cue.anchorWord == "air")
    }

    @Test func plotTicksAreRoundAndCoverTheData() {
        for (low, high) in [(3.0, 97.0), (-12.5, 4.0), (1000.0, 1001.0), (0.0, 7_300_000.0), (5.0, 5.0), (0.0, 1e-12)] {
            let spec = PlotSpec(series: [PlotSeries(name: "s", samples: [PlotSample(x: 0, y: low), PlotSample(x: 9, y: high)])])
            for scale in [BoardPlotScale.x(spec), BoardPlotScale.y(spec)] {
                #expect(scale.ticks.count >= 2 && scale.ticks.count <= 12)
                guard scale.ticks.count >= 2 else { continue }
                let step = scale.ticks[1] - scale.ticks[0]
                let magnitude = pow(10, (log10(step) + 1e-9).rounded(.down))
                let lead = step / magnitude
                #expect([1.0, 2.0, 5.0, 10.0].contains { abs($0 - lead) < 0.01 }, "step \(step)")
            }
            let y = BoardPlotScale.y(spec)
            #expect(y.lower <= low && y.upper >= high && y.lower < y.upper)
        }
        let spec = PlotSpec(xLabel: "years", yLabel: "euros", series: [
            PlotSeries(name: "savings", samples: [PlotSample(x: 0, y: 100), PlotSample(x: 30, y: 761)]),
        ])
        let d = BoardCompiler.compile(one(.plot, items: [BoardItem(id: "p", ink: .plot(spec))]), measure: measurer).drawing
        #expect(d.inks.first?.source == .plot(spec), "no invented points")
        #expect(d.texts.contains { $0.text == "years" })
        #expect(d.texts.filter { $0.id.hasPrefix("tick.") }.count >= 5)
        #expect(faults(d).isEmpty, "\(faults(d))")
    }

    @Test func impossibleInputGivesIssuesNotCrashes() {
        let huge = String(repeating: "x", count: 5000)
        let items = [item("n0")] + (0..<400).map { item("n\($0)") }
        let beat = BoardBeat(id: "a", say: huge, layout: .cycle, items: items,
                             relations: [BoardRelation(kind: .pushesUp, from: "ghost", to: "n0"),
                                         BoardRelation(kind: .flowsTo, from: "n0", to: "n0")],
                             labels: [BoardLabel(target: "ghost", text: huge), BoardLabel(target: "n1", text: huge),
                                      BoardLabel(target: "n2", text: "b")])
        let script = BoardScript(title: huge, subtitle: huge, beats: Array(repeating: beat, count: 200))
        let result = BoardCompiler.compile(script, measure: measurer)
        #expect(result.drawing.beatCount == ShowLimits.beats)
        #expect(faults(result.drawing).isEmpty, "\(faults(result.drawing).prefix(5))")
        let codes = Set(result.issues.map(\.code))
        #expect(codes.isSuperset(of: [.unknownID, .tooManyItems, .tooManyLabels, .duplicateID]), "\(codes)")
        #expect(result.issues.count <= 200)
        let empty = BoardCompiler.compile(BoardScript(title: "", beats: []), measure: measurer)
        #expect(empty.drawing.inks.isEmpty && empty.drawing.beatCount == 0)
    }

    @Test func theExampleScriptCompilesClean() throws {
        let script = try BoardScript.decode(json: ShowFixtures.skyBlueData)
        let result = BoardCompiler.compile(script, measure: measurer)
        #expect(result.issues.isEmpty, "\(result.issues.map(\.message))")
        #expect(result.drawing.inks.count == 6)
        #expect(result.drawing.arrows.filter { $0.relation != nil }.count == 4)
        #expect(result.drawing.texts.filter { $0.id.hasPrefix("label.") }.count == 4)
        #expect(faults(result.drawing).isEmpty, "\(faults(result.drawing))")
    }
}
