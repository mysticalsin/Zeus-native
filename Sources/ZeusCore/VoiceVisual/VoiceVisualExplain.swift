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
        guard let local = localPlan(utterance, grounding: grounding), HeyClickyExplainBar.plan(for: local) != nil else { return nil }
        guard let modelJSON, let drafted = modelPlan(modelJSON, utterance: utterance, grounding: grounding) else {
            return local
        }
        if HeyClickyExplainBar.plan(for: drafted) != nil { return drafted }
        let mixed = supplement(drafted, local: local)
        if HeyClickyExplainBar.plan(for: mixed) != nil { return mixed }
        return local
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
        let objects: [(String, Int, VoiceVisualObject)] = [
            ("subject", 0, VoiceVisualObject(id: "subject-ring", revision: 1, owner: .assistant, scope: .turn, kind: .ring, anchor: ringAnchor, accessibleDescription: "Ring on the subject")),
            ("subject", 0, VoiceVisualObject(id: "subject-label", revision: 1, owner: .assistant, scope: .turn, kind: .label, anchor: VoiceVisualAnchor(kind: .normalized, u: 0.34, v: 0.34), text: shown, accessibleDescription: shown)),
            ("subject", 0, VoiceVisualObject(id: "relation-ink", revision: 1, owner: .assistant, scope: .turn, kind: .path, points: [VoiceVisualPoint(u: 0.28, v: 0.62), VoiceVisualPoint(u: 0.62, v: 0.48)], accessibleDescription: "Outline")),
            ("relation", 500, VoiceVisualObject(id: "relation-arrow", revision: 1, owner: .assistant, scope: .turn, kind: .arrow, points: [VoiceVisualPoint(u: 0.28, v: 0.62), VoiceVisualPoint(u: 0.62, v: 0.48)], accessibleDescription: "Arrow")),
            ("question", 1000, VoiceVisualObject(id: "question-card", revision: 1, owner: .assistant, scope: .turn, kind: .card, text: shown, accessibleDescription: "Question")),
        ]
        let events = objects.enumerated().map { index, item in
            VoiceVisualEvent(sessionId: "explain", turnId: "turn", generationId: "local", sequence: index, type: .visualCue,
                              payload: .cue(VoiceVisualCue(cueId: item.0, phraseId: item.0, atMs: item.1, durationMs: 400, ops: [.upsert(item.2), .reveal(objectId: item.2.id, durationMs: 300)])))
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
            if case .text(let line, _) = grounded.payload {
                spoken.append(VoiceVisualSpokenPhrase(id: "model-\(spoken.count)", text: line))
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
        let overlay = diversifyOpening(talkDraw(events: events, phrases: phrases))
        let draft = VoiceVisualExplainTurn(phrases: phrases, events: events, speaksWhileDrawing: false, usedModelDraft: usedModelDraft, overlay: overlay)
        let armed = HeyClickyExplainBar.plan(for: draft) != nil
        return VoiceVisualExplainTurn(phrases: phrases, events: events, speaksWhileDrawing: armed, usedModelDraft: usedModelDraft, overlay: overlay)
    }

    /// A draft that is only a ring, or that is missing an arrow, ink, or card, gains those
    /// marks from the local outline. Fixture object ids are not copied.
    private static func supplement(_ drafted: VoiceVisualExplainTurn, local: VoiceVisualExplainTurn) -> VoiceVisualExplainTurn {
        var missing = Set(["ring", "arrow", "ink", "card"]).subtracting(overlayShapes(drafted.overlay))
        var events = drafted.events
        var seen = objectIDs(in: events)
        for event in local.events {
            guard let cue = event.cue else { continue }
            let added = cue.ops.compactMap { op -> String? in
                guard case .upsert(let object) = op else { return nil }
                return overlayShape(object.kind)
            }
            guard added.contains(where: { missing.contains($0) }) else { continue }
            let ids = cue.ops.compactMap { op -> String? in
                if case .upsert(let object) = op { return object.id }
                return nil
            }
            if ids.contains(where: { seen.contains($0) }) { continue }
            events.append(event)
            seen.formUnion(ids)
            missing.subtract(added)
            if missing.isEmpty { break }
        }
        let numbered = events.enumerated().map { index, event in
            var copy = event
            copy.sequence = index
            return copy
        }
        let phrases = drafted.phrases.isEmpty ? local.phrases : drafted.phrases
        return finish(phrases: phrases, events: numbered, usedModelDraft: true)
    }

    /// The first sentence keeps a ring and one other mark, so the bar does not open on a lone ring.
    private static func diversifyOpening(_ draw: TalkDraw) -> TalkDraw {
        func name(_ mark: TalkDraw.Mark) -> String {
            switch mark.shape {
            case .ring: return "ring"
            case .arrow: return "arrow"
            case .ink: return "ink"
            case .card: return "card"
            }
        }
        var marks = draw.marks
        if !marks.contains(where: { $0.at == 0 && name($0) == "ring" }),
           let ring = marks.firstIndex(where: { name($0) == "ring" }) {
            marks[ring].at = 0
        }
        let opening = Set(marks.filter { $0.at == 0 }.map(name))
        if opening.contains("ring"), opening.count < 2,
           let other = marks.firstIndex(where: { name($0) != "ring" && $0.at != 0 }) {
            marks[other].at = 0
        }
        return TalkDraw(screen: draw.screen, marks: marks)
    }

    private static func overlayShapes(_ draw: TalkDraw) -> Set<String> {
        Set(draw.marks.map { mark in
            switch mark.shape {
            case .ring: return "ring"
            case .arrow: return "arrow"
            case .ink: return "ink"
            case .card: return "card"
            }
        })
    }

    private static func overlayShape(_ kind: VoiceVisualKind) -> String? {
        switch kind {
        case .ring, .point, .frame, .highlight: return "ring"
        case .arrow, .connector: return "arrow"
        case .path, .underline: return "ink"
        case .label, .badge, .pill, .card: return "card"
        case .chart, .image, .box, .sphere, .cylinder, .cone, .plane: return nil
        }
    }

    private static func objectIDs(in events: [VoiceVisualEvent]) -> Set<String> {
        var ids: Set<String> = []
        for event in events {
            for op in event.cue?.ops ?? [] {
                if case .upsert(let object) = op { ids.insert(object.id) }
            }
        }
        return ids
    }

    private static func talkDraw(events: [VoiceVisualEvent], phrases: [VoiceVisualSpokenPhrase]) -> TalkDraw {
        var marks: [TalkDraw.Mark] = []
        for event in events {
            guard let cue = event.cue else { continue }
            let lastPhrase = max(phrases.count - 1, 0)
            let matched = phrases.firstIndex { $0.id == cue.phraseId }
            let raw = matched ?? min(marks.count, lastPhrase)
            let beat = min(max(raw, 0), min(TalkDraw.maxSentenceIndex, lastPhrase))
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
