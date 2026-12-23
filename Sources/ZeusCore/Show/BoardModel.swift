import Foundation

/// Everything the paper board's intent, layout, ink, script and director packages share.
///
/// The model never writes board coordinates: a `BoardScript` names items, roles and relations, the
/// compiler places them into a `BoardDrawing`, and the renderer draws that drawing. There is no
/// behaviour here beyond validation and plain geometry.
///
/// Items persist: a beat adds to the sheet, and its relations and labels may name items from earlier
/// beats. Ids are unique across a whole script (`ShowLint` checks this; decoding does not).

// MARK: - Script

public enum BoardLayout: String, Codable, CaseIterable, Sendable {
    case hero, forces, cutaway, flow, cycle, timeline, compare, plot, layers, rays
}

/// The meaning colour of a mark. Red is always force, blue flow, amber energy; neutral is plain ink.
public enum BoardRole: String, Codable, CaseIterable, Sendable { case neutral, force, flow, energy }

/// How real a thing is. Every status other than `real` is shown with its own line style and words.
public enum FactStatus: String, Codable, CaseIterable, Sendable { case real, prototype, claimed, estimate, hypothetical }

/// One data value of a plot, in the plot's own units (not board coordinates).
public struct PlotSample: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    private enum CodingKeys: String, CodingKey { case x, y }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(x: try c.showNumber(.x), y: try c.showNumber(.y))
    }
}

public struct PlotSeries: Codable, Equatable, Sendable {
    public var name: String
    public var role: BoardRole
    public var samples: [PlotSample]

    public init(name: String, role: BoardRole = .neutral, samples: [PlotSample]) {
        self.name = name
        self.role = role
        self.samples = samples
    }

    private enum CodingKeys: String, CodingKey { case name, role, samples }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.showString(.name, max: ShowLimits.caption, default: "")
        role = try c.decodeIfPresent(BoardRole.self, forKey: .role) ?? .neutral
        samples = try c.showArray(PlotSample.self, .samples, max: ShowLimits.plotSamples, required: true)
    }
}

public struct PlotSpec: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable { case line, bar }

    public var kind: Kind
    public var xLabel: String
    public var yLabel: String
    public var series: [PlotSeries]
    /// Words under the bars or points, one for each x of the first series, in order.
    public var categories: [String]

    public init(kind: Kind = .line, xLabel: String = "", yLabel: String = "", series: [PlotSeries],
                categories: [String] = []) {
        self.categories = categories
        self.kind = kind
        self.xLabel = xLabel
        self.yLabel = yLabel
        self.series = series
    }

    private enum CodingKeys: String, CodingKey { case kind, xLabel, yLabel, series, categories }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = try c.decodeIfPresent(Kind.self, forKey: .kind) ?? .line
        xLabel = try c.showString(.xLabel, max: ShowLimits.caption, default: "")
        yLabel = try c.showString(.yLabel, max: ShowLimits.caption, default: "")
        series = try c.showArray(PlotSeries.self, .series, max: ShowLimits.plotSeries, required: true)
        categories = try c.showArray(String.self, .categories, max: 8).map { String($0.prefix(12)) }
    }
}

/// One big number with its unit and caption.
public struct StatSpec: Codable, Equatable, Sendable {
    public var value: Double
    public var unit: String
    public var caption: String
    public var status: FactStatus
    /// Decimal places to show, 0 to 4.
    public var decimals: Int

    public init(value: Double, unit: String = "", caption: String = "", status: FactStatus = .real, decimals: Int = 0) {
        self.value = value
        self.unit = unit
        self.caption = caption
        self.status = status
        self.decimals = min(4, max(0, decimals))
    }

    private enum CodingKeys: String, CodingKey { case value, unit, caption, status, decimals }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(value: try c.showNumber(.value),
                  unit: try c.showString(.unit, max: ShowLimits.unit, default: ""),
                  caption: try c.showString(.caption, max: ShowLimits.caption, default: ""),
                  status: try c.decodeIfPresent(FactStatus.self, forKey: .status) ?? .real,
                  decimals: try c.decodeIfPresent(Int.self, forKey: .decimals) ?? 0)
    }
}

/// What to draw for an item. Encoded as an object with exactly one key:
/// `{"glyph": "sun"}`, `{"path": "M 0 0 L 100 100"}`, `{"plot": {...}}` or `{"stat": {...}}`.
/// A path's grammar (M, L, C, Q, Z in a 0 to 100 box) is checked by the path parser, not here.
public enum InkSource: Codable, Equatable, Sendable {
    case glyph(String)
    case path(String)
    case plot(PlotSpec)
    case stat(StatSpec)

    private enum CodingKeys: String, CodingKey, CaseIterable { case glyph, path, plot, stat }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard c.allKeys.count == 1, let key = c.allKeys.first else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath,
                                                    debugDescription: "ink needs exactly one of glyph, path, plot, stat"))
        }
        switch key {
        case .glyph: self = .glyph(try c.showString(key, max: ShowLimits.glyphName, allowEmpty: false))
        case .path: self = .path(try c.showString(key, max: ShowLimits.path, allowEmpty: false))
        case .plot: self = .plot(try c.decode(PlotSpec.self, forKey: key))
        case .stat: self = .stat(try c.decode(StatSpec.self, forKey: key))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .glyph(let name): try c.encode(name, forKey: .glyph)
        case .path(let commands): try c.encode(commands, forKey: .path)
        case .plot(let spec): try c.encode(spec, forKey: .plot)
        case .stat(let spec): try c.encode(spec, forKey: .stat)
        }
    }
}

/// Where an attached item sits relative to the named part of its host.
public enum BoardPlace: String, Codable, CaseIterable, Sendable {
    case inside = "in"
    case on, under, over
}

/// "This item sits on, in or under that part of that item." The script names the part; it never gives
/// coordinates. `part` is one of the host glyph's anchors or parts, or "top", "bottom", "left", "right",
/// "centre". An unknown part means the centre.
public struct BoardAttachment: Codable, Equatable, Sendable {
    public var item: String
    public var part: String?
    public var place: BoardPlace

    public init(item: String, part: String? = nil, place: BoardPlace = .on) {
        self.item = item
        self.part = part
        self.place = place
    }

    private enum CodingKeys: String, CodingKey { case item, part, place }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        item = try c.showString(.item, max: ShowLimits.identifier, allowEmpty: false)
        part = try c.showOptionalString(.part, max: ShowLimits.glyphName)
        place = try c.decodeIfPresent(BoardPlace.self, forKey: .place) ?? .on
    }
}

/// A small movement that carries meaning. `rise` lifts an item (and what is attached to it) off its
/// ground line and keeps it there; `stream` sends particles out of a part; `scatter` sends them out in
/// every direction; `pulse` makes an item beat.
/// `vanish` takes an item off the sheet; `reveal` draws a chart's lines up to `upTo` on its x axis;
/// `link` draws arcs between an item's word tiles.
public enum BoardMoveKind: String, Codable, CaseIterable, Sendable {
    case rise, stream, pulse, scatter, vanish, reveal, link
}

public struct BoardMove: Codable, Equatable, Sendable {
    public var target: String
    public var kind: BoardMoveKind
    /// Where a stream or scatter starts.
    public var part: String?
    /// Which way a stream goes; nil is down.
    public var toward: BoardDirection?
    public var anchorWord: String?
    /// How far along the x axis a `reveal` draws.
    public var upTo: Double?

    public init(target: String, kind: BoardMoveKind, part: String? = nil, toward: BoardDirection? = nil,
                anchorWord: String? = nil, upTo: Double? = nil) {
        self.upTo = upTo
        self.target = target
        self.kind = kind
        self.part = part
        self.toward = toward
        self.anchorWord = anchorWord
    }

    private enum CodingKeys: String, CodingKey { case target, kind, part, toward, anchorWord, upTo }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        target = try c.showString(.target, max: ShowLimits.identifier, allowEmpty: false)
        kind = try c.decode(BoardMoveKind.self, forKey: .kind)
        part = try c.showOptionalString(.part, max: ShowLimits.glyphName)
        toward = try c.decodeIfPresent(BoardDirection.self, forKey: .toward)
        upTo = try c.decodeIfPresent(Double.self, forKey: .upTo).flatMap { $0.isFinite ? $0 : nil }
        anchorWord = try c.showOptionalString(.anchorWord, max: ShowLimits.anchorWord)
    }
}

/// A thing on the sheet. Within a beat, earlier items matter more to the layout.
public struct BoardItem: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var ink: InkSource
    /// A short description, read by VoiceOver.
    public var name: String
    public var role: BoardRole
    public var status: FactStatus
    /// The word of the beat's `say` at which the item starts to appear; nil appears with the beat.
    public var anchorWord: String?
    /// Set when the item belongs on, in or under another item instead of in a place of its own.
    public var at: BoardAttachment?
    /// Words drawn as tiles, one tile each, such as the tokens of a sentence.
    public var words: [String]
    /// What a "What if" item supposes, such as "7%".
    public var premise: String?
    /// How high the item stands beside the subject, from 0 (its top) to 1 (its foot): two items at
    /// one level are joined by a level line, which may pass through the subject.
    public var level: Double?
    /// A part of the subject this item waits above.
    public var above: String?

    public init(id: String, ink: InkSource, name: String = "", role: BoardRole = .neutral,
                status: FactStatus = .real, anchorWord: String? = nil, at: BoardAttachment? = nil,
                words: [String] = [], premise: String? = nil, level: Double? = nil, above: String? = nil) {
        self.level = level
        self.above = above
        self.words = words
        self.premise = premise
        self.id = id
        self.ink = ink
        self.name = name
        self.role = role
        self.status = status
        self.anchorWord = anchorWord
        self.at = at
    }

    private enum CodingKeys: String, CodingKey { case id, ink, name, role, status, anchorWord, at, words, premise, level, above }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.showString(.id, max: ShowLimits.identifier, allowEmpty: false)
        ink = try c.decode(InkSource.self, forKey: .ink)
        name = try c.showString(.name, max: ShowLimits.itemName, default: "")
        role = try c.decodeIfPresent(BoardRole.self, forKey: .role) ?? .neutral
        status = try c.decodeIfPresent(FactStatus.self, forKey: .status) ?? .real
        anchorWord = try c.showOptionalString(.anchorWord, max: ShowLimits.anchorWord)
        at = try c.decodeIfPresent(BoardAttachment.self, forKey: .at)
        words = try c.showArray(String.self, .words, max: 6).map { String($0.prefix(10)) }
        premise = try c.showOptionalString(.premise, max: 12)
        level = try c.decodeIfPresent(Double.self, forKey: .level).flatMap { $0.isFinite ? min(1, max(0, $0)) : nil }
        above = try c.showOptionalString(.above, max: ShowLimits.glyphName)
    }
}

public enum BoardDirection: String, Codable, CaseIterable, Sendable { case up, down, left, right }

/// A relation's kind, with the direction stated in the name for forces. `from` acts on `to`:
/// "a `pushesDown` b" draws a force arrow on b that points down the sheet.
public enum BoardRelationKind: String, Codable, CaseIterable, Sendable {
    case pushesUp, pushesDown, pushesLeft, pushesRight
    case pullsUp, pullsDown, pullsLeft, pullsRight
    case flowsTo, causes, partOf, becomes

    /// The direction the arrow must point on screen; nil when the arrow simply runs from `from` to `to`.
    public var direction: BoardDirection? {
        switch self {
        case .pushesUp, .pullsUp: .up
        case .pushesDown, .pullsDown: .down
        case .pushesLeft, .pullsLeft: .left
        case .pushesRight, .pullsRight: .right
        case .flowsTo, .causes, .partOf, .becomes: nil
        }
    }

    public var isForce: Bool { direction != nil }
}

public struct BoardRelation: Codable, Equatable, Sendable {
    public var kind: BoardRelationKind
    /// Item ids.
    public var from: String
    public var to: String
    public var anchorWord: String?
    /// The part of `to` the arrow reaches.
    public var toPart: String?
    /// The colour of a flow, when it is not the usual blue.
    public var role: BoardRole?
    /// The word a flow back into a row of word tiles adds to it.
    public var word: String?

    /// Actors a force may name that are not drawn: weight needs no drawing of the planet.
    public static let unseenActors: Set<String> = ["gravity", "thrust"]

    public init(kind: BoardRelationKind, from: String, to: String, anchorWord: String? = nil, toPart: String? = nil,
                role: BoardRole? = nil, word: String? = nil) {
        self.word = word
        self.role = role
        self.kind = kind
        self.from = from
        self.to = to
        self.anchorWord = anchorWord
        self.toPart = toPart
    }

    private enum CodingKeys: String, CodingKey { case kind, from, to, anchorWord, toPart, role, word }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = try c.decode(BoardRelationKind.self, forKey: .kind)
        from = try c.showString(.from, max: ShowLimits.identifier, allowEmpty: false)
        to = try c.showString(.to, max: ShowLimits.identifier, allowEmpty: false)
        anchorWord = try c.showOptionalString(.anchorWord, max: ShowLimits.anchorWord)
        toPart = try c.showOptionalString(.toPart, max: ShowLimits.glyphName)
        role = try c.decodeIfPresent(BoardRole.self, forKey: .role)
        word = try c.showOptionalString(.word, max: 10)
    }
}

/// Words written beside an item.
public struct BoardLabel: Codable, Equatable, Sendable {
    /// The id of the item the label names.
    public var target: String
    public var text: String
    public var anchorWord: String?
    /// The part of the target the words point at.
    public var part: String?
    /// On a chart, the point of the line named by `part` that the words belong to.
    public var x: Double?

    public init(target: String, text: String, anchorWord: String? = nil, part: String? = nil, x: Double? = nil) {
        self.x = x
        self.target = target
        self.text = text
        self.anchorWord = anchorWord
        self.part = part
    }

    private enum CodingKeys: String, CodingKey { case target, text, anchorWord, part, x }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        target = try c.showString(.target, max: ShowLimits.identifier, allowEmpty: false)
        text = try c.showString(.text, max: ShowLimits.labelText, allowEmpty: false)
        anchorWord = try c.showOptionalString(.anchorWord, max: ShowLimits.anchorWord)
        part = try c.showOptionalString(.part, max: ShowLimits.glyphName)
        x = try c.decodeIfPresent(Double.self, forKey: .x).flatMap { $0.isFinite ? $0 : nil }
    }
}

/// The backing for a spoken or drawn number.
public struct FactClaim: Codable, Equatable, Sendable {
    public var value: Double
    public var unit: String
    public var status: FactStatus
    /// ISO 8601 date, month or year the value was true ("2026-10"). Kept as text: no date decoding strategy.
    public var asOf: String?
    public var source: String?
    /// Arithmetic that produces `value`, such as "(700/450)^4", for Swift to recompute.
    public var expression: String?

    public init(value: Double, unit: String = "", status: FactStatus, asOf: String? = nil,
                source: String? = nil, expression: String? = nil) {
        self.value = value
        self.unit = unit
        self.status = status
        self.asOf = asOf
        self.source = source
        self.expression = expression
    }

    private enum CodingKeys: String, CodingKey { case value, unit, status, asOf, source, expression }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        value = try c.showNumber(.value)
        unit = try c.showString(.unit, max: ShowLimits.unit, default: "")
        status = try c.decode(FactStatus.self, forKey: .status)
        asOf = try c.showOptionalString(.asOf, max: ShowLimits.asOf)
        source = try c.showOptionalString(.source, max: ShowLimits.source)
        expression = try c.showOptionalString(.expression, max: ShowLimits.expression)
    }
}

/// One spoken sentence or two, and what appears while it is said.
public struct BoardBeat: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var say: String
    public var layout: BoardLayout
    public var items: [BoardItem]
    public var relations: [BoardRelation]
    public var labels: [BoardLabel]
    public var facts: [FactClaim]
    public var moves: [BoardMove]

    public init(id: String, say: String, layout: BoardLayout, items: [BoardItem] = [],
                relations: [BoardRelation] = [], labels: [BoardLabel] = [], facts: [FactClaim] = [],
                moves: [BoardMove] = []) {
        self.id = id
        self.say = say
        self.layout = layout
        self.items = items
        self.relations = relations
        self.labels = labels
        self.facts = facts
        self.moves = moves
    }

    private enum CodingKeys: String, CodingKey { case id, say, layout, items, relations, labels, facts, moves }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.showString(.id, max: ShowLimits.identifier, allowEmpty: false)
        say = try c.showString(.say, max: ShowLimits.say, allowEmpty: false)
        layout = try c.decode(BoardLayout.self, forKey: .layout)
        items = try c.showArray(BoardItem.self, .items, max: ShowLimits.items)
        relations = try c.showArray(BoardRelation.self, .relations, max: ShowLimits.relations)
        labels = try c.showArray(BoardLabel.self, .labels, max: ShowLimits.labels)
        facts = try c.showArray(FactClaim.self, .facts, max: ShowLimits.facts)
        moves = try c.showArray(BoardMove.self, .moves, max: ShowLimits.moves)
    }
}

public struct BoardScript: Codable, Equatable, Sendable {
    public var title: String
    public var subtitle: String
    /// BCP 47, such as "en" or "fr".
    public var language: String
    public var beats: [BoardBeat]

    public init(title: String, subtitle: String = "", language: String = "en", beats: [BoardBeat]) {
        self.title = title
        self.subtitle = subtitle
        self.language = language
        self.beats = beats
    }

    private enum CodingKeys: String, CodingKey { case title, subtitle, language, beats }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        title = try c.showString(.title, max: ShowLimits.title, allowEmpty: false)
        subtitle = try c.showString(.subtitle, max: ShowLimits.subtitle, default: "")
        language = try c.showString(.language, max: ShowLimits.language, default: "en")
        beats = try c.showArray(BoardBeat.self, .beats, max: ShowLimits.beats, required: true)
    }

    /// The way to read a whole script from a model or a file: the byte limit is checked before any
    /// JSON is parsed. Decoding a `BoardScript` with another decoder skips that first check.
    public static func decode(json: Data) throws -> BoardScript {
        guard json.count <= ShowLimits.scriptBytes else {
            throw DecodingError.dataCorrupted(.init(codingPath: [],
                                                    debugDescription: "script is over \(ShowLimits.scriptBytes) bytes"))
        }
        return try JSONDecoder().decode(BoardScript.self, from: json)
    }
}

// MARK: - Geometry (no CoreGraphics: this compiles on Linux)

/// Board coordinates are points on the virtual sheet: origin top left, x right, y down.
public struct BoardSize: Codable, Equatable, Sendable {
    public var width: Double
    public var height: Double

    public static let zero = BoardSize(width: 0, height: 0)

    /// Non-finite or negative values become 0.
    public init(width: Double, height: Double) {
        self.width = width.isFinite ? max(0, width) : 0
        self.height = height.isFinite ? max(0, height) : 0
    }

    private enum CodingKeys: String, CodingKey { case width, height }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(width: try c.showNumber(.width), height: try c.showNumber(.height))
    }
}

public struct BoardPoint: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double

    public static let zero = BoardPoint(x: 0, y: 0)

    /// Non-finite values become 0.
    public init(x: Double, y: Double) {
        self.x = x.isFinite ? x : 0
        self.y = y.isFinite ? y : 0
    }

    private enum CodingKeys: String, CodingKey { case x, y }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(x: try c.showNumber(.x), y: try c.showNumber(.y))
    }
}

public struct BoardRect: Codable, Equatable, Sendable {
    public var origin: BoardPoint
    public var size: BoardSize

    public static let zero = BoardRect(x: 0, y: 0, width: 0, height: 0)

    public init(origin: BoardPoint, size: BoardSize) {
        self.origin = origin
        self.size = size
    }

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.init(origin: BoardPoint(x: x, y: y), size: BoardSize(width: width, height: height))
    }

    public var minX: Double { origin.x }
    public var minY: Double { origin.y }
    public var maxX: Double { origin.x + size.width }
    public var maxY: Double { origin.y + size.height }
    public var width: Double { size.width }
    public var height: Double { size.height }
    public var midX: Double { origin.x + size.width / 2 }
    public var midY: Double { origin.y + size.height / 2 }

    /// True when the two share area; touching edges do not count.
    public func intersects(_ other: BoardRect) -> Bool {
        minX < other.maxX && other.minX < maxX && minY < other.maxY && other.minY < maxY
    }

    /// True when `other` lies inside, edges included.
    public func contains(_ other: BoardRect) -> Bool {
        other.minX >= minX && other.maxX <= maxX && other.minY >= minY && other.maxY <= maxY
    }

    private enum CodingKeys: String, CodingKey { case x, y, width, height }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(x: try c.showNumber(.x), y: try c.showNumber(.y),
                  width: try c.showNumber(.width), height: try c.showNumber(.height))
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(origin.x, forKey: .x)
        try c.encode(origin.y, forKey: .y)
        try c.encode(size.width, forKey: .width)
        try c.encode(size.height, forKey: .height)
    }
}

/// The virtual sheet every layout works on.
public enum BoardMetrics {
    public static let sheet = BoardSize(width: 1200, height: 750)
    public static let margin: Double = 48
    /// The provenance strip along the bottom edge.
    public static let provenanceHeight: Double = 28
}

// MARK: - Text

public enum BoardTextStyle: String, Codable, CaseIterable, Sendable {
    case title, label, caption, number, unit, tag

    /// Sizes in sheet points, from the design. Text is never rendered below 15.
    public var pointSize: Double {
        switch self {
        case .title: 34
        case .label: 24
        case .caption: 20
        case .number: 44
        case .unit: 25
        case .tag: 19
        }
    }

    /// The size this style is drawn at, in sheet points, when one sheet point covers `viewScale` screen
    /// points: never under 15 on screen. Below the smallest supported sheet (760 wide) it stops growing,
    /// so words still fit the frames reserved for them.
    public func drawnPointSize(viewScale: Double) -> Double {
        let scale = viewScale.isFinite && viewScale > 0 ? max(760.0 / 1200.0, viewScale) : 1
        return max(pointSize, 15 / scale)
    }

    public var lineHeight: Double {
        switch self {
        case .title: 38
        case .label: 29
        case .caption: 25
        case .number: 48
        case .unit: 30
        case .tag: 23
        }
    }
}

/// Measures text for the compiler. It does not wrap: lines break only at "\n", so the compiler wraps
/// and measures what it wrapped.
public protocol BoardTextMeasuring: Sendable {
    func size(_ text: String, style: BoardTextStyle) -> BoardSize
}

/// A font-free measurer for tests: every character is 0.6 of the point size wide.
public struct FixedWidthBoardTextMeasurer: BoardTextMeasuring, Equatable {
    public var widthPerPoint: Double

    public init(widthPerPoint: Double = 0.6) {
        self.widthPerPoint = widthPerPoint
    }

    public func size(_ text: String, style: BoardTextStyle) -> BoardSize {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        let longest = lines.map(\.count).max() ?? 0
        return BoardSize(width: Double(longest) * style.pointSize * widthPerPoint,
                         height: Double(lines.count) * style.lineHeight)
    }
}

// MARK: - Drawing

/// When one element appears. Times are seconds from the start of `beat` (a 0-based index). The
/// compiler's `start` is its estimate; a player with real audio timing may replace it from `anchorWord`.
public struct BoardCue: Equatable, Sendable {
    public var beat: Int
    public var anchorWord: String?
    public var start: Double
    /// How long it takes to draw or fade in.
    public var duration: Double
    /// The last beat the element stays on the sheet (inclusive); nil stays to the end.
    public var lastBeat: Int?

    public init(beat: Int, anchorWord: String? = nil, start: Double = 0, duration: Double = 0, lastBeat: Int? = nil) {
        self.beat = beat
        self.anchorWord = anchorWord
        self.start = start
        self.duration = duration
        self.lastBeat = lastBeat
    }

    public var end: Double { start + duration }
}

/// An item's ink placed on the sheet: the plan's "placed strokes". The renderer turns `source` into
/// strokes fitted inside `frame`, seeding its jitter from `id`.
public struct BoardPlacedInk: Equatable, Sendable, Identifiable {
    /// The item's id.
    public var id: String
    public var source: InkSource
    public var frame: BoardRect
    public var role: BoardRole
    public var status: FactStatus
    public var cue: BoardCue
    /// The id of the host this ink sits on, in or under.
    public var attachedTo: String?
    public var place: BoardPlace?
    public var words: [String] = []
    /// Tiles that join the row from `moreBeat` on.
    public var moreWords: [String] = []
    public var moreBeat = 0

    /// The word tiles in `frame`: at most three to a row, with room between the rows for links.
    public static func tiles(_ count: Int, in frame: BoardRect) -> [BoardRect] {
        let count = min(6, max(0, count))
        guard count > 0 else { return [] }
        let columns = min(3, count)
        let rows = (count + columns - 1) / columns
        let gap = 24.0
        let width = min(96, (frame.width - Double(columns - 1) * 6) / Double(columns))
        let height = min(48, (frame.height - Double(rows - 1) * gap) / Double(rows))
        return (0..<count).map { index in
            let row = index / columns
            let inRow = min(columns, count - row * columns)
            let left = frame.midX - (Double(inRow) * width + Double(inRow - 1) * 6) / 2
            let top = frame.midY - (Double(rows) * height + Double(rows - 1) * gap) / 2
            return BoardRect(x: left + Double(index % columns) * (width + 6), y: top + Double(row) * (height + gap),
                             width: width, height: height)
        }
    }

    public init(id: String, source: InkSource, frame: BoardRect, role: BoardRole = .neutral,
                status: FactStatus = .real, cue: BoardCue, attachedTo: String? = nil, place: BoardPlace? = nil) {
        self.id = id
        self.source = source
        self.frame = frame
        self.role = role
        self.status = status
        self.cue = cue
        self.attachedTo = attachedTo
        self.place = place
    }
}

/// A movement placed on the sheet. For `rise`, `itemIDs` move up by `length` points from `cue` on and
/// stay there (parts of a glyph that are its ground stay put). For `stream`, particles run from `origin`
/// towards `toward` for `length` points; for `scatter`, outwards from `origin`; for `pulse`, the items beat.
public struct BoardPlacedMotion: Equatable, Sendable, Identifiable {
    public var id: String
    public var kind: BoardMoveKind
    public var itemIDs: [String]
    public var origin: BoardPoint
    public var toward: BoardDirection
    public var length: Double
    public var role: BoardRole
    public var cue: BoardCue

    public init(id: String, kind: BoardMoveKind, itemIDs: [String], origin: BoardPoint = .zero,
                toward: BoardDirection = .down, length: Double = 0, role: BoardRole = .flow, cue: BoardCue) {
        self.id = id
        self.kind = kind
        self.itemIDs = itemIDs
        self.origin = origin
        self.toward = toward
        self.length = length
        self.role = role
        self.cue = cue
    }
}

public struct BoardPlacedText: Equatable, Sendable, Identifiable {
    public var id: String
    /// The item it belongs to; nil for sheet furniture such as the title.
    public var itemID: String?
    /// Already wrapped, with "\n" between lines.
    public var text: String
    public var style: BoardTextStyle
    public var frame: BoardRect
    public var role: BoardRole
    public var status: FactStatus
    public var cue: BoardCue

    public init(id: String, itemID: String? = nil, text: String, style: BoardTextStyle, frame: BoardRect,
                role: BoardRole = .neutral, status: FactStatus = .real, cue: BoardCue) {
        self.id = id
        self.itemID = itemID
        self.text = text
        self.style = style
        self.frame = frame
        self.role = role
        self.status = status
        self.cue = cue
    }
}

/// A straight arrow or leader from `from` to `to`; the head is at `to`.
public struct BoardArrow: Equatable, Sendable, Identifiable {
    public var id: String
    public var from: BoardPoint
    public var to: BoardPoint
    /// nil is a label's leader line, which has no head.
    public var relation: BoardRelationKind?
    public var fromItemID: String?
    public var toItemID: String?
    public var role: BoardRole
    public var status: FactStatus
    public var cue: BoardCue
    /// Corners an arrow turns at on its way, when a straight one would cross something.
    public var via: [BoardPoint] = []

    /// `from`, the corners, then `to`.
    public var path: [BoardPoint] { [from] + via + [to] }

    public init(id: String, from: BoardPoint, to: BoardPoint, relation: BoardRelationKind? = nil,
                fromItemID: String? = nil, toItemID: String? = nil, role: BoardRole = .neutral,
                status: FactStatus = .real, cue: BoardCue) {
        self.id = id
        self.from = from
        self.to = to
        self.relation = relation
        self.fromItemID = fromItemID
        self.toItemID = toItemID
        self.role = role
        self.status = status
        self.cue = cue
    }
}

/// A moment in a show: `seconds` since beat `beat` (0-based) began.
public struct BoardTime: Equatable, Sendable {
    public static let maximumSeconds: Double = 3600

    public var beat: Int
    public var seconds: Double

    /// Clamped to a beat of 0 or more and 0 to `maximumSeconds`.
    public init(beat: Int, seconds: Double) {
        self.beat = max(0, beat)
        self.seconds = seconds.isFinite ? min(Self.maximumSeconds, max(0, seconds)) : 0
    }

    /// The beat with everything in it drawn.
    public static func end(ofBeat beat: Int) -> BoardTime { BoardTime(beat: beat, seconds: maximumSeconds) }
}

/// A compiled sheet. Draw order is inks, then arrows, then texts, each in array order.
/// Not saved: it is recompiled from the script.
public struct BoardDrawing: Equatable, Sendable {
    public var size: BoardSize
    public var beatCount: Int
    public var inks: [BoardPlacedInk]
    public var arrows: [BoardArrow]
    public var texts: [BoardPlacedText]
    public var motions: [BoardPlacedMotion]
    /// The item the whole show is about. It never leaves and never fades.
    public var subjectID: String?
    /// The closing beat, which shows everything at full strength again; nil when there is none.
    public var recapBeat: Int?

    public init(size: BoardSize = BoardMetrics.sheet, beatCount: Int, inks: [BoardPlacedInk] = [],
                arrows: [BoardArrow] = [], texts: [BoardPlacedText] = [], motions: [BoardPlacedMotion] = [],
                subjectID: String? = nil, recapBeat: Int? = nil) {
        self.size = size
        self.beatCount = beatCount
        self.inks = inks
        self.arrows = arrows
        self.texts = texts
        self.motions = motions
        self.subjectID = subjectID
        self.recapBeat = recapBeat
    }

    /// How far above its frame an item stands during `beat`, because it has risen.
    public func lift(of id: String, atBeat beat: Int) -> Double {
        motions.reduce(0) { $1.kind == .rise && $1.cue.beat <= beat && $1.itemIDs.contains(id) ? max($0, $1.length) : $0 }
    }
}

public struct BoardCompilation: Equatable, Sendable {
    public var drawing: BoardDrawing
    public var issues: [ShowIssue]

    public init(drawing: BoardDrawing, issues: [ShowIssue] = []) {
        self.drawing = drawing
        self.issues = issues
    }
}

public enum BoardThemeID: String, Codable, CaseIterable, Sendable { case day, night }

// MARK: - Script stream, lint and repair

/// Something wrong with a script or its drawing.
public struct ShowIssue: Codable, Equatable, Sendable {
    /// A string code rather than an enum, so a later package can add its own without editing this file.
    public struct Code: RawRepresentable, Codable, Hashable, Sendable {
        public var rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }

        public static let malformed = Code(rawValue: "malformed")
        public static let oversized = Code(rawValue: "oversized")
        public static let unknownID = Code(rawValue: "unknownID")
        public static let duplicateID = Code(rawValue: "duplicateID")
        public static let tooManyLabels = Code(rawValue: "tooManyLabels")
        public static let tooManyItems = Code(rawValue: "tooManyItems")
        public static let spokenLength = Code(rawValue: "spokenLength")
        public static let arrowDirection = Code(rawValue: "arrowDirection")
        public static let unbackedNumber = Code(rawValue: "unbackedNumber")
        public static let arithmetic = Code(rawValue: "arithmetic")
        public static let badInk = Code(rawValue: "badInk")
        public static let overlap = Code(rawValue: "overlap")
        public static let clipped = Code(rawValue: "clipped")
    }

    public var code: Code
    /// The broken beat, when the issue belongs to one; repair asks only for these.
    public var beatID: String?
    public var itemID: String?
    public var message: String

    public init(code: Code, beatID: String? = nil, itemID: String? = nil, message: String) {
        self.code = code
        self.beatID = beatID
        self.itemID = itemID
        self.message = message
    }

    private enum CodingKeys: String, CodingKey { case code, beatID, itemID, message }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = Code(rawValue: try c.showString(.code, max: ShowLimits.identifier, allowEmpty: false))
        beatID = try c.showOptionalString(.beatID, max: ShowLimits.identifier)
        itemID = try c.showOptionalString(.itemID, max: ShowLimits.identifier)
        message = try c.showString(.message, max: ShowLimits.message, default: "")
    }
}

/// What to do about a script's issues.
public enum RepairAction: Equatable, Sendable {
    /// Nothing is wrong.
    case play
    /// Every issue can be dropped or fixed without a model.
    case fixLocally
    /// One model call naming only these beats.
    case askModel(beatIDs: [String])
    /// Play the script without these beats.
    case playValidBeats(droppingBeatIDs: [String])
    /// "I couldn't draw this one properly."
    case fail
}

/// What the streaming script parser reports as text arrives.
public enum BoardScriptEvent: Equatable, Sendable {
    case header(title: String, subtitle: String, language: String)
    case beat(BoardBeat)
    /// A part of the stream that was rejected.
    case issue(ShowIssue)
}
