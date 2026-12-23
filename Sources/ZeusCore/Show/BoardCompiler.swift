import Foundation

/// Turns a `BoardScript` (named items, roles and relations) into placed drawings on the virtual sheet.
///
/// A script that opens on a hero, forces, cutaway, cycle or rays beat has a stage: its subject takes the
/// middle and stays, what goes into it stands on the left and what comes out on the right. Items attached
/// with `at` are drawn on, in or under the named part of their host.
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
    /// The least room between two labels, in sheet points, so that they never read as one line.
    public static let labelGap: Double = 10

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
        run.recapAt = beats.count >= 3 ? beats.count - 1 : nil
        for (index, beat) in beats.enumerated() { run.place(beat, index: index) }
        let recap = beats.count >= 3 ? beats.count - 1 : nil
        return BoardCompilation(drawing: BoardDrawing(beatCount: beats.count, inks: run.inks,
                                                      arrows: run.arrows, texts: run.texts, motions: run.motions,
                                                      subjectID: run.subjectID, recapBeat: recap),
                                issues: run.issues)
    }
}

/// The state of one compilation. Visible means not yet retired.
private struct BoardRun {
    let measure: any BoardTextMeasuring
    let french: Bool
    var inks: [BoardPlacedInk] = []
    var recapAt: Int?
    var levelled: Set<String> = []
    /// The words being placed belong to one point of a chart.
    var onChartPoint = false
    var premises: [String: String] = [:]
    /// Items something streams out of.
    var streaming: Set<String> = []
    var arrows: [BoardArrow] = []
    var texts: [BoardPlacedText] = []
    var issues: [ShowIssue] = []
    /// Item id to the space it holds, including the room for its words.
    var cells: [String: BoardRect] = [:]
    var index: [String: Int] = [:]
    var beat = 0
    var beatID = ""
    var narration: [String] = []
    var motions: [BoardPlacedMotion] = []
    var subjectID: String?
    /// Set by the first beat.
    var stage: BoardLayout?
    /// Status words already written: each is shown once, by the first thing that carries it.
    var tagged: Set<FactStatus> = []

    private static let riseOnGround: Double = 96
    private static let stageGround: Double = 590
    private static let riseInAir: Double = 36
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

    /// Where an item is now: its frame, moved up if it has risen.
    func current(_ ink: BoardPlacedInk) -> BoardRect {
        let lift = liftOf(ink.id)
        return BoardRect(x: ink.frame.minX, y: ink.frame.minY - lift, width: ink.frame.width, height: ink.frame.height)
    }

    func liftOf(_ id: String) -> Double {
        motions.reduce(0) { $1.kind == .rise && $1.itemIDs.contains(id) ? max($0, $1.length) : $0 }
    }

    /// Everything an item covers on the sheet, before and after rising.
    func covered(_ ink: BoardPlacedInk) -> BoardRect {
        let lift = liftOf(ink.id)
        return BoardRect(x: ink.frame.minX, y: ink.frame.minY - lift, width: ink.frame.width, height: ink.frame.height + lift)
    }

    private func glyph(of ink: BoardPlacedInk) -> InkGlyph? {
        if case .glyph(let name) = ink.source { return InkGlyphs.glyph(named: name) }
        return nil
    }

    /// The named part of an item on the sheet, where it is now; nil when the drawing has no such part.
    func point(_ part: String?, of ink: BoardPlacedInk) -> BoardPoint? {
        guard let part, let glyph = glyph(of: ink), let spot = glyph.location(of: part) else { return nil }
        let at = glyph.point(spot, in: ink.frame)
        return BoardPoint(x: at.x, y: at.y - liftOf(ink.id))
    }

    /// The ground line an item stands on, which stays where it is when the item rises.
    func ground(of ink: BoardPlacedInk) -> Double? {
        guard let glyph = glyph(of: ink), let line = glyph.groundLine else { return nil }
        return glyph.point(BoardPoint(x: 0, y: line), in: ink.frame).y
    }

    /// An item, its host and everything attached to either: marks may cross these.
    func family(_ id: String) -> Set<String> {
        let root = visibleInk(id)?.attachedTo ?? id
        var all: Set<String> = [id, root]
        for ink in inks where ink.attachedTo == root && ink.cue.lastBeat == nil { all.insert(ink.id) }
        return all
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
        for item in items { if let host = item.at?.item { needed.insert(host) } }
        for move in source.moves.prefix(ShowLimits.moves) { needed.insert(move.target) }

        var seen = Set<String>()
        items = items.filter { item in
            let fresh = seen.insert(item.id).inserted
            if !fresh { issue(.duplicateID, beatID, item.id, "Two items in one beat share an id.") }
            return fresh && index[item.id] == nil
        }
        if beat == 0 { openStage(source, items: items) }
        for move in source.moves.prefix(ShowLimits.moves) where move.kind == .vanish { retire(move.target) }
        // Hosts first, so what sits on them has somewhere to sit.
        let ids = Set(items.map(\.id))
        func hasHost(_ item: BoardItem) -> Bool {
            guard let at = item.at, at.item != item.id else { return false }
            if case .stat = item.ink { return false }
            return visibleInk(at.item) != nil || ids.contains(at.item)
        }
        var free = items.filter { !hasHost($0) }
        if let subjectID, let at = free.firstIndex(where: { $0.id == subjectID }) {
            free.insert(free.remove(at: at), at: 0)
        } else if source.layout == .forces {
            // The body being pushed or pulled is placed first, so it takes the middle.
            let targets = Set(relations.filter { $0.kind.isForce }.map(\.to))
            free = free.filter { targets.contains($0.id) } + free.filter { !targets.contains($0.id) }
        }
        var order = 0
        for item in free {
            // The sheet's subject is always drawn first, so nothing can crowd it out.
            if let at = item.at, at.item != item.id, visibleInk(at.item) == nil {
                issue(.unknownID, beatID, at.item, "An item sits on something that is not on the sheet.")
            }
            placeItem(item, layout: source.layout, relations: relations, needed: needed, order: order)
            order += 1
        }
        for item in items where hasHost(item) {
            if attach(item, order: order) == false {
                placeItem(item, layout: source.layout, relations: relations, needed: needed, order: order)
            }
            order += 1
        }
        let moves = Array(source.moves.prefix(ShowLimits.moves))
        rises(moves)
        if beat == recapAt, stage != nil { clearForRecap(source) }
        streaming.formUnion(moves.filter { $0.kind == .stream }.map(\.target))
        clearForForces(relations.filter { $0.kind.isForce && $0.to == subjectID })
        forceArrows(relations.filter { $0.kind.isForce })
        for (number, relation) in relations.enumerated() where !relation.kind.isForce {
            flowArrow(relation, number: number)
        }
        particles(moves)
        retireCrossedLeaders()
        tags(for: items)
        placeLabels(labels, needed: needed, relations: relations)
        names(for: items)
    }

    private mutating func clearForForces(_ forces: [BoardRelation]) {
        guard stage != nil, !forces.isEmpty else { return }
        // The closing beat shows only the forces it states.
        if beat == recapAt {
            for i in arrows.indices where arrows[i].cue.lastBeat == nil && arrows[i].relation?.isForce == true {
                arrows[i].cue.lastBeat = beat - 1
            }
        }
        let new = forces.contains { force in
            !arrows.contains { $0.cue.lastBeat == nil && $0.relation == force.kind
                && $0.fromItemID == force.from && $0.toItemID == force.to }
        }
        guard new else { return }
        for i in texts.indices where texts[i].cue.lastBeat == nil && texts[i].id.hasPrefix("label.")
            && !texts[i].id.hasSuffix(".value") && texts[i].cue.beat < beat {
            retireLabel(i)
        }
    }

    /// An arrow drawn over an older leader sends those words away.
    private mutating func retireCrossedLeaders() {
        let fresh = arrows.filter { $0.relation != nil && $0.cue.beat == beat && $0.cue.lastBeat == nil }
        for i in texts.indices where texts[i].cue.lastBeat == nil && texts[i].cue.beat < beat {
            guard let leader = arrows.first(where: { $0.id == "leader." + texts[i].id }) else { continue }
            let crossed = fresh.contains { arrow in
                zip(arrow.path, arrow.path.dropFirst()).contains {
                    BoardGeometry.intersect(leader.from, leader.to, $0.0, $0.1)
                }
            }
            if crossed { retireLabel(i) }
        }
    }

    /// Takes an item off the sheet from this beat on, with its words, arrows and movements.
    private mutating func retire(_ id: String) {
        guard id != subjectID else { return }
        let gone = Set([id] + inks.filter { $0.attachedTo == id }.map(\.id))
        for i in inks.indices where gone.contains(inks[i].id) && inks[i].cue.lastBeat == nil {
            inks[i].cue.lastBeat = beat - 1
        }
        for i in texts.indices where texts[i].cue.lastBeat == nil && texts[i].itemID.map(gone.contains) == true {
            retireLabel(i)
        }
        for i in arrows.indices where arrows[i].cue.lastBeat == nil
            && (arrows[i].fromItemID.map(gone.contains) == true || arrows[i].toItemID.map(gone.contains) == true) {
            let arrow = arrows[i]
            arrows[i].cue.lastBeat = beat - 1
            // What was said about a flow leaves with whatever sent it.
            guard arrow.relation != nil, arrow.fromItemID.map(gone.contains) == true else { continue }
            for t in texts.indices where texts[t].cue.lastBeat == nil && texts[t].id.hasPrefix("label.")
                && texts[t].cue.beat == arrow.cue.beat && texts[t].cue.beat < beat && texts[t].itemID == arrow.toItemID {
                retireLabel(t)
            }
        }
        motions.removeAll { $0.itemIDs.contains(where: gone.contains) && $0.cue.beat == beat }
        for i in motions.indices where motions[i].cue.lastBeat == nil && motions[i].itemIDs.contains(where: gone.contains) {
            motions[i].cue.lastBeat = beat - 1
        }
    }

    /// The closing beat shows the subject, what flows through it and one thing to remember: earlier
    /// words and whatever never touched the subject leave.
    private mutating func clearForRecap(_ source: BoardBeat) {
        guard let subjectID else { return }
        var keep: Set<String> = [subjectID]
        for item in source.items { keep.insert(item.id) }
        for label in source.labels { keep.insert(label.target) }
        for move in source.moves where move.kind != .vanish { keep.insert(move.target) }
        for relation in source.relations { keep.formUnion([relation.from, relation.to]) }
        var grew = true
        while grew {
            let before = keep.count
            for ink in inks where ink.cue.lastBeat == nil {
                if let host = ink.attachedTo, keep.contains(host) { keep.insert(ink.id) }
            }
            for arrow in arrows where arrow.cue.lastBeat == nil && arrow.relation != nil {
                guard let from = arrow.fromItemID, let to = arrow.toItemID else { continue }
                if keep.contains(to) { keep.insert(from) }
                if keep.contains(from) { keep.insert(to) }
            }
            grew = keep.count > before
        }
        for ink in inks where ink.cue.lastBeat == nil && !keep.contains(ink.id) && ink.attachedTo == nil {
            retire(ink.id)
        }
        // Words that name a point of a chart are part of the chart.
        for i in texts.indices where texts[i].cue.lastBeat == nil && texts[i].id.hasPrefix("label.")
            && !texts[i].id.hasSuffix(".value") {
            retireLabel(i)
        }
    }

    /// A drawing nobody has described is captioned with its name, so nothing on the sheet is a riddle.
    private mutating func names(for items: [BoardItem]) {
        for item in items where item.id != subjectID && !item.name.isEmpty && item.name.count <= 28 {
            guard case .glyph = item.ink, let ink = visibleInk(item.id), ink.attachedTo == nil else { continue }
            if texts.contains(where: { $0.cue.lastBeat == nil && $0.itemID == ink.id && $0.id.hasPrefix("label.") }) { continue }
            let shown = texts.filter { $0.cue.lastBeat == nil && $0.id.hasPrefix("label.") }
            if shown.count >= BoardCompiler.visibleLabels
                || shown.filter({ $0.cue.beat == beat }).count >= BoardCompiler.newLabelsPerBeat { return }
            _ = write(item.name, style: .label, id: "label.\(beat).name.\(ink.id)", ink: ink, status: ink.status,
                      cue: BoardCue(beat: beat, start: ink.cue.end, duration: 0.16), preferRight: false, at: nil)
        }
    }

    /// The first beat decides whether there is a stage, and what the show is about.
    private mutating func openStage(_ source: BoardBeat, items: [BoardItem]) {
        let free = items.filter {
            if case .stat = $0.ink { return false }
            return $0.at == nil
        }
        // The subject is the first thing the opening beat names.
        subjectID = free.first?.id
        if subjectID != nil, BoardStage.layouts.contains(source.layout) { stage = source.layout }
    }

    // MARK: Items

    mutating func placeItem(_ item: BoardItem, layout: BoardLayout, relations: [BoardRelation],
                            needed: Set<String>, order: Int) {
        makeRoom(keeping: needed)
        var found = slot(for: item, layout: layout, relations: relations)
        while found == nil {
            if !retireOldest(keeping: needed) { break }
            found = slot(for: item, layout: layout, relations: relations)
        }
        // Then old words give way: the picture matters more.
        if found == nil {
            for i in texts.indices where texts[i].cue.lastBeat == nil && texts[i].id.hasPrefix("label.")
                && texts[i].cue.beat < beat {
                retireLabel(i)
            }
            found = slot(for: item, layout: layout, relations: relations)
        }
        guard let slot = found else {
            issue(.tooManyItems, beatID, item.id, "There is no room left for this item.")
            return
        }
        var start = spoken(item.anchorWord)
        // Unanchored items are drawn one after the other.
        if item.anchorWord == nil { start = Double(order) * 0.3 }
        // A drawing's frame is the drawing itself, so arrows, words and parts meet the ink.
        var frame = slot.ink
        var cell = slot.cell
        if case .glyph(let name) = item.ink, let glyph = InkGlyphs.glyph(named: name) {
            frame = glyph.fitted(in: slot.ink)
            // A grounded subject stands low on the sheet, leaving room to rise and to push from below.
            if stage != nil, item.id == subjectID, let line = glyph.groundLine, glyph.box.height > 0 {
                let low = Self.stageGround - frame.height * line / glyph.box.height
                frame.origin.y = max(frame.minY, min(low, BoardLayouts.content.maxY - frame.height))
            }
            // Headroom for something that may lift off its ground.
            let headroom = glyph.groundLine == nil ? 0 : min(Self.riseOnGround, max(0, frame.minY - BoardLayouts.content.minY))
            cell = BoardRect(x: cell.minX, y: frame.minY - headroom, width: cell.width,
                             height: frame.height + headroom + slot.below)
        }
        if stage != nil, let subject = subjectID.flatMap(visibleInk), item.id != subject.id {
            let host = current(subject)
            let area = BoardLayouts.content
            var moved: BoardRect?
            if let part = item.above, let spot = point(part, of: subject) {
                // Just over the subject, straight above the part it feeds.
                let room = max(40, host.minY - (area.minY - 16) - 6)
                let scale = min(1, room / max(1, frame.height), 90 / max(1, frame.height))
                let size = BoardSize(width: frame.width * scale, height: frame.height * scale)
                moved = BoardRect(x: spot.x - size.width / 2, y: max(area.minY - 16, host.minY - 6 - size.height),
                                  width: size.width, height: size.height)
            } else if let level = item.level {
                var box = frame
                box.origin.y = min(area.maxY - box.height, max(area.minY, host.minY + host.height * level - box.height / 2))
                moved = box
                levelled.insert(item.id)
            }
            if let box = moved {
                for i in texts.indices where texts[i].cue.lastBeat == nil && texts[i].id.hasPrefix("label.")
                    && texts[i].cue.beat < beat && texts[i].frame.intersects(BoardGeometry.inflate(box, 8)) {
                    retireLabel(i)
                }
                frame = box
                cell = BoardRect(x: box.minX, y: box.minY, width: box.width, height: box.height + 40)
            }
        }
        add(item, frame: frame, cell: cell, start: start)
    }

    private mutating func add(_ item: BoardItem, frame: BoardRect, cell: BoardRect?, start: Double,
                              host: String? = nil, place: BoardPlace? = nil) {
        let longest = max(frame.width, frame.height)
        let duration = min(0.9, max(0.18, longest * 2.5 / 900))
        let cue = BoardCue(beat: beat, anchorWord: item.anchorWord, start: start, duration: duration)
        index[item.id] = inks.count
        cells[item.id] = cell
        inks.append(BoardPlacedInk(id: item.id, source: item.ink, frame: frame, role: item.role,
                                   status: item.status, cue: cue, attachedTo: host, place: place))
        inks[inks.count - 1].words = item.words.prefix(6).map { String($0.prefix(10)) }
        premises[item.id] = item.premise
        switch item.ink {
        case .stat(let stat): statWords(stat, item: item, frame: frame, cue: cue)
        case .plot(let spec): plotWords(spec, item: item, frame: frame, cue: cue)
        case .glyph, .path: break
        }
    }

    private mutating func makeRoom(keeping needed: Set<String>) {
        while inks.filter({ $0.cue.lastBeat == nil }).count >= BoardCompiler.visibleItems {
            if !retireOldest(keeping: needed) { break }
        }
    }

    /// Draws an item on, in or under the named part of its host. False when the host is not there.
    private mutating func attach(_ item: BoardItem, order: Int) -> Bool {
        guard let at = item.at, let host = visibleInk(at.item), host.attachedTo == nil,
              inks.filter({ $0.cue.lastBeat == nil }).count < BoardCompiler.visibleItems else { return false }
        let h = host.frame
        let share: (Double, Double) = switch at.place {
        case .inside: (0.22, 0.30)
        case .on: (0.24, 0.30)
        case .under: (0.11, 0.30)
        case .over: (0.22, 0.30)
        }
        var width = max(36, h.width * share.0)
        var height = max(at.place == .under ? 44 : 32, h.height * share.1)
        if case .glyph(let name) = item.ink, let glyph = InkGlyphs.glyph(named: name), glyph.box.height > 0 {
            let shape = glyph.box.width / glyph.box.height
            if width / height > shape { width = height * shape } else { height = width / shape }
        }
        var anchor = BoardPoint(x: h.midX, y: h.midY)
        if let part = at.part {
            if let glyph = glyph(of: host), let spot = glyph.location(of: part) {
                anchor = glyph.point(spot, in: h)
            } else {
                issue(.unknownID, beatID, item.id, "An item names a part its host does not have.")
            }
        }
        var y = anchor.y - height / 2
        if at.place == .under { y = anchor.y }
        if at.place == .over { y = anchor.y - height }
        let area = BoardLayouts.content
        var x = anchor.x - width / 2
        // Siblings on one spot stand side by side.
        let siblings = inks.filter { $0.attachedTo == host.id && $0.cue.lastBeat == nil }
        for step in [0.0, 1, -1, 2, -2, 3, -3] {
            x = anchor.x - width / 2 + step * (width + 8)
            let box = BoardRect(x: x, y: y, width: width, height: height)
            if !siblings.contains(where: { $0.frame.intersects(box) }) { break }
        }
        x = min(area.maxX - width, max(area.minX, x))
        y = min(area.maxY - height, max(area.minY, y))
        if at.place == .inside {
            var box = BoardRect(x: x, y: y, width: width, height: height)
            let others: [BoardPoint] = glyph(of: host).map { art in
                art.anchors.filter { $0.key != at.part }.values.map { art.point($0, in: h) }
            } ?? []
            let walled = glyph(of: host)?.location(of: "membrane") != nil
            for _ in 0..<30 {
                let outside = walled ? !BoardGeometry.isWithinOutline(BoardGeometry.inflate(box, 8), of: h, reach: 0.62)
                    : !BoardGeometry.isWithinOutline(box, of: h)
                let hides = others.contains { box.contains($0) && BoardGeometry.distance($0, anchor) > 12 }
                if !outside, !hides { break }
                // Towards the middle of the host, a little smaller each time.
                let w = box.width * 0.94, t = box.height * 0.94
                let cx = box.midX + (h.midX - box.midX) * (outside ? 0.12 : 0)
                let cy = box.midY + (h.midY - box.midY) * (outside ? 0.12 : 0)
                box = BoardRect(x: cx - w / 2, y: cy - t / 2, width: w, height: t)
            }
            x = box.minX
            y = box.minY
            width = box.width
            height = box.height
        }
        var start = spoken(item.anchorWord)
        if item.anchorWord == nil { start = Double(order) * 0.3 }
        add(item, frame: BoardRect(x: x, y: y, width: width, height: height), cell: nil,
            start: max(start, drawnAt(host)), host: host.id, place: at.place)
        for i in motions.indices where motions[i].kind == .rise && motions[i].itemIDs.contains(host.id) {
            motions[i].itemIDs.append(item.id)
        }
        return true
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

    /// The stage's places for this item: the middle for the subject; otherwise inputs on the left and
    /// results on the right.
    private func stageSlots(_ layout: BoardLayout, for item: BoardItem, relations: [BoardRelation]) -> [BoardSlot] {
        var plot = false
        if case .plot = item.ink { plot = true }
        let places = BoardStage(layout, plot: plot)
        if item.id == subjectID { return [places.subject] }
        if plot { return [BoardSlot(958, 204, 180, 164, below: 84), BoardSlot(958, 448, 180, 148, below: 70)] }
        func isRight(_ id: String) -> Bool? {
            guard let frame = visibleInk(id)?.frame else { return nil }
            if id == subjectID { return nil }
            return frame.midX > 600
        }
        var right: Bool?
        for relation in relations {
            if relation.from == item.id { right = relation.to == subjectID ? false : isRight(relation.to) }
            if relation.to == item.id { right = relation.from == subjectID ? true : isRight(relation.from) }
            if right != nil { break }
        }
        let sides = inks.filter { $0.cue.lastBeat == nil && $0.id != subjectID && $0.attachedTo == nil }
        let onRight = sides.filter { $0.frame.midX > 600 }.count
        let first = right ?? (onRight <= sides.count - onRight)
        // A smaller place on the side that reads right comes before the other side.
        func smaller(_ slots: [BoardSlot]) -> [BoardSlot] {
            slots.map { BoardSlot($0.ink.minX + 12, $0.ink.minY + 40, $0.ink.width - 24, $0.ink.height - 40, below: 16) }
        }
        let near = first ? places.right : places.left
        let far = first ? places.left : places.right
        return near + smaller(near) + far + smaller(far)
    }

    private mutating func slot(for item: BoardItem, layout: BoardLayout, relations: [BoardRelation]) -> BoardSlot? {
        var choices = BoardLayouts.slots(layout)
        var smallest = BoardSize(width: 96, height: 64)
        var scanSizes: [BoardSize] = [BoardSize(width: 196, height: 130), BoardSize(width: 160, height: 100),
                                      BoardSize(width: 124, height: 80), BoardSize(width: 96, height: 64)]
        var below: Double = 58
        switch item.ink {
        case .stat(let stat):
            // A caption needs two lines under its number.
            smallest = BoardSize(width: 168, height: stat.caption.isEmpty ? 110 : 136)
            scanSizes = [BoardSize(width: 240, height: 152), smallest, BoardSize(width: 168, height: 128)]
        case .plot:
            smallest = BoardSize(width: 300, height: 180)
            below = 84
            scanSizes = [BoardSize(width: 480, height: 280), BoardSize(width: 360, height: 220),
                         BoardSize(width: 300, height: 180)]
        case .glyph, .path:
            break
        }
        if let stage {
            choices = stageSlots(stage, for: item, relations: relations)
            if case .glyph = item.ink { smallest = BoardSize(width: 96, height: 64) }
            if case .stat = item.ink { smallest = BoardSize(width: 168, height: 128) }
            if case .plot = item.ink, item.id != subjectID { smallest = BoardSize(width: 180, height: 120) }
        }
        // A plot needs room on its left for tick words.
        if case .plot = item.ink { choices = choices.filter { $0.ink.minX >= 148 } }
        if stage == nil, layout == .forces, let side = side(for: item.id, relations: relations) {
            let preferred = choices.filter { $0.side == side }
            choices = preferred + choices.filter { $0.side != side }
        }
        let taken = held()
        let wanted = stage == nil ? headroom(for: item.id, relations: relations) : []
        let fitting = choices.filter { $0.ink.width >= smallest.width && $0.ink.height >= smallest.height }
        // On a stage an item keeps to its side (inputs left, results right): old words make way for it.
        if stage != nil, item.id != subjectID, let first = fitting.first {
            let side = fitting.filter { ($0.ink.midX > 600) == (first.ink.midX > 600) }
            if let free = side.first(where: { isFree($0, taken, headroom: wanted) }) { return free }
            for choice in side {
                var trial = self
                let room = BoardGeometry.inflate(choice.ink, 8)
                for i in texts.indices where texts[i].cue.lastBeat == nil && texts[i].id.hasPrefix("label.")
                    && texts[i].cue.beat < beat && texts[i].frame.intersects(room) {
                    trial.retireLabel(i)
                }
                if trial.isFree(choice, trial.held(), headroom: wanted) {
                    self = trial
                    return choice
                }
            }
        }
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
        let hosts = Set(inks.compactMap { $0.cue.lastBeat == nil ? $0.attachedTo : nil })
        guard let at = inks.firstIndex(where: { $0.cue.lastBeat == nil && $0.cue.beat < beat && !needed.contains($0.id)
            && $0.id != subjectID && !hosts.contains($0.id) })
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

    /// A stat's words, centred in its own frame: "about" when it is an estimate, the number, its unit,
    /// then the caption. These are the only words of a stat: the renderer draws no text of its own.
    mutating func statWords(_ stat: StatSpec, item: BoardItem, frame: BoardRect, cue: BoardCue) {
        let number = BoardWords.figure(stat.value, decimals: stat.decimals, french: french)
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
        let estimate = item.status == .estimate || stat.status == .estimate
        let about = estimate ? (french ? "environ" : "about") : ""
        var before = about.isEmpty ? BoardSize.zero : reserved(about, .unit)
        var after = unit.isEmpty ? BoardSize.zero : reserved(unit, .unit)
        // Too wide for one line: "about" moves to the caption before the unit does.
        if before.width > 0, before.width + 8 + size.width + (after.width > 0 ? 8 + after.width : 0) > frame.width {
            before = .zero
            caption = caption.isEmpty ? about : about + ", " + caption
        }
        let lead = before.width > 0 ? before.width + 8 : 0
        if after.width > 0, lead + size.width + 8 + after.width > frame.width { after = .zero }
        let total = lead + size.width + (after.width > 0 ? 8 + after.width : 0)
        var x = frame.midX - total / 2
        if before.width > 0 {
            add("about", about, .unit, x, frame.minY + size.height - before.height, before)
            x += lead
        }
        add("number", number, .number, x, frame.minY, size)
        if after.width > 0 {
            add("unit", unit, .unit, x + size.width + 8, frame.minY + size.height - after.height, after)
            unit = ""
        }
        if !unit.isEmpty { caption = caption.isEmpty ? unit : unit + ", " + caption }
        guard !caption.isEmpty else { return }
        let room = frame.height - size.height - 2
        let lineHeight = reserved("A", .caption).height
        let lines = min(3, Int(room / max(1, lineHeight)))
        let wrapped = lines > 0 ? wrap(caption, .caption, width: frame.width, lines: lines) : ""
        let box = reserved(wrapped, .caption)
        guard !wrapped.isEmpty, box.height <= room, box.width <= frame.width else {
            issue(.clipped, beatID, item.id, "The caption does not fit under its number.")
            return
        }
        add("caption", wrapped, .caption, frame.midX - box.width / 2, frame.minY + size.height + 2, box)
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
        let named = Array(zip((spec.series.first?.samples.map(\.x) ?? []).sorted(), spec.categories.prefix(8)))
        let marks: [(Double, String)] = named.isEmpty
            ? xs.ticks.map { ($0, BoardWords.number($0, french: french)) }
            : named.map { ($0.0, String($0.1.prefix(12))) }
        for (number, (value, text)) in marks.enumerated() {
            let size = reserved(text, .tag)
            let x = frame.minX + xs.fraction(value) * frame.width - size.width / 2
            add("tick.x\(number)", text, .tag, x, frame.maxY + 6)
        }
        let across = wrap(String(spec.xLabel.prefix(ShowLimits.caption)), .caption, width: frame.width, lines: 1)
        add("axis.x", across, .caption, frame.maxX - reserved(across, .caption).width, frame.maxY + 38)
        // With no series named above the chart, its words have the whole width.
        let room = spec.series.allSatisfy { $0.name.isEmpty }
            ? max(frame.width, min(230, BoardLayouts.content.maxX - frame.minX)) : frame.width / 2
        let up = wrap(String(spec.yLabel.prefix(ShowLimits.caption)), .caption, width: room, lines: 1)
        add("axis.y", up, .caption, frame.minX, frame.minY - reserved(up, .caption).height - 8)
        var right = frame.maxX
        for (number, series) in spec.series.prefix(ShowLimits.plotSeries).enumerated() {
            let full = String(series.name.prefix(ShowLimits.caption))
            let name = wrap(full, .tag, width: frame.width / 3, lines: 1)
            if name.isEmpty, !full.isEmpty { issue(.clipped, beatID, item.id, "A series name is too long.") }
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
            for (c, d) in segments where BoardGeometry.intersect(a, b, c, d) { return true }
            return false
        }
    }

    /// The room what streams out of things needs.
    private func streams() -> [BoardRect] {
        motions.filter { $0.kind == .stream && $0.length > 8 }.map { motion in
            let o = motion.origin, l = motion.length, half = 24.0
            return switch motion.toward {
            case .down: BoardRect(x: o.x - half, y: o.y, width: half * 2, height: l)
            case .up: BoardRect(x: o.x - half, y: o.y - l, width: half * 2, height: l)
            case .left: BoardRect(x: o.x - l, y: o.y - half, width: l, height: half * 2)
            case .right: BoardRect(x: o.x, y: o.y - half, width: l, height: half * 2)
            }
        }
    }

    private func segments() -> [(BoardPoint, BoardPoint)] {
        arrows.filter { $0.cue.lastBeat == nil }.flatMap { arrow in
            zip(arrow.path, arrow.path.dropFirst()).map { ($0, $1) }
        }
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
            rects.append(BoardGeometry.inflate(covered(ink), inkAir))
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

    /// The value an actor states, when it is a stat.
    private func stated(_ ink: BoardPlacedInk) -> Double? {
        if case .stat(let stat) = ink.source, stat.value.isFinite, stat.value != 0 { return abs(stat.value) }
        return nil
    }

    private static let forceLength: Double = 150
    private static let forceHalfWidth: Double = 25

    /// Big arrows that start or end on the thing acted on. Lengths share one scale within the beat, so
    /// stated values stay proportional.
    private mutating func forceArrows(_ relations: [BoardRelation]) {
        var accepted: [(Int, BoardRelation, BoardPlacedInk?, BoardPlacedInk)] = []
        for (number, relation) in relations.enumerated() {
            if arrows.contains(where: { $0.cue.lastBeat == nil && $0.relation == relation.kind
                && $0.fromItemID == relation.from && $0.toItemID == relation.to }) { continue }
            let unseen = BoardRelation.unseenActors.contains(relation.from) && visibleInk(relation.from) == nil
            let from = visibleInk(relation.from)
            guard relation.from != relation.to, let body = visibleInk(relation.to), unseen || from != nil else {
                rejected(relation)
                continue
            }
            accepted.append((number, relation, from, body))
        }
        let largest: Double = accepted.compactMap { $0.2.flatMap(stated) }.max() ?? 0
        // All forces of a beat share one scale: the largest at which every one of them fits.
        let scales: [Double] = [Self.forceLength, 110, 76, 44, 32]
        for (step, scale) in scales.enumerated() {
            let before = arrows.count
            var missed: [String] = []
            for (number, relation, from, body) in accepted {
                var weight: Double = 1
                if largest > 0, let value = from.flatMap(stated) { weight = value / largest }
                if !forceArrow(relation, number: number, from: from, body: body, length: max(9, scale * weight),
                               measured: largest > 0) {
                    missed.append(body.id)
                }
            }
            if missed.isEmpty { return }
            if step == scales.count - 1 {
                for id in missed { issue(.overlap, beatID, id, "There is no room for this force.") }
            } else {
                arrows.removeSubrange(before...)
            }
        }
    }

    private mutating func forceArrow(_ relation: BoardRelation, number: Int, from: BoardPlacedInk?, body: BoardPlacedInk,
                                     length wanted: Double, measured: Bool) -> Bool {
        guard let direction = relation.kind.direction else { return true }
        let push = Self.isPush(relation.kind)
        var dx: Double = 0
        var dy: Double = 0
        switch direction {
        case .up: dy = -1
        case .down: dy = 1
        case .left: dx = -1
        case .right: dx = 1
        }
        let frame = current(body)
        let gravity = !push && relation.from == "gravity"
        let lifted = push && direction == .up && ground(of: body) != nil && relation.toPart == nil
        // The middle first, then to either side of it; weight and lift stand next to each other.
        var shares: [Double] = [0.5, 0.3, 0.7, 0.14, 0.86]
        if gravity { shares.insert(0.44, at: 0) }
        if lifted { shares.insert(0.56, at: 0) }
        // What streams out of the body keeps its middle: the arrow stands beside it.
        if streaming.contains(body.id) {
            shares = [0.86, 0.14] + shares
        }
        // Lift stands at the nose and weight at the tail, each with open air beside it for its words.
        if liftOf(body.id) > 0 { shares = (gravity ? [0.95, 0.86] : lifted ? [0.2] : []) + shares }
        var length = wanted
        // What is fixed to the body pulls or pushes from where it sits.
        if !push, let from, from.attachedTo == body.id, relation.toPart == nil {
            let box = current(from)
            let x = dx == 0 ? box.midX : (dx > 0 ? box.maxX : box.minX)
            let y = dy == 0 ? box.midY : (dy > 0 ? box.maxY : box.minY)
            for scale in [1.0, 0.7] {
                let end = BoardPoint(x: x + dx * wanted * scale, y: y + dy * wanted * scale)
                if isClearForce(from: BoardPoint(x: x, y: y), to: end, body: body.id, actor: from.id) {
                    addArrow(relation, number: number, from: BoardPoint(x: x, y: y), to: end, source: from, target: body)
                    return true
                }
            }
        }
        // Unmeasured lift spans exactly the air under the body.
        if lifted, !measured || wanted >= Self.forceLength, let line = ground(of: body), let under = point("underside", of: body), line - under.y > 30 {
            length = line - under.y
        }
        for share in shares {
            let edge: BoardPoint
            if let part = point(relation.toPart, of: body) {
                edge = part
            } else if gravity {
                edge = dx == 0 ? BoardPoint(x: frame.minX + frame.width * share, y: frame.midY)
                    : BoardPoint(x: frame.midX, y: frame.minY + frame.height * share)
            } else {
                // A push arrives from behind; a pull leaves towards its direction.
                let side = push ? -1.0 : 1.0
                let x = dx == 0 ? frame.minX + frame.width * share : (dx * side < 0 ? frame.minX - 2 : frame.maxX + 2)
                var y = dx != 0 ? frame.minY + frame.height * share : (dy * side < 0 ? frame.minY - 2 : frame.maxY + 2)
                if lifted, let under = point("underside", of: body) { y = under.y + 2 }
                edge = BoardPoint(x: x, y: y)
            }
            let other = BoardPoint(x: edge.x + dx * length * (push ? -1 : 1), y: edge.y + dy * length * (push ? -1 : 1))
            let start = push ? other : edge
            let end = push ? edge : other
            if !isClearForce(from: start, to: end, body: body.id, actor: from?.id) { continue }
            addArrow(relation, number: number, from: start, to: end, source: from, target: body)
            return true
        }
        return false
    }

    /// A thick arrow must stay on the sheet, clear of other forces, words and unrelated drawings.
    private func isClearForce(from a: BoardPoint, to b: BoardPoint, body: String, actor: String?) -> Bool {
        let area = BoardLayouts.content
        for p in [a, b] where p.x < area.minX || p.x > area.maxX || p.y < area.minY - 16 || p.y > area.maxY { return false }
        var near = family(body)
        if let actor, visibleInk(actor)?.attachedTo == nil { near.remove(actor) }
        // A short arrow is a thin one: it needs less room.
        let half = min(Self.forceHalfWidth, max(6, BoardGeometry.distance(a, b) * 0.2))
        var rects: [BoardRect] = []
        for ink in inks where ink.cue.lastBeat == nil && !near.contains(ink.id) && ink.id != actor {
            rects.append(BoardGeometry.inflate(covered(ink), half))
        }
        for text in texts where text.cue.lastBeat == nil {
            rects.append(BoardGeometry.inflate(text.frame, half))
        }
        for rect in rects where BoardGeometry.crosses(a, b, rect) { return false }
        for other in arrows where other.cue.lastBeat == nil && other.relation?.isForce == true {
            let steps = 8
            for i in 0...steps {
                let t = Double(i) / Double(steps)
                let p = BoardPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
                for j in 0...steps {
                    let u = Double(j) / Double(steps)
                    let q = BoardPoint(x: other.from.x + (other.to.x - other.from.x) * u,
                                       y: other.from.y + (other.to.y - other.from.y) * u)
                    if BoardGeometry.distance(p, q) < half * 1.7 { return false }
                }
            }
        }
        return true
    }

    private mutating func addArrow(_ relation: BoardRelation, number: Int, from: BoardPoint, to: BoardPoint,
                                   source: BoardPlacedInk?, target: BoardPlacedInk, via: [BoardPoint] = []) {
        let ready = max(source.map(drawnAt) ?? 0, drawnAt(target))
        let start = max(spoken(relation.anchorWord), ready)
        let duration = min(0.9, max(0.18, BoardGeometry.distance(from, to) / 900))
        let usual: BoardRole = relation.kind.isForce ? .force : relation.kind == .flowsTo ? .flow : source?.role ?? .neutral
        let role = relation.kind.isForce ? usual : relation.role ?? usual
        arrows.append(BoardArrow(id: "arrow.\(beat).\(relation.kind.isForce ? "f" : "r")\(number)", from: from, to: to,
                                 relation: relation.kind, fromItemID: source?.id ?? relation.from, toItemID: target.id,
                                 role: role, status: source?.status ?? .real,
                                 cue: BoardCue(beat: beat, anchorWord: relation.anchorWord, start: start, duration: duration)))
        arrows[arrows.count - 1].via = via
    }

    /// A straight arrow from the source's edge to the target's edge that crosses nothing else.
    private mutating func flowArrow(_ relation: BoardRelation, number: Int, retrying: Bool = false) {
        guard let (from, to) = endpoints(relation) else {
            rejected(relation)
            return
        }
        // Already drawn by an earlier beat.
        if arrows.contains(where: { $0.cue.lastBeat == nil && $0.relation == relation.kind
            && $0.fromItemID == from.id && $0.toItemID == to.id && relation.toPart == nil }) { return }
        var near: Set<String> = [from.id, to.id]
        if from.attachedTo != nil || to.attachedTo != nil { near.formUnion(family(from.id).union(family(to.id))) }
        // Only a flow that closes a loop may bend; every other arrow is straight.
        let returning = reaches(to.id, from.id)
        if returning, let word = relation.word, !to.words.isEmpty, let at = index[to.id] {
            inks[at].moreWords = [word]
            inks[at].moreBeat = beat
            let tile = BoardPlacedInk.tiles(to.words.count + 1, in: current(to)).last ?? current(to)
            if bend(relation, number: number, from: from, to: to, end: tile) { return }
        }
        if straight(relation, number: number, from: from, to: to, near: near) { return }
        // Something that arrived this beat moves until the line is straight: the source first.
        if !returning, moved(relation, number: number, from: from, to: to, near: near) { return }
        if returning, bend(relation, number: number, from: from, to: to, end: current(to)) { return }
        // Old words give way to a new arrow between their items, and only then old arrows too.
        let before = self
        for arrowsToo in [false, true] {
            var cleared = false
            for i in texts.indices where texts[i].cue.lastBeat == nil && texts[i].id.hasPrefix("label.")
                && texts[i].cue.beat < beat {
                retireLabel(i)
                cleared = true
            }
            for i in arrows.indices where arrowsToo && arrows[i].cue.lastBeat == nil
                && arrows[i].relation?.isForce == false && arrows[i].cue.beat < beat {
                arrows[i].cue.lastBeat = beat - 1
                cleared = true
            }
            if cleared, !retrying {
                flowArrow(relation, number: number, retrying: true)
                if arrows.contains(where: { $0.cue.lastBeat == nil && $0.relation == relation.kind
                    && $0.fromItemID == from.id && $0.toItemID == to.id }) { return }
                self = before
            }
        }
        issue(.overlap, beatID, to.id, "There is no clear path for this arrow.")
    }

    private mutating func moved(_ relation: BoardRelation, number: Int, from: BoardPlacedInk, to: BoardPlacedInk,
                                near: Set<String>) -> Bool {
        let area = BoardLayouts.content
        for mover in [from, to] where mover.cue.beat == beat && mover.id != subjectID && mover.attachedTo == nil {
            guard let at = index[mover.id], mover.words.isEmpty, !levelled.contains(mover.id),
                  !texts.contains(where: { $0.itemID == mover.id }),
                  !arrows.contains(where: { $0.fromItemID == mover.id || $0.toItemID == mover.id }),
                  !inks.contains(where: { $0.attachedTo == mover.id }) else { continue }
            let other = mover.id == from.id ? to : from
            let aim = (mover.id == from.id ? chartStart(of: to, relation) ?? point(relation.toPart, of: to) : nil)?.y
                ?? current(other).midY
            // Level first, then a step above, below or to a side of it.
            for offset in [0.0, -45, 45, -90, 90, -135, 135, -180, 180, -250, 250] {
                for shift in [0.0, -70, 70, -140, 140] {
                    var box = mover.frame
                    box.origin.x = min(area.maxX - box.width, max(area.minX, box.minX + shift))
                    box.origin.y = min(area.maxY - box.height, max(area.minY, aim + offset - box.height / 2))
                    var room = Obstacles(rects: drawn(ignoring: [mover.id], inkAir: 4, textAir: 2))
                    room.segments = segments()
                    if room.blocks(box) { continue }
                    let old = inks[at].frame
                    inks[at].frame = box
                    if straight(relation, number: number, from: mover.id == from.id ? inks[at] : from,
                                to: mover.id == to.id ? inks[at] : to, near: near, quick: true) {
                        cells[mover.id] = box
                        return true
                    }
                    inks[at].frame = old
                }
            }
        }
        return false
    }

    /// Whether flows already lead from one item to another.
    private func reaches(_ start: String, _ goal: String) -> Bool {
        var seen: Set<String> = [start]
        var queue = [start]
        while let id = queue.popLast() {
            for arrow in arrows where arrow.relation?.isForce == false && arrow.fromItemID == id {
                guard let next = arrow.toItemID, !seen.contains(next) else { continue }
                if next == goal { return true }
                seen.insert(next)
                queue.append(next)
            }
        }
        return false
    }

    /// Where a line to a spot on a ball first meets it: light does not pass through.
    private func surface(of ink: BoardPlacedInk, from start: BoardPoint, towards spot: BoardPoint) -> BoardPoint {
        guard let glyph = glyph(of: ink), let disc = glyph.disc, glyph.box.width > 0 else { return spot }
        let centre = glyph.point(disc.centre, in: current(ink))
        let radius = disc.radius * glyph.fitted(in: current(ink)).width / glyph.box.width
        let dx = spot.x - start.x, dy = spot.y - start.y
        let fx = start.x - centre.x, fy = start.y - centre.y
        let a = dx * dx + dy * dy, b = 2 * (fx * dx + fy * dy), c = fx * fx + fy * fy - radius * radius
        let under = b * b - 4 * a * c
        guard a > 0, c > 0, under > 0 else { return spot }
        let t = (-b - under.squareRoot()) / (2 * a)
        guard t > 0, t < 1 else { return spot }
        return BoardPoint(x: start.x + dx * t, y: start.y + dy * t)
    }

    /// A flow into a chart starts its line.
    private func chartStart(of to: BoardPlacedInk, _ relation: BoardRelation) -> BoardPoint? {
        guard relation.toPart == nil, case .plot(let spec) = to.source, to.id == subjectID else { return nil }
        return Self.chartPoint(spec, series: nil, x: -.greatestFiniteMagnitude / 2, in: to.frame)
    }

    /// One straight line, which may cross the outline of what it points to.
    private mutating func straight(_ relation: BoardRelation, number: Int, from: BoardPlacedInk, to: BoardPlacedInk,
                                   near: Set<String>, quick: Bool = false) -> Bool {
        var near = near
        if var spot = chartStart(of: to, relation) ?? point(relation.toPart, of: to) {
            near.formUnion(family(to.id))
            near.insert(to.id)
            let start = BoardGeometry.edge(of: BoardGeometry.inflate(current(from), 5), towards: spot)
            spot = surface(of: to, from: start, towards: spot)
            guard BoardGeometry.distance(start, spot) >= 16, isClear(path: [start, spot], ignoring: near) else { return false }
            addArrow(relation, number: number, from: start, to: spot, source: from, target: to)
            return true
        }
        // Two things standing at one level are joined level, through the subject if it is between them.
        if levelled.contains(from.id), levelled.contains(to.id), let subjectID {
            near.insert(subjectID)
            let f = current(from), t = current(to)
            let start = BoardPoint(x: f.midX < t.midX ? f.maxX + 5 : f.minX - 5, y: t.midY)
            let end = BoardPoint(x: f.midX < t.midX ? t.minX - 5 : t.maxX + 5, y: t.midY)
            if isClear(path: [start, end], ignoring: near) {
                addArrow(relation, number: number, from: start, to: end, source: from, target: to)
                return true
            }
        }
        // Centre to centre first, then other points of each ink.
        let shifts: [(Double, Double)] = [(0, 0), (0, -0.3), (0, 0.3), (-0.3, 0), (0.3, 0), (-0.48, 0), (0.48, 0), (0, -0.48), (0, 0.48),
                                          (-0.4, -0.4), (0.4, -0.4), (-0.4, 0.4), (0.4, 0.4), (0, -0.15), (0, 0.15),
                                          (-0.15, 0), (0.15, 0), (-0.48, -0.48), (0.48, -0.48), (-0.48, 0.48), (0.48, 0.48),
                                          (-0.25, -0.48), (0.25, -0.48), (-0.25, 0.48), (0.25, 0.48)]
        // A moved item is tried from fewer points: there are many places to try it in.
        let points = quick ? Array(shifts.prefix(9)) : shifts
        for (ax, ay) in points {
            for (bx, by) in points {
                let f = current(from)
                let t = current(to)
                let a = BoardPoint(x: f.midX + f.width * ax, y: f.midY + f.height * ay)
                let b = BoardPoint(x: t.midX + t.width * bx, y: t.midY + t.height * by)
                let start = BoardGeometry.edge(of: BoardGeometry.inflate(f, 5), from: a, towards: b)
                let end = BoardGeometry.edge(of: BoardGeometry.inflate(t, 5), from: b, towards: a)
                if BoardGeometry.distance(start, end) < 16 { continue }
                // Neither end may run back through its own item, unless one sits inside the other.
                let nested = from.attachedTo == to.id || to.attachedTo == from.id
                if !nested, BoardGeometry.crosses(start, end, f) || BoardGeometry.crosses(start, end, t) { continue }
                if isClear(from: start, to: end, ignoring: near) {
                    addArrow(relation, number: number, from: start, to: end, source: from, target: to)
                    return true
                }
            }
        }
        // One above the other with words between: the arrow leaves from under the words.
        let upper = current(from)
        let lower = current(to)
        for text in texts where text.cue.lastBeat == nil && text.itemID == from.id && text.frame.minY >= upper.maxY - 1 {
            let start = BoardPoint(x: text.frame.midX, y: text.frame.maxY + 5)
            let end = BoardPoint(x: min(lower.maxX, max(lower.minX, start.x)), y: lower.minY - 5)
            if end.y - start.y >= 16, isClear(from: start, to: end, ignoring: near) {
                addArrow(relation, number: number, from: start, to: end, source: from, target: to)
                return true
            }
        }
        return false
    }

    /// A loop's way back: round by the foot or the head of the sheet, from under the source's words.
    private mutating func bend(_ relation: BoardRelation, number: Int, from: BoardPlacedInk, to: BoardPlacedInk,
                               end: BoardRect) -> Bool {
        var source = current(from)
        for text in texts where text.cue.lastBeat == nil && text.itemID == from.id {
            source.size.height = max(source.maxY, text.frame.maxY) - source.minY
        }
        guard let route = detour(from: source, to: end, ignoring: [from.id, to.id]) else { return false }
        addArrow(relation, number: number, from: route[0], to: route[route.count - 1], source: from, target: to,
                 via: Array(route.dropFirst().dropLast()))
        return true
    }

    private func isClear(path: [BoardPoint], ignoring: Set<String>) -> Bool {
        let area = BoardLayouts.content
        guard path.allSatisfy({ $0.x >= area.minX && $0.x <= area.maxX && $0.y >= area.minY - 16 && $0.y <= area.maxY })
        else { return false }
        // Words stay readable even when they belong to an end of the arrow.
        let words = texts.filter { $0.cue.lastBeat == nil }.map(\.frame)
        var others = Obstacles(rects: drawn(ignoring: ignoring, inkAir: 4, textAir: 3) + words)
        others.segments = segments()
        return zip(path, path.dropFirst()).allSatisfy { !others.blocks(from: $0, to: $1) }
    }

    /// A path into `spot`, a part of `host`: straight in when the part is on the source's own side,
    /// else round by a lane above (or below) the host and straight down (or up) into it. Only the last
    /// leg may cross the host. `ignoring` holds the host and what is on it.
    private func entry(into host: BoardRect, at spot: BoardPoint, from source: BoardRect,
                       ignoring: Set<String>) -> [BoardPoint]? {
        let area = BoardLayouts.content
        if (source.midX - host.midX) * (spot.x - host.midX) > 0 {
            let start = BoardGeometry.edge(of: BoardGeometry.inflate(source, 5), towards: spot)
            if isClear(path: [start, spot], ignoring: ignoring) { return [start, spot] }
        }
        let above = max(area.minY, host.minY - 18), below = min(area.maxY, host.maxY + 18)
        // From above unless the part is clearly nearer the foot.
        let lanes = spot.y - host.minY <= (host.maxY - spot.y) * 1.5 ? [above, below] : [below, above]
        for lane in lanes {
            var path: [BoardPoint]
            if lane >= source.minY, lane <= source.maxY {
                let x = source.midX < spot.x ? source.maxX + 5 : source.minX - 5
                path = [BoardPoint(x: x, y: lane)]
            } else {
                path = [BoardPoint(x: source.midX, y: lane < source.minY ? source.minY - 5 : source.maxY + 5),
                        BoardPoint(x: source.midX, y: lane)]
            }
            path += [BoardPoint(x: spot.x, y: lane), spot]
            let outside = zip(path.dropLast(), path.dropLast().dropFirst())
            if outside.contains(where: { BoardGeometry.crosses($0.0, $0.1, host) }) { continue }
            if isClear(path: path, ignoring: ignoring) { return path }
        }
        return nil
    }

    /// Down (or up) to a clear lane, along it, and back.
    private func detour(from a: BoardRect, to b: BoardRect, ignoring: Set<String>) -> [BoardPoint]? {
        let area = BoardLayouts.content
        for lane in [area.maxY - 8, area.minY] {
            let below = lane > a.midY
            for share in [0.5, 0.2, 0.8] {
                let start = BoardPoint(x: a.minX + a.width * share, y: below ? a.maxY + 5 : a.minY - 5)
                let end = BoardPoint(x: b.minX + b.width * share, y: below ? b.maxY + 5 : b.minY - 5)
                var path = [start, BoardPoint(x: start.x, y: lane), BoardPoint(x: end.x, y: lane), end]
                // Too near the lane for the head to show: come in from the side instead.
                if abs(end.y - lane) < 30 {
                    let left = a.midX < b.midX
                    let gate = left ? b.minX - 36 : b.maxX + 36
                    path = [start, BoardPoint(x: start.x, y: lane), BoardPoint(x: gate, y: lane),
                            BoardPoint(x: gate, y: b.midY), BoardPoint(x: left ? b.minX - 3 : b.maxX + 3, y: b.midY)]
                }
                if isClear(path: path, ignoring: ignoring) { return path }
            }
        }
        return nil
    }

    // MARK: Motions

    private mutating func motionCue(_ move: BoardMove, _ ink: BoardPlacedInk, duration: Double) -> BoardCue {
        BoardCue(beat: beat, anchorWord: move.anchorWord, start: max(spoken(move.anchorWord), drawnAt(ink)),
                 duration: duration)
    }

    private mutating func rises(_ moves: [BoardMove]) {
        for (number, move) in moves.enumerated() where move.kind == .rise {
            guard let ink = visibleInk(move.target), ink.attachedTo == nil else {
                issue(.unknownID, beatID, move.target, "A movement names an item that is not on the sheet.")
                continue
            }
            if liftOf(ink.id) > 0 { continue }
            let wanted = ground(of: ink) == nil ? Self.riseInAir : Self.riseOnGround
            let length = min(wanted, max(0, ink.frame.minY - BoardLayouts.content.minY))
            var ids = [ink.id]
            ids += inks.filter { $0.attachedTo == ink.id && $0.cue.lastBeat == nil }.map(\.id)
            motions.append(BoardPlacedMotion(id: "move.\(beat).\(number)", kind: .rise, itemIDs: ids, toward: .up,
                                             length: length, role: ink.role,
                                             cue: motionCue(move, ink, duration: 1.2)))
        }
    }

    private mutating func particles(_ moves: [BoardMove]) {
        for (number, move) in moves.enumerated() where move.kind == .reveal || move.kind == .link {
            guard let ink = visibleInk(move.target) else {
                issue(.unknownID, beatID, move.target, "A movement names an item that is not on the sheet.")
                continue
            }
            motions.append(BoardPlacedMotion(id: "move.\(beat).\(number)", kind: move.kind, itemIDs: [ink.id],
                                             length: move.upTo ?? 0, role: ink.role,
                                             cue: motionCue(move, ink, duration: 1.2)))
        }
        for (number, move) in moves.enumerated()
            where move.kind == .stream || move.kind == .scatter || move.kind == .pulse {
            guard let ink = visibleInk(move.target) else {
                issue(.unknownID, beatID, move.target, "A movement names an item that is not on the sheet.")
                continue
            }
            let frame = current(ink)
            let toward = move.toward ?? .down
            var origin = BoardPoint(x: frame.midX, y: frame.midY)
            var length: Double = 90
            if let spot = point(move.part, of: ink) { origin = spot }
            else if move.kind == .stream {
                switch toward {
                case .down: origin.y = frame.maxY
                case .up: origin.y = frame.minY
                case .left: origin.x = frame.minX
                case .right: origin.x = frame.maxX
                }
            }
            if move.kind == .scatter { length = min(170, max(frame.width, frame.height) * 0.42 + 40) }
            if move.kind == .stream {
                // A jet under something runs to the ground it stands on.
                if toward == .down, let host = ink.attachedTo.flatMap(visibleInk), let line = ground(of: host),
                   line - origin.y > 8 {
                    length = line - origin.y
                }
                let area = BoardLayouts.content
                let room: Double = switch toward {
                case .down: area.maxY - origin.y
                case .up: origin.y - area.minY
                case .left: origin.x - area.minX
                case .right: area.maxX - origin.x
                }
                length = max(0, min(length, room))
            }
            motions.append(BoardPlacedMotion(id: "move.\(beat).\(number)", kind: move.kind, itemIDs: [ink.id],
                                             origin: origin, toward: toward, length: length, role: ink.role,
                                             cue: motionCue(move, ink, duration: 0.5)))
        }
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

    /// Each status is written once, on the first thing that carries it (the subject comes first).
    private mutating func tags(for items: [BoardItem]) {
        let ordered = items.filter { $0.id == subjectID } + items.filter { $0.id != subjectID }
        for item in ordered {
            guard let ink = visibleInk(item.id) else { continue }
            var status = ink.status
            if case .stat(let stat) = ink.source, status == .real { status = stat.status }
            guard var word = tagWord(status), !tagged.contains(status) else { continue }
            if status == .hypothetical, let premise = premises[ink.id], !premise.isEmpty {
                word += " " + String(premise.prefix(12)) + (french ? " ?" : "?")
            }
            func written() -> Bool {
                write(word, style: .tag, id: "tag.\(item.id)", ink: ink, status: status,
                      cue: BoardCue(beat: beat, start: ink.cue.end, duration: 0.16), preferRight: false,
                      at: ink.attachedTo == nil ? nil : BoardPoint(x: ink.frame.midX, y: current(ink).midY))
            }
            var placed = written()
            // Old words make way for a tag.
            for i in texts.indices where !placed && texts[i].cue.lastBeat == nil && texts[i].id.hasPrefix("label.")
                && texts[i].cue.beat < beat {
                retireLabel(i)
                placed = written()
            }
            if placed {
                tagged.insert(status)
            } else {
                issue(.overlap, beatID, item.id, "There is no room for the status tag.")
            }
        }
    }

    private mutating func placeLabels(_ labels: [BoardLabel], needed: Set<String>, relations: [BoardRelation]) {
        if labels.count > BoardCompiler.newLabelsPerBeat {
            issue(.tooManyLabels, beatID, nil, "A beat shows at most \(BoardCompiler.newLabelsPerBeat) new labels.")
        }
        var count = 0
        for label in labels {
            if count == BoardCompiler.newLabelsPerBeat { break }
            // Words about what pushes or pulls belong at its arrow.
            let force = arrows.first { $0.cue.lastBeat == nil && $0.cue.beat == beat && $0.fromItemID == label.target
                && $0.relation?.isForce == true }
            var target = visibleInk(label.target)
            var callout: BoardPoint?
            var onChart = false
            if let value = label.x, let ink = target, case .plot(let spec) = ink.source,
               let spot = Self.chartPoint(spec, series: label.part, x: value, in: ink.frame) {
                callout = spot
                onChart = true
            } else if let force {
                target = force.toItemID.flatMap(visibleInk)
                // The middle of the arrow: the shortest leader from either side.
                callout = BoardPoint(x: (force.from.x + force.to.x) / 2, y: (force.from.y + force.to.y) / 2)
            } else if let ink = target {
                callout = point(label.part, of: ink)
                if label.part != nil, callout == nil {
                    issue(.unknownID, beatID, ink.id, "A label names a part the drawing does not have.")
                }
                // What sits inside something else is pointed at from outside it.
                if callout == nil, ink.attachedTo != nil {
                    let box = current(ink)
                    callout = BoardPoint(x: box.midX, y: box.midY)
                }
            }
            guard let ink = target else {
                issue(.unknownID, beatID, label.target, "A label names an item that is not on the sheet.")
                continue
            }
            let words = String(label.text.prefix(ShowLimits.labelText))
            // The same words stay where they are.
            if texts.contains(where: { $0.cue.lastBeat == nil && $0.id.hasPrefix("label.")
                && $0.text.split(whereSeparator: \.isWhitespace) == words.split(whereSeparator: \.isWhitespace) }) { continue }
            // One plain label per item, seven on the sheet: the older one gives way.
            if callout == nil {
                for i in texts.indices where texts[i].cue.lastBeat == nil && texts[i].itemID == ink.id
                    && texts[i].id.hasPrefix("label.") && !texts[i].id.hasSuffix(".part") && texts[i].cue.beat < beat {
                    retireLabel(i)
                }
            }
            while texts.filter({ $0.cue.lastBeat == nil && $0.id.hasPrefix("label.") }).count >= BoardCompiler.visibleLabels {
                guard let oldest = texts.firstIndex(where: { $0.cue.lastBeat == nil && $0.id.hasPrefix("label.")
                    && $0.cue.beat < beat }) else { break }
                retireLabel(oldest)
            }
            let start = max(spoken(label.anchorWord), force?.cue.end ?? drawnAt(ink))
            let cue = BoardCue(beat: beat, anchorWord: label.anchorWord, start: start, duration: 0.16)
            let id = "label.\(beat).\(count)" + (onChart ? ".value" : callout == nil ? "" : ".part")
            func attempt() -> Bool {
                onChartPoint = onChart
                defer { onChartPoint = false }
                return write(words, style: .label, id: id, ink: ink, status: ink.status, cue: cue,
                      preferRight: (cells[ink.id]?.width ?? 0) > ink.frame.width, at: callout,
                      role: force == nil ? nil : .force, beside: force)
            }
            let before = self
            var written = attempt()
            // A force is named beside its arrow: a long leader is worse than losing an old remark.
            func reach() -> Double {
                arrows.last { $0.id == "leader." + id }.map { BoardGeometry.distance($0.from, $0.to) } ?? 0
            }
            if force != nil, written, reach() > 120 {
                let far = (self, reach())
                self = before
                for i in texts.indices where texts[i].cue.lastBeat == nil && texts[i].id.hasPrefix("label.")
                    && texts[i].cue.beat < beat && !arrows.contains(where: { $0.id == "leader." + texts[i].id }) {
                    retireLabel(i)
                }
                written = attempt()
                if !written || reach() > far.1 - 40 { self = far.0 }
                written = true
            }
            // A full sheet: up to four of the oldest words give way to the new ones.
            for _ in 0..<4 where !written {
                guard let oldest = texts.firstIndex(where: { $0.cue.lastBeat == nil && $0.id.hasPrefix("label.")
                    && $0.cue.beat < beat }) else { break }
                retireLabel(oldest)
                written = attempt()
            }
            // The closing words outrank a side item: the oldest ones leave until there is room.
            if !written, beat == recapAt, stage != nil {
                for other in inks where !written && other.cue.lastBeat == nil && other.cue.beat < beat
                    && other.id != ink.id && other.attachedTo == nil && other.id != subjectID {
                    retire(other.id)
                    written = attempt()
                }
            }
            if written {
                count += 1
            } else if reserved(wrap(words, .label, width: 420, lines: 4), .label).width == 0 {
                issue(.clipped, beatID, ink.id, "This label is too long to write without cutting it.")
            } else {
                issue(.overlap, beatID, ink.id, "There is no room for this label.")
            }
        }
    }

    /// Where the line called `series` (or the first) passes over `x`.
    static func chartPoint(_ spec: PlotSpec, series: String?, x: Double, in frame: BoardRect) -> BoardPoint? {
        let line = spec.series.first { $0.name.lowercased() == series?.lowercased() } ?? spec.series.first
        let samples = (line?.samples ?? []).filter { $0.x.isFinite && $0.y.isFinite }
        guard let near = samples.min(by: { abs($0.x - x) < abs($1.x - x) }) else { return nil }
        let across = BoardPlotScale.x(spec), up = BoardPlotScale.y(spec)
        return BoardPoint(x: frame.minX + min(1, max(0, across.fraction(near.x))) * frame.width,
                          y: frame.maxY - min(1, max(0, up.fraction(near.y))) * frame.height)
    }

    private mutating func retireLabel(_ i: Int) {
        texts[i].cue.lastBeat = beat - 1
        retireArrow("leader." + texts[i].id, last: beat - 1)
    }

    /// The labels on the sheet, each with the room another label must leave it.
    private func labelRoom() -> [BoardRect] {
        texts.filter { $0.cue.lastBeat == nil && $0.id.hasPrefix("label.") }
            .map { BoardGeometry.inflate($0.frame, BoardCompiler.labelGap - 2) }
    }

    /// A clear spot touching a force arrow: at its sides, or past either end.
    private func flank(_ size: BoardSize, of arrow: BoardArrow) -> BoardRect? {
        var taken = Obstacles(rects: drawn(ignoring: [], inkAir: 0, textAir: 0) + streams(), segments: segments())
        if let host = arrow.toItemID.flatMap(visibleInk), liftOf(host.id) > 0 {
            // Below the risen body is open air, although its frame still reaches the ground.
            taken.rects = drawn(ignoring: [host.id], inkAir: 0, textAir: 0) + streams() + [current(host)]
        }
        let road = arrow.toItemID.flatMap(visibleInk).flatMap { host in
            ground(of: host).map { (host: host.frame, y: $0) }
        }
        if let road {
            taken.segments.append((BoardPoint(x: road.host.minX, y: road.y), BoardPoint(x: road.host.maxX, y: road.y)))
        }
        for other in arrows where other.cue.lastBeat == nil && other.relation?.isForce == true {
            let half = Self.forceHalfWidth + 4
            taken.rects.append(BoardRect(x: min(other.from.x, other.to.x) - half, y: min(other.from.y, other.to.y),
                                         width: abs(other.to.x - other.from.x) + half * 2,
                                         height: abs(other.to.y - other.from.y)))
        }
        taken.rects += labelRoom()
        let top = arrow.from.y < arrow.to.y ? arrow.from : arrow.to
        let foot = arrow.from.y < arrow.to.y ? arrow.to : arrow.from
        let mid = BoardPoint(x: (top.x + foot.x) / 2, y: (top.y + foot.y) / 2)
        let aside = Self.forceHalfWidth + 8
        let w = size.width, h = size.height
        var places: [BoardPoint] = []
        var heights = [mid.y - h / 2, foot.y - h, foot.y - h / 2, top.y, top.y - h / 2]
        // Just above the road, under a body that has risen.
        if let road { heights.append(road.y - h - 8) }
        for y in heights {
            places.append(BoardPoint(x: max(top.x, foot.x) + aside, y: y))
            places.append(BoardPoint(x: min(top.x, foot.x) - aside - w, y: y))
        }
        for y in [foot.y + 10, top.y - h - 10] {
            for shift in [0.5, 0.15, 0.85] { places.append(BoardPoint(x: mid.x - w * shift, y: y)) }
        }
        // An arrow inside what it pushes: just past that thing, in line with the arrow.
        if let host = arrow.toItemID.flatMap(visibleInk) {
            let under = current(host).maxY + 6
            if under - foot.y < 90 {
                for shift in [0.5, 0.92, 0.08] { places.append(BoardPoint(x: mid.x - w * shift, y: under)) }
            }
        }
        return places.lazy.map { BoardRect(x: $0.x, y: $0.y, width: w, height: h) }
            .first { Self.fitsContent($0) && !taken.blocks(BoardGeometry.inflate($0, 2)) }
    }

    /// Places words beside their item (or beside the spot `at`), or further off with a leader. Words are
    /// never cut: false when no shape of them fits anywhere.
    private mutating func write(_ words: String, style: BoardTextStyle, id: String, ink: BoardPlacedInk,
                                status: FactStatus, cue: BoardCue, preferRight: Bool, at callout: BoardPoint?,
                                role: BoardRole? = nil, beside: BoardArrow? = nil) -> Bool {
        let shapes: [(Double, Int)] = [(280, 3), (236, 3), (190, 4), (420, 2), (170, 4), (150, 5), (300, 3), (240, 4), (340, 3), (300, 4)]
        var tried: [String] = []
        // Words about a force stand right beside its arrow, with no leader at all.
        if let beside {
            for (width, lines) in shapes {
                let text = wrap(words, style, width: width, lines: lines)
                guard !text.isEmpty, let box = flank(reserved(text, style), of: beside) else { continue }
                texts.append(BoardPlacedText(id: id, itemID: ink.id, text: text, style: style, frame: box,
                                             role: role ?? ink.role, status: status, cue: cue))
                return true
            }
        }
        for (width, lines) in shapes {
            let text = wrap(words, style, width: width, lines: lines)
            if text.isEmpty || tried.contains(text) { continue }
            tried.append(text)
            let size = reserved(text, style)
            let found = spot(size, style: style, ink: ink, preferRight: preferRight, at: callout)
            let tone = role ?? ink.role
            guard let (box, leader) = found else { continue }
            texts.append(BoardPlacedText(id: id, itemID: ink.id, text: text, style: style, frame: box,
                                         role: tone, status: status, cue: cue))
            if let (from, to) = leader {
                arrows.append(BoardArrow(id: "leader." + id, from: from, to: to, toItemID: ink.id,
                                         role: tone, status: status, cue: cue))
            }
            return true
        }
        return false
    }

    private typealias Leader = (BoardPoint, BoardPoint)

    private func spot(_ size: BoardSize, style: BoardTextStyle, ink: BoardPlacedInk, preferRight: Bool,
                      at callout: BoardPoint?) -> (BoardRect, Leader?)? {
        let f = callout.map { BoardRect(x: $0.x - 4, y: $0.y - 4, width: 8, height: 8) } ?? current(ink)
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
        // Under it but pushed in from the edge, for wide words under something near the side.
        let inside = min(BoardLayouts.content.maxX - w, max(BoardLayouts.content.minX, f.midX - w / 2))
        near.insert(box(inside, f.maxY + 14), at: 2)
        if preferRight { near.insert(right, at: 0) }
        // A chart's status tag sits past its axis words, on either side.
        if style == .tag, case .plot = ink.source {
            let words = texts.filter { $0.itemID == ink.id && $0.cue.lastBeat == nil }.map(\.frame.maxY)
            let low = max(f.maxY, words.max() ?? f.maxY) + 6
            near.insert(contentsOf: [box(f.maxX - w, low), box(f.minX, low)], at: 0)
        }
        // The subject's own words sit under it, away from what comes in and goes out at its sides.
        if ink.id == subjectID, callout == nil {
            near.insert(box(f.midX - w / 2, ink.frame.maxY + 14), at: 0)
            // Its status tag keeps to a corner, clear of the middle where the mechanism is.
            if style == .tag {
                if case .plot = ink.source {} else { near.insert(box(ink.frame.maxX - w, ink.frame.maxY + 8), at: 0) }
            }
        }
        var taken = Obstacles(rects: drawn(ignoring: [], inkAir: 0, textAir: 0) + streams(), segments: segments())
        if onChartPoint, case .plot(let spec) = ink.source {
            // Inside the chart: clear of its lines and words, not of its whole frame.
            taken.rects = drawn(ignoring: [ink.id], inkAir: 0, textAir: 0) + streams()
            for series in spec.series {
                let line = series.samples.sorted { $0.x < $1.x }
                    .compactMap { Self.chartPoint(spec, series: series.name, x: $0.x, in: ink.frame) }
                taken.segments += zip(line, line.dropFirst()).map { ($0, $1) }
            }
            near.insert(contentsOf: [box(f.minX - w - 2, f.minY - h - 2), above, left,
                                     box(f.maxX + 2, f.maxY + 2)], at: 0)
        }
        // Labels only: a status tag or a chart's own words may stand closer.
        if style == .label { taken.rects += labelRoom() }
        let own = callout == nil ? [ink.id] : family(ink.id)
        let neighbours: [BoardRect] = inks.compactMap { $0.cue.lastBeat == nil && !own.contains($0.id) ? covered($0) : nil }
        // Words must read as their own item's: another item may not sit as close as this one.
        func readsAsOwn(_ candidate: BoardRect) -> Bool {
            let mine = BoardGeometry.gap(candidate, f)
            return neighbours.allSatisfy { BoardGeometry.gap(candidate, $0) >= min(mine, 12) + 10 }
        }
        // On a stage, words about a part of the subject stay between the side columns.
        let onSubject = stage != nil && ink.id == subjectID
        for candidate in near where Self.fitsContent(candidate) && !taken.blocks(BoardGeometry.inflate(candidate, 3))
            && readsAsOwn(candidate) && !(onSubject && callout != nil && (candidate.minX < 262 || candidate.maxX > 938)) {
            return (candidate, nil)
        }
        // Further off: the nearest clear place whose leader also crosses nothing.
        // A leader crosses no arrow and no other leader, and keeps off the thick arrows.
        var others = Obstacles(rects: drawn(ignoring: own, inkAir: 4, textAir: 3))
        others.segments = segments().filter { segment in
            // Not the arrow the words are about.
            callout.map { BoardGeometry.distance($0, BoardPoint(x: (segment.0.x + segment.1.x) / 2,
                                                              y: (segment.0.y + segment.1.y) / 2)) > 2 } ?? true
        }
        let body = subjectID.flatMap(visibleInk).map(current)
        for arrow in arrows where arrow.cue.lastBeat == nil && arrow.relation?.isForce == true {
            let half = Self.forceHalfWidth + 6
            let shaft = BoardRect(x: min(arrow.from.x, arrow.to.x) - half, y: min(arrow.from.y, arrow.to.y) - half,
                                  width: abs(arrow.to.x - arrow.from.x) + half * 2,
                                  height: abs(arrow.to.y - arrow.from.y) + half * 2)
            // Not the arrow the words are about.
            if callout.map({ !shaft.intersects(BoardRect(x: $0.x - 1, y: $0.y - 1, width: 2, height: 2)) }) ?? true {
                others.rects.append(shaft)
            }
        }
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
                var score: Double = gap + BoardGeometry.distance(centre, middle) * 0.1
                if onSubject, candidate.minX < 262 || candidate.maxX > 938 { score += 400 }
                if score >= bestScore || taken.blocks(BoardGeometry.inflate(candidate, 3)) { continue }
                var leader: Leader?
                if gap > 12 || !readsAsOwn(candidate) {
                    let to = callout ?? BoardGeometry.edge(of: BoardGeometry.inflate(f, 3), towards: centre)
                    let from = BoardGeometry.edge(of: BoardGeometry.inflate(candidate, 4), towards: to)
                    if others.blocks(from: from, to: to) { continue }
                    if let body {
                        // How much of the leader runs over the subject: none, unless it names a part of it,
                        // and then the shorter the better.
                        var inside = 0
                        for step in 1...20 {
                            let t = Double(step) / 20
                            if BoardGeometry.inflate(body, -12).contains(BoardPoint(x: from.x + (to.x - from.x) * t,
                                                                                    y: from.y + (to.y - from.y) * t)) {
                                inside += 1
                            }
                        }
                        if inside > 0 {
                            // Only when there is no way round at all.
                            if callout == nil && ink.id != subjectID { score += 5000 }
                            score += BoardGeometry.distance(from, to) * Double(inside) / 20 * 3
                            if score >= bestScore { continue }
                        }
                    }
                    if BoardGeometry.distance(from, to) >= 10 { leader = (from, to) }
                }
                best = (candidate, leader)
                bestScore = score
            }
            y += 16
        }
        return best
    }
}
