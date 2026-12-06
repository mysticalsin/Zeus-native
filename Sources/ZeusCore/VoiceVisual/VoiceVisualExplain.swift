import Foundation

/// One spoken line of a general explanation. The Roadster list is not this type.
public struct VoiceVisualSpokenPhrase: Equatable, Sendable {
    public var id: String
    public var text: String
    public init(id: String, text: String) {
        self.id = id
        self.text = text
    }
}

/// Trusted screen facts supplied by Zeus. A model does not get to invent these.
public struct VoiceVisualScreenHint: Equatable, Sendable {
    public var targetId: String?
    public var captureRevision: Int?
    public var words: [String]
    public init(targetId: String? = nil, captureRevision: Int? = nil, words: [String] = []) {
        self.targetId = targetId
        self.captureRevision = captureRevision
        self.words = words
    }
}

/// Scene plus the lines to speak in the same turn. Fixtures A and B are not required to build this.
public struct VoiceVisualExplainTurn: Equatable, Sendable {
    public var phrases: [VoiceVisualSpokenPhrase]
    public var events: [VoiceVisualEvent]
    public var speaksWhileDrawing: Bool
    public var usedModelDraft: Bool
    /// Marks the existing talk overlay can show. The scene events remain the source of truth.
    public var overlay: TalkDraw
    public init(phrases: [VoiceVisualSpokenPhrase], events: [VoiceVisualEvent], speaksWhileDrawing: Bool, usedModelDraft: Bool, overlay: TalkDraw) {
        self.phrases = phrases
        self.events = events
        self.speaksWhileDrawing = speaksWhileDrawing
        self.usedModelDraft = usedModelDraft
        self.overlay = overlay
    }

    /// Marks and pen ink admitted at `elapsed`. Cue milliseconds come from the fake playback clock.
    /// Once a sentence's audio has started, later marks stay on that sentence instead of a wall gap.
    /// `holdForSpeech` keeps the pen on the first sentence until some sentence audio actually starts.
    public func playbackFrame(at elapsed: TimeInterval, audioStarts: [TimeInterval?] = [], holdForSpeech: Bool = false) -> VoiceVisualExplainFrame {
        VoiceVisualExplainClock.frame(phrases: phrases, overlay: overlay, at: elapsed, audioStarts: audioStarts, holdForSpeech: holdForSpeech)
    }
}

/// Any explain request becomes a scene protocol turn. Cues are placed on the fake playback
/// clock, and the pen grows while those lines are spoken. A model draft is accepted only when it validates.
public enum VoiceVisualExplainRouter {
    public static func handles(_ utterance: String) -> Bool {
        let key = normalize(utterance)
        if key.hasPrefix("point ") || key.hasPrefix("highlight ") || key.hasPrefix("where is ") { return false }
        if key.hasPrefix("how can i ") || key.hasPrefix("how do i ") || key.hasPrefix("how could i ") { return false }
        if key == "what time is it" || key.hasPrefix("what time ") { return false }
        // A bare "why …" question is a brain ask. AheadBrain revises it while the person is still talking.
        // "explain why …" stays here because it matches the explain lead, not this prefix.
        if key == "why" || key.hasPrefix("why ") { return false }
        guard let rest = subject(in: key), !rest.isEmpty else { return false }
        return rest.split(separator: " ").count >= 1 && key.split(separator: " ").count >= 2
    }

    /// `modelJSON` is a JSON array of scene events. Invalid drafts fall back to the local outline.
    /// Target ids and capture revisions on the draft are replaced with `grounding` when Zeus has them.
    public static func plan(utterance: String, grounding: VoiceVisualScreenHint = VoiceVisualScreenHint(), modelJSON: String? = nil) -> VoiceVisualExplainTurn? {
        guard handles(utterance) else { return nil }
        let local = localPlan(utterance, grounding: grounding)
        guard let modelJSON, let drafted = modelPlan(modelJSON, utterance: utterance, grounding: grounding) else {
            return local
        }
        return drafted
    }

    private static func localPlan(_ utterance: String, grounding: VoiceVisualScreenHint) -> VoiceVisualExplainTurn? {
        let key = normalize(utterance)
        guard let topic = subject(in: key) else { return nil }
        let shown = String(topic.prefix(TalkDraw.maxTextCharacters))
        let seen = mentionsOnScreen(topic, words: grounding.words)
        let phrases = [
            VoiceVisualSpokenPhrase(id: "subject", text: seen ? "You asked about \(shown). A matching word is on the screen." : "You asked about \(shown)."),
            VoiceVisualSpokenPhrase(id: "relation", text: "The arrow marks \(shown). The line is only an outline."),
            VoiceVisualSpokenPhrase(id: "question", text: "The card holds the question. This drawing does not prove an outcome that was not supplied."),
        ]
        let ringAnchor: VoiceVisualAnchor
        if let targetId = grounding.targetId, let revision = grounding.captureRevision, !targetId.isEmpty, revision >= 0 {
            ringAnchor = VoiceVisualAnchor(kind: .target, targetId: targetId, captureRevision: revision)
        } else {
            ringAnchor = VoiceVisualAnchor(kind: .normalized, u: 0.34, v: 0.46)
        }
        let objects: [(String, VoiceVisualObject)] = [
            ("subject", VoiceVisualObject(id: "subject-ring", revision: 1, owner: .assistant, scope: .turn, kind: .ring, anchor: ringAnchor, accessibleDescription: "Ring on the subject")),
            ("subject", VoiceVisualObject(id: "subject-label", revision: 1, owner: .assistant, scope: .turn, kind: .label, anchor: VoiceVisualAnchor(kind: .normalized, u: 0.34, v: 0.34), text: shown, accessibleDescription: shown)),
            ("relation", VoiceVisualObject(id: "relation-ink", revision: 1, owner: .assistant, scope: .turn, kind: .path, points: [VoiceVisualPoint(u: 0.28, v: 0.62), VoiceVisualPoint(u: 0.62, v: 0.48)], accessibleDescription: "Outline")),
            ("relation", VoiceVisualObject(id: "relation-arrow", revision: 1, owner: .assistant, scope: .turn, kind: .arrow, points: [VoiceVisualPoint(u: 0.28, v: 0.62), VoiceVisualPoint(u: 0.62, v: 0.48)], accessibleDescription: "Arrow")),
            ("question", VoiceVisualObject(id: "question-card", revision: 1, owner: .assistant, scope: .turn, kind: .card, text: shown, accessibleDescription: "Question")),
        ]
        let events = objects.enumerated().map { index, item in
            VoiceVisualEvent(sessionId: "explain", turnId: "turn", generationId: "local", sequence: index, type: .visualCue,
                              payload: .cue(VoiceVisualCue(cueId: item.0, phraseId: item.0, atMs: 0, durationMs: 400, ops: [.upsert(item.1), .reveal(objectId: item.1.id, durationMs: 300)])))
        }
        return finish(phrases: phrases, events: events, usedModelDraft: false)
    }

    private static func modelPlan(_ json: String, utterance: String, grounding: VoiceVisualScreenHint) -> VoiceVisualExplainTurn? {
        guard let data = json.data(using: .utf8),
              let rows = try? JSONSerialization.jsonObject(with: data) as? [Any], !rows.isEmpty else { return nil }
        var events: [VoiceVisualEvent] = []
        var spoken: [VoiceVisualSpokenPhrase] = []
        for row in rows {
            guard JSONSerialization.isValidJSONObject(row),
                  let encoded = try? JSONSerialization.data(withJSONObject: row),
                  let text = String(data: encoded, encoding: .utf8),
                  let event = try? VoiceVisualDecoder.event(from: text) else { return nil }
            let grounded = rebind(event, grounding: grounding)
            events.append(grounded)
            if case .text(let line, let phraseId) = grounded.payload {
                let fallback = "model-\(spoken.count)"
                let id = phraseId.flatMap { candidate in
                    candidate.isEmpty || spoken.contains { $0.id == candidate } ? nil : candidate
                } ?? fallback
                spoken.append(VoiceVisualSpokenPhrase(id: id, text: line))
            }
        }
        guard events.contains(where: { $0.cue != nil }) else { return nil }
        if spoken.isEmpty, let local = localPlan(utterance, grounding: grounding) {
            spoken = local.phrases
        }
        guard !spoken.isEmpty else { return nil }
        return finish(phrases: spoken, events: events, usedModelDraft: true)
    }

    private static func rebind(_ event: VoiceVisualEvent, grounding: VoiceVisualScreenHint) -> VoiceVisualEvent {
        guard case .cue(var cue) = event.payload else { return event }
        cue.ops = cue.ops.map { op in
            guard case .upsert(var object) = op, var anchor = object.anchor, anchor.kind == .target else { return op }
            if let targetId = grounding.targetId, let revision = grounding.captureRevision, !targetId.isEmpty, revision >= 0 {
                anchor.targetId = targetId
                anchor.captureRevision = revision
            } else {
                anchor = VoiceVisualAnchor(kind: .normalized, u: 0.4, v: 0.4)
            }
            object.anchor = anchor
            return .upsert(object)
        }
        var copy = event
        copy.payload = .cue(cue)
        return copy
    }

    private static func finish(phrases: [VoiceVisualSpokenPhrase], events: [VoiceVisualEvent], usedModelDraft: Bool) -> VoiceVisualExplainTurn {
        let scheduled = onClock(events, phrases: phrases)
        let overlay = talkDraw(events: scheduled, phrases: phrases)
        return VoiceVisualExplainTurn(phrases: phrases, events: scheduled, speaksWhileDrawing: !phrases.isEmpty, usedModelDraft: usedModelDraft, overlay: overlay)
    }

    /// Each cue starts when its phrase starts on the fake playback clock.
    /// A model millisecond before that phrase, or past it, is moved onto the phrase
    /// so a later mark cannot play during an earlier sentence.
    private static func onClock(_ events: [VoiceVisualEvent], phrases: [VoiceVisualSpokenPhrase]) -> [VoiceVisualEvent] {
        guard let spans = try? VoiceVisualExplainClock.spans(for: phrases), !spans.isEmpty,
              let clock = try? VoiceVisualFakeClock(sampleRate: VoiceVisualExplainClock.sampleRate, generationId: "explain") else {
            return events
        }
        let startByID = Dictionary(uniqueKeysWithValues: spans.map { ($0.id, clock.milliseconds(for: $0.startSample)) })
        var cueOrdinal = 0
        return events.map { event in
            guard var cue = event.cue else { return event }
            let onset: Int
            if let phraseId = cue.phraseId, let start = startByID[phraseId] {
                onset = start
            } else {
                let index = min(cueOrdinal, spans.count - 1)
                onset = clock.milliseconds(for: spans[index].startSample)
                cue.phraseId = spans[index].id
            }
            cueOrdinal += 1
            cue.atMs = onset
            var copy = event
            copy.payload = .cue(cue)
            return copy
        }
    }

    private static func talkDraw(events: [VoiceVisualEvent], phrases: [VoiceVisualSpokenPhrase]) -> TalkDraw {
        var marks: [TalkDraw.Mark] = []
        for event in events {
            guard let cue = event.cue else { continue }
            let beat = min(max(phrases.firstIndex { $0.id == cue.phraseId } ?? marks.count, 0), TalkDraw.maxSentenceIndex)
            for op in cue.ops {
                guard case .upsert(let object) = op, marks.count < TalkDraw.maxMarks else { continue }
                if let mark = mark(object, at: beat) { marks.append(mark) }
            }
        }
        if marks.isEmpty {
            marks.append(TalkDraw.Mark(shape: .card(origin: TalkDraw.Point(x: 180, y: 160), text: "Question"), at: 0))
        }
        return TalkDraw(screen: 1, marks: marks)
    }

    private static func mark(_ object: VoiceVisualObject, at beat: Int) -> TalkDraw.Mark? {
        let width = 1280.0
        let height = 720.0
        func point(_ u: Double, _ v: Double) -> TalkDraw.Point {
            TalkDraw.Point(x: min(max(u, 0), 1) * width, y: min(max(v, 0), 1) * height)
        }
        switch object.kind {
        case .ring, .point, .frame, .highlight:
            let center: TalkDraw.Point
            if let anchor = object.anchor, anchor.kind == .normalized, let u = anchor.u, let v = anchor.v {
                center = point(u, v)
            } else {
                center = point(0.34, 0.46)
            }
            return TalkDraw.Mark(shape: .ring(center: center, radius: 28), at: beat)
        case .arrow, .connector:
            guard let points = object.points, points.count == 2 else { return nil }
            return TalkDraw.Mark(shape: .arrow(from: point(points[0].u, points[0].v), to: point(points[1].u, points[1].v)), at: beat)
        case .path, .underline:
            guard let points = object.points, points.count >= 2 else { return nil }
            return TalkDraw.Mark(shape: .ink(points.map { point($0.u, $0.v) }), at: beat)
        case .label, .badge, .pill, .card:
            let text = String((object.text ?? object.accessibleDescription).prefix(TalkDraw.maxTextCharacters))
            guard !text.isEmpty else { return nil }
            return TalkDraw.Mark(shape: .card(origin: point(0.18, beat == 0 ? 0.22 : 0.12), text: text), at: beat)
        case .chart, .image, .box, .sphere, .cylinder, .cone, .plane:
            return nil
        }
    }

    private static func mentionsOnScreen(_ topic: String, words: [String]) -> Bool {
        let skip: Set<String> = ["password", "secret", "token", "pin"]
        let wanted = Set(topic.split(separator: " ").map(String.init).filter { $0.count > 2 && !skip.contains($0) })
        guard !wanted.isEmpty else { return false }
        let seen = Set(words.map { normalize($0) }.flatMap { $0.split(separator: " ").map(String.init) })
        return !wanted.isDisjoint(with: seen)
    }

    private static func subject(in key: String) -> String? {
        let leads = ["walk me through ", "show me how ", "how could ", "how would ", "how does ", "how do ", "how can ", "what is ", "what are ", "explain "]
        guard let lead = leads.first(where: { key.hasPrefix($0) }) else { return nil }
        var words = key.dropFirst(lead.count).split(separator: " ").map(String.init)
        while let first = words.first, ["the", "a", "an", "this"].contains(first) { words.removeFirst() }
        let text = words.joined(separator: " ")
        guard !text.isEmpty, text.count <= 240 else { return nil }
        return text
    }

    private static func normalize(_ text: String) -> String {
        let folded = text.replacingOccurrences(of: "\u{2019}", with: "'").replacingOccurrences(of: "\u{2018}", with: "'").lowercased()
        let spaced = folded.unicodeScalars.map { scalar -> Character in
            CharacterSet.alphanumerics.contains(scalar) ? Character(scalar) : " "
        }
        return String(spaced).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

/// One moment of a general explain: the pen grown so far, and the marks for the sentence that is playing.
public struct VoiceVisualExplainFrame: Equatable, Sendable {
    public var draw: TalkDraw
    public var bolt: TalkDraw.Point
    public var pointCount: Int
    public var sentence: Int
    public var finished: Bool

    public init(draw: TalkDraw, bolt: TalkDraw.Point, pointCount: Int, sentence: Int, finished: Bool) {
        self.draw = draw
        self.bolt = bolt
        self.pointCount = pointCount
        self.sentence = sentence
        self.finished = finished
    }
}

/// Fixture playback clock for a general explain.
///
/// Each phrase is `samplesPerPhrase` samples on `VoiceVisualFakeClock`. That span is not a
/// words-per-minute estimate and not a live provider measurement. Cue onsets are the phrase
/// starts. The pen grows inside the sentence that is playing; a later sentence's marks stay
/// off until that sentence has started.
public enum VoiceVisualExplainClock {
    public static let sampleRate = VoiceVisualFakeClock.defaultSampleRate
    /// Half a second at 16 kHz. Every general-explain phrase uses this span.
    public static let samplesPerPhrase = 8_000
    public static let phraseSeconds = Double(samplesPerPhrase) / Double(sampleRate)

    /// Open stroke the pen grows while any explain is spoken. This is not the Tesla showcase stroke.
    public static let pen: [TalkDraw.Point] = [
        .init(x: 240, y: 480),
        .init(x: 400, y: 440),
        .init(x: 560, y: 400),
        .init(x: 720, y: 340),
        .init(x: 880, y: 280),
        .init(x: 1040, y: 220),
    ]

    public static func spans(for phrases: [VoiceVisualSpokenPhrase]) throws -> [VoiceVisualPhraseSpan] {
        let rows = phrases.enumerated().map { index, phrase -> (id: String, sampleCount: Int) in
            let id = phrase.id.isEmpty ? "phrase-\(index)" : phrase.id
            return (id, samplesPerPhrase)
        }
        return try VoiceVisualFakeClock.spans(rows)
    }

    public static func frame(phrases: [VoiceVisualSpokenPhrase], overlay: TalkDraw, at elapsed: TimeInterval,
                             audioStarts: [TimeInterval?] = [], holdForSpeech: Bool = false) -> VoiceVisualExplainFrame {
        let time = elapsed.isFinite && elapsed >= 0 ? elapsed : 0
        let stroke = pen
        let steps = max(stroke.count - 1, 1)
        let sentences = max(phrases.count, 1)
        var starts = audioStarts
        if holdForSpeech && !starts.contains(where: { $0?.isFinite == true }) {
            if starts.isEmpty {
                starts = [0 as TimeInterval?]
            } else {
                starts[0] = 0
            }
        }
        let sentence = playingSentence(sentences: sentences, at: time, audioStarts: starts)
        let window = sentenceWindow(sentence, sentences: sentences, audioStarts: starts)
        var due = 0
        for step in 0..<steps {
            let stepSentence = sentenceBeat(of: step, steps: steps, sentences: sentences)
            if stepSentence < sentence {
                due = step
                continue
            }
            if stepSentence > sentence { break }
            let inBeat = (0..<steps).filter { sentenceBeat(of: $0, steps: steps, sentences: sentences) == stepSentence }
            let local = inBeat.firstIndex(of: step) ?? 0
            let atStep = window.start + window.duration * Double(local) / Double(max(inBeat.count, 1))
            if atStep <= time { due = step }
        }
        let count = min(stroke.count, due + 2)
        let shown = Array(stroke.prefix(max(count, 2)))
        var marks: [TalkDraw.Mark] = [
            .init(shape: .ink(shown), at: 0),
        ]
        for mark in overlay.marks {
            if case .ink = mark.shape { continue }
            guard mark.at <= sentence, marks.count < TalkDraw.maxMarks else { continue }
            marks.append(mark)
        }
        let bolt = shown[shown.count - 1]
        return VoiceVisualExplainFrame(draw: TalkDraw(screen: overlay.screen, marks: marks), bolt: bolt,
                                       pointCount: shown.count, sentence: sentence, finished: shown.count == stroke.count)
    }

    private static func sentenceBeat(of step: Int, steps: Int, sentences: Int) -> Int {
        min(max(sentences - 1, 0), step * sentences / max(steps, 1))
    }

    private static func playingSentence(sentences: Int, at time: TimeInterval, audioStarts: [TimeInterval?]) -> Int {
        if audioStarts.contains(where: { $0?.isFinite == true }) {
            var playing = 0
            for index in 0..<sentences {
                guard index < audioStarts.count, let start = audioStarts[index], start.isFinite, start <= time else { continue }
                playing = index
            }
            return playing
        }
        guard phraseSeconds > 0, time > 0 else { return 0 }
        let index = Int((time / phraseSeconds).rounded(.down))
        return min(sentences - 1, max(0, index))
    }

    private static func sentenceWindow(_ sentence: Int, sentences: Int, audioStarts: [TimeInterval?]) -> (start: TimeInterval, duration: TimeInterval) {
        if sentence < audioStarts.count, let start = audioStarts[sentence], start.isFinite {
            let next = ((sentence + 1)..<sentences).compactMap { index -> TimeInterval? in
                guard index < audioStarts.count, let value = audioStarts[index], value.isFinite, value > start else { return nil }
                return value
            }.first
            let duration = next.map { max($0 - start, 0.05) } ?? phraseSeconds
            return (start, duration)
        }
        return (Double(sentence) * phraseSeconds, phraseSeconds)
    }
}
