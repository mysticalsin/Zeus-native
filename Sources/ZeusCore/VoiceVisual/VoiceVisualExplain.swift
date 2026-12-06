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

    /// Marks already due at the start of the turn. A spoken line is armed only after this frame
    /// has a ring, ink, and a card. A lone ring is not this frame.
    public var openingOverlay: TalkDraw { scheduledOverlay(at: 0) }

    /// Marks whose sentence is due at `elapsed`. Sentence starts, when the caller has them,
    /// hold a later beat until that sentence actually starts. With no starts, each beat waits
    /// `TalkDrawTiming.beatGap`. This does not play audio.
    public func scheduledOverlay(at elapsed: TimeInterval, audioStarts: [TimeInterval?] = []) -> TalkDraw {
        let due = Set(dueSentenceIndexes(at: elapsed, audioStarts: audioStarts))
        return TalkDraw(screen: overlay.screen, marks: overlay.marks.filter { due.contains($0.at) })
    }

    public func dueSentenceIndexes(at elapsed: TimeInterval, audioStarts: [TimeInterval?] = []) -> [Int] {
        let time = (elapsed.isFinite && elapsed > 0) ? elapsed : 0
        let maxBeat = overlay.marks.map(\.at).max() ?? 0
        let heard = audioStarts.contains { $0 != nil }
        var due: [Int] = []
        for beat in 0...maxBeat {
            if beat == 0 {
                due.append(0)
                continue
            }
            if heard, beat < audioStarts.count, let start = audioStarts[beat] {
                if start.isFinite, start <= time { due.append(beat) }
            } else if time + 0.000_001 >= TalkDrawTiming.beatGap * Double(beat) {
                due.append(beat)
            }
        }
        return due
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
        guard let local = localPlan(utterance, grounding: grounding) else { return nil }
        guard let modelJSON, let drafted = modelPlan(modelJSON, utterance: utterance, grounding: grounding) else {
            return local
        }
        guard !meetsDrawBar(drafted) else { return drafted }
        let events = supplement(drafted.events, local: local.events)
        let phrases = drafted.phrases.isEmpty ? local.phrases : drafted.phrases
        let completed = finish(phrases: phrases, events: events, usedModelDraft: true)
        return meetsDrawBar(completed) ? completed : local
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
            if case .text(let line, let phraseId) = grounded.payload {
                let id = phraseId.flatMap { $0.isEmpty ? nil : $0 } ?? "model-\(spoken.count)"
                if !spoken.contains(where: { $0.id == id }) {
                    spoken.append(VoiceVisualSpokenPhrase(id: id, text: line))
                }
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
        let overlay = talkDraw(events: events, phrases: phrases)
        let turn = VoiceVisualExplainTurn(phrases: phrases, events: events, speaksWhileDrawing: false, usedModelDraft: usedModelDraft, overlay: overlay)
        return VoiceVisualExplainTurn(phrases: phrases, events: events, speaksWhileDrawing: meetsDrawBar(turn), usedModelDraft: usedModelDraft, overlay: overlay)
    }

    /// Speech is armed only when the opening frame already has a ring, ink, and a card,
    /// and the finished overlay also has an arrow. A lone ring does not pass.
    private static func meetsDrawBar(_ turn: VoiceVisualExplainTurn) -> Bool {
        guard !turn.phrases.isEmpty, turn.openingOverlay.marks.count > 1 else { return false }
        let open = shapeNames(turn.openingOverlay)
        let done = shapeNames(turn.overlay)
        return open.isSuperset(of: ["ring", "ink", "card"])
            && open != Set(["ring"])
            && done.isSuperset(of: ["ring", "arrow", "ink", "card"])
    }

    private static func shapeNames(_ draw: TalkDraw) -> Set<String> {
        var names: Set<String> = []
        for mark in draw.marks {
            switch mark.shape {
            case .ring: names.insert("ring")
            case .arrow: names.insert("arrow")
            case .ink: names.insert("ink")
            case .card: names.insert("card")
            }
        }
        return names
    }

    /// A draft that is only a ring, or that has no drawable marks, gains the missing
    /// opening ink and card, the arrow, and the later card from the local outline.
    /// Fixture object ids are not copied from Roadster or the composer example.
    private static func supplement(_ events: [VoiceVisualEvent], local: [VoiceVisualEvent]) -> [VoiceVisualEvent] {
        var merged = events
        var have = coveredMarks(merged)
        var next = (merged.map(\.sequence).max() ?? -1) + 1
        for event in local {
            guard let cue = event.cue else { continue }
            let keys = markKeys(cue)
            let needed = keys.filter { VoiceVisualExplainRouter.requiredMarks.contains($0) && !have.contains($0) }
            guard !needed.isEmpty else { continue }
            var copy = event
            copy.sequence = next
            next += 1
            merged.append(copy)
            have.formUnion(keys)
            if VoiceVisualExplainRouter.requiredMarks.allSatisfy({ have.contains($0) }) { break }
        }
        return merged
    }

    private static let requiredMarks = ["ring@0", "ink@0", "card@0", "arrow@1", "card@2"]

    private static func coveredMarks(_ events: [VoiceVisualEvent]) -> Set<String> {
        var keys: Set<String> = []
        for event in events {
            guard let cue = event.cue else { continue }
            keys.formUnion(markKeys(cue))
        }
        return keys
    }

    private static func markKeys(_ cue: VoiceVisualCue) -> Set<String> {
        let beat = cue.atMs < 500 ? 0 : (cue.atMs < 1000 ? 1 : 2)
        var keys: Set<String> = []
        for op in cue.ops {
            guard case .upsert(let object) = op else { continue }
            switch object.kind {
            case .ring, .point, .frame, .highlight: keys.insert("ring@\(beat)")
            case .arrow, .connector: keys.insert("arrow@\(beat)")
            case .path, .underline: keys.insert("ink@\(beat)")
            case .label, .badge, .pill, .card: keys.insert("card@\(beat)")
            case .chart, .image, .box, .sphere, .cylinder, .cone, .plane: break
            }
        }
        return keys
    }

    private static func talkDraw(events: [VoiceVisualEvent], phrases: [VoiceVisualSpokenPhrase]) -> TalkDraw {
        var marks: [TalkDraw.Mark] = []
        for event in events {
            guard let cue = event.cue else { continue }
            let beat = beat(for: cue, phrases: phrases)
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

    /// A matching spoken line keeps the mark on that sentence. Otherwise `atMs` picks the beat,
    /// so an unmatched ring does not push the ink and the arrow onto later sentences by itself.
    private static func beat(for cue: VoiceVisualCue, phrases: [VoiceVisualSpokenPhrase]) -> Int {
        if let phraseId = cue.phraseId, let index = phrases.firstIndex(where: { $0.id == phraseId }) {
            return min(max(index, 0), TalkDraw.maxSentenceIndex)
        }
        if cue.atMs < 500 { return 0 }
        if cue.atMs < 1000 { return 1 }
        return min(2, TalkDraw.maxSentenceIndex)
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
