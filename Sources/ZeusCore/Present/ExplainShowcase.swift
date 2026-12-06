import Foundation

/// A spoken explanation plus the marks the existing talk drawing surface already shows.
///
/// Beats are revealed in order, one `ExplainBeatSchedule.gap` apart, including when no voice
/// engine starts. A motion ask (fly, move, path, and the words listed below) draws an open pen
/// stroke that grows across those beats: a ring on the subject, a ring on the pen, an upward
/// arrow, the ink, and callout cards. A spoken turn queues those same beats on the voice path
/// while the first marks are already scheduled. A still ask draws its box during the first
/// sentence, one side at a time, then the arrow, then the card. The words name the mechanism
/// and say the drawing does not prove the asked end happens. Canvas is 1280 by 720 screenshot
/// pixels, top-left origin. No model call and no provider key. Screen words, when the caller
/// already has them, only record that a vehicle was visible. They are not a capture request.
public struct ExplainShowcase: Equatable, Sendable {
    public static let canvasWidth = 1280.0
    public static let canvasHeight = 720.0

    public var sentences: [String]
    public var draw: TalkDraw
    /// True when the mechanism beat is an open traveling stroke rather than a closed box.
    public var travels: Bool
    public var schedule: ExplainBeatSchedule
    /// Open stroke, or the still box, in canvas pixels. A moving ask shows a prefix one point
    /// per beat. A still ask draws this box during the first sentence, one side at a time.
    public var stroke: [TalkDraw.Point]
    /// True when the caller already read a vehicle word off the screen. Otherwise the sketch is the subject.
    public var sawSubject: Bool

    public init(sentences: [String], draw: TalkDraw, travels: Bool, schedule: ExplainBeatSchedule,
                stroke: [TalkDraw.Point] = [], sawSubject: Bool = false) {
        self.sentences = sentences
        self.draw = draw
        self.travels = travels
        self.schedule = schedule
        self.stroke = stroke
        self.sawSubject = sawSubject
    }

    public var explanation: String { sentences.joined(separator: " ") }

    /// Nil for a command, or for "explain" with no subject.
    /// A spoken "draw on my screen" or "annotate" uses this same plan, so the overlay
    /// is the one "explain how a car can fly" already draws. "how can this Tesla fly"
    /// is that same plan. It does not call a model.
    /// `screenWords` are labels the caller already read. They never start a capture.
    public static func plan(for request: String, screenWords: [String] = []) -> ExplainShowcase? {
        let request = screenDrawRequest(request) ?? conceptualHowRequest(request) ?? request
        if let equation = equationShowcase(for: request) { return equation }
        guard let subject = subject(in: request) else { return nil }
        let pieces = parts(of: subject)
        let start = clip(pieces.start)
        let asked = clip(pieces.asked)
        guard !start.isEmpty, !asked.isEmpty else { return nil }
        let motion = asksMotion(subject)
        let grounded = motion && sawVehicle(in: screenWords)
        let sentences = motion ? motionSentences(start: start, asked: asked, grounded: grounded) : stillSentences(start: start, asked: asked)
        let stroke = motion ? motionStroke : stillBox
        let marks = motion ? motionMarks(asked: asked, stroke: stroke) : stillMarks(start: start, asked: asked)
        guard let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json) else { return nil }
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return ExplainShowcase(sentences: sentences, draw: draw, travels: motion,
                               schedule: ExplainBeatSchedule(indexes: indexes), stroke: stroke,
                               sawSubject: grounded)
    }

    /// The short line beside the bolt for the sentence that is visible at `elapsed`.
    /// A negative or non-finite time stays on the first sentence. The line is at most 40 characters.
    public func boltCaption(at elapsed: TimeInterval) -> String {
        let beat: Int
        if travels {
            beat = penFrame(at: elapsed)?.beat ?? 0
        } else {
            beat = max(schedule.revealed(at: elapsed).count - 1, 0)
        }
        guard !sentences.isEmpty else { return "Here" }
        let index = min(max(beat, 0), sentences.count - 1)
        return Self.shortLine(sentences[index])
    }

    /// Where the bolt sits at `elapsed`. A moving ask follows the pen tip. A still ask
    /// sits on the newest mark: a ring, then an arrow, then the ink, then a card.
    public func guideBolt(at elapsed: TimeInterval) -> TalkDraw.Point? {
        if travels {
            guard let bolt = penFrame(at: elapsed)?.bolt, Self.finite(bolt) else { return nil }
            return bolt
        }
        let shown = Set(schedule.revealed(at: elapsed))
        let marks = draw.marks.filter { shown.contains($0.at) }
        guard let beat = marks.map(\.at).max() else { return nil }
        let atBeat = marks.filter { $0.at == beat }
        let placed = atBeat.compactMap { mark -> (Int, TalkDraw.Point)? in
            guard let point = Self.anchor(of: mark) else { return nil }
            return (Self.preference(mark), point)
        }
        return placed.min { $0.0 < $1.0 }?.1
    }

    /// A ring is the place to land. An arrow, the ink, then a card follow.
    private static func preference(_ mark: TalkDraw.Mark) -> Int {
        switch mark.shape {
        case .ring: return 0
        case .arrow: return 1
        case .ink: return 2
        case .card: return 3
        }
    }

    private static func finite(_ point: TalkDraw.Point) -> Bool {
        point.x.isFinite && point.y.isFinite
    }

    private static func anchor(of mark: TalkDraw.Mark) -> TalkDraw.Point? {
        let point: TalkDraw.Point
        switch mark.shape {
        case .ring(let center, let radius):
            guard radius.isFinite, radius > 0 else { return nil }
            point = center
        case .arrow(let from, let to):
            point = .init(x: (from.x + to.x) / 2, y: (from.y + to.y) / 2)
        case .ink(let points):
            guard let last = points.last else { return nil }
            point = last
        case .card(let origin, _):
            point = origin
        }
        guard finite(point) else { return nil }
        return point
    }

    /// The still box drawn so far, plus the beats that are already due. Nil for a moving ask.
    /// The first sentence draws one side at a time. Later sentences keep the closed box and add
    /// the arrow, then the card. A negative or non-finite time stays on the first side.
    public func builtFrame(at elapsed: TimeInterval) -> TalkDraw? {
        guard !travels, stroke.count >= 2 else { return nil }
        let time = elapsed.isFinite && elapsed > 0 ? elapsed : 0
        let shown = Set(schedule.revealed(at: time))
        var marks = draw.marks.filter { shown.contains($0.at) && !Self.isInk($0) }
        let count = builtInkCount(at: time)
        marks.insert(.init(shape: .ink(Array(stroke.prefix(count))), at: 0), at: 0)
        return TalkDrawParser.parse(TalkDraw(screen: draw.screen, marks: marks).json)
    }

    /// How many box corners are on screen at `elapsed`. Two at the start of the first sentence,
    /// the whole box by the end of that sentence.
    public func builtInkCount(at elapsed: TimeInterval) -> Int {
        guard !travels, stroke.count >= 2 else { return 0 }
        let time = elapsed.isFinite && elapsed > 0 ? elapsed : 0
        let steps = stroke.count - 1
        let span = min(time, ExplainBeatSchedule.gap)
        let done = Int((span / ExplainBeatSchedule.gap * Double(steps)).rounded(.down))
        return min(stroke.count, max(2, done + 2))
    }

    private static func isInk(_ mark: TalkDraw.Mark) -> Bool {
        if case .ink = mark.shape { return true }
        return false
    }

    /// The ink that follows heard speech. Nil when this turn has no speech clock.
    /// The opening point stays up before the first phrase. Later points wait for that
    /// phrase's frames, and the next sentence's marks wait for its boundary.
    /// Wall `elapsed` is not an argument: a long wait cannot skip ahead of the playhead.
    public func speechPenFrame(_ speech: SpeechSampleDrawClock) -> ExplainPenFrame? {
        guard speech.engaged, travels, stroke.count >= 2 else { return nil }
        let steps = stroke.count - 1
        let last = lastSpeechStep(steps: steps, speech: speech)
        let count = min(stroke.count, last + 2)
        let shown = Array(stroke.prefix(count))
        let beat = min(2, last * 3 / steps)
        let marks = Self.motionOverlay(shown: shown, full: stroke, askedText: askedEndText, beat: beat)
        let draw = TalkDraw(screen: 1, marks: marks)
        return ExplainPenFrame(draw: draw, bolt: shown[shown.count - 1], pointCount: count, beat: beat,
                               finished: count == stroke.count)
    }

    /// Beats whose phrase has started. The first beat is the opening frame.
    /// Nil when speech was not armed, so the caller keeps the silent gap.
    public func speechRevealedIndexes(_ speech: SpeechSampleDrawClock) -> [Int]? {
        guard speech.engaged else { return nil }
        let started = speech.highestStartedPhrase
        return schedule.indexes.filter { index in
            if index == schedule.indexes.min() { return true }
            guard let started else { return false }
            return index <= started
        }
    }

    /// Box corners that the heard frames of the first sentence have reached.
    /// The closed box waits until that sentence's frames are done or the next phrase starts.
    public func speechBuiltInkCount(_ speech: SpeechSampleDrawClock) -> Int? {
        guard speech.engaged, !travels, stroke.count >= 2 else { return nil }
        if speech.phraseIsComplete(0) || (speech.highestStartedPhrase ?? -1) >= 1 {
            return stroke.count
        }
        let steps = stroke.count - 1
        let fraction = speech.highestStartedPhrase == nil ? 0 : speech.fraction(for: 0)
        let done = Int((fraction * Double(steps)).rounded(.down))
        return min(stroke.count, max(2, done + 2))
    }

    /// The still box and the beats the speech clock has opened. Nil when speech is not armed.
    public func speechBuiltFrame(_ speech: SpeechSampleDrawClock) -> TalkDraw? {
        guard speech.engaged, !travels, stroke.count >= 2 else { return nil }
        guard let shownIndexes = speechRevealedIndexes(speech) else { return nil }
        let shown = Set(shownIndexes)
        var marks = draw.marks.filter { shown.contains($0.at) && !Self.isInk($0) }
        let count = speechBuiltInkCount(speech) ?? 2
        marks.insert(.init(shape: .ink(Array(stroke.prefix(count))), at: 0), at: 0)
        return TalkDrawParser.parse(TalkDraw(screen: draw.screen, marks: marks).json)
    }

    /// Where the bolt sits for the phrase the speech clock has opened. Nil when speech is not armed.
    public func speechGuideBolt(_ speech: SpeechSampleDrawClock) -> TalkDraw.Point? {
        guard speech.engaged else { return nil }
        if travels {
            guard let bolt = speechPenFrame(speech)?.bolt, Self.finite(bolt) else { return nil }
            return bolt
        }
        guard let shownIndexes = speechRevealedIndexes(speech) else { return nil }
        let shown = Set(shownIndexes)
        let marks = draw.marks.filter { shown.contains($0.at) }
        guard let beat = marks.map(\.at).max() else { return nil }
        let placed = marks.filter { $0.at == beat }.compactMap { mark -> (Int, TalkDraw.Point)? in
            guard let point = Self.anchor(of: mark) else { return nil }
            return (Self.preference(mark), point)
        }
        return placed.min { $0.0 < $1.0 }?.1
    }

    /// The caption for the phrase the speech clock has reached. Nil when speech is not armed.
    public func speechBoltCaption(_ speech: SpeechSampleDrawClock) -> String? {
        guard speech.engaged else { return nil }
        let beat: Int
        if travels {
            beat = speechPenFrame(speech)?.beat ?? 0
        } else {
            beat = max((speechRevealedIndexes(speech)?.count ?? 1) - 1, 0)
        }
        guard !sentences.isEmpty else { return "Here" }
        let index = min(max(beat, 0), sentences.count - 1)
        return Self.shortLine(sentences[index])
    }

    private func lastSpeechStep(steps: Int, speech: SpeechSampleDrawClock) -> Int {
        var last = 0
        for step in 0..<steps where speechStepIsDue(step, steps: steps, speech: speech) {
            last = step
        }
        return last
    }

    private func speechStepIsDue(_ step: Int, steps: Int, speech: SpeechSampleDrawClock) -> Bool {
        let beat = min(2, step * 3 / steps)
        let inBeat = (0..<steps).filter { min(2, $0 * 3 / steps) == beat }
        let local = inBeat.firstIndex(of: step) ?? 0
        return local < allowance(for: beat, count: inBeat.count, speech: speech)
    }

    private func allowance(for beat: Int, count: Int, speech: SpeechSampleDrawClock) -> Int {
        guard count > 0 else { return 0 }
        if let started = speech.highestStartedPhrase, beat > started { return 0 }
        if speech.phraseIsComplete(beat) { return count }
        guard let started = speech.highestStartedPhrase else { return beat == 0 ? 1 : 0 }
        if beat < started { return count }
        if beat == started { return partialAllowance(count, fraction: speech.fraction(for: beat)) }
        return 0
    }

    /// The opening step, then more of the phrase as heard frames accumulate.
    /// A fraction below 1 does not include the last step. That step waits until the phrase is complete.
    private func partialAllowance(_ count: Int, fraction: Double) -> Int {
        guard count > 0, fraction.isFinite, fraction > 0 else { return count > 0 ? 1 : 0 }
        if fraction >= 1 { return count }
        let extra = Int((fraction * Double(max(count - 1, 0))).rounded(.down))
        return min(count, max(1, 1 + extra))
    }

    /// The ink visible at `elapsed`. Without audio, one new point every `ExplainBeatSchedule.gap`.
    /// With sentence start times, points stay inside the sentence that is actually playing.
    public func penFrame(at elapsed: TimeInterval, audioStarts: [TimeInterval?] = []) -> ExplainPenFrame? {
        guard travels, stroke.count >= 2 else { return nil }
        let steps = stroke.count - 1
        let due = (0..<steps).filter { stepTime($0, steps: steps, audioStarts: audioStarts) <= max(0, elapsed) }
        let step = due.max() ?? 0
        let count = min(stroke.count, step + 2)
        let shown = Array(stroke.prefix(count))
        let beat = min(2, step * 3 / steps)
        let marks = Self.motionOverlay(shown: shown, full: stroke, askedText: askedEndText, beat: beat)
        // These marks are already inside TalkDraw's limits, so the frame does not encode and
        // parse JSON on every pen step. `plan` still parses the showcase once.
        let draw = TalkDraw(screen: 1, marks: marks)
        return ExplainPenFrame(draw: draw, bolt: shown[shown.count - 1], pointCount: count, beat: beat,
                               finished: count == stroke.count)
    }

    private func stepTime(_ step: Int, steps: Int, audioStarts: [TimeInterval?]) -> TimeInterval {
        let beat = min(2, step * 3 / steps)
        let inBeat = (0..<steps).filter { min(2, $0 * 3 / steps) == beat }
        let local = inBeat.firstIndex(of: step) ?? 0
        if audioStarts.contains(where: { $0 != nil }), beat < audioStarts.count, let start = audioStarts[beat] {
            let next = beat + 1 < audioStarts.count ? audioStarts[beat + 1] : nil
            let window = next.map { max($0 - start, 0.05) } ?? ExplainBeatSchedule.gap * Double(max(inBeat.count, 1))
            return start + window * Double(local) / Double(max(inBeat.count, 1))
        }
        return Double(step) * ExplainBeatSchedule.gap
    }

    /// The marks the talk turn puts on the overlay at `elapsed`.
    /// A moving ask is the pen frame. A still ask is the box built so far.
    public func scheduledOverlay(at elapsed: TimeInterval) -> TalkDraw? {
        if travels {
            return penFrame(at: elapsed)?.draw
        }
        return builtFrame(at: elapsed)
    }

    /// What a spoken turn queues while the overlay is already scheduled.
    /// `speaksWhileDrawing` is true only when replies are spoken and the opening frame has marks.
    /// Speech off still returns the frames, with no lines, so a silent sketch is not this success path.
    public func speakDraw(speakReplies: Bool) -> ExplainSpeakDraw? {
        guard let opening = scheduledOverlay(at: 0),
              let finished = scheduledOverlay(at: ExplainBeatSchedule.gap * 4) else { return nil }
        let lines = speakReplies ? sentences : []
        return ExplainSpeakDraw(
            lines: lines,
            speaksWhileDrawing: speakReplies && !lines.isEmpty && opening.marks.count > 1,
            opening: opening,
            finished: finished)
    }

    /// The asked-end card already stored on the plan. The live pen repeats it on the last beat.
    private var askedEndText: String {
        for mark in draw.marks.reversed() {
            if case .card(_, let text) = mark.shape, mark.at == 2 { return text }
        }
        return "fly?"
    }

    /// True while the words are an explain request, including before the subject is long enough
    /// to draw. The speculative model race stays quiet for these, so the local plan is the answer.
    public static func blocksModelRace(_ request: String) -> Bool {
        // The prefix check covers every request `plan` would draw, including one whose subject
        // is not long enough yet. Building the drawing here only to throw it away stalled the
        // speculative gate on every partial.
        let key = normalized(request)
        if key == "explain" || key.hasPrefix("explain ") || key.contains(" explain ")
            || key.hasPrefix("show me how") || key.hasPrefix("walk me through") {
            return true
        }
        if let rewritten = screenDrawRequest(fromNormalized: key) {
            return rewritten == "explain" || rewritten.hasPrefix("explain ")
        }
        if conceptualHowRequest(fromNormalized: key) != nil { return true }
        return false
    }

    private static let screenDrawLeadWords: Set<Substring> = [
        "hey", "hi", "ok", "okay", "zeus", "please", "um", "uh",
    ]

    private static let screenDrawWrappers: [String] = [
        "please draw on my screen",
        "draw on my screen",
        "please draw on the screen",
        "draw on the screen",
        "please draw on screen",
        "draw on screen",
        "please annotate on my screen",
        "annotate on my screen",
        "please annotate on the screen",
        "annotate on the screen",
        "please annotate",
        "annotate",
        "please draw",
        "draw",
    ]

    /// "how can this Tesla fly" is the same local overlay as "explain how this tesla can fly".
    /// The last word has to be a motion word. "how can I open Safari" stays nil.
    private static func conceptualHowRequest(_ request: String) -> String? {
        conceptualHowRequest(fromNormalized: normalized(request))
    }

    private static let conceptualHowLeads = [
        "how can ", "how could ", "how does ", "how do ", "how would ",
    ]

    private static func conceptualHowRequest(fromNormalized key: String) -> String? {
        let stripped = screenDrawKey(fromNormalized: key)
        for lead in conceptualHowLeads where stripped.hasPrefix(lead) {
            let rest = stripped.dropFirst(lead.count)
            let words = rest.split(separator: " ").map(String.init)
            guard words.count >= 2, rest.count <= 240, let verb = words.last, motionWords.contains(verb) else { return nil }
            let thing = words.dropLast().joined(separator: " ")
            guard !thing.isEmpty else { return nil }
            return "explain how \(thing) can \(verb)"
        }
        return nil
    }

    /// A vehicle word already read off the screen. A secret label is not a vehicle.
    private static func sawVehicle(in screenWords: [String]) -> Bool {
        for raw in screenWords {
            let key = normalized(raw)
            if key.contains("tesla") { return true }
            if key == "car" || key.hasPrefix("car ") || key.contains(" car") { return true }
        }
        return false
    }

    /// "draw on my screen how a car can fly" is the same local overlay as "explain how a car can fly".
    /// A settings question ("draw on screen is on") is not a drawing and stays nil.
    static func screenDrawRequest(_ request: String) -> String? {
        screenDrawRequest(fromNormalized: normalized(request))
    }

    private static func screenDrawRequest(fromNormalized normalizedRequest: String) -> String? {
        let key = screenDrawKey(fromNormalized: normalizedRequest)
        guard key.hasPrefix("draw") || key.hasPrefix("annotate") || key.hasPrefix("please ") else {
            return nil
        }
        for wrapper in screenDrawWrappers {
            guard key.hasPrefix(wrapper) else { continue }
            if key.count == wrapper.count { return "explain" }
            let boundary = key.index(key.startIndex, offsetBy: wrapper.count)
            guard key[boundary] == " " else { continue }
            let rest = key[key.index(after: boundary)...]
            if isStatusRest(rest) { return nil }
            if rest.hasPrefix("how ") || rest.hasPrefix("why ") || rest.hasPrefix("what ") {
                return "explain \(rest)"
            }
            return "explain how \(rest)"
        }
        return nil
    }

    /// Drops a wake word so "hey zeus, draw on my screen…" matches the same leads.
    private static func screenDrawKey(fromNormalized key: String) -> String {
        var slice = key[...]
        while let space = slice.firstIndex(of: " ") {
            let first = slice[..<space]
            guard screenDrawLeadWords.contains(first) else { break }
            slice = slice[slice.index(after: space)...]
        }
        return String(slice)
    }

    private static func isStatusRest(_ rest: Substring) -> Bool {
        rest == "on" || rest == "off" || rest == "settings" || rest == "enabled" || rest.hasPrefix("is ")
    }

    /// The same marks in the pixel size of one real display. The presenter matches `displayFrame`
    /// to that display; these pixels are the shot size for that frame.
    public func scaled(toWidth width: Int, toHeight height: Int) -> TalkDraw {
        Self.scaled(draw, toWidth: width, toHeight: height)
    }

    public static func scaled(_ draw: TalkDraw, toWidth width: Int, toHeight height: Int) -> TalkDraw {
        let sx = Double(max(width, 1)) / canvasWidth
        let sy = Double(max(height, 1)) / canvasHeight
        let sr = min(sx, sy)
        func point(_ value: TalkDraw.Point) -> TalkDraw.Point {
            .init(x: value.x * sx, y: value.y * sy)
        }
        let marks: [TalkDraw.Mark] = draw.marks.map { mark in
            switch mark.shape {
            case .ring(let center, let radius):
                return .init(shape: .ring(center: point(center), radius: max(TalkDraw.minRingRadius, radius * sr)), at: mark.at)
            case .arrow(let from, let to):
                return .init(shape: .arrow(from: point(from), to: point(to)), at: mark.at)
            case .ink(let points):
                return .init(shape: .ink(points.map(point)), at: mark.at)
            case .card(let origin, let text):
                return .init(shape: .card(origin: point(origin), text: text), at: mark.at)
            }
        }
        return TalkDrawParser.parse(TalkDraw(screen: draw.screen, marks: marks).json) ?? TalkDraw(screen: draw.screen, marks: marks)
    }

    /// Pixel size of a display frame at `scale` backing, the same numbers the talk presenter uses.
    /// A non-finite edge is one pixel, except positive infinity, which is the largest 32-bit pixel count.
    public static func pixelSize(width: Double, height: Double, scale: Double) -> (width: Int, height: Int) {
        let factor = scale.isFinite ? max(scale, 1) : 1
        func axis(_ value: Double) -> Int {
            guard value.isFinite else { return value > 0 ? Int(Int32.max) : 1 }
            let scaled = (value * factor).rounded()
            guard scaled.isFinite else { return scaled > 0 ? Int(Int32.max) : 1 }
            if scaled >= Double(Int32.max) { return Int(Int32.max) }
            return max(1, Int(scaled))
        }
        return (axis(width), axis(height))
    }

    /// A plain relation such as "E = mc^2" is drawn as that line. The usual explain
    /// fold turns "=" and "^" into spaces, so this check reads the request first.
    /// TeX introducers stay on the ordinary plan. The box still grows beside the line.
    private static func equationShowcase(for request: String) -> ExplainShowcase? {
        guard let line = equationLine(in: request) else { return nil }
        let shown = String(line.prefix(TalkDraw.maxTextCharacters))
        let sentences = [
            "The relation is \(shown).",
            "Each character stays on one line. The drawing does not prove it.",
        ]
        let marks = [
            TalkDraw.Mark(shape: .ink(stillBox), at: 0),
            TalkDraw.Mark(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            TalkDraw.Mark(shape: .card(origin: .init(x: 180, y: 160), text: shown), at: 0),
        ]
        guard let draw = TalkDrawParser.parse(TalkDraw(screen: 1, marks: marks).json) else { return nil }
        let indexes = Array(Set(draw.marks.map(\.at))).sorted()
        return ExplainShowcase(sentences: sentences, draw: draw, travels: false,
                               schedule: ExplainBeatSchedule(indexes: indexes), stroke: stillBox)
    }

    private static func equationLine(in request: String) -> String? {
        let folded = request.replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: "\u{2018}", with: "'")
        let lower = folded.lowercased()
        for lead in leads where lower.hasPrefix(lead) {
            let rest = folded.dropFirst(lead.count).trimmingCharacters(in: .whitespacesAndNewlines)
            guard rest.contains("="), rest.count <= 240 else { continue }
            guard case .block = ExplanationEquationGeometry.layout(rest) else { continue }
            return String(rest)
        }
        return nil
    }

    private static let leads = [
        "can you explain how ",
        "could you explain how ",
        "please explain how ",
        "explain to me how ",
        "explain how ",
        "explain why ",
        "explain what ",
        "show me how ",
        "walk me through ",
        "can you explain ",
        "please explain ",
        "explain ",
    ]

    private static let motionWords: Set<String> = [
        "fly", "flying", "flight", "move", "moving", "motion", "path", "travel", "traveling",
        "rise", "rising", "lift", "drive", "roll", "spin", "jump", "fall", "swim", "run",
    ]

    private static func subject(in request: String) -> String? {
        let key = normalized(request)
        for lead in leads where key.hasPrefix(lead) {
            let subject = String(key.dropFirst(lead.count))
            let words = subject.split(separator: " ")
            guard words.count >= 2, subject.count <= 240 else { return nil }
            return subject
        }
        return nil
    }

    private static func asksMotion(_ subject: String) -> Bool {
        !Set(subject.split(separator: " ").map(String.init)).isDisjoint(with: motionWords)
    }

    /// "the tesla car can fly" -> start "tesla car", asked "fly".
    private static func parts(of subject: String) -> (start: String, asked: String) {
        for separator in [" can ", " could ", " to ", " will "] {
            guard let range = subject.range(of: separator) else { continue }
            let start = bare(String(subject[..<range.lowerBound]))
            let asked = bare(String(subject[range.upperBound...]))
            if !start.isEmpty, !asked.isEmpty { return (start, asked) }
        }
        let words = subject.split(separator: " ").map(String.init)
        if words.count >= 2, let last = words.last, ["works", "work", "happens", "happen"].contains(last) {
            let start = bare(words.dropLast().joined(separator: " "))
            if !start.isEmpty { return (start, last) }
        }
        let start = bare(subject)
        let named = start.isEmpty ? subject : start
        return (named, named)
    }

    private static func bare(_ text: String) -> String {
        var words = text.split(separator: " ").map(String.init)
        while let first = words.first, ["the", "a", "an", "this"].contains(first) { words.removeFirst() }
        return words.joined(separator: " ")
    }

    private static func clip(_ text: String) -> String {
        String(text.prefix(TalkDraw.maxTextCharacters))
    }

    private static func askedCard(_ asked: String) -> String {
        if asked == "question" { return "question" }
        let marked = asked.hasSuffix("?") ? asked : asked + "?"
        return String(marked.prefix(TalkDraw.maxTextCharacters))
    }

    /// One caption line, matching the bolt's 40-character limit.
    private static func shortLine(_ raw: String) -> String {
        var current = ""
        for word in raw.split(whereSeparator: \.isWhitespace) {
            let piece = String(word)
            let next = current.isEmpty ? piece : current + " " + piece
            if next.count > 40 { break }
            current = next
        }
        let line = current.trimmingCharacters(in: .whitespacesAndNewlines)
        return line.isEmpty ? "Here" : line
    }

    /// The mechanism is an upward force the sketch does not contain. No registry source is invented.
    /// The last sentence still refuses to treat the drawing as proof.
    /// Each sentence is one beat: the subject, then the arrow, then the asked end.
    private static func motionSentences(start: String, asked: String, grounded: Bool) -> [String] {
        let seen = grounded ? "A \(start) is on the screen. " : ""
        return [
            "\(seen)\(start) stays on the ground because its weight pulls down. To leave the ground, \(start) would need an upward force greater than its weight. A wing or a rotor would push air downward, and the air would push back up. This sketch does not draw that wing or rotor.",
            "The arrow marks that upward force, from the subject toward the sky. No source is on file for that force. The ink is only the question the pen traces.",
            "The asked end is \(asked). The cards name the force and the question. The drawing does not prove that the end happens.",
        ]
    }

    private static func stillSentences(start: String, asked: String) -> [String] {
        let change = asked == start
            ? "The arrow marks the change you asked to see."
            : "Next is how \(start) \(asked)."
        return [
            "You asked about \(start).",
            change,
            "The drawing does not prove that the end happens.",
        ]
    }

    /// Closed box. The live still path shows a prefix during the first sentence, one side at a time.
    private static let stillBox: [TalkDraw.Point] = [
        .init(x: 180, y: 220), .init(x: 460, y: 220),
        .init(x: 460, y: 420), .init(x: 180, y: 420),
        .init(x: 180, y: 220),
    ]

    /// One open stroke. The live pen shows a prefix, one new point at a time. Not a closed box.
    private static let motionStroke: [TalkDraw.Point] = [
        .init(x: 200, y: 500), .init(x: 480, y: 500), .init(x: 640, y: 440),
        .init(x: 760, y: 360), .init(x: 900, y: 280), .init(x: 1040, y: 200),
    ]

    private static func motionMarks(asked: String, stroke: [TalkDraw.Point]) -> [TalkDraw.Mark] {
        motionOverlay(shown: stroke, full: stroke, askedText: askedCard(asked), beat: 2)
    }

    /// Ring on the pen and on the start, an upward arrow, the ink, and the callout cards.
    /// The arrow waits for the climb beat. The asked-end card waits for the last beat.
    /// Six marks is the talk-draw limit, so the last card is never dropped on a parse.
    private static func motionOverlay(shown: [TalkDraw.Point], full: [TalkDraw.Point], askedText: String, beat: Int) -> [TalkDraw.Mark] {
        let tip = shown.last ?? .init(x: 200, y: 500)
        let start = full.first ?? tip
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ink(shown), at: 0),
            .init(shape: .ring(center: tip, radius: 18), at: 0),
        ]
        if start != tip {
            marks.append(.init(shape: .ring(center: start, radius: 36), at: 0))
        }
        marks.append(.init(shape: .card(origin: .init(x: 200, y: 140), text: "upward force"), at: 0))
        if beat >= 1, let arrow = liftArrow(from: start) {
            marks.append(.init(shape: .arrow(from: arrow.from, to: arrow.to), at: 1))
        }
        if beat >= 2 {
            marks.append(.init(shape: .card(origin: .init(x: 200, y: 80), text: askedText), at: 2))
        }
        return marks
    }

    /// Upward on a top-left canvas is a smaller y. The arrow leaves the subject and points at the sky.
    private static func liftArrow(from start: TalkDraw.Point) -> (from: TalkDraw.Point, to: TalkDraw.Point)? {
        let to = TalkDraw.Point(x: start.x, y: max(80, start.y - 220))
        guard to != start else { return nil }
        return (start, to)
    }

    private static func stillMarks(start: String, asked: String) -> [TalkDraw.Mark] {
        return [
            .init(shape: .ink(stillBox), at: 0),
            .init(shape: .ring(center: .init(x: 320, y: 320), radius: 36), at: 0),
            .init(shape: .card(origin: .init(x: 180, y: 160), text: start), at: 0),
            .init(shape: .arrow(from: .init(x: 480, y: 320), to: .init(x: 900, y: 320)), at: 1),
            .init(shape: .card(origin: .init(x: 920, y: 280), text: askedCard(asked)), at: 2),
        ]
    }

    private static func normalized(_ request: String) -> String {
        if let ascii = normalizedASCII(request) { return ascii }
        let folded = request.replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: "\u{2018}", with: "'")
            .lowercased()
        let spaced = folded.unicodeScalars.map { scalar -> Character in
            CharacterSet.alphanumerics.contains(scalar) ? Character(scalar) : " "
        }
        return String(spaced).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Exact ASCII equivalent of `normalized`: keeps 0-9 and a-z (folding A-Z), collapses any
    /// other ASCII byte into a single space, trims ends, and returns nil on any non-ASCII byte.
    private static func normalizedASCII(_ request: String) -> String? {
        let utf8 = request.utf8
        if utf8.isEmpty { return "" }
        if let fast = utf8.withContiguousStorageIfAvailable({ src -> String? in
            guard let base = src.baseAddress else { return "" }
            for index in 0..<src.count where base[index] >= 128 {
                return nil
            }
            let result = String(unsafeUninitializedCapacity: src.count) { dst in
                guard let out = dst.baseAddress else { return 0 }
                var written = 0
                var pendingSpace = false
                var started = false
                for index in 0..<src.count {
                    let byte = base[index]
                    let isUpper = byte >= 65 && byte <= 90
                    let isLower = byte >= 97 && byte <= 122
                    let isDigit = byte >= 48 && byte <= 57
                    if isUpper || isLower || isDigit {
                        if pendingSpace {
                            out[written] = 32
                            written += 1
                            pendingSpace = false
                        }
                        started = true
                        out[written] = isUpper ? byte &+ 32 : byte
                        written += 1
                    } else if started {
                        pendingSpace = true
                    }
                }
                return written
            }
            return result
        }) {
            return fast
        }
        return nil
    }
}

/// The voice lines and the overlay frames of one explain turn.
/// The opening frame is what is already scheduled when the first line is queued.
public struct ExplainSpeakDraw: Equatable, Sendable {
    public var lines: [String]
    /// True when this turn queues `lines` on the voice path while `opening` is already scheduled.
    public var speaksWhileDrawing: Bool
    public var opening: TalkDraw
    public var finished: TalkDraw

    public init(lines: [String], speaksWhileDrawing: Bool, opening: TalkDraw, finished: TalkDraw) {
        self.lines = lines
        self.speaksWhileDrawing = speaksWhileDrawing
        self.opening = opening
        self.finished = finished
    }
}

/// One moment of the pen: the ink drawn so far and where the bolt sits.
public struct ExplainPenFrame: Equatable, Sendable {
    public var draw: TalkDraw
    public var bolt: TalkDraw.Point
    public var pointCount: Int
    public var beat: Int
    public var finished: Bool

    public init(draw: TalkDraw, bolt: TalkDraw.Point, pointCount: Int, beat: Int, finished: Bool) {
        self.draw = draw
        self.bolt = bolt
        self.pointCount = pointCount
        self.beat = beat
        self.finished = finished
    }
}

/// When each explain beat becomes visible. Time zero shows only the first beat.
public struct ExplainBeatSchedule: Equatable, Sendable {
    public static let gap: TimeInterval = 0.7

    public var indexes: [Int]

    public init(indexes: [Int]) {
        let unique = Array(Set(indexes)).sorted()
        self.indexes = unique.isEmpty ? [0] : unique
    }

    /// Beats whose start time is at or before `elapsed`. Later beats stay hidden.
    /// A negative or non-finite time stays on the first beat.
    public func revealed(at elapsed: TimeInterval) -> [Int] {
        guard elapsed.isFinite, elapsed > 0 else {
            return Array(indexes.prefix(1))
        }
        let raw = elapsed / Self.gap
        if !raw.isFinite || raw >= Double(indexes.count) {
            return indexes
        }
        let steps = Int(raw.rounded(.down))
        let count = min(indexes.count, steps + 1)
        return Array(indexes.prefix(max(count, 1)))
    }
}
