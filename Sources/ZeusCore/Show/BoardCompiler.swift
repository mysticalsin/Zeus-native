import Foundation

/// Turns a `BoardScript` (named items, roles and relations) into placed drawings on the virtual sheet.
///
/// Pure and deterministic. It is also causal: beat N is placed from beats 0 to N only, so compiling a
/// script as its beats stream in never moves anything already drawn. A later beat can only retire an
/// element (by setting its cue's `lastBeat`) to make room or to keep seven labels at most.
///
/// Text frames are reserved for the smallest supported sheet: the renderer draws each text at
/// `max(style.pointSize, 15 / scale)` sheet points, where `scale` is rendered width over 1200, and it
/// then fits its frame at every width from `minimumRenderedWidth` up.
public enum BoardCompiler {
    public static let minimumRenderedWidth: Double = 760
    public static let minimumRenderedText: Double = 15
    public static let visibleLabels = ShowLimits.visibleLabels
    public static let newLabelsPerBeat = ShowLimits.labelsPerBeat
    public static let visibleItems = ShowLimits.visibleItems

    /// How much larger than its design size a style must be reserved to stay readable at the minimum width.
    public static func textScale(_ style: BoardTextStyle) -> Double {
        let smallest: Double = minimumRenderedText * BoardMetrics.sheet.width / minimumRenderedWidth
        return max(1, smallest / style.pointSize)
    }

    public static func compile(_ script: BoardScript, measure: any BoardTextMeasuring) -> BoardCompilation {
        var run = BoardRun(measure: measure, french: script.language.lowercased().hasPrefix("fr"))
        let beats = Array(script.beats.prefix(ShowLimits.beats))
        if script.beats.count > beats.count {
            run.issue(.oversized, nil, nil, "Only the first \(ShowLimits.beats) beats are drawn.")
        }
        if !beats.isEmpty { run.titleBlock(title: script.title, subtitle: script.subtitle) }
        for (index, beat) in beats.enumerated() { run.place(beat, index: index) }
        return BoardCompilation(drawing: BoardDrawing(beatCount: beats.count, inks: run.inks,
                                                      arrows: run.arrows, texts: run.texts),
                                issues: run.issues)
    }
}

/// The state of one compilation. Visible means not yet retired.
private struct BoardRun {
    let measure: any BoardTextMeasuring
    let french: Bool
    var inks: [BoardPlacedInk] = []
    var arrows: [BoardArrow] = []
    var texts: [BoardPlacedText] = []
    var issues: [ShowIssue] = []
    /// Item id to the space it holds, including the room for its words.
    var cells: [String: BoardRect] = [:]
    var index: [String: Int] = [:]
    var beat = 0
    var beatID = ""
    var narration: [String] = []

    private static let speechRate: Double = 2.5
    private static let maxIssues = 200

    init(measure: any BoardTextMeasuring, french: Bool) {
        self.measure = measure
        self.french = french
    }

    mutating func issue(_ code: ShowIssue.Code, _ beat: String?, _ item: String?, _ message: String) {
        guard issues.count < Self.maxIssues else { return }
        issues.append(ShowIssue(code: code, beatID: beat, itemID: item.map { String($0.prefix(ShowLimits.identifier)) },
                                message: message))
    }

    // MARK: Sizes and cues

    /// The space a text needs on the sheet, large enough for the smallest rendered width.
    func reserved(_ text: String, _ style: BoardTextStyle) -> BoardSize {
        let natural = measure.size(text, style: style)
        let factor = BoardCompiler.textScale(style)
        return BoardSize(width: (natural.width * factor).rounded(.up), height: (natural.height * factor).rounded(.up))
    }

    func wrap(_ text: String, _ style: BoardTextStyle, width: Double, lines: Int) -> String {
        BoardWords.wrap(text, style: style, width: width / BoardCompiler.textScale(style), maxLines: lines, measure: measure)
    }

    func spoken(_ anchor: String?) -> Double {
        guard let anchor else { return 0 }
        let wanted = BoardWords.normalized(String(anchor.prefix(ShowLimits.anchorWord)))
        guard !wanted.isEmpty, narration.count >= wanted.count else { return 0 }
        for start in 0...(narration.count - wanted.count) where Array(narration[start..<(start + wanted.count)]) == wanted {
            return Double(start) / Self.speechRate
        }
        return 0
    }

    func visibleInk(_ id: String) -> BoardPlacedInk? {
        guard let at = index[id], inks[at].cue.lastBeat == nil else { return nil }
        return inks[at]
    }

    /// When the item is drawn in the current beat: earlier items are already there.
    func drawnAt(_ ink: BoardPlacedInk) -> Double { ink.cue.beat == beat ? ink.cue.end : 0 }

    // MARK: Title

    mutating func titleBlock(title: String, subtitle: String) {
        var y: Double = BoardMetrics.margin
        let heading = wrap(String(title.prefix(ShowLimits.title)), .title, width: 1104, lines: 2)
        if !heading.isEmpty {
            let size = reserved(heading, .title)
            texts.append(BoardPlacedText(id: "title", text: heading, style: .title,
                                         frame: BoardRect(x: BoardMetrics.margin, y: y, width: size.width, height: size.height),
                                         cue: BoardCue(beat: 0, duration: 0.16)))
            y += size.height + 4
        }
        let line = wrap(String(subtitle.prefix(ShowLimits.subtitle)), .caption, width: 1104, lines: 1)
        guard !line.isEmpty else { return }
        let size = reserved(line, .caption)
        let frame = BoardRect(x: BoardMetrics.margin, y: y, width: size.width, height: size.height)
        guard frame.maxY <= BoardLayouts.content.minY else { return }
        texts.append(BoardPlacedText(id: "subtitle", text: line, style: .caption, frame: frame,
                                     cue: BoardCue(beat: 0, duration: 0.16)))
    }

    // MARK: A beat

    mutating func place(_ source: BoardBeat, index number: Int) {
        beat = number
        beatID = String(source.id.prefix(ShowLimits.identifier))
        narration = BoardWords.normalized(String(source.say.prefix(ShowLimits.say)))
        var items = Array(source.items.prefix(ShowLimits.items))
        if source.items.count > items.count {
            issue(.tooManyItems, beatID, nil, "Only the first \(ShowLimits.items) items of a beat are drawn.")
        }
        let relations = Array(source.relations.prefix(ShowLimits.relations))
        let labels = Array(source.labels.prefix(ShowLimits.labels))
        var needed = Set<String>()
        for item in items { needed.insert(item.id) }
        for relation in relations {
            needed.insert(relation.from)
            needed.insert(relation.to)
        }
        for label in labels { needed.insert(label.target) }

        var seen = Set<String>()
        items = items.filter { item in
            let fresh = seen.insert(item.id).inserted
            if !fresh { issue(.duplicateID, beatID, item.id, "Two items in one beat share an id.") }
            return fresh && index[item.id] == nil
        }
        if source.layout == .forces {
            // The body being pushed or pulled is placed first, so it takes the middle.
            let targets = Set(relations.filter { $0.kind.isForce }.map(\.to))
            items = items.filter { targets.contains($0.id) } + items.filter { !targets.contains($0.id) }
        }
        var order = 0
        for item in items {
            placeItem(item, layout: source.layout, relations: relations, needed: needed, order: order)
            order += 1
        }
        forceArrows(relations.filter { $0.kind.isForce })
        for (number, relation) in relations.enumerated() where !relation.kind.isForce {
            flowArrow(relation, number: number)
        }
        tags(for: items)
        placeLabels(labels, needed: needed)
    }

    // MARK: Items

    mutating func placeItem(_ item: BoardItem, layout: BoardLayout, relations: [BoardRelation],
                            needed: Set<String>, order: Int) {
        while inks.filter({ $0.cue.lastBeat == nil }).count >= BoardCompiler.visibleItems {
            if !retireOldest(keeping: needed) { break }
        }
        var found = slot(for: item, layout: layout, relations: relations)
        while found == nil {
            if !retireOldest(keeping: needed) { break }
            found = slot(for: item, layout: layout, relations: relations)
        }
        guard let slot = found else {
            issue(.tooManyItems, beatID, item.id, "There is no room left for this item.")
            return
        }
        var start = spoken(item.anchorWord)
        // Unanchored items are drawn one after the other.
        if item.anchorWord == nil { start = Double(order) * 0.3 }
        let longest = max(slot.ink.width, slot.ink.height)
        let duration = min(0.9, max(0.18, longest * 2.5 / 900))
        let cue = BoardCue(beat: beat, anchorWord: item.anchorWord, start: start, duration: duration)
        index[item.id] = inks.count
        cells[item.id] = slot.cell
        inks.append(BoardPlacedInk(id: item.id, source: item.ink, frame: slot.ink, role: item.role,
                                   status: item.status, cue: cue))
        switch item.ink {
        case .stat(let stat): statWords(stat, item: item, frame: slot.ink, cue: cue)
        case .plot(let spec): plotWords(spec, item: item, frame: slot.ink, cue: cue)
        case .glyph, .path: break
        }
    }

    /// The sides of an item that this beat's force arrows will need.
    private func headroom(for id: String, relations: [BoardRelation]) -> [BoardDirection] {
        var sides: [BoardDirection] = []
        for relation in relations where relation.to == id && relation.from != id {
            guard let direction = relation.kind.direction else { continue }
            sides.append(Self.isPush(relation.kind) ? Self.opposite(direction) : direction)
        }
        return sides
    }

    private static func opposite(_ direction: BoardDirection) -> BoardDirection {
        switch direction {
        case .up: .down
        case .down: .up
        case .left: .right
        case .right: .left
        }
    }

    private func isFree(_ slot: BoardSlot, _ held: Obstacles, headroom: [BoardDirection]) -> Bool {
        if held.blocks(BoardGeometry.inflate(slot.cell, 8)) { return false }
        let f = slot.ink
        let reach: Double = 48
        for side in headroom {
            let strip: BoardRect
            switch side {
            case .up: strip = BoardRect(x: f.midX - 8, y: f.minY - reach, width: 16, height: reach)
            case .down: strip = BoardRect(x: f.midX - 8, y: f.maxY, width: 16, height: reach)
            case .left: strip = BoardRect(x: f.minX - reach, y: f.midY - 8, width: reach, height: 16)
            case .right: strip = BoardRect(x: f.maxX, y: f.midY - 8, width: reach, height: 16)
            }
            if !BoardLayouts.content.contains(strip) || held.blocks(strip) { return false }
        }
        return true
    }

    private func slot(for item: BoardItem, layout: BoardLayout, relations: [BoardRelation]) -> BoardSlot? {
        var choices = BoardLayouts.slots(layout)
        var smallest = BoardSize(width: 96, height: 64)
        var scanSizes: [BoardSize] = [BoardSize(width: 196, height: 130), BoardSize(width: 160, height: 100),
                                      BoardSize(width: 124, height: 80), BoardSize(width: 96, height: 64)]
        var below: Double = 58
        switch item.ink {
        case .stat:
            smallest = BoardSize(width: 168, height: 100)
            scanSizes = [BoardSize(width: 220, height: 130), BoardSize(width: 176, height: 100)]
        case .plot:
            smallest = BoardSize(width: 300, height: 180)
            below = 84
            scanSizes = [BoardSize(width: 480, height: 280), BoardSize(width: 360, height: 220),
                         BoardSize(width: 300, height: 180)]
            // A plot needs room on its left for tick words.
            choices = choices.filter { $0.ink.minX >= 148 }
        case .glyph, .path:
            break
        }
        if layout == .forces, let side = side(for: item.id, relations: relations) {
            let preferred = choices.filter { $0.side == side }
            choices = preferred + choices.filter { $0.side != side }
        }
        let taken = held()
        let wanted = headroom(for: item.id, relations: relations)
        let fitting = choices.filter { $0.ink.width >= smallest.width && $0.ink.height >= smallest.height }
        for choice in fitting where isFree(choice, taken, headroom: wanted) { return choice }
        // Off the composition: the free spot nearest the sheet's centre of the largest size that fits.
        let area = BoardLayouts.content
        var isPlot = false
        if case .plot = item.ink { isPlot = true }
        let left: Double = isPlot ? area.minX + 108 : area.minX
        // A full sheet is the common failure: one quick pass with the smallest size rules it out.
        if let size = scanSizes.last, !hasRoom(size, below: below, left: left, taken) {
            return fitting.first { isFree($0, taken, headroom: []) }
        }
        // Headroom for forces is wanted, but an item is placed without it before it is refused.
        for (size, sides) in scanSizes.map({ ($0, wanted) }) + scanSizes.map({ ($0, []) }) {
            if sides.isEmpty, !wanted.isEmpty, size == scanSizes[0] {
                for choice in fitting where isFree(choice, taken, headroom: []) { return choice }
            }
            var best: BoardSlot?
            var bestDistance = Double.greatestFiniteMagnitude
            var y: Double = area.minY + (isPlot ? 24 : 4)
            while y + size.height + below <= area.maxY {
                var x: Double = left
                while x + size.width <= area.maxX {
                    let candidate = BoardSlot(x, y, size.width, size.height, below: below)
                    let centre = BoardPoint(x: x + size.width / 2, y: y + size.height / 2)
                    let distance = BoardGeometry.distance(centre, BoardPoint(x: 600, y: 420))
                    if distance < bestDistance, isFree(candidate, taken, headroom: sides) {
                        best = candidate
                        bestDistance = distance
                    }
                    x += 32
                }
                y += 24
            }
            if let best { return best }
        }
        return nil
    }

    private func hasRoom(_ size: BoardSize, below: Double, left: Double, _ taken: Obstacles) -> Bool {
        let area = BoardLayouts.content
        var y: Double = area.minY + (left > area.minX ? 24 : 4)
        while y + size.height + below <= area.maxY {
            var x: Double = left
            while x + size.width <= area.maxX {
                if isFree(BoardSlot(x, y, size.width, size.height, below: below), taken, headroom: []) { return true }
                x += 32
            }
            y += 24
        }
        return false
    }

    /// Where an actor of a force belongs: a push comes from the opposite side, a pull from its own.
    private func side(for id: String, relations: [BoardRelation]) -> BoardDirection? {
        for relation in relations where relation.from == id && relation.kind.isForce {
            guard let direction = relation.kind.direction else { continue }
            if !Self.isPush(relation.kind) { return direction }
            return Self.opposite(direction)
        }
        return nil
    }

    /// Hides the item drawn longest ago that this beat does not mention, with its words and arrows.
    mutating func retireOldest(keeping needed: Set<String>) -> Bool {
        guard let at = inks.firstIndex(where: { $0.cue.lastBeat == nil && $0.cue.beat < beat && !needed.contains($0.id) })
        else { return false }
        let id = inks[at].id
        let last = beat - 1
        inks[at].cue.lastBeat = last
        cells[id] = nil
        for i in texts.indices where texts[i].itemID == id && texts[i].cue.lastBeat == nil {
            texts[i].cue.lastBeat = last
            retireArrow("leader." + texts[i].id, last: last)
        }
        for i in arrows.indices where arrows[i].cue.lastBeat == nil && (arrows[i].fromItemID == id || arrows[i].toItemID == id) {
            arrows[i].cue.lastBeat = last
        }
        return true
    }

    mutating func retireArrow(_ id: String, last: Int) {
        for i in arrows.indices where arrows[i].id == id && arrows[i].cue.lastBeat == nil {
            arrows[i].cue.lastBeat = last
        }
    }

    // MARK: Words that belong to an ink

    /// A stat's number, unit and caption, inside its own frame.
    mutating func statWords(_ stat: StatSpec, item: BoardItem, frame: BoardRect, cue: BoardCue) {
        let number = BoardWords.number(stat.value, decimals: stat.decimals, french: french)
        var unit = String(stat.unit.prefix(ShowLimits.unit))
        var caption = String(stat.caption.prefix(ShowLimits.caption))
        let size = reserved(number, .number)
        guard size.width <= frame.width, size.height <= frame.height else {
            issue(.clipped, beatID, item.id, "The number is too wide for its place.")
            return
        }
        func add(_ part: String, _ text: String, _ style: BoardTextStyle, _ x: Double, _ y: Double, _ box: BoardSize) {
            texts.append(BoardPlacedText(id: "stat.\(part).\(item.id)", itemID: item.id, text: text, style: style,
                                         frame: BoardRect(x: x, y: y, width: box.width, height: box.height),
                                         role: item.role, status: stat.status, cue: cue))
        }
        add("number", number, .number, frame.minX, frame.minY, size)
        if !unit.isEmpty {
            let box = reserved(unit, .unit)
            if size.width + 8 + box.width <= frame.width {
                add("unit", unit, .unit, frame.minX + size.width + 8, frame.minY + size.height - box.height, box)
                unit = ""
            }
        }
        if !unit.isEmpty { caption = caption.isEmpty ? unit : unit + ", " + caption }
        let room = frame.height - size.height - 2
        let lineHeight = reserved("A", .caption).height
        let lines = min(3, Int(room / max(1, lineHeight)))
        guard !caption.isEmpty, lines > 0 else { return }
        let wrapped = wrap(caption, .caption, width: frame.width, lines: lines)
        let box = reserved(wrapped, .caption)
        guard !wrapped.isEmpty, box.height <= room, box.width <= frame.width else { return }
        add("caption", wrapped, .caption, frame.minX, frame.minY + size.height + 2, box)
    }

    /// Tick words left of and under the plot area, then the axis titles. A word with no room is left out.
    mutating func plotWords(_ spec: PlotSpec, item: BoardItem, frame: BoardRect, cue: BoardCue) {
        if spec.series.allSatisfy({ $0.samples.isEmpty }) {
            issue(.badInk, beatID, item.id, "The plot has no values.")
        }
        func add(_ id: String, _ text: String, _ style: BoardTextStyle, _ x: Double, _ y: Double,
                 _ role: BoardRole = .neutral) {
            guard !text.isEmpty else { return }
            let size = reserved(text, style)
            let box = BoardRect(x: x, y: y, width: size.width, height: size.height)
            guard isClear(box) else { return }
            texts.append(BoardPlacedText(id: "\(id).\(item.id)", itemID: item.id, text: text, style: style,
                                         frame: box, role: role, cue: cue))
        }
        let ys = BoardPlotScale.y(spec)
        for (number, value) in ys.ticks.enumerated() {
            let text = BoardWords.number(value, french: french)
            let size = reserved(text, .tag)
            let y = frame.maxY - ys.fraction(value) * frame.height - size.height / 2
            add("tick.y\(number)", text, .tag, frame.minX - size.width - 6, y)
        }
        let xs = BoardPlotScale.x(spec)
        for (number, value) in xs.ticks.enumerated() {
            let text = BoardWords.number(value, french: french)
            let size = reserved(text, .tag)
            let x = frame.minX + xs.fraction(value) * frame.width - size.width / 2
            add("tick.x\(number)", text, .tag, x, frame.maxY + 6)
        }
        let across = wrap(String(spec.xLabel.prefix(ShowLimits.caption)), .caption, width: frame.width, lines: 1)
        add("axis.x", across, .caption, frame.maxX - reserved(across, .caption).width, frame.maxY + 38)
        let up = wrap(String(spec.yLabel.prefix(ShowLimits.caption)), .caption, width: frame.width / 2, lines: 1)
        add("axis.y", up, .caption, frame.minX, frame.minY - reserved(up, .caption).height - 8)
        var right = frame.maxX
        for (number, series) in spec.series.prefix(ShowLimits.plotSeries).enumerated() {
            let name = wrap(String(series.name.prefix(ShowLimits.caption)), .tag, width: frame.width / 4, lines: 1)
            let size = reserved(name, .tag)
            right -= size.width
            add("series.\(number)", name, .tag, right, frame.minY - size.height - 8, series.role)
            right -= 16
        }
    }

    // MARK: Room

    /// What is on the sheet now, gathered once so that a search does not re-read it for every candidate.
    private struct Obstacles {
        var rects: [BoardRect] = []
        var segments: [(BoardPoint, BoardPoint)] = []

        func blocks(_ box: BoardRect) -> Bool {
            for rect in rects where rect.intersects(box) { return true }
            for (a, b) in segments where BoardGeometry.crosses(a, b, box) { return true }
            return false
        }

        func blocks(from a: BoardPoint, to b: BoardPoint) -> Bool {
            for rect in rects where BoardGeometry.crosses(a, b, rect) { return true }
            return false
        }
    }

    private func segments() -> [(BoardPoint, BoardPoint)] {
        arrows.compactMap { $0.cue.lastBeat == nil ? ($0.from, $0.to) : nil }
    }

    /// Space no new item may take: other items with their room, words and marks.
    private func held() -> Obstacles {
        var held = Obstacles(rects: [], segments: segments())
        for ink in inks where ink.cue.lastBeat == nil {
            if let cell = cells[ink.id] { held.rects.append(cell) }
        }
        for text in texts where text.cue.lastBeat == nil { held.rects.append(text.frame) }
        return held
    }

    /// The inks (but one) and words, each with a little air around it.
    private func drawn(ignoring: Set<String>, inkAir: Double, textAir: Double) -> [BoardRect] {
        var rects: [BoardRect] = []
        for ink in inks where ink.cue.lastBeat == nil && !ignoring.contains(ink.id) {
            rects.append(BoardGeometry.inflate(ink.frame, inkAir))
        }
        for text in texts where text.cue.lastBeat == nil { rects.append(BoardGeometry.inflate(text.frame, textAir)) }
        return rects
    }

    private static func fitsContent(_ box: BoardRect) -> Bool {
        let area = BoardLayouts.content
        // Plot axis titles may reach a little above the content area, under the title block.
        return box.minX >= area.minX && box.maxX <= area.maxX && box.minY >= area.minY - 16 && box.maxY <= area.maxY + 24
    }

    /// Whether a text may sit in `box`.
    private func isClear(_ box: BoardRect) -> Bool {
        guard Self.fitsContent(box) else { return false }
        return !Obstacles(rects: drawn(ignoring: [], inkAir: 0, textAir: 0), segments: segments())
            .blocks(BoardGeometry.inflate(box, 3))
    }

    /// Whether a straight mark crosses no item and no word.
    private func isClear(from a: BoardPoint, to b: BoardPoint, ignoring: Set<String>) -> Bool {
        !Obstacles(rects: drawn(ignoring: ignoring, inkAir: 4, textAir: 3)).blocks(from: a, to: b)
    }

    // MARK: Arrows

    private func endpoints(_ relation: BoardRelation) -> (BoardPlacedInk, BoardPlacedInk)? {
        guard relation.from != relation.to, let from = visibleInk(relation.from), let to = visibleInk(relation.to)
        else { return nil }
        return (from, to)
    }

    private mutating func rejected(_ relation: BoardRelation) {
        if relation.from == relation.to {
            issue(.arrowDirection, beatID, relation.from, "An item cannot act on itself.")
        } else {
            let missing = visibleInk(relation.from) == nil ? relation.from : relation.to
            issue(.unknownID, beatID, missing, "A relation names an item that is not on the sheet.")
        }
    }

    private static func isPush(_ kind: BoardRelationKind) -> Bool {
        switch kind {
        case .pushesUp, .pushesDown, .pushesLeft, .pushesRight: true
        default: false
        }
    }

    private struct Force {
        var relation: BoardRelation
        var number: Int
        /// The point on the edge of the thing acted on.
        var base: BoardPoint
        /// Unit vector from the edge outwards.
        var outX: Double
        var outY: Double
        var room: Double
        var weight: Double
    }

    /// The value an actor states, when it is a stat.
    private func stated(_ ink: BoardPlacedInk) -> Double? {
        if case .stat(let stat) = ink.source, stat.value.isFinite, stat.value != 0 { return abs(stat.value) }
        return nil
    }

    /// Forces on the body's edge. Lengths share one scale within the beat, so they stay proportional.
    private mutating func forceArrows(_ relations: [BoardRelation]) {
        var accepted: [(Int, BoardRelation, BoardPlacedInk, BoardPlacedInk)] = []
        for (number, relation) in relations.enumerated() {
            if let (from, to) = endpoints(relation) { accepted.append((number, relation, from, to)) }
            else { rejected(relation) }
        }
        let largest: Double = accepted.compactMap { stated($0.2) }.max() ?? 0
        var forces: [Force] = []
        for (number, relation, from, body) in accepted {
            guard let direction = relation.kind.direction else { continue }
            var dx: Double = 0
            var dy: Double = 0
            switch direction {
            case .up: dy = -1
            case .down: dy = 1
            case .left: dx = -1
            case .right: dx = 1
            }
            // A push arrives from behind; a pull leaves towards its direction.
            let out: Double = Self.isPush(relation.kind) ? -1 : 1
            let outX = dx * out
            let outY = dy * out
            var weight: Double = 1
            if largest > 0, let value = stated(from) { weight = value / largest }
            var best: (BoardPoint, Double)?
            // Several forces on one side spread along the edge: the middle first.
            for share in [0.5, 0.25, 0.75, 0.12, 0.88] {
                let base: BoardPoint
                if outX == 0 {
                    base = BoardPoint(x: body.frame.minX + body.frame.width * share,
                                      y: outY < 0 ? body.frame.minY - 2 : body.frame.maxY + 2)
                } else {
                    base = BoardPoint(x: outX < 0 ? body.frame.minX - 2 : body.frame.maxX + 2,
                                      y: body.frame.minY + body.frame.height * share)
                }
                let taken = forces.contains { BoardGeometry.distance($0.base, base) < 16 }
                    || arrows.contains { $0.cue.lastBeat == nil && $0.relation?.isForce == true
                        && (BoardGeometry.distance($0.from, base) < 16 || BoardGeometry.distance($0.to, base) < 16) }
                if taken { continue }
                let room = clearLength(from: base, outX: outX, outY: outY, body: body.id)
                if room > (best?.1 ?? 0) { best = (base, room) }
                if room >= 72 { break }
            }
            guard let (base, room) = best, room >= 16 else {
                issue(.overlap, beatID, body.id, "There is no room for this force.")
                continue
            }
            forces.append(Force(relation: relation, number: number, base: base, outX: outX, outY: outY,
                                room: room, weight: weight))
        }
        var scale: Double = 160
        for force in forces where force.weight > 0 { scale = min(scale, force.room / force.weight) }
        for force in forces {
            let length = max(9, scale * force.weight)
            let far = BoardPoint(x: force.base.x + force.outX * length, y: force.base.y + force.outY * length)
            let push = Self.isPush(force.relation.kind)
            guard length <= force.room else { continue }
            addArrow(force.relation, number: force.number, from: push ? far : force.base, to: push ? force.base : far)
        }
    }

    /// How far a mark can run from `base` before it meets an item, a word, another mark or the edge.
    private func clearLength(from base: BoardPoint, outX: Double, outY: Double, body: String) -> Double {
        let area = BoardLayouts.content
        var reach: Double = 160
        if outX < 0 { reach = min(reach, base.x - area.minX) }
        if outX > 0 { reach = min(reach, area.maxX - base.x) }
        if outY < 0 { reach = min(reach, base.y - area.minY) }
        if outY > 0 { reach = min(reach, area.maxY - base.y) }
        while reach >= 16 {
            let end = BoardPoint(x: base.x + outX * reach, y: base.y + outY * reach)
            if isClear(from: base, to: end, ignoring: [body]) { return reach }
            reach -= 6
        }
        return 0
    }

    private mutating func addArrow(_ relation: BoardRelation, number: Int, from: BoardPoint, to: BoardPoint) {
        guard let source = visibleInk(relation.from), let target = visibleInk(relation.to) else { return }
        let ready = max(drawnAt(source), drawnAt(target))
        let start = max(spoken(relation.anchorWord), ready)
        let duration = min(0.9, max(0.18, BoardGeometry.distance(from, to) / 900))
        let role: BoardRole = relation.kind.isForce ? .force : relation.kind == .flowsTo ? .flow : source.role
        arrows.append(BoardArrow(id: "arrow.\(beat).\(relation.kind.isForce ? "f" : "r")\(number)", from: from, to: to,
                                 relation: relation.kind, fromItemID: source.id, toItemID: target.id, role: role,
                                 status: source.status,
                                 cue: BoardCue(beat: beat, anchorWord: relation.anchorWord, start: start, duration: duration)))
    }

    /// A straight arrow from the source's edge to the target's edge that crosses nothing else.
    private mutating func flowArrow(_ relation: BoardRelation, number: Int) {
        guard let (from, to) = endpoints(relation) else {
            rejected(relation)
            return
        }
        // Already drawn by an earlier beat.
        if arrows.contains(where: { $0.cue.lastBeat == nil && $0.relation == relation.kind
            && $0.fromItemID == from.id && $0.toItemID == to.id }) { return }
        // Centre to centre first, then other points of each ink.
        let shifts: [(Double, Double)] = [(0, 0), (0, -0.3), (0, 0.3), (-0.3, 0), (0.3, 0)]
        for (ax, ay) in shifts {
            for (bx, by) in shifts {
                let a = BoardPoint(x: from.frame.midX + from.frame.width * ax, y: from.frame.midY + from.frame.height * ay)
                let b = BoardPoint(x: to.frame.midX + to.frame.width * bx, y: to.frame.midY + to.frame.height * by)
                let start = BoardGeometry.edge(of: BoardGeometry.inflate(from.frame, 5), from: a, towards: b)
                let end = BoardGeometry.edge(of: BoardGeometry.inflate(to.frame, 5), from: b, towards: a)
                if BoardGeometry.distance(start, end) < 16 { continue }
                // Neither end may run back through its own item.
                if BoardGeometry.crosses(start, end, from.frame) || BoardGeometry.crosses(start, end, to.frame) { continue }
                if isClear(from: start, to: end, ignoring: [from.id, to.id]) {
                    addArrow(relation, number: number, from: start, to: end)
                    return
                }
            }
        }
        issue(.overlap, beatID, to.id, "There is no clear path for this arrow.")
    }

    // MARK: Tags and labels

    private func tagWord(_ status: FactStatus) -> String? {
        switch status {
        case .real: nil
        case .prototype: "Prototype"
        case .claimed: french ? "Annoncé" : "Claimed"
        case .estimate: french ? "Estimation" : "Estimate"
        case .hypothetical: french ? "Et si" : "What if"
        }
    }

    private mutating func tags(for items: [BoardItem]) {
        for item in items {
            guard let ink = visibleInk(item.id) else { continue }
            var status = ink.status
            if case .stat(let stat) = ink.source, status == .real { status = stat.status }
            guard let word = tagWord(status) else { continue }
            if !write(word, style: .tag, id: "tag.\(item.id)", ink: ink, status: status,
                      cue: BoardCue(beat: beat, start: ink.cue.end, duration: 0.16), preferRight: false) {
                issue(.overlap, beatID, item.id, "There is no room for the status tag.")
            }
        }
    }

    private mutating func placeLabels(_ labels: [BoardLabel], needed: Set<String>) {
        if labels.count > BoardCompiler.newLabelsPerBeat {
            issue(.tooManyLabels, beatID, nil, "A beat shows at most \(BoardCompiler.newLabelsPerBeat) new labels.")
        }
        var count = 0
        for label in labels {
            if count == BoardCompiler.newLabelsPerBeat { break }
            guard let ink = visibleInk(label.target) else {
                issue(.unknownID, beatID, label.target, "A label names an item that is not on the sheet.")
                continue
            }
            let words = String(label.text.prefix(ShowLimits.labelText))
            // The same words on the same item stay where they are.
            if texts.contains(where: { $0.cue.lastBeat == nil && $0.itemID == ink.id && $0.id.hasPrefix("label.")
                && $0.text.split(whereSeparator: \.isWhitespace) == words.split(whereSeparator: \.isWhitespace) }) { continue }
            // One label per item, seven on the sheet: the older one gives way.
            for i in texts.indices where texts[i].cue.lastBeat == nil && texts[i].itemID == ink.id
                && texts[i].id.hasPrefix("label.") && texts[i].cue.beat < beat {
                retireLabel(i)
            }
            while texts.filter({ $0.cue.lastBeat == nil && $0.id.hasPrefix("label.") }).count >= BoardCompiler.visibleLabels {
                guard let oldest = texts.firstIndex(where: { $0.cue.lastBeat == nil && $0.id.hasPrefix("label.")
                    && $0.cue.beat < beat }) else { break }
                retireLabel(oldest)
            }
            let start = max(spoken(label.anchorWord), drawnAt(ink))
            let cue = BoardCue(beat: beat, anchorWord: label.anchorWord, start: start, duration: 0.16)
            if write(words, style: .label, id: "label.\(beat).\(count)", ink: ink, status: ink.status, cue: cue,
                     preferRight: (cells[ink.id]?.width ?? 0) > ink.frame.width) {
                count += 1
            } else {
                issue(.overlap, beatID, ink.id, "There is no room for this label.")
            }
        }
    }

    private mutating func retireLabel(_ i: Int) {
        texts[i].cue.lastBeat = beat - 1
        retireArrow("leader." + texts[i].id, last: beat - 1)
    }

    /// Places words beside their item, further off with a leader, or shortened. False when nothing fits.
    private mutating func write(_ words: String, style: BoardTextStyle, id: String, ink: BoardPlacedInk,
                                status: FactStatus, cue: BoardCue, preferRight: Bool) -> Bool {
        // Wrapped wide, then narrow, then cut short: the full words win over a nearer place.
        let shapes: [(Double, Int)] = [(280, 4), (236, 6), (190, 5), (420, 3), (170, 2), (130, 1)]
        var tried: [String] = []
        for (width, lines) in shapes {
            let text = wrap(words, style, width: width, lines: lines)
            if text.isEmpty || tried.contains(text) { continue }
            tried.append(text)
            let size = reserved(text, style)
            guard let (box, leader) = spot(size, ink: ink, preferRight: preferRight) else { continue }
            texts.append(BoardPlacedText(id: id, itemID: ink.id, text: text, style: style, frame: box,
                                         role: ink.role, status: status, cue: cue))
            if let (from, to) = leader {
                arrows.append(BoardArrow(id: "leader." + id, from: from, to: to, toItemID: ink.id,
                                         role: ink.role, status: status, cue: cue))
            }
            return true
        }
        return false
    }

    private typealias Leader = (BoardPoint, BoardPoint)

    private func spot(_ size: BoardSize, ink: BoardPlacedInk, preferRight: Bool) -> (BoardRect, Leader?)? {
        let f = ink.frame
        let w = size.width
        let h = size.height
        func box(_ x: Double, _ y: Double) -> BoardRect { BoardRect(x: x, y: y, width: w, height: h) }
        let below = box(f.midX - w / 2, f.maxY + 8)
        let belowLeft = box(f.minX, f.maxY + 8)
        let above = box(f.midX - w / 2, f.minY - h - 8)
        let right = box(f.maxX + 10, f.midY - h / 2)
        let left = box(f.minX - w - 10, f.midY - h / 2)
        var near: [BoardRect] = [belowLeft, below, right, left, above, box(f.maxX + 10, f.minY),
                                 box(f.minX - w - 10, f.minY), box(f.maxX - w, f.maxY + 8)]
        if preferRight { near.insert(right, at: 0) }
        let taken = Obstacles(rects: drawn(ignoring: [], inkAir: 0, textAir: 0), segments: segments())
        let neighbours: [BoardRect] = inks.compactMap { $0.cue.lastBeat == nil && $0.id != ink.id ? $0.frame : nil }
        // Words must read as their own item's: another item may not sit as close as this one.
        func readsAsOwn(_ candidate: BoardRect) -> Bool {
            let own = BoardGeometry.gap(candidate, f)
            return neighbours.allSatisfy { BoardGeometry.gap(candidate, $0) >= min(own, 12) + 10 }
        }
        for candidate in near where Self.fitsContent(candidate) && !taken.blocks(BoardGeometry.inflate(candidate, 3))
            && readsAsOwn(candidate) {
            return (candidate, nil)
        }
        // Further off: the nearest clear place whose leader also crosses nothing.
        let others = Obstacles(rects: drawn(ignoring: [ink.id], inkAir: 4, textAir: 3))
        var best: (BoardRect, Leader?)?
        var bestScore: Double = .greatestFiniteMagnitude
        let area = BoardLayouts.content
        let middle = BoardPoint(x: f.midX, y: f.midY)
        var y: Double = area.minY
        while y + h <= area.maxY {
            var x: Double = area.minX
            while x + w <= area.maxX {
                let candidate = box(x, y)
                x += 20
                let centre = BoardPoint(x: candidate.midX, y: candidate.midY)
                let gap = BoardGeometry.gap(candidate, f)
                let score: Double = gap + BoardGeometry.distance(centre, middle) * 0.1
                if score >= bestScore || taken.blocks(BoardGeometry.inflate(candidate, 3)) { continue }
                var leader: Leader?
                if gap > 12 || !readsAsOwn(candidate) {
                    let to = BoardGeometry.edge(of: BoardGeometry.inflate(f, 3), towards: centre)
                    let from = BoardGeometry.edge(of: BoardGeometry.inflate(candidate, 4), towards: to)
                    if others.blocks(from: from, to: to) { continue }
                    leader = (from, to)
                }
                best = (candidate, leader)
                bestScore = score
            }
            y += 16
        }
        return best
    }
}
