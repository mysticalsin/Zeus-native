import Foundation

/// A moment at which a drawing is looked at.
public struct DrawingMoment: Equatable, Hashable, Sendable {
    public var beat: Int
    /// Seconds since the drawing began.
    public var time: Double

    public init(beat: Int, time: Double) {
        self.beat = beat
        self.time = time
    }
}

/// A box in the drawing's own units, from the top left of its 1600 by 900 frame.
public struct DrawingBox: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    var isMeasured: Bool { [x, y, width, height].allSatisfy(\.isFinite) && width >= 0 && height >= 0 }

    func isWithinAPixel(of other: DrawingBox) -> Bool {
        [x - other.x, y - other.y, width - other.width, height - other.height].allSatisfy { abs($0) < 1 }
    }

    /// The size of the part both boxes cover; negative in a direction where they do not meet.
    func shared(with other: DrawingBox) -> (width: Double, height: Double) {
        (min(x + width, other.x + other.width) - max(x, other.x), min(y + height, other.y + other.height) - max(y, other.y))
    }
}

/// What was measured in a drawing at one moment.
public struct DrawingSample: Equatable, Sendable {
    public struct Text: Equatable, Sendable {
        public var content: String
        public var box: DrawingBox

        public init(content: String, box: DrawingBox) {
            self.content = content
            self.box = box
        }
    }

    public struct Focus: Equatable, Sendable {
        public var box: DrawingBox
        /// 0 to 1, with every parent counted in.
        public var opacity: Double

        public init(box: DrawingBox, opacity: Double) {
            self.box = box
            self.opacity = opacity
        }
    }

    public var moment: DrawingMoment
    /// Every text that can be seen.
    public var texts: [Text]
    /// The part the beat is about, or nil when the page has no such part.
    public var focus: Focus?
    /// A fingerprint of the picture without its text. Equal pictures have equal fingerprints.
    public var picture: String

    public init(moment: DrawingMoment, texts: [Text], focus: Focus?, picture: String) {
        self.moment = moment
        self.texts = texts
        self.focus = focus
        self.picture = picture
    }
}

/// Something wrong with a drawing that can be seen without knowing the subject. Beats count from zero.
public enum DrawingFault: Equatable, Sendable {
    case notMeasured(beat: Int)
    case textOverlap(beat: Int, first: String, second: String)
    case textOutside(beat: Int, text: String)
    case focusMissing(beat: Int, id: String)
    case focusHidden(beat: Int, id: String)
    case nothingMoves(beat: Int)
    case notRepeatable(beat: Int)

    /// One plain sentence that tells the model what to change.
    public var repairLine: String {
        func short(_ text: String) -> String { text.count > 60 ? text.prefix(60) + "…" : text }
        return switch self {
        case .notMeasured(let beat): "The picture in beat \(beat + 1) could not be measured. window.seek(t) must work for every t."
        case .textOverlap(let beat, let first, let second): "In beat \(beat + 1), \"\(short(first))\" and \"\(short(second))\" overlap. Move one."
        case .textOutside(let beat, let text): "In beat \(beat + 1), \"\(short(text))\" runs outside the 1600 by 900 frame."
        case .focusMissing(let beat, let id): "Beat \(beat + 1) is about #\(id), but no part has that id."
        case .focusHidden(let beat, let id): "Beat \(beat + 1) is about #\(id), but it cannot be seen."
        case .nothingMoves(let beat): "In beat \(beat + 1) the driving values change but the picture stays the same."
        case .notRepeatable(let beat): "In beat \(beat + 1), window.seek(t) draws different pictures for the same t."
        }
    }
}

/// The rules a drawing's picture has to keep. They say nothing about whether a motion is physically right.
public enum DrawingCheck {
    public static let frame = DrawingBox(x: 0, y: 0, width: 1600, height: 900)
    /// Every moment is measured this many times, in separate passes, to see that it repeats.
    public static let passes = 2
    static let maxTexts = 200
    /// A drawing with more wrong than this is not going to be repaired from a longer list.
    public static let maxFaults = 12

    /// Near the start, in the middle and near the end of each beat, never on the boundary two beats share.
    public static func moments(of manifest: DrawingManifest) -> [DrawingMoment] {
        manifest.beats.indices.flatMap { index in
            [0.05, 0.5, 0.95].map { DrawingMoment(beat: index, time: manifest.start(ofBeat: index) + $0 * manifest.beats[index].seconds) }
        }
    }

    /// Each fault once, in the order of the beats, up to `maxFaults`. A moment without enough good measurements is a fault, never a pass.
    public static func faults(manifest: DrawingManifest, samples: [DrawingSample]) -> [DrawingFault] {
        let measured = Dictionary(grouping: samples, by: \.moment)
        let moments = Dictionary(grouping: moments(of: manifest), by: \.beat)
        var faults: [DrawingFault] = []
        /// False once the list is full.
        func add(_ fault: DrawingFault) -> Bool {
            if faults.count < maxFaults, !faults.contains(fault) { faults.append(fault) }
            return faults.count < maxFaults
        }

        for (index, beat) in manifest.beats.enumerated() {
            let looks = (moments[index] ?? []).map { measured[$0] ?? [] }
            guard looks.allSatisfy({ $0.count >= passes && $0.allSatisfy(isMeasured) }) else {
                guard add(.notMeasured(beat: index)) else { return faults }
                continue
            }
            for sample in looks.joined() {
                guard checkTexts(sample.texts, beat: index, add: add) else { return faults }
                if let focus = sample.focus {
                    if !isSeen(focus) { _ = add(.focusHidden(beat: index, id: beat.focus)) }
                } else {
                    _ = add(.focusMissing(beat: index, id: beat.focus))
                }
            }
            if looks.contains(where: { look in look.dropFirst().contains { !isSamePicture($0, look[0]) } }) { _ = add(.notRepeatable(beat: index)) }
            if beat.moves, Set(looks.joined().map(\.picture)).count == 1 { _ = add(.nothingMoves(beat: index)) }
        }
        return faults
    }

    /// The same shapes, and the same words within a pixel of the same places, in whatever order they were listed.
    private static func isSamePicture(_ one: DrawingSample, _ other: DrawingSample) -> Bool {
        guard one.picture == other.picture, one.texts.count == other.texts.count else { return false }
        var left = other.texts
        for text in one.texts {
            guard let match = left.firstIndex(where: { $0.content == text.content && $0.box.isWithinAPixel(of: text.box) }) else { return false }
            left.remove(at: match)
        }
        return true
    }

    private static func isMeasured(_ sample: DrawingSample) -> Bool {
        sample.texts.count <= maxTexts && sample.texts.allSatisfy { $0.box.isMeasured }
            && sample.focus.map { $0.box.isMeasured && $0.opacity.isFinite } ?? true
    }

    private static func checkTexts(_ texts: [DrawingSample.Text], beat: Int, add: (DrawingFault) -> Bool) -> Bool {
        for (index, text) in texts.enumerated() {
            let inside = text.box.shared(with: frame)
            if inside.width < text.box.width - 2 || inside.height < text.box.height - 2 {
                guard add(.textOutside(beat: beat, text: text.content)) else { return false }
            }
            for other in texts[(index + 1)...] {
                // The same words twice in one place are an outline drawn behind its own text.
                if other == text { continue }
                let shared = text.box.shared(with: other.box)
                let smaller = min(text.box.width * text.box.height, other.box.width * other.box.height)
                // Text boxes are taller than their letters, so stacked lines may share a sliver.
                if shared.width > 2, shared.height > 2, shared.width * shared.height > 0.1 * smaller {
                    guard add(.textOverlap(beat: beat, first: text.content, second: other.content)) else { return false }
                }
            }
        }
        return true
    }

    /// A level or upright line has no area, so a side shorter than 4 only has to be inside whole.
    private static func isSeen(_ focus: DrawingSample.Focus) -> Bool {
        let inside = focus.box.shared(with: frame)
        return focus.opacity >= 0.15 && inside.width >= min(focus.box.width, 4) && inside.height >= min(focus.box.height, 4)
            && max(inside.width, inside.height) >= 4
    }
}
