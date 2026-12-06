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
}

/// Any explain request becomes a scene protocol turn. A model draft is accepted only when it validates.
/// Cue `atMs` values here are placeholders. `VoiceVisualExplainScheduler` replaces them from the playback clock.
public enum VoiceVisualExplainRouter {
    /// The words the explain plan can ground, after the same normalization `handles` uses.
    static func screenSubject(in utterance: String) -> String? {
        subject(in: normalize(utterance))
    }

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
                              payload: .cue(VoiceVisualCue(cueId: item.1.id, phraseId: item.0, atMs: 0, durationMs: 400, ops: [.upsert(item.1), .reveal(objectId: item.1.id, durationMs: 300)])))
        }
        return finish(phrases: phrases, events: events, usedModelDraft: false, shown: shown)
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
                spoken.append(VoiceVisualSpokenPhrase(id: uniquePhraseId(phraseId, taken: spoken.map(\.id), fallback: "model-\(spoken.count)"), text: line))
            }
        }
        guard events.contains(where: { $0.cue != nil }) else { return nil }
        if spoken.isEmpty, let local = localPlan(utterance, grounding: grounding) {
            spoken = local.phrases
        }
        guard !spoken.isEmpty else { return nil }
        let shown = String((subject(in: normalize(utterance)) ?? "the question").prefix(TalkDraw.maxTextCharacters))
        return finish(phrases: spoken, events: events, usedModelDraft: true, shown: shown)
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

    private static func finish(phrases: [VoiceVisualSpokenPhrase], events: [VoiceVisualEvent], usedModelDraft: Bool, shown: String) -> VoiceVisualExplainTurn {
        let detailed = usedModelDraft ? fillMissingMarks(events, phrases: phrases, shown: shown) : events
        let overlay = talkDraw(events: detailed, phrases: phrases)
        let kinds = objectKinds(in: detailed)
        let draws = kinds.contains(.ring) || kinds.contains(.point) || kinds.contains(.arrow) || kinds.contains(.path) || kinds.contains(.card) || kinds.contains(.label)
            || kinds.contains(.freehand) || kinds.contains(.sticky) || kinds.contains(.shape)
        let hasSubject = kinds.contains(.ring) || kinds.contains(.point) || kinds.contains(.frame) || kinds.contains(.highlight) || kinds.contains(.shape)
        let hasArrow = kinds.contains(.arrow) || kinds.contains(.connector)
        let hasInk = kinds.contains(.path) || kinds.contains(.underline) || kinds.contains(.freehand)
        let hasNote = kinds.contains(.card) || kinds.contains(.sticky)
        let detailedDraw = draws && hasArrow && hasInk && hasNote && hasSubject
        return VoiceVisualExplainTurn(phrases: phrases, events: detailed, speaksWhileDrawing: detailedDraw && !phrases.isEmpty, usedModelDraft: usedModelDraft, overlay: overlay)
    }

    /// A draft that is only a ring, or only speech, still leaves the turn with an arrow, ink, and a card.
    private static func fillMissingMarks(_ events: [VoiceVisualEvent], phrases: [VoiceVisualSpokenPhrase], shown: String) -> [VoiceVisualEvent] {
        guard let base = events.last, !phrases.isEmpty else { return events }
        let present = objectKinds(in: events)
        var taken = Set(events.flatMap { event in
            event.cue?.ops.compactMap { op -> String? in
                if case .upsert(let object) = op { return object.id }
                return nil
            } ?? []
        })
        func phraseId(at index: Int) -> String {
            phrases[min(max(index, 0), phrases.count - 1)].id
        }
        var extra: [(String, VoiceVisualObject)] = []
        let text = String(shown.prefix(TalkDraw.maxTextCharacters))
        if !present.contains(.ring) && !present.contains(.point) && !present.contains(.frame) && !present.contains(.highlight) && !present.contains(.shape),
           taken.insert("subject-ring").inserted {
            extra.append((phraseId(at: 0), VoiceVisualObject(id: "subject-ring", revision: 1, owner: .assistant, scope: .turn, kind: .ring, anchor: VoiceVisualAnchor(kind: .normalized, u: 0.34, v: 0.46), accessibleDescription: "Ring on the subject")))
        }
        if !present.contains(.path) && !present.contains(.underline) && !present.contains(.freehand), taken.insert("relation-ink").inserted {
            extra.append((phraseId(at: 1), VoiceVisualObject(id: "relation-ink", revision: 1, owner: .assistant, scope: .turn, kind: .path, points: [VoiceVisualPoint(u: 0.28, v: 0.62), VoiceVisualPoint(u: 0.62, v: 0.48)], accessibleDescription: "Outline")))
        }
        if !present.contains(.arrow) && !present.contains(.connector), taken.insert("relation-arrow").inserted {
            extra.append((phraseId(at: 1), VoiceVisualObject(id: "relation-arrow", revision: 1, owner: .assistant, scope: .turn, kind: .arrow, points: [VoiceVisualPoint(u: 0.28, v: 0.62), VoiceVisualPoint(u: 0.62, v: 0.48)], accessibleDescription: "Arrow")))
        }
        if !present.contains(.card) && !present.contains(.sticky), taken.insert("question-card").inserted {
            extra.append((phraseId(at: phrases.count - 1), VoiceVisualObject(id: "question-card", revision: 1, owner: .assistant, scope: .turn, kind: .card, text: text, accessibleDescription: "Question")))
        }
        guard !extra.isEmpty else { return events }
        let added = extra.enumerated().map { offset, item in
            VoiceVisualEvent(sessionId: base.sessionId, turnId: base.turnId, generationId: base.generationId,
                              sequence: events.count + offset, type: .visualCue,
                              payload: .cue(VoiceVisualCue(cueId: item.1.id, phraseId: item.0, atMs: 0, durationMs: 400,
                                                           ops: [.upsert(item.1), .reveal(objectId: item.1.id, durationMs: 300)])))
        }
        return events + added
    }

    private static func objectKinds(in events: [VoiceVisualEvent]) -> Set<VoiceVisualKind> {
        Set(events.compactMap { event -> [VoiceVisualKind]? in
            guard let cue = event.cue else { return nil }
            return cue.ops.compactMap { if case .upsert(let object) = $0 { return object.kind }; return nil }
        }.flatMap { $0 })
    }

    private static func uniquePhraseId(_ preferred: String?, taken: [String], fallback: String) -> String {
        let candidate = preferred.flatMap { $0.isEmpty ? nil : $0 } ?? fallback
        if !taken.contains(candidate) { return candidate }
        var suffix = 2
        while taken.contains("\(candidate)-\(suffix)") { suffix += 1 }
        return "\(candidate)-\(suffix)"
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
        case .freehand:
            guard let points = object.points, points.count >= 2 else { return nil }
            return TalkDraw.Mark(shape: .ink(points.map { point($0.u, $0.v) }), at: beat)
        case .sticky:
            let note = String((object.text ?? object.accessibleDescription).prefix(TalkDraw.maxTextCharacters))
            guard !note.isEmpty else { return nil }
            let origin: TalkDraw.Point
            if let anchor = object.anchor, anchor.kind == .normalized, let u = anchor.u, let v = anchor.v {
                origin = point(u, v)
            } else {
                origin = point(0.18, 0.22)
            }
            return TalkDraw.Mark(shape: .card(origin: origin, text: note), at: beat)
        case .shape:
            switch object.shape {
            case .line, .triangle:
                guard let points = object.points, points.count >= 2 else { return nil }
                return TalkDraw.Mark(shape: .ink(points.map { point($0.u, $0.v) }), at: beat)
            case .rectangle, .ellipse, .none:
                let center: TalkDraw.Point
                if let anchor = object.anchor, anchor.kind == .normalized, let u = anchor.u, let v = anchor.v {
                    center = point(u, v)
                } else {
                    center = point(0.5, 0.5)
                }
                return TalkDraw.Mark(shape: .ring(center: center, radius: 24), at: beat)
            }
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

/// One general explain, with cue times taken from measured phrase samples.
///
/// `sampleCounts` are playback lengths. They are not guessed from the words.
/// Overlay marks use the same phrase index as those cues, so a playhead reveals
/// the line and its marks together. Pause holds the playhead. Cancel drops cues
/// whose phrase has not started and leaves marks already reached.
public struct VoiceVisualExplainSchedule: Equatable, Sendable {
    public var phrases: [VoiceVisualSpokenPhrase]
    public var spans: [VoiceVisualPhraseSpan]
    public var events: [VoiceVisualEvent]
    public var overlay: TalkDraw
    public var clock: VoiceVisualFakeClock

    public func cues(for phraseId: String) -> [VoiceVisualCue] {
        events.compactMap(\.cue).filter { $0.phraseId == phraseId }
    }

    public func marks(for phraseId: String) -> [TalkDraw.Mark] {
        guard let index = phrases.firstIndex(where: { $0.id == phraseId }) else { return [] }
        return overlay.marks.filter { $0.at == index }
    }

    /// After cancel, a phrase that already started keeps the frozen playhead timing.
    /// A phrase that has not started is dropped, matching `visibleMarks()`.
    public func timing(for phraseId: String) -> VoiceVisualCueTiming? {
        guard let cue = cues(for: phraseId).first,
              let span = spans.first(where: { $0.id == phraseId }) else { return nil }
        if clock.cancelled {
            guard span.startSample <= clock.playhead else { return .dropped }
            let past = clock.playheadMs - cue.atMs
            if past < 0 { return .waiting }
            if past <= cue.durationMs { return .due(onsetErrorMs: past) }
            return .late(latenessMs: past - cue.durationMs)
        }
        return clock.timing(atMs: cue.atMs, durationMs: cue.durationMs)
    }

    /// Marks whose phrase has reached its first sample. Later phrases stay hidden.
    public func visibleMarks() -> [TalkDraw.Mark] {
        let admitted = Set(spans.filter { $0.startSample <= clock.playhead }.map(\.id))
        return overlay.marks.filter { mark in
            guard phrases.indices.contains(mark.at) else { return false }
            return admitted.contains(phrases[mark.at].id)
        }
    }
}

public enum VoiceVisualExplainScheduler {
    /// Stamps every cue at the playback-clock millisecond of its phrase.
    /// A count of zero, a missing phrase, or a count that does not match the spoken lines is refused.
    public static func schedule(
        _ turn: VoiceVisualExplainTurn,
        sampleCounts: [Int],
        sampleRate: Int = VoiceVisualFakeClock.defaultSampleRate,
        generationId: String
    ) throws -> VoiceVisualExplainSchedule {
        guard sampleCounts.count == turn.phrases.count, !turn.phrases.isEmpty else {
            throw VoiceVisualFailure.missingField("sampleCount")
        }
        let clock = try VoiceVisualFakeClock(sampleRate: sampleRate, generationId: generationId)
        let spans = try VoiceVisualFakeClock.spans(zip(turn.phrases, sampleCounts).map { ($0.0.id, $0.1) })
        let startMs = Dictionary(uniqueKeysWithValues: spans.map { ($0.id, clock.milliseconds(for: $0.startSample)) })
        var events: [VoiceVisualEvent] = []
        events.reserveCapacity(turn.events.count)
        for event in turn.events {
            guard let cue = event.cue else {
                events.append(event)
                continue
            }
            guard let phraseId = cue.phraseId, let atMs = startMs[phraseId] else {
                throw VoiceVisualFailure.missingField("phraseId")
            }
            var stamped = cue
            stamped.atMs = atMs
            var copy = event
            copy.payload = .cue(stamped)
            events.append(copy)
        }
        return VoiceVisualExplainSchedule(phrases: turn.phrases, spans: spans, events: events, overlay: turn.overlay, clock: clock)
    }
}

/// Which overlay beats a general explain may show.
///
/// Spoken turns reveal the opening beat as soon as the lines are queued, then each later
/// beat only after that phrase's audio start. `ExplainBeatSchedule.gap` does not admit a
/// beat while speech is on. A silent sketch still advances on `silentGap`, which matches
/// that schedule, because no engine will report a start. Sample counts stay on
/// `VoiceVisualExplainScheduler`. This type does not invent them from the words.
public enum VoiceVisualExplainPlayback {
    public static let silentGap: TimeInterval = 0.7

    public static func visibleBeats(
        markIndexes: [Int],
        phraseCount: Int,
        audioStarts: [TimeInterval?],
        elapsed: TimeInterval,
        speak: Bool
    ) -> [Int] {
        let beats = Array(Set(markIndexes.filter { $0 >= 0 })).sorted()
        let indexes = beats.isEmpty ? [0] : beats
        if !speak {
            guard elapsed.isFinite, elapsed > 0 else { return Array(indexes.prefix(1)) }
            let raw = elapsed / silentGap
            if !raw.isFinite || raw >= Double(indexes.count) { return indexes }
            let steps = Int(raw.rounded(.down))
            return Array(indexes.prefix(max(min(indexes.count, steps + 1), 1)))
        }
        let now = (elapsed.isFinite && elapsed > 0) ? elapsed : 0
        let opening = indexes[0]
        return indexes.filter { beat in
            if beat == opening { return true }
            guard phraseCount > 0, beat < phraseCount, beat < audioStarts.count else { return false }
            guard let start = audioStarts[beat], start.isFinite, start >= 0 else { return false }
            return start <= now
        }
    }

    public static func visibleMarks(_ overlay: TalkDraw, beats: [Int]) -> [TalkDraw.Mark] {
        let allowed = Set(beats)
        return overlay.marks.filter { allowed.contains($0.at) }
    }
}
